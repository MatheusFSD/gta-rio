extends RefCounted
## Traçado da Estrada da Serra sobre a topografia preliminar (Etapa 0, item 4.2; Etapa 4, item 8.2).
## A* num espaço de estados (célula, rumo): o rumo é um de 16 (vizinhos de 8 e de "cavalo" da grade), e cada passo
## só pode girar um rumo (≈ 22,5°) — curvatura máxima rígida; a inclinação ao longo do passo tem limite rígido
## (INCL_MAX) e o custo de cada passo é
##     J = Δs · [1 + λg·(i/iref)² + λκ·(κ/κref)² + λc·P]
## com i a rampa, κ = Δθ/Δs a curvatura do passo e P a penalidade de encosta transversal (corte e aterro).
## Depois: simplificação (RDP), suavização (Catmull-Rom centrípeta), relaxamento das curvas abaixo do raio mínimo
## e conferência de rampa e região permitida.
const Geo = preload("geo.gd")

const CEL := 10.0
const DIRS := [Vector2i(1, 0), Vector2i(2, 1), Vector2i(1, 1), Vector2i(1, 2), Vector2i(0, 1), Vector2i(-1, 2), Vector2i(-1, 1), Vector2i(-2, 1),
	Vector2i(-1, 0), Vector2i(-2, -1), Vector2i(-1, -1), Vector2i(-1, -2), Vector2i(0, -1), Vector2i(1, -2), Vector2i(1, -1), Vector2i(2, -1)]
const INCL_MAX := .12       # rígido, sobre o terreno suavizado (o greide final, com corte e aterro, fica em ≤ 10%)
const INCL_REF := .07
const KAPPA_REF := 1.0 / 45.0
const LAMBDA_G := 2.2
const LAMBDA_K := .9
const LAMBDA_C := .6
const R_MIN := 24.0          # m: raio mínimo da estrada de serra depois da suavização

var topo
var box := Rect2()
var w := 0
var hgt := 0
var alt := PackedFloat32Array()
var livre := PackedByteArray()
var relatorio := {}

func _init(t, regiao: Rect2, permitido: Callable) -> void:
	topo = t
	box = regiao
	w = int(regiao.size.x / CEL) + 1
	hgt = int(regiao.size.y / CEL) + 1
	alt.resize(w * hgt)
	livre.resize(w * hgt)
	for j in hgt:
		for i in w:
			var p := _pos(i, j)
			alt[j * w + i] = t.altura_suave(p, 8.0)
			livre[j * w + i] = 1 if permitido.call(p) else 0

func _pos(i: int, j: int) -> Vector2:
	return box.position + Vector2(i, j) * CEL

func _cel(p: Vector2) -> Vector2i:
	return Vector2i(clampi(roundi((p.x - box.position.x) / CEL), 0, w - 1), clampi(roundi((p.y - box.position.y) / CEL), 0, hgt - 1))

static func rumo_de(d: Vector2) -> int:
	var best := 0
	var bd := -2.0
	for k in 16:
		var dd := Vector2(DIRS[k]).normalized().dot(d.normalized())
		if dd > bd:
			bd = dd
			best = k
	return best

## Rota pelos pontos (o primeiro e o último com rumo dado: continuidade com a rua que chega e a que sai).
func rota(pontos: Array, rumo_ini: Vector2, rumo_fim: Vector2) -> PackedVector2Array:
	var bruto := PackedVector2Array([pontos[0]])
	var h0 := rumo_de(rumo_ini)
	var expandidos := 0
	for k in pontos.size() - 1:
		var alvo_h := rumo_de(rumo_fim) if k == pontos.size() - 2 else -1
		var r := _astar(pontos[k], h0, pontos[k + 1], alvo_h)
		expandidos += int(r.exp)
		if r.pts.is_empty():
			relatorio["falhou_trecho"] = k
			bruto.append(pontos[k + 1])
			continue
		var pts: PackedVector2Array = r.pts
		for q in range(1, pts.size()): bruto.append(pts[q])
		bruto[bruto.size() - 1] = pontos[k + 1]
		h0 = int(r.rumo)
	relatorio["estados_expandidos"] = expandidos
	relatorio["pontos_brutos"] = bruto.size()
	return _acabar(bruto, pontos)

func _astar(a: Vector2, h0: int, b: Vector2, alvo_h: int) -> Dictionary:
	var ca := _cel(a)
	var cb := _cel(b)
	var n := w * hgt * 16
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(1e30)
	var de := PackedInt32Array()
	de.resize(n)
	de.fill(-1)
	var fechado := PackedByteArray()
	fechado.resize(n)
	var hf := PackedFloat32Array()
	var hi := PackedInt32Array()
	var s0 := (ca.y * w + ca.x) * 16 + h0
	g[s0] = 0.0
	_push(hf, hi, 0.0, s0)
	var pb := _pos(cb.x, cb.y)
	var fim := -1
	var exp := 0
	while not hi.is_empty():
		var s := _pop(hf, hi)
		if fechado[s]: continue
		fechado[s] = 1
		exp += 1
		var c := s / 16
		var hd := s % 16
		var ci := c % w
		var cj := c / w
		if ci == cb.x and cj == cb.y and (alvo_h < 0 or absi(posmod(hd - alvo_h + 8, 16) - 8) <= 1):
			fim = s
			break
		var hc := alt[c]
		for dh in [-1, 0, 1]:
			var nh := posmod(hd + dh, 16)
			var dv: Vector2i = DIRS[nh]
			var ni := ci + dv.x
			var nj := cj + dv.y
			if ni < 0 or nj < 0 or ni >= w or nj >= hgt: continue
			var nc := nj * w + ni
			if not livre[nc]: continue
			var ns := nc * 16 + nh
			if fechado[ns]: continue
			var L := Vector2(dv).length() * CEL
			var incl := (alt[nc] - hc) / L
			if absf(incl) > INCL_MAX: continue
			var dtheta := absf(Vector2(DIRS[hd]).angle_to(Vector2(dv)))
			var kap := dtheta / L
			var meio := (_pos(ci, cj) + _pos(ni, nj)) * .5
			var nrm := Vector2(-dv.y, dv.x).normalized()
			var lateral := absf(topo.gradiente(meio, 6.0).dot(nrm))
			var custo := L * (1.0 + LAMBDA_G * pow(incl / INCL_REF, 2) + LAMBDA_K * pow(kap / KAPPA_REF, 2) + LAMBDA_C * pow(lateral / .35, 2))
			var ng := g[s] + custo
			if ng < g[ns]:
				g[ns] = ng
				de[ns] = s
				_push(hf, hi, ng + _pos(ni, nj).distance_to(pb), ns)
	if fim < 0:
		var md := INF
		var mp := Vector2.ZERO
		for q in fechado.size():
			if fechado[q]:
				var cq := q / 16
				var pq := _pos(cq % w, cq / w)
				if pq.distance_to(pb) < md:
					md = pq.distance_to(pb)
					mp = pq
		relatorio["mais_perto"] = [mp, md, livre[cb.y * w + cb.x], alt[cb.y * w + cb.x]]
		return {"pts": PackedVector2Array(), "exp": exp, "rumo": h0}
	var rev := PackedVector2Array()
	var k := fim
	while k != -1:
		var c := k / 16
		rev.append(_pos(c % w, c / w))
		k = de[k]
	rev.reverse()
	rev[0] = a
	return {"pts": rev, "exp": exp, "rumo": fim % 16}

## Simplifica, suaviza e relaxa as curvas fechadas (mantendo as pontas e os pontos obrigatórios), e confere.
func _acabar(bruto: PackedVector2Array, fixos: Array) -> PackedVector2Array:
	var simp := Geo.rdp(bruto, 3.0)
	for p in fixos:
		var tem := false
		for q in simp:
			if q.distance_to(p) < .5: tem = true
		if not tem:   # um ponto obrigatório (o mirante) nunca sai da rota
			var info := Geo.perto(p, simp)
			simp.insert(int(info[2]) + 1, p)
	var pts := Geo.suave(simp, false, 5.0)
	var voltas := 0
	while voltas < 60:
		var rmin := INF
		var mexe := PackedVector2Array(pts)
		var mudou := false
		for i in range(2, pts.size() - 2):
			var r := raio(pts, i)
			rmin = minf(rmin, r)
			if r >= R_MIN: continue
			var fixo := false
			for p in fixos:
				if pts[i].distance_to(p) < 6.0: fixo = true
			if fixo: continue
			var alvo := (pts[i - 2] + pts[i - 1] * 4.0 + pts[i + 1] * 4.0 + pts[i + 2]) / 10.0
			if topo.lagoa(alvo) < -2.0 and topo.costa(alvo) > 8.0:
				mexe[i] = pts[i].lerp(alvo, .6)
				mudou = true
		pts = mexe
		voltas += 1
		if not mudou: break
	var rmin2 := INF
	for i in range(1, pts.size() - 1): rmin2 = minf(rmin2, raio(pts, i))
	relatorio["raio_minimo"] = rmin2
	relatorio["relaxamentos"] = voltas
	relatorio["comprimento"] = Geo.comprimento(pts)
	var imax := 0.0
	var rp := Geo.reamostrar(pts, 10.0)
	for i in rp.size() - 1: imax = maxf(imax, absf(topo.altura_suave(rp[i + 1], 8.0) - topo.altura_suave(rp[i], 8.0)) / maxf(rp[i].distance_to(rp[i + 1]), .1))
	relatorio["rampa_max_terreno"] = imax
	return pts

## Raio do círculo pelos três pontos (i-1, i, i+1).
static func raio(pts: PackedVector2Array, i: int) -> float:
	var a := pts[i - 1]
	var b := pts[i]
	var c := pts[i + 1]
	var cr := absf((b - a).cross(c - a))
	if cr < 1e-6: return INF
	return a.distance_to(b) * b.distance_to(c) * c.distance_to(a) / (2.0 * cr)

static func _push(hf: PackedFloat32Array, hi: PackedInt32Array, f: float, i: int) -> void:
	hf.append(f)
	hi.append(i)
	var k := hf.size() - 1
	while k > 0:
		var p := (k - 1) >> 1
		if hf[p] <= hf[k]: break
		var tf := hf[p]
		hf[p] = hf[k]
		hf[k] = tf
		var ti := hi[p]
		hi[p] = hi[k]
		hi[k] = ti
		k = p

static func _pop(hf: PackedFloat32Array, hi: PackedInt32Array) -> int:
	var top := hi[0]
	var last := hf.size() - 1
	hf[0] = hf[last]
	hi[0] = hi[last]
	hf.resize(last)
	hi.resize(last)
	var k := 0
	while true:
		var l := 2 * k + 1
		if l >= last: break
		var m := l
		if l + 1 < last and hf[l + 1] < hf[l]: m = l + 1
		if hf[k] <= hf[m]: break
		var tf := hf[m]
		hf[m] = hf[k]
		hf[k] = tf
		var ti := hi[m]
		hi[m] = hi[k]
		hi[k] = ti
		k = m
	return top
