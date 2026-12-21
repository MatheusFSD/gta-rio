extends RefCounted
## A malha da arquitetura: por pedaço de CHUNK m, a casca (LOD 1: paredes em faixas, coroamentos, telhados) e a versão de
## longe (LOD 2: um quad por face, com a cor média); mais a "grade" (o módulo de cada célula de fachada, 2 bytes) e as
## instâncias dos componentes 3D (LOD 0). O formato por vértice está em shaders/arq_casca.gdshader.
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const CHUNK := 128.0
const CEL_M := 64.0          # m: lado das células de MultiMesh
const GRADE_L := 1024
const FMT := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)

class Pedaco:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var i := PackedInt32Array()
	var lv := PackedVector3Array()
	var ln := PackedVector3Array()
	var lc := PackedColorArray()
	var luv := PackedVector2Array()
	var li := PackedInt32Array()

## Uma faixa de fachada: a malha de células de um quad.
class Faixa:
	var base := 0
	var n := 0
	var r := 0.0
	var s := 1.0
	var y0 := 0.0
	var hp := 3.0
	var linhas := 0

var pedacos := {}            # Vector2i -> Pedaco
var grade := PackedByteArray()
var instancias := {}         # Vector3i(cx, cz, tipo) -> PackedFloat32Array (16 por instância)
var n_inst := 0
var tris := 0
var tris_longe := 0
var P: Pedaco
var id := 0
var y := 0.0                 # a soleira
var sem := Faixa.new()

func comecar(e: Dictionary) -> void:
	var k := Vector2i(floori(e.pos.x / CHUNK), floori(e.pos.z / CHUNK))
	if not pedacos.has(k): pedacos[k] = Pedaco.new()
	P = pedacos[k]
	id = int(e.id)
	y = e.pos.y

## Quad (ou triângulo, com 3 pontos) com normal nr; uv2 em metros.
func face(p: PackedVector3Array, nr: Vector3, uv2: PackedVector2Array, cod: int, f: Faixa = null) -> void:
	if f == null: f = sem
	var b := P.v.size()
	var chave := float(id + 8192 * cod)
	var lo := float(f.base % 2048)
	var hi := float(f.base / 2048)
	P.v.append_array(p)
	P.uv2.append_array(uv2)
	for q in p:
		P.n.append(nr)
		P.uv.append(Vector2(chave, q.y - y))
		P.c0.append_array([lo, hi, float(f.n), f.r])
		P.c1.append_array([f.s, f.y0, f.hp, float(f.linhas)])
	var gira := (p[1] - p[0]).cross(p[2] - p[0]).dot(nr) > 0.0
	for k in range(1, p.size() - 1):
		P.i.append(b)
		P.i.append(b + (k + 1 if gira else k))
		P.i.append(b + (k if gira else k + 1))
	tris += p.size() - 2

func longe(p: PackedVector3Array, nr: Vector3, cor: Color) -> void:
	var b := P.lv.size()
	P.lv.append_array(p)
	for q in p:
		P.ln.append(nr)
		P.lc.append(cor)
		P.luv.append(Vector2(id, q.y - y))
	var gira := (p[1] - p[0]).cross(p[2] - p[0]).dot(nr) > 0.0
	for k in range(1, p.size() - 1):
		P.li.append(b)
		P.li.append(b + (k + 1 if gira else k))
		P.li.append(b + (k if gira else k + 1))
	tris_longe += p.size() - 2

static func v3(q: Vector2, h: float) -> Vector3: return Vector3(q.x, h, q.y)

## Um pedaço de parede de o (canto esquerdo, visto de fora) na direção u, de x0 a x1 e das alturas a a b (acima da soleira).
func parede(o: Vector2, u: Vector2, x0: float, x1: float, a: float, b: float, cod: int, f: Faixa = null, d := 0.0) -> void:
	if x1 - x0 < .02 or b - a < .015: return
	var n := Vector2(-u.y, u.x)
	var p := o + u * x0 + n * d
	var q := o + u * x1 + n * d
	face(PackedVector3Array([v3(p, y + a), v3(q, y + a), v3(q, y + b), v3(p, y + b)]), Vector3(n.x, 0, n.y), PackedVector2Array([Vector2(x0, a), Vector2(x1, a), Vector2(x1, b), Vector2(x0, b)]), cod, f)

## Uma peça reta pregada na parede (marquise, cornija, friso, laje): de x0 a x1, a a b de altura, d0 a d1 para fora.
func barra(o: Vector2, u: Vector2, x0: float, x1: float, a: float, b: float, d: float, cod: int, baixo := true, pontas := true) -> void:
	if x1 - x0 < .05: return
	var n := Vector2(-u.y, u.x)
	var p := o + u * x0
	var q := o + u * x1
	parede(o, u, x0, x1, a, b, cod, null, d)
	var w := PackedVector2Array([Vector2(x0, 0), Vector2(x1, 0), Vector2(x1, d), Vector2(x0, d)])
	face(PackedVector3Array([v3(p, y + b), v3(q, y + b), v3(q + n * d, y + b), v3(p + n * d, y + b)]), Vector3.UP, w, cod)
	if baixo: face(PackedVector3Array([v3(p, y + a), v3(q, y + a), v3(q + n * d, y + a), v3(p + n * d, y + a)]), Vector3.DOWN, w, cod)
	if pontas:
		var w2 := PackedVector2Array([Vector2(0, a), Vector2(d, a), Vector2(d, b), Vector2(0, b)])
		face(PackedVector3Array([v3(p, y + a), v3(p + n * d, y + a), v3(p + n * d, y + b), v3(p, y + b)]), Vector3(-u.x, 0, -u.y), w2, cod)
		face(PackedVector3Array([v3(q, y + a), v3(q + n * d, y + a), v3(q + n * d, y + b), v3(q, y + b)]), Vector3(u.x, 0, u.y), w2, cod)

## Tampa horizontal de um polígono na altura h (acima da soleira); ax: a direção da textura.
func tampa(p: PackedVector2Array, h: float, cod: int, ax: Vector2, cima := true, cor_longe := Color(0, 0, 0, 0)) -> void:
	var t := Geometry2D.triangulate_polygon(p)
	if t.is_empty():
		p = Geometry2D.convex_hull(p).slice(0, -1)
		t = Geometry2D.triangulate_polygon(p)
	var az := Vector2(-ax.y, ax.x)
	var nr := Vector3.UP if cima else Vector3.DOWN
	if p.size() == 4:   # um quad só, quando é convexo
		var c := true
		for k in 4: c = c and (p[(k + 1) % 4] - p[k]).cross(p[(k + 2) % 4] - p[(k + 1) % 4]) > 0.0
		if c: t = PackedInt32Array()
		if c:
			var q := PackedVector3Array()
			var w := PackedVector2Array()
			for k in 4:
				q.append(v3(p[k], y + h))
				w.append(Vector2(p[k].dot(ax), p[k].dot(az)))
			face(q, nr, w, cod)
			if cor_longe.a > 0.0: longe(q, nr, cor_longe)
	for k in range(0, t.size(), 3):
		var q := PackedVector3Array()
		var w := PackedVector2Array()
		for j in 3:
			var z := p[t[k + j]]
			q.append(v3(z, y + h))
			w.append(Vector2(z.dot(ax), z.dot(az)))
		face(q, nr, w, cod)
		if cor_longe.a > 0.0: longe(q, nr, cor_longe)

## Uma faixa de células nova: nomes por linha e coluna (índice do módulo e trio · 64 + sorteio).
func celulas(cel: PackedByteArray) -> int:
	var b := grade.size() / 2
	grade.append_array(cel)
	return b

## Um componente: pé em p (x, z) na altura h acima da soleira, virado para n (para fora), escalado por esc.
func instancia(tipo: int, p: Vector2, h: float, n: Vector2, esc: Vector3, dado: int) -> void:
	var k := Vector3i(floori(p.x / CEL_M), floori(p.y / CEL_M), tipo)
	if not instancias.has(k): instancias[k] = PackedFloat32Array()
	# x = direita de quem olha de fora, y = cima, z = para fora
	instancias[k].append_array([n.y * esc.x, 0.0, n.x * esc.z, p.x, 0.0, esc.y, 0.0, y + h, -n.x * esc.x, 0.0, n.y * esc.z, p.y, float(id % 128), float(id / 128), h, float(dado)])
	n_inst += 1

func imagem_grade() -> Image:
	var alt := maxi(1, ceili(grade.size() / 2.0 / GRADE_L))
	var d := grade.duplicate()
	d.resize(GRADE_L * alt * 2)
	return Image.create_from_data(GRADE_L, alt, false, Image.FORMAT_RG8, d)

static func malha(p: Pedaco) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = p.v
	arr[Mesh.ARRAY_NORMAL] = p.n
	arr[Mesh.ARRAY_TEX_UV] = p.uv
	arr[Mesh.ARRAY_TEX_UV2] = p.uv2
	arr[Mesh.ARRAY_CUSTOM0] = p.c0
	arr[Mesh.ARRAY_CUSTOM1] = p.c1
	arr[Mesh.ARRAY_INDEX] = p.i
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, FMT)
	return m

static func malha_longe(p: Pedaco) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = p.lv
	arr[Mesh.ARRAY_NORMAL] = p.ln
	arr[Mesh.ARRAY_COLOR] = p.lc
	arr[Mesh.ARRAY_TEX_UV] = p.luv
	arr[Mesh.ARRAY_INDEX] = p.li
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
