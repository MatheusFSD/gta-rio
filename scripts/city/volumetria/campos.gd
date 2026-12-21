extends RefCounted
## Os campos espaciais da volumetria: em qualquer ponto p da ilha, os parâmetros urbanísticos e a altura-alvo.
##  - Transição entre bairros: cada bairro pesa S(t) = 3t² - 2t³, t = 1/2 + d/banda, com d a distância assinada de p ao
##    território dele (positiva dentro) e a banda (50 a 110 m) do perfil: na divisa os dois valem 1/2. O vizinho só entra
##    se houver ligação urbana: o segmento de p até ele não pode cruzar mar, lagoa, serra, morro nem trilho.
##  - Ruído: FastNoiseLite (Simplex) de baixa frequência, N = clamp((ruido(p·f) + 1)/2, 0, 1): conjuntos coerentes.
##  - Centralidades: G(d) = A·exp(-d²/(2σ²)), só nos perfis em que cada uma vale.
##  - H_alvo = base + Σ G_i + ruido·(2N - 1), presa em [h_min, h_max] já interpolados; perto dos morros a Zona Sul baixa.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Perfis = preload("res://scripts/city/volumetria/perfis.gd")
const CEL := 12.0        # m: os pesos são calculados uma vez por célula desta grade e interpolados

var terr: Array = []     # {id, perfil, polys: [anel fechado], box}
var barreiras: Array = []   # polilinhas
var ilha: PackedVector2Array
var central: Array = []
var ruidos := {}
var ruido2 := FastNoiseLite.new()
var morros: Array = []
var _memo := {}

func _init(ctx: Dictionary, semente: int) -> void:
	for t in ctx.territorios:
		var pf := Perfis.de(t.id)
		if pf == "" or pf in Perfis.SEM_MISTURA: continue
		for p: PackedVector2Array in t.polys:
			var a := Geo.rdp(p + PackedVector2Array([p[0]]), 1.0)
			terr.append({"id": t.id, "perfil": pf, "anel": a, "box": Geo.caixa(a)})
	for p in [ctx.serra, ctx.lagoa] + ctx.morros:
		var a := Geo.rdp(p, 2.0)
		barreiras.append(a + PackedVector2Array([a[0]]))
	barreiras.append(Geo.rdp(ctx.trem, 1.0))
	ilha = Geo.rdp(ctx.ilha, 2.0)
	for m in [ctx.serra, ctx.favela] + ctx.morros: morros.append(Geo.rdp(m + PackedVector2Array([m[0]]), 1.5))
	for nome in Perfis.PERFIS:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 2
		n.frequency = float(Perfis.perfil(nome).f)
		n.seed = semente + 101
		ruidos[nome] = n
	ruido2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ruido2.frequency = .014
	ruido2.seed = semente + 211
	for c in Perfis.CENTRALIDADES:
		var linhas: Array = []
		for v in ctx.vias:
			if v.via in c.get("via", []): linhas.append(Geo.rdp(v.pts, 1.0))
		var pts: Array = c.get("pts", []).map(func(q): return Vector2(q[0], q[1]))
		if c.get("estacoes", false): pts.append_array(ctx.estacoes)
		central.append({"A": c.A, "s2": 2.0 * float(c.sigma) * float(c.sigma), "alc": float(c.sigma) * 3.2, "so": c.so, "linhas": linhas, "pts": pts})

static func norm01(v: float) -> float:
	return clampf((v + 1.0) * .5, 0.0, 1.0)

func _barrado(a: Vector2, b: Vector2) -> bool:
	for l: PackedVector2Array in barreiras:
		for i in l.size() - 1:
			if Geometry2D.segment_intersects_segment(a, b, l[i], l[i + 1]) != null: return true
	return not Geometry2D.is_point_in_polygon((a + b) * .5, ilha)

## {perfil: peso}, somando 1. dono: o perfil do bairro da quadra (vale sempre).
func pesos(p: Vector2, dono: String) -> Dictionary:
	if dono in Perfis.SEM_MISTURA: return {dono: 1.0}
	var k := "%s|%d|%d" % [dono, roundi(p.x / CEL), roundi(p.y / CEL)]
	if _memo.has(k): return _memo[k]
	var out := {}
	var soma := 0.0
	for t in terr:
		var banda: float = Perfis.perfil(t.perfil).banda
		if not (t.box as Rect2).grow(banda * .5).has_point(p): continue
		var r := Geo.perto(p, t.anel)
		var d: float = r[0] if Geometry2D.is_point_in_polygon(p, t.anel) else -float(r[0])
		var w := G.smooth(.5 + d / banda)
		if w <= .001: continue
		if t.perfil != dono and d < 0.0 and _barrado(p, r[1]): continue
		out[t.perfil] = maxf(float(out.get(t.perfil, 0.0)), w)
	if not out.has(dono): out[dono] = .5
	for q in out: soma += out[q]
	for q in out: out[q] /= soma
	_memo[k] = out
	return out

## Os parâmetros no ponto: números e pesos das tipologias interpolados; perfil: o dominante.
func em(p: Vector2, dono: String) -> Dictionary:
	var w := pesos(p, dono)
	var out := Perfis.perfil(dono)
	out["perfil"] = dono
	out["pesos"] = w
	if w.size() < 2: return out
	for k in Perfis.NUM: out[k] = 0.0
	var tip := {}
	for q in w:
		var pf := Perfis.perfil(q)
		for k in Perfis.NUM: out[k] += float(pf[k]) * float(w[q])
		for t in pf.tip: tip[t] = float(tip.get(t, 0.0)) + float(pf.tip[t]) * float(w[q])
	out["tip"] = tip
	return out

func gauss(p: Vector2, w: Dictionary) -> float:
	var s := 0.0
	for c in central:
		var af := 0.0
		for q in c.so: af += float(w.get(q, 0.0)) * float(c.so[q])
		if af < .01: continue
		var d := INF
		for l in c.linhas: d = minf(d, float(Geo.perto(p, l)[0]))
		for q: Vector2 in c.pts: d = minf(d, p.distance_to(q))
		if d < float(c.alc): s += af * float(c.A) * exp(-d * d / float(c.s2))
	return s

func altura_alvo(p: Vector2, prm: Dictionary) -> float:
	var w: Dictionary = prm.pesos
	var r := 0.0
	for q in w: r += float(w[q]) * (2.0 * norm01((ruidos[q] as FastNoiseLite).get_noise_2dv(p) * 1.5) - 1.0)
	var h: float = float(prm.base) + gauss(p, w) + float(prm.ruido) * r
	var zs := float(w.get("copacabana", 0.0)) + float(w.get("ipanema", 0.0)) + float(w.get("botafogo", 0.0))
	if zs > .05:   # os prédios baixam ao pé dos morros
		var d := INF
		for m in morros: d = minf(d, float(Geo.perto(p, m)[0]))
		h *= 1.0 - .45 * zs * exp(-d * d / (2.0 * 48.0 * 48.0))
	return clampf(h, float(prm.h_min), float(prm.h_max))

## O tecido antigo (sobrados) dentro do Centro e de Botafogo: manchas, não casas soltas.
func tecido_antigo(p: Vector2) -> float:
	return norm01(ruido2.get_noise_2dv(p) * 1.4)
