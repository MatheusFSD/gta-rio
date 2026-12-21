extends RefCounted
## A volumetria urbana da ilha, de ponta a ponta: contexto (contexto.gd) -> edificações em dados.
##   1. restrições e área construível de cada quadra      (restricoes.gd)
##   2. lugares especiais, que reservam as quadras deles   (especiais.gd)
##   3. por quadra: lotes com frente para a rua            (loteamento.gd), parâmetros e altura-alvo do lugar (campos.gd,
##      perfis.gd), tipologia e volumes                    (tipologias.gd); nas favelas, Poisson + Voronoi (favela.gd)
##   4. fora das quadras (rural, vila, beiras): lotes ao longo das estradas
## Toda edificação passa por aceitar(): contida no lote, fora de via, calçada, trilho, água e relevo, sem sobrepor
## outra, com o terreno viável. Se não passa, encolhe duas vezes; se ainda não passa, o lote fica vago.
## Determinístico: cada lote sorteia com a semente do lugar dele (SEMENTE, quadra, lote).
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Restricoes = preload("res://scripts/city/volumetria/restricoes.gd")
const Campos = preload("res://scripts/city/volumetria/campos.gd")
const Perfis = preload("res://scripts/city/volumetria/perfis.gd")
const Loteamento = preload("res://scripts/city/volumetria/loteamento.gd")
const Tip = preload("res://scripts/city/volumetria/tipologias.gd")
const Favela = preload("res://scripts/city/volumetria/favela.gd")
const Especiais = preload("res://scripts/city/volumetria/especiais.gd")
const SEMENTE := 1970
const CEL_E := 24.0
const CHANFRO := 4.0        # m: o raio da abertura que chanfra as esquinas (90° perde 1,7 m; 60°, 4 m)
const ESBELTEZ := 9.5       # altura máxima / espessura média da planta (2A/P)
const ENTERRA := .7        # m que o volume desce abaixo do ponto mais baixo do terreno
## Classes do chão (solo.gd): 1 grama, 2 concreto, 3 terra batida, 4 piso claro, 5 asfalto velho, 6 areia, 7 calçadão, 8 mato.
const SOLO := {"concreto": [2], "jardim": [1, 1, 2], "quintal": [3, 1, 1, 2], "terra": [3, 3, 8], "patio": [2, 5], "restinga": [6, 1, 8], "pasto": [8, 1, 3]}
const BASE_SOLO := {"centro": 2, "copacabana": 2, "ipanema": 1, "botafogo": 1, "urca": 1, "zona_norte": 3, "suburbio": 3, "periferia": 3, "porto": 2, "industrial": 2,
	"barra": 6, "rural": 8, "vila": 3, "favela": 3}
const FORA_DE_QUADRA := ["rural", "vila", "nucleo_0", "nucleo_1", "nucleo_2", "nucleo_3", "periferia", "zona_norte", "suburbio", "barra", "industrial"]

var ctx: Dictionary
var res
var campos
var ilha_in: PackedVector2Array
var edifs: Array = []
var lotes: Array = []
var quadras: Array = []        # {bairro, uso, lotes, edifs}
var chao_base: Array = []
var chao_lote: Array = []
var grade := {}
var motivos := {}
var tempos := {}
var _areas := {}
var _territorios: Array = []

func _init(c: Dictionary) -> void:
	ctx = c
	var t := Time.get_ticks_msec()
	res = Restricoes.new(ctx)
	campos = Campos.new(ctx, SEMENTE)
	ilha_in = Geo.maior(Geometry2D.offset_polygon(ctx.ilha, -4.0))
	for q in ctx.territorios:
		for p in q.polys: _territorios.append({"id": q.id, "poly": p, "box": Geo.caixa(p)})
	tempos["restricoes"] = Time.get_ticks_msec() - t

func sorteio(a: int, b: int, c := 0) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = G.semente(SEMENTE + a, b, c)
	return r

func gerar() -> void:
	var t := Time.get_ticks_msec()
	for q in ctx.quadras: quadras.append({"bairro": q.bairro, "uso": "lotes", "lotes": 0, "edifs": 0})
	var esp = Especiais.new(self)
	esp.construir()
	for i in esp.uso: quadras[i].uso = esp.uso[i]
	tempos["especiais"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	for i in quadras.size():
		if quadras[i].uso == "lotes": _quadra(i)
	tempos["quadras"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	for q in ctx.quadras: res.incluir(q.pts, "quadra")
	_estradas()
	tempos["estradas"] = Time.get_ticks_msec() - t
	for l in lotes:
		if l.quadra >= 0: quadras[l.quadra].lotes += 1
	for e in edifs:
		if e.quadra >= 0: quadras[e.quadra].edifs += 1

# ------------------------------------------------------------------------------------------ terreno
func altura(p: Vector2) -> float:
	var fx := clampf(p.x / 4.0, 0.0, ctx.nx - 1.001)
	var fz := clampf(p.y / 4.0, 0.0, ctx.nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var k: int = j * int(ctx.nx) + i
	var hf: PackedFloat32Array = ctx.hf
	return lerpf(lerpf(hf[k], hf[k + 1], fx - i), lerpf(hf[k + ctx.nx], hf[k + ctx.nx + 1], fx - i), fz - j)

func gradiente(p: Vector2) -> Vector2:
	return Vector2(altura(p + Vector2(3, 0)) - altura(p - Vector2(3, 0)), altura(p + Vector2(0, 3)) - altura(p - Vector2(0, 3))) / 6.0

## A costa e a lagoa no ponto: distância assinada até a água (negativa na água).
func terra_firme(p: Vector2) -> float:
	var k: int = clampi(roundi(p.y / 4.0), 0, ctx.nz - 1) * int(ctx.nx) + clampi(roundi(p.x / 4.0), 0, ctx.nx - 1)
	return minf(ctx.sdf_costa[k], -float(ctx.sdf_lagoa[k]) if float(ctx.sdf_lagoa[k]) > -200.0 else INF)

## O terreno sob a pegada: menor e maior altura (os lados a cada 1 m e os vértices da grade de 4 m por dentro).
func cota(p: PackedVector2Array) -> Vector2:
	var lo := INF
	var hi := -INF
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		var n := maxi(1, ceili(a.distance_to(b)))
		for k in n:
			var h := altura(a.lerp(b, float(k) / n))
			lo = minf(lo, h)
			hi = maxf(hi, h)
	var box := Geo.caixa(p)
	for y in range(ceili(box.position.y / 4.0), floori(box.end.y / 4.0) + 1):
		for x in range(ceili(box.position.x / 4.0), floori(box.end.x / 4.0) + 1):
			var q := Vector2(x, y) * 4.0
			if Geometry2D.is_point_in_polygon(q, p):
				var h := altura(q)
				lo = minf(lo, h)
				hi = maxf(hi, h)
	return Vector2(lo, hi)

# ------------------------------------------------------------------------------------------ áreas e registros
func bairro_em(p: Vector2) -> String:
	for n in ctx.nucleos.size():
		if p.distance_to(ctx.nucleos[n].p) < float(ctx.nucleos[n].r): return "nucleo_%d" % n
	for t in _territorios:
		if (t.box as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, t.poly): return t.id
	return ""

## A área construível da quadra: a quadra menos as restrições, simplificada para dentro (o simplificador pode avançar
## até .18 m, então antes recua .2). Pedaços estreitos demais saem.
func area_construivel(i: int) -> Array:
	if _areas.has(i): return _areas[i]
	var out: Array = []
	var fav: bool = Perfis.de(ctx.quadras[i].bairro) == "favela"
	for p: PackedVector2Array in res.livre(ctx.quadras[i].pts):
		for q: PackedVector2Array in Geo.solidos(Geometry2D.offset_polygon(p, -.2, Geometry2D.JOIN_MITER)):
			var s := G.limpar(Geo.rdp(q + PackedVector2Array([q[0]]), .18).slice(0, -1))
			if s.size() < 3 or Geo.area(s) < (14.0 if fav else 45.0): continue
			if Geometry2D.is_polygon_clockwise(s) or Geometry2D.triangulate_polygon(s).is_empty(): s = q
			if Geo.solidos(Geometry2D.offset_polygon(s, -1.2 if fav else -4.0)).is_empty(): continue   # canteiro, sobra de esquina
			if fav: out.append(s)
			else: out.append_array(_chanfrar(s))
	_areas[i] = out
	return out

## Chanfro de esquina: abertura morfológica (recua r e volta com junta reta). Os lados ficam onde estavam; as quinas
## são cortadas, tanto mais quanto mais agudas, e somem as pontas e os dentes que nenhuma parede teria.
static func _chanfrar(p: PackedVector2Array) -> Array:
	for r in [CHANFRO, CHANFRO * .5]:
		var out: Array = []
		var a := 0.0
		for q in Geo.solidos(Geometry2D.offset_polygon(p, -r, Geometry2D.JOIN_MITER)):
			for w in Geo.solidos(Geometry2D.offset_polygon(q, r, Geometry2D.JOIN_SQUARE)):
				var x := G.limpar(G.maior(Geometry2D.intersect_polygons(w, p)))
				if x.size() < 3 or Geo.area(x) < 45.0 or Geometry2D.triangulate_polygon(x).is_empty(): continue
				var novo := true
				for y in out: novo = novo and G.area_comum(x, y) < .5
				if not novo: continue
				out.append(x)
				a += Geo.area(x)
		if a > Geo.area(p) * .86: return out
	return [p]

func chao(p: PackedVector2Array, classe: int) -> void:
	chao_lote.append([p, classe])

func reservar_area(p: PackedVector2Array, tipo: String) -> void:
	res.incluir(p, tipo)

func novo_lote(l: Dictionary, bairro: String, quadra: int, vago: bool) -> int:
	lotes.append({"id": lotes.size(), "bairro": bairro, "quadra": quadra, "poly": l.poly, "area": l.area, "via": l.via, "vago": vago, "esquina": l.esquina})
	return lotes.size() - 1

static func _escalar(e: Dictionary, c: Vector2, k: float) -> void:
	var f := func(p: PackedVector2Array) -> PackedVector2Array:
		var o := PackedVector2Array()
		for q in p: o.append(c + (q - c) * k)
		return o
	e.pegada = f.call(e.pegada)
	for v in e.vols: v.p = f.call(v.p)

## Baixa a edificação até perto de h, em pavimentos inteiros; os volumes que ficariam acima saem.
func _rebaixar(e: Dictionary, h: float) -> void:
	var n := maxi(1, floori(h / float(e.pd)))
	var topo := n * float(e.pd) + .9
	var vols: Array = []
	for v in e.vols:
		if float(v.z0) > topo - 2.0: continue
		if float(v.z1) > topo:
			v.z1 = topo
			v.z2 = topo
			v.c = "laje"
		vols.append(v)
	e.vols = vols
	e.pav = n
	e.h = 0.0
	for v in vols: e.h = maxf(e.h, float(v.z2))

func _rejeita(motivo: String, e: Dictionary) -> String:
	var k := "%s/%s" % [motivo, e.tip]
	motivos[k] = int(motivos.get(k, 0)) + 1
	return motivo

func _problema(e: Dictionary, l: Dictionary, especial: bool) -> String:
	var p: PackedVector2Array = e.pegada
	if p.size() < 3 or Geo.area(p) < 5.0: return "pequena"
	if G.fora(p, l.poly) > .1: return "fora do lote"
	for q in p:
		if terra_firme(q) < 3.0: return "água"
	var c: String = res.conflito(p, .05, "reserva" if especial else "")
	if c != "": return c
	for i in vizinhas(Geo.caixa(p)):
		if G.area_comum(p, edifs[i].pegada) > .05: return "sobreposição"
	return ""

## Confere e registra. e: de tipologias.gd; l: o lote. Devolve se entrou.
func aceitar(e: Dictionary, l: Dictionary, bairro: String, quadra: int, lote: int, especial := false) -> bool:
	# Só as formas recortadas (os retângulos com telhado não têm agulha).
	var fina := G.quina_minima(e.pegada) < 50.0
	for v in e.vols: fina = fina or v.c == "laje" and G.quina_minima(v.p) < 40.0
	if fina:
		var antes: PackedVector2Array = e.pegada
		e.pegada = G.abrir(antes, .8)
		for v in e.vols:
			if v.p == antes: v.p = e.pegada
			else:
				if v.c == "laje": v.p = G.abrir(v.p, .8)
				if (v.p as PackedVector2Array).size() >= 3 and G.fora(v.p, e.pegada) > .1:   # a pegada perdeu um pedaço: o volume também
					v.p = G.abrir(G.maior(Geometry2D.intersect_polygons(v.p, e.pegada)), .5)
					v.c = "laje"
			for r in [1.3, 2.0, 2.8]:
				if v.c == "laje" and (v.p as PackedVector2Array).size() >= 3 and G.quina_minima(v.p) < 25.0: v.p = G.abrir(v.p, r)
	e.vols = e.vols.filter(func(v): return (v.p as PackedVector2Array).size() >= 3)
	if (e.pegada as PackedVector2Array).size() < 3 or e.vols.is_empty():
		_rejeita("pequena", e)
		return false
	# Esbeltez: numa sobra estreita de quadra não sobe prédio alto; ele baixa até a altura que a planta sustenta.
	if not especial and float(e.h) > 9.0 and not (e.tip in ["barraco", "casebre"]):
		var lim := G.espessura(e.pegada) * ESBELTEZ
		if e.tip != "patio" and Geo.area(e.pegada) < Geo.area(Geometry2D.convex_hull(e.pegada).slice(0, -1)) * .8: lim = minf(lim, 10.0)   # planta recortada entre becos: até 3 pavimentos
		if lim < 9.0 and G.espessura(e.pegada) < 1.6:
			_rejeita("esbelta", e)
			return false
		if float(e.h) > lim: _rebaixar(e, maxf(lim, 6.0))
	var c := Geo.caixa(e.pegada).get_center()
	var prob := ""
	for tentativa in 3:
		prob = _problema(e, l, especial)
		var ct := cota(e.pegada) if prob == "" else Vector2.ZERO
		if prob == "":
			var lim := 2.3
			if e.tip in ["barraco", "casebre"]: lim = 5.2
			elif e.tip in ["galpao", "armazem", "hangar", "estadio"]: lim = 2.8
			elif float(e.h) > 9.0: lim = clampf(float(e.h) * .28, 2.6, 5.5)
			if ct.y - ct.x > lim: prob = "terreno"
		if prob == "":
			var id := edifs.size()
			var cx := G.extensao(e.pegada, e.t, G.normal(e.t))
			var v: Dictionary = ctx.vias[l.via] if int(l.via) >= 0 else {}
			var y0 := ct.y + .06   # a soleira fica no ponto mais alto do terreno: nada enterrado
			edifs.append({"id": id, "bairro": bairro, "quadra": quadra, "lote": lote, "tip": e.tip, "pos": Vector3(c.x, y0, c.y), "yaw": G.yaw(e.t), "pegada": e.pegada, "larg": cx.size.x, "prof": cx.size.y,
				"h": e.h, "pav": e.pav, "pd": e.pd, "ht": e.ht, "via": int(l.via), "rua": String(v.get("nome", "")), "cat": String(v.get("cat", "")), "frente": -G.normal(e.t), "recuos": e.recuos,
				"semente": G.semente(SEMENTE, lote, id), "base": ct.x - ENTERRA, "desnivel": ct.y - ct.x, "vols": e.vols, "to": e.to, "ca": e.ca, "especial": especial})
			var box := Geo.caixa(e.pegada)
			for y in range(floori(box.position.y / CEL_E), floori(box.end.y / CEL_E) + 1):
				for x in range(floori(box.position.x / CEL_E), floori(box.end.x / CEL_E) + 1):
					var key := Vector2i(x, y)
					if not grade.has(key): grade[key] = []
					grade[key].append(id)
			return true
		_escalar(e, c, .92 if tentativa == 0 else .84)
	_rejeita(prob, e)
	return false

func vizinhas(box: Rect2) -> Array:
	var vis := {}
	for y in range(floori(box.position.y / CEL_E), floori(box.end.y / CEL_E) + 1):
		for x in range(floori(box.position.x / CEL_E), floori(box.end.x / CEL_E) + 1):
			for i in grade.get(Vector2i(x, y), []):
				if not vis.has(i) and Geo.caixa(edifs[i].pegada).intersects(box): vis[i] = true
	return vis.keys()

# ------------------------------------------------------------------------------------------ quadras
func _borda_em(q: PackedVector2Array, alvo: Array, d: float) -> float:
	var n := 0
	var perto := 0
	var r := Geo.reamostrar(q, 6.0)
	for p in r:
		n += 1
		for a: PackedVector2Array in alvo:
			if Geometry2D.is_point_in_polygon(p, a) or G.dist_borda(a, p) < d:
				perto += 1
				break
	return float(perto) / maxf(n, 1.0)

func _quadra(i: int) -> void:
	var q: Dictionary = ctx.quadras[i]
	var pf := Perfis.de(q.bairro)
	var areas := area_construivel(i)
	if pf == "" or areas.is_empty():
		quadras[i].uso = "canteiro"
		_base(q.pts, 1)
		return
	# A faixa entre a avenida e a praia (calçadão) e a margem da lagoa ficam livres.
	if pf in ["copacabana", "ipanema", "botafogo", "urca"]:
		var uso := ""
		if _borda_em(q.pts, ctx.praias, 7.0) > .22: uso = "orla"
		elif _borda_em(q.pts, [ctx.lagoa], 9.0) > .22: uso = "margem_da_lagoa"
		if uso != "":
			quadras[i].uso = uso
			for p in areas: _base(p, 7 if uso == "orla" else 1)
			return
	for k in areas.size():
		var P: PackedVector2Array = areas[k]
		_base(P, int(BASE_SOLO.get(pf, 2)))
		if pf == "favela": _favela(i, P, q.bairro, k)
		else: _lotear(i, P, q.bairro, pf, k)

## O chão de fundo da quadra entra 1,4 m por baixo da calçada (a malha dela cobre): não sobra uma tira de mato na divisa.
func _base(p: PackedVector2Array, classe: int) -> void:
	for q in Geo.solidos(Geometry2D.offset_polygon(p, 1.4)): chao_base.append([q, classe])

func _favela(i: int, P: PackedVector2Array, bairro: String, k: int) -> void:
	var pr := Perfis.perfil("favela")
	pr["perfil"] = "favela"
	for c in Favela.ocupar(P, pr, self, sorteio(77, i, k), i):
		var id := novo_lote(c.lote, bairro, i, false)
		var algum := false
		for e in c.edifs: algum = aceitar(e, c.lote, bairro, i, id) or algum
		lotes[id].vago = not algum

func _lotear(i: int, P: PackedVector2Array, bairro: String, pf: String, k: int) -> void:
	var rng := sorteio(11, i, k)
	var lt = Loteamento.new(P, res, rng)
	var r: Dictionary = lt.lotear(func(p: Vector2) -> Dictionary: return campos.em(p, pf))
	for l in r.lotes: _lote(l, bairro, pf, i)
	for m: PackedVector2Array in r.miolo:   # o que sobra no meio da quadra: pátio, quintal, campo
		if Geo.area(m) > 60.0: chao_lote.append([m, [2, 1, 1][G.semente(i, k, 5) % 3] if pf == "centro" else ([1, 3][G.semente(i, k, 6) % 2] if pf in ["suburbio", "zona_norte", "periferia"] else int({"porto": 5, "industrial": 5, "barra": 8, "copacabana": 1}.get(pf, 1)))])

func _lote(l: Dictionary, bairro: String, pf: String, quadra: int) -> void:
	var rng := sorteio(23, quadra + 1000, lotes.size())
	var pr: Dictionary = campos.em(l.meio, pf)
	var id := novo_lote(l, bairro, quadra, true)
	var v: Dictionary = ctx.vias[l.via]
	var solos: Array = SOLO.get(String(pr.solo), [2])
	var classe: int = solos[rng.randi() % solos.size()]
	if pf == "urca" and (l.meio as Vector2).y < 1165.0:   # a enseada de Botafogo: jardim entre a avenida e a água
		chao_lote.append([l.poly, 1])
		return
	if rng.randf() < float(pr.vazio):
		chao_lote.append([l.poly, (5 if rng.randf() < .7 else 3) if pf in ["centro", "copacabana", "porto", "industrial"] else (8 if rng.randf() < .7 else 3)])
		return
	var h: float = campos.altura_alvo(l.meio, pr) * rng.randf_range(.88, 1.13)
	var antigo: float = campos.tecido_antigo(l.meio)
	if pf == "centro" and v.cat != "arterial" and antigo < .34:   # as manchas de sobrados: 2 a 4 pavimentos
		h *= lerpf(.32, .55, rng.randf())
		pr.h_min = 6.5
		pr.tip = {"alinhado": .8, "patio": .2}
	elif pf == "copacabana" and antigo < .22 and v.cat != "arterial":
		h *= .5
		pr.h_min = 9.0
	if v.cat == "arterial" and pf in ["centro", "copacabana", "ipanema", "botafogo"]: h = minf(h * 1.12, float(pr.h_max))
	var est := 0.0
	for e: Vector2 in ctx.estacoes: est = maxf(est, exp(-(l.meio as Vector2).distance_squared_to(e) / (2.0 * 90.0 * 90.0)))
	var out := Tip.edificar(l, pr, h, rng, {"cat": v.cat, "estacao": est * .7})
	var algum := false
	for e in out: algum = aceitar(e, l, bairro, quadra, id) or algum
	lotes[id].vago = not algum
	chao_lote.append([l.poly, classe])

# ------------------------------------------------------------------------------------------ fora das quadras
## Ao longo das estradas e das ruas sem quadra atrás (rural, vila, beira da periferia e da Barra): glebas com frente
## para a via, dos dois lados, com muitos vazios.
func _estradas() -> void:
	for vi in ctx.vias.size():
		var v: Dictionary = ctx.vias[vi]
		if not (v.cat in ["estrada", "terra", "arterial", "coletora", "local"]) or not v.tunel.is_empty(): continue
		var linha: PackedVector2Array = Geo.reamostrar(v.pts, 3.0)
		for lado in [-1.0, 1.0]: _beira(vi, linha, float(lado), float(v.ext))

func _beira(vi: int, linha: PackedVector2Array, lado: float, ext: float) -> void:
	var L := Geo.comprimento(linha)
	if L < 14.0: return
	var rng := sorteio(41, vi, 1 if lado > 0.0 else 2)
	var acum := PackedFloat32Array([0.0])
	for i in linha.size() - 1: acum.append(acum[i] + linha[i].distance_to(linha[i + 1]))
	var em := func(s: float) -> Array:
		var i := clampi(acum.bsearch(s) - 1, 0, linha.size() - 2)
		var t := (linha[mini(i + 2, linha.size() - 1)] - linha[maxi(i - 1, 0)]).normalized()
		var f := clampf((s - acum[i]) / maxf(acum[i + 1] - acum[i], 1e-4), 0.0, 1.0)
		return [linha[i].lerp(linha[i + 1], f), t, G.normal(t) * lado]
	var s := 5.0 + rng.randf() * 6.0
	while s < L - 8.0:
		var a: Array = em.call(s)
		var q: Vector2 = (a[0] as Vector2) + (a[2] as Vector2) * (ext + 7.0)
		var b := bairro_em(q)
		if not (b in FORA_DE_QUADRA) or res.conflito(G.ret(q, Vector2.RIGHT, 1.0, 1.0)) != "":
			s += 6.0
			continue
		var pf := Perfis.de(b)
		var pr: Dictionary = campos.em(q, pf)
		var w := minf(rng.randf_range(pr.frente_min, pr.frente_max), L - 4.0 - s)
		if w < float(pr.frente_min) * .6: break
		var d := rng.randf_range(pr.prof_min, pr.prof_max)
		var z: Array = em.call(s + w)
		s += w + (0.0 if pf != "rural" else rng.randf() * 14.0)
		if rng.randf() < float(pr.vazio): continue
		var o1: Vector2 = a[0] + a[2] * (ext + .15)
		var o2: Vector2 = z[0] + z[2] * (ext + .15)
		var cel := PackedVector2Array([o1, o2, o2 + (z[2] as Vector2) * d, o1 + (a[2] as Vector2) * d])
		if Geo.area_assinada(cel) < 0.0: cel.reverse()
		if Geometry2D.triangulate_polygon(cel).is_empty(): continue
		var terra: PackedVector2Array = G.maior(Geometry2D.intersect_polygons(cel, ilha_in))
		if terra.size() < 3: continue
		var poly: PackedVector2Array = G.limpar(G.maior(res.livre(terra)))
		if poly.size() < 3 or Geo.area(poly) < w * d * .55: continue
		var tg := (o2 - o1).normalized()
		var n: Vector2 = a[2]
		if tg.cross(n) < 0.0: tg = -tg
		n = G.normal(tg)
		var ex := G.extensao(poly, tg, n)
		var l := {"poly": poly, "box": Geo.caixa(poly), "area": Geo.area(poly), "a": o1, "b": o2, "t": tg, "n": n, "meio": (o1 + o2) * .5 + n, "via": vi, "larg": ex.size.x, "prof": ex.size.y, "v0": ex.position.y,
			"esquina": false, "lado_esq": 1.0}
		var tipos := PackedByteArray()
		for i in poly.size():
			var p1 := poly[i]
			var p2 := poly[(i + 1) % poly.size()]
			var dd := (p2 - p1).normalized()
			tipos.append(1 if absf(dd.dot(n)) > .6 else (0 if ((p1 + p2) * .5).dot(n) < ex.position.y + ex.size.y * .4 else 2))
		l["lados"] = tipos
		_lote(l, b, pf, -1)
		res.incluir(poly, "lote")
