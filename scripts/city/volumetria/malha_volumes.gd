extends RefCounted
## Das edificações em dados (gerador.gd) à cena: uma ArrayMesh e um corpo de colisão por pedaço de CHUNK m, e as
## "partes" convexas que a simulação (corpo, visão, tiros, caminho) e a transparência da câmera usam. O desenho, a física
## e a simulação saem dos mesmos polígonos: não há parede invisível nem parede que se atravessa.
## Por vértice: cor em sRGB; UV.x = id da edificação, UV.y = altura acima da soleira (shaders/volumetria.gdshader).
## Fachadas depois: cada edificação tem no JSON a pegada, os volumes, a frente e a rua; a cena pode ser refeita por bairro.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const CHUNK := 128.0
const PLATIBANDA_H := .7
const PLATIBANDA_L := .28
const COLIDE_ATE := 9.0     # m: acima disto (nenhum carro chega) a parede de colisão para

class Pedaco:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var i := PackedInt32Array()
	var f := PackedVector3Array()

var pedacos := {}           # Vector2i -> Pedaco
var partes: Array = []      # {p, n, d, bb, y0, y1, h, id, solo}
var tris := 0
var tris_col := 0
var _P: Pedaco
var _cor: Color
var _id := 0.0
var _y := 0.0

func montar(edifs: Array) -> void:
	for e in edifs: _edif(e)

func _face(pts: PackedVector3Array, n: Vector3, cor: Color) -> void:
	var b := _P.v.size()
	for p in pts:
		_P.v.append(p)
		_P.n.append(n)
		_P.c.append(cor)
		_P.uv.append(Vector2(_id, p.y - _y))
	var gira := (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(n) > 0.0
	for k in range(1, pts.size() - 1):
		_P.i.append(b)
		_P.i.append(b + (k + 1 if gira else k))
		_P.i.append(b + (k if gira else k + 1))
	tris += pts.size() - 2

func _parede(a: Vector2, b: Vector2, y0: float, y1: float, cor: Color, para_dentro := false) -> void:
	if y1 - y0 < .02 or a.distance_squared_to(b) < 1e-4: return
	var d := (b - a).normalized()
	var n := Vector3(d.y, 0, -d.x) * (-1.0 if para_dentro else 1.0)
	_face(PackedVector3Array([Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)]), n, cor)

func _tampa(p: PackedVector2Array, y: float, cor: Color, cima := 1.0) -> void:
	var t := Geometry2D.triangulate_polygon(p)
	if t.is_empty():
		p = Geometry2D.convex_hull(p).slice(0, -1)
		t = Geometry2D.triangulate_polygon(p)
	for k in range(0, t.size(), 3):
		_face(PackedVector3Array([Vector3(p[t[k]].x, y, p[t[k]].y), Vector3(p[t[k + 1]].x, y, p[t[k + 1]].y), Vector3(p[t[k + 2]].x, y, p[t[k + 2]].y)]), Vector3(0, cima, 0), cor)

func _edif(e: Dictionary) -> void:
	var k := Vector2i(floori(e.pos.x / CHUNK), floori(e.pos.z / CHUNK))
	if not pedacos.has(k): pedacos[k] = Pedaco.new()
	_P = pedacos[k]
	_id = float(e.id)
	_y = e.pos.y
	# Quase branco (maquete), com uma variação leve de claridade e de temperatura por edificação.
	var r := float(int(e.semente) % 997) / 997.0
	var r2 := float(int(e.semente) / 997 % 991) / 991.0
	var v := lerpf(.61, .74, r)
	_cor = Color(v + .012 * r2, v, v - .02 - .025 * r2)
	var cob := Color(_cor.r * .9, _cor.g * .9, _cor.b * .91)
	for u in e.vols: _volume(u, float(e.base), cob, e)

func _volume(u: Dictionary, base: float, cob: Color, e: Dictionary) -> void:
	var p: PackedVector2Array = u.p
	if p.size() < 3: return
	var no_chao: bool = float(u.z0) < .05
	var y0 := base if no_chao else _y + float(u.z0)
	var y1 := _y + float(u.z1)
	var y2 := _y + float(u.z2)
	var laje: bool = u.c == "laje" or p.size() != 4
	for i in p.size(): _parede(p[i], p[(i + 1) % p.size()], y0, y1, _cor)
	if float(u.z0) > .05 and float(u.z0) < 6.0: _tampa(p, y0, _cor * Color(.8, .8, .8), -1.0)
	if laje: _laje(p, y1, float(u.z1) - float(u.z0), cob)
	else: _telhado(p, y1, y2, u.c, cob)
	# Colisão: só o que um carro alcança.
	if float(u.z0) < COLIDE_ATE * .5:
		var yt := minf(y1, _y + COLIDE_ATE)
		for i in p.size():
			var a := p[i]
			var b := p[(i + 1) % p.size()]
			_P.f.append_array(PackedVector3Array([Vector3(a.x, y0, a.y), Vector3(b.x, yt, b.y), Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y), Vector3(a.x, yt, a.y), Vector3(b.x, yt, b.y)]))
			tris_col += 2
		var t := Geometry2D.triangulate_polygon(p)
		for q in range(0, t.size(), 3):
			var A := p[t[q]]
			var B := p[t[q + 1]]
			var C := p[t[q + 2]]
			if (B - A).cross(C - A) < 0.0:
				var x := B
				B = C
				C = x
			_P.f.append_array(PackedVector3Array([Vector3(A.x, yt, A.y), Vector3(B.x, yt, B.y), Vector3(C.x, yt, C.y)]))
			tris_col += 1
	for c: PackedVector2Array in G.convexos(p):
		if Geo.area(c) < .08: continue   # lasca da decomposição: as vizinhas cobrem
		var n := PackedVector2Array()
		var d := PackedFloat32Array()
		for i in c.size():
			var w := (c[(i + 1) % c.size()] - c[i]).normalized()
			if w == Vector2.ZERO: continue
			n.append(Vector2(w.y, -w.x))
			d.append(c[i].dot(Vector2(w.y, -w.x)))
		partes.append({"p": c, "n": n, "d": d, "bb": Geo.caixa(c), "y0": y0, "y1": y2, "h": float(u.z2), "id": int(e.id), "solo": float(u.z0) < 2.0})

## Laje com platibanda: a borda sobe em volta e a laje fica um pouco abaixo dela.
func _laje(p: PackedVector2Array, y: float, alt: float, cob: Color) -> void:
	var q := PackedVector2Array()
	if alt > 4.0 and Geo.area(p) > 30.0: q = G.maior(Geometry2D.offset_polygon(p, -PLATIBANDA_L, Geometry2D.JOIN_MITER))
	if q.size() != p.size() or q.size() < 3:
		_tampa(p, y, cob)
		return
	# O recuado sai com os vértices em outra ordem de começo: casa cada um com o mais próximo.
	var ini := 0
	for i in q.size():
		if q[i].distance_squared_to(p[0]) < q[ini].distance_squared_to(p[0]): ini = i
	var m := p.size()
	for i in m:
		if q[(ini + i) % m].distance_squared_to(p[i]) > 1.5:
			_tampa(p, y, cob)
			return
	for i in m:
		var a := p[i]
		var b := p[(i + 1) % m]
		var c := q[(ini + i + 1) % m]
		var d := q[(ini + i) % m]
		_face(PackedVector3Array([Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(c.x, y, c.y), Vector3(d.x, y, d.y)]), Vector3.UP, _cor)
		_parede(d, c, y - PLATIBANDA_H, y, _cor, true)
	_tampa(q, y - PLATIBANDA_H, cob)

func _telhado(p: PackedVector2Array, y1: float, y2: float, tipo: String, cob: Color) -> void:
	var a := p[0]
	var b := p[1]
	var c := p[2]
	var d := p[3]
	if a.distance_to(b) < b.distance_to(c):   # ab passa a ser o lado comprido (a cumeeira corre ao longo dele)
		a = p[1]
		b = p[2]
		c = p[3]
		d = p[0]
	var L := a.distance_to(b)
	var W := b.distance_to(c)
	var u := (b - a) / L
	var up := func(q: Vector2, y: float) -> Vector3: return Vector3(q.x, y, q.y)
	if tipo == "serra":   # dentes de serra ao longo do comprimento
		var n := maxi(2, roundi(L / 9.0))
		for i in n:
			var a0 := a + u * L * i / n
			var b0 := d + u * L * i / n
			var a1 := a + u * L * (i + 1) / n
			var b1 := d + u * L * (i + 1) / n
			_agua([up.call(a0, y2), up.call(b0, y2), up.call(b1, y1), up.call(a1, y1)], cob)
			_face(PackedVector3Array([up.call(a0, y1), up.call(b0, y1), up.call(b0, y2), up.call(a0, y2)]), Vector3(-u.x, 0, -u.y), _cor)
			_face(PackedVector3Array([up.call(a0, y1), up.call(a1, y1), up.call(a0, y2)]), _lado(a, b, d), _cor)
			_face(PackedVector3Array([up.call(b0, y1), up.call(b1, y1), up.call(b0, y2)]), -_lado(a, b, d), _cor)
		return
	if tipo == "uma":   # uma água: o lado p[0]-p[1] fica no alto (y2) e o oposto no beiral (y1)
		_agua([up.call(p[0], y2), up.call(p[1], y2), up.call(p[2], y1), up.call(p[3], y1)], cob)
		_parede(p[0], p[1], y1, y2, _cor)
		for q in [[p[1], p[2], p[1]], [p[3], p[0], p[0]]]:
			var dd: Vector2 = (q[1] - q[0]).normalized()
			_face(PackedVector3Array([up.call(q[0], y1), up.call(q[1], y1), up.call(q[2], y2)]), Vector3(dd.y, 0, -dd.x), _cor)
		return
	var rec := minf(W * .5, L * .5) if tipo == "quatro" else 0.0
	var m0 := (a + d) * .5 + u * rec
	var m1 := (b + c) * .5 - u * rec
	if m0.distance_to(m1) < .05:
		_agua([up.call(a, y1), up.call(b, y1), up.call(m0, y2)], cob)
		_agua([up.call(c, y1), up.call(d, y1), up.call(m0, y2)], cob)
	else:
		_agua([up.call(a, y1), up.call(b, y1), up.call(m1, y2), up.call(m0, y2)], cob)
		_agua([up.call(c, y1), up.call(d, y1), up.call(m0, y2), up.call(m1, y2)], cob)
	if tipo == "quatro":
		_agua([up.call(b, y1), up.call(c, y1), up.call(m1, y2)], cob)
		_agua([up.call(d, y1), up.call(a, y1), up.call(m0, y2)], cob)
	else:   # as empenas
		_face(PackedVector3Array([up.call(b, y1), up.call(c, y1), up.call(m1, y2)]), Vector3(u.x, 0, u.y), _cor)
		_face(PackedVector3Array([up.call(d, y1), up.call(a, y1), up.call(m0, y2)]), Vector3(-u.x, 0, -u.y), _cor)

static func _lado(a: Vector2, b: Vector2, d: Vector2) -> Vector3:
	var w := (a - d).normalized()
	return Vector3(w.x, 0, w.y)

func _agua(pts: Array, cor: Color) -> void:
	var v := PackedVector3Array(pts)
	var n := (v[1] - v[0]).cross(v[2] - v[0]).normalized()
	_face(v, n if n.y > 0.0 else -n, cor)

## O desenho: Visual/E_x_z (uma malha por pedaço).
func cena_visual(material: Material) -> Node3D:
	var raiz := Node3D.new()
	raiz.name = "Visual"
	for k: Vector2i in pedacos:
		var P: Pedaco = pedacos[k]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = P.v
		arr[Mesh.ARRAY_NORMAL] = P.n
		arr[Mesh.ARRAY_COLOR] = P.c
		arr[Mesh.ARRAY_TEX_UV] = P.uv
		arr[Mesh.ARRAY_INDEX] = P.i
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(0, material)
		var mi := MeshInstance3D.new()
		mi.name = "E_%d_%d" % [k.x, k.y]
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		raiz.add_child(mi)
		mi.owner = raiz
	return raiz

## A física: Colisao/K_x_z (trimesh por pedaço), só na camada 1.
func cena_colisao() -> Node3D:
	var raiz := Node3D.new()
	raiz.name = "Colisao"
	for k: Vector2i in pedacos:
		var P: Pedaco = pedacos[k]
		if P.f.is_empty(): continue
		var body := StaticBody3D.new()
		body.name = "K_%d_%d" % [k.x, k.y]
		body.collision_layer = 1
		body.collision_mask = 0
		raiz.add_child(body)
		body.owner = raiz
		var cs := CollisionShape3D.new()
		var forma := ConcavePolygonShape3D.new()
		forma.backface_collision = true
		forma.set_faces(P.f)
		cs.shape = forma
		body.add_child(cs)
		cs.owner = raiz
	return raiz
