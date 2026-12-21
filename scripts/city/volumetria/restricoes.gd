extends RefCounted
## Onde não se constrói: vias com calçada (o eixo real do 3D), cruzamentos, trilho e estações, bocas de túnel,
## relevo, lagoa, praias, pista e as reservas (marcos). Tudo em polígonos com tipo, numa grade espacial; e o índice
## das vias para saber que rua uma testada tem na frente.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const CEL := 40.0
const CEL_V := 24.0
const FOLGA := .1         # m entre a calçada e a edificação
const FRENTE := ["arterial", "coletora", "local", "estrada", "terra", "beco", "viela", "acesso"]

var ctx: Dictionary
var polys: Array = []      # PackedVector2Array
var tipos: PackedStringArray = []
var caixas: Array = []
var grade := {}
var seg_a := PackedVector2Array()
var seg_b := PackedVector2Array()
var seg_v := PackedInt32Array()
var grade_v := {}

func _init(c: Dictionary) -> void:
	ctx = c
	for i in ctx.vias.size(): _via(i)
	for J in ctx.juncoes: incluir(J.poly, "cruzamento")
	if (ctx.trem as PackedVector2Array).size() > 1:
		for p in _pedacos(ctx.trem, 60.0):
			for f in Geo.faixa(p, 5.6): incluir(f, "ferrovia")
		for e in ctx.get("plataformas", []):
			incluir(G.ret(e.p, e.t, 38.0, 10.4), "ferrovia")
	for b in ctx.bocas: incluir(G.ret((b.p as Vector2) + (b.t as Vector2) * 1.0, b.t, 10.0, float(b.ext) + 15.5), "tunel")
	incluir(ctx.serra, "relevo")
	for m: PackedVector2Array in ctx.morros:
		for parte in Geo.solidos(Geometry2D.clip_polygons(m, ctx.favela)): incluir(parte, "relevo")
	incluir(Geo.maior(Geometry2D.offset_polygon(ctx.lagoa, 4.0)), "agua")
	for p in ctx.praias: incluir(p, "praia")
	for p in ctx.pista: incluir(Geo.maior(Geometry2D.offset_polygon(p, 8.0)), "pista")
	for l in ctx.largos: incluir(Geo.circulo(l[0], l[1]), "largo")

static func _pedacos(pts: PackedVector2Array, comp: float) -> Array:
	var out: Array = []
	var at := PackedVector2Array([pts[0]])
	var s := 0.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var n := maxi(1, ceili(a.distance_to(b) / comp))
		for k in range(1, n + 1):
			var q := a.lerp(b, float(k) / n)
			s += at[at.size() - 1].distance_to(q)
			at.append(q)
			if s >= comp:
				out.append(at)
				at = PackedVector2Array([q])
				s = 0.0
	if at.size() > 1: out.append(at)
	return out

func _via(i: int) -> void:
	var v: Dictionary = ctx.vias[i]
	var pts: PackedVector2Array = v.pts
	var acum := 0.0
	var partes: Array = [PackedVector2Array()]
	# Fora do trecho em túnel (lá em cima é a serra, que já é restrição).
	for k in pts.size():
		if k > 0: acum += pts[k - 1].distance_to(pts[k])
		var dentro := false
		for t: Vector2 in v.tunel: dentro = dentro or (acum > t.x + 1.0 and acum < t.y - 1.0)
		if dentro:
			if not (partes[-1] as PackedVector2Array).is_empty(): partes.append(PackedVector2Array())
		else:
			var u: PackedVector2Array = partes[-1]
			u.append(pts[k])
			partes[-1] = u
	for p: PackedVector2Array in partes:
		if p.size() < 2: continue
		for pc in _pedacos(p, 60.0):
			for f in Geo.faixa(pc, float(v.ext) + FOLGA, true): incluir(f, "via")
		if not (v.cat in FRENTE): continue
		for k in p.size() - 1:
			var id := seg_a.size()
			seg_a.append(p[k])
			seg_b.append(p[k + 1])
			seg_v.append(i)
			var r: float = float(v.ext) + 9.0
			for x in range(floori((minf(p[k].x, p[k + 1].x) - r) / CEL_V), floori((maxf(p[k].x, p[k + 1].x) + r) / CEL_V) + 1):
				for y in range(floori((minf(p[k].y, p[k + 1].y) - r) / CEL_V), floori((maxf(p[k].y, p[k + 1].y) + r) / CEL_V) + 1):
					var key := Vector2i(x, y)
					if not grade_v.has(key): grade_v[key] = PackedInt32Array()
					var arr: PackedInt32Array = grade_v[key]
					arr.append(id)
					grade_v[key] = arr

func incluir(p: PackedVector2Array, tipo: String) -> void:
	if p.size() < 3: return
	var id := polys.size()
	var box := Geo.caixa(p)
	polys.append(p)
	tipos.append(tipo)
	caixas.append(box)
	for y in range(floori(box.position.y / CEL), floori(box.end.y / CEL) + 1):
		for x in range(floori(box.position.x / CEL), floori(box.end.x / CEL) + 1):
			var key := Vector2i(x, y)
			if not grade.has(key): grade[key] = []
			grade[key].append(id)

func perto(box: Rect2) -> Array:
	var vis := {}
	for y in range(floori(box.position.y / CEL), floori(box.end.y / CEL) + 1):
		for x in range(floori(box.position.x / CEL), floori(box.end.x / CEL) + 1):
			for i in grade.get(Vector2i(x, y), []):
				if not vis.has(i) and (caixas[i] as Rect2).intersects(box): vis[i] = true
	var out := vis.keys()
	out.sort()
	return out

## P_construível: o polígono menos todas as restrições (furos viram pedaços fora: um furo inteiro some com uma fenda).
func livre(p: PackedVector2Array, ignora := "") -> Array:
	var pecas: Array = [p]
	for i in perto(Geo.caixa(p)):
		if tipos[i] == ignora: continue
		var novas: Array = []
		for q: PackedVector2Array in pecas:
			var r: Array = Geometry2D.clip_polygons(q, polys[i])
			var furo := false
			for x: PackedVector2Array in r: furo = furo or Geometry2D.is_polygon_clockwise(x)
			if furo:   # a restrição está toda dentro: corta a peça em duas por ela, para não haver furo
				var c := Geo.ponto_interno(polys[i])
				for lado in [-1.0, 1.0]:
					var m := PackedVector2Array([c, c + Vector2(lado * 2000.0, 0)])
					var meia: PackedVector2Array = G.maior(Geometry2D.intersect_polygons(q, G.ret(c + Vector2(lado * 1000.0, 0), Vector2.RIGHT, 1000.0, 1000.0)))
					if meia.size() >= 3: novas.append_array(Geo.solidos(Geometry2D.clip_polygons(meia, polys[i])))
			else: novas.append_array(Geo.solidos(r))
		pecas = novas
		if pecas.is_empty(): break
	return pecas

## A primeira restrição que a pegada invade em mais de tol m2 ("" se nenhuma).
func conflito(p: PackedVector2Array, tol := .05, ignora := "") -> String:
	for i in perto(Geo.caixa(p)):
		if tipos[i] == ignora: continue
		if G.area_comum(p, polys[i]) > tol: return tipos[i]
	return ""

## A via que passa em frente de p (na direção para fora): índice em ctx.vias, ou -1.
func via_em_frente(p: Vector2, fora: Vector2, alem := 3.0) -> int:
	var best := INF
	var bi := -1
	for id in grade_v.get(Vector2i(floori(p.x / CEL_V), floori(p.y / CEL_V)), PackedInt32Array()):
		var c := Geometry2D.get_closest_point_to_segment(p, seg_a[id], seg_b[id])
		var d := p.distance_to(c)
		var e: float = float(ctx.vias[seg_v[id]].ext)
		if d > e + alem or d - e > best: continue
		if d > .1 and fora != Vector2.ZERO and (c - p).dot(fora) < d * .25: continue
		best = d - e
		bi = seg_v[id]
	return bi

## A via mais perto de p, a qualquer distância (busca direta: só para os poucos lugares especiais).
func via_mais_perto(p: Vector2) -> int:
	var best := INF
	var bi := -1
	for id in seg_a.size():
		var d := p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, seg_a[id], seg_b[id]))
		if d < best:
			best = d
			bi = seg_v[id]
	return bi
