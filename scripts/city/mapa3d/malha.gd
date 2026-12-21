extends RefCounted
## Acumulador de geometria por pedaço (chunk) de CHUNK m (Etapa 18): malhas indexadas por camada (uma
## superfície por material) e, separada, a geometria de colisão (triângulos para ConcavePolygonShape3D).
## Faces de frente: o Godot desenha como frente o triângulo em sentido horário visto de frente; toda face entra
## orientada pela normal "dica" (n): (b - a) × (c - a) · n < 0.
## As cores entram e são guardadas em sRGB: o renderizador converte a cor de vértice para linear antes do shader.
const CHUNK := 128.0

var partes := {}     # "camada|cx|cz" -> {v, n, c, i}
var colisao := {}    # Vector2i -> PackedVector3Array (3 vértices por triângulo)
var avulsas := {}    # camada sem chunk (ex.: a tampa de um túnel) -> mesma estrutura de partes
var tris := 0
var tris_col := 0

static func chave(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))

func _parte(camada: String, k: Vector2i) -> Dictionary:
	var nome := "%s|%d|%d" % [camada, k.x, k.y]
	if camada.begins_with("tampa"):
		nome = camada
		if not avulsas.has(nome): avulsas[nome] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array()}
		return avulsas[nome]
	if not partes.has(nome): partes[nome] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array()}
	return partes[nome]

func _col(k: Vector2i, a: Vector3, b: Vector3, c: Vector3) -> void:
	if not colisao.has(k): colisao[k] = PackedVector3Array()
	var arr: PackedVector3Array = colisao[k]
	arr.append(a)
	arr.append(b)
	arr.append(c)
	colisao[k] = arr
	tris_col += 1

## Um triângulo solto.
func tri(camada: String, a: Vector3, b: Vector3, c: Vector3, cor: Color, dica: Vector3, colide := true) -> void:
	var cr := (b - a).cross(c - a)
	if cr.length_squared() < 1e-12: return
	if cr.dot(dica) > 0.0:
		var t := b
		b = c
		c = t
		cr = -cr
	var n := -cr.normalized()
	var k := chave(Vector2((a.x + b.x + c.x) / 3.0, (a.z + b.z + c.z) / 3.0))
	var P := _parte(camada, k)
	var base: int = (P.v as PackedVector3Array).size()
	var lin := cor   # sRGB: o renderizador converte a cor de vértice para linear
	for q in [a, b, c]:
		P.v.append(q)
		P.n.append(n)
		P.c.append(lin)
	P.i.append_array([base, base + 1, base + 2])
	tris += 1
	if colide: _col(k, a, b, c)

func quad(camada: String, a: Vector3, b: Vector3, c: Vector3, e: Vector3, cor: Color, dica: Vector3, colide := true) -> void:
	tri(camada, a, b, c, cor, dica, colide)
	tri(camada, a, c, e, cor, dica, colide)

## Polígono (pontos 3D já com altura) pela triangulação dada (índices de Geometry2D.triangulate_polygon).
func poligono(camada: String, pts: PackedVector3Array, idx: PackedInt32Array, cor: Color, dica := Vector3.UP, colide := true) -> void:
	for k in range(0, idx.size() - 2, 3):
		tri(camada, pts[idx[k]], pts[idx[k + 1]], pts[idx[k + 2]], cor, dica, colide)

## Uma fita entre duas bordas com o mesmo número de pontos (a[i] e b[i] na mesma estação). Os quads de um mesmo
## chunk compartilham vértices (malha indexada) e a normal de cada vértice é a média das faces vizinhas ao longo
## da fita. cores: uma cor só ou uma por estação. dica: para que lado a face olha (por estação, ou fixa).
func fita(camada: String, a: PackedVector3Array, b: PackedVector3Array, cores, dica, colide := true) -> void:
	var m := mini(a.size(), b.size())
	if m < 2: return
	# Normais de face por quad, orientadas pela dica.
	var fn := PackedVector3Array()
	var inverte := PackedByteArray()
	fn.resize(m - 1)
	inverte.resize(m - 1)
	for i in m - 1:
		var cr := (b[i] - a[i]).cross(a[i + 1] - a[i]) + (b[i + 1] - b[i]).cross(a[i + 1] - b[i])
		var hint: Vector3 = dica[i] if dica is PackedVector3Array else dica
		if cr.length_squared() < 1e-14: cr = -hint
		var inv := cr.dot(hint) > 0.0
		inverte[i] = 1 if inv else 0
		fn[i] = (cr if inv else -cr).normalized()
	var i0 := 0
	while i0 < m - 1:
		var k := chave(Vector2((a[i0].x + b[i0 + 1].x) * .5, (a[i0].z + b[i0 + 1].z) * .5))
		var i1 := i0 + 1
		while i1 < m - 1 and chave(Vector2((a[i1].x + b[i1 + 1].x) * .5, (a[i1].z + b[i1 + 1].z) * .5)) == k: i1 += 1
		# Quads i0..i1-1 neste chunk: estações i0..i1.
		var P := _parte(camada, k)
		var base: int = (P.v as PackedVector3Array).size()
		for i in range(i0, i1 + 1):
			var nrm := (fn[maxi(i - 1, 0)] + fn[mini(i, m - 2)]).normalized()
			var cor: Color = (cores[i] if cores is PackedColorArray else cores)
			P.v.append(a[i])
			P.n.append(nrm)
			P.c.append(cor)
			P.v.append(b[i])
			P.n.append(nrm)
			P.c.append(cor)
		for i in range(i0, i1):
			var q := base + (i - i0) * 2
			var A := q
			var B := q + 1
			var A1 := q + 2
			var B1 := q + 3
			if inverte[i]: P.i.append_array([A, A1, B, B, A1, B1])
			else: P.i.append_array([A, B, A1, B, B1, A1])
			tris += 2
			if colide:
				_col(k, a[i], b[i], a[i + 1])
				_col(k, b[i], b[i + 1], a[i + 1])
		i0 = i1

## Só colisão: a fita entre duas bordas (o meio-fio chanfrado da colisão), sem malha visual.
func fita_col(a: PackedVector3Array, b: PackedVector3Array) -> void:
	for i in mini(a.size(), b.size()) - 1:
		var k := chave(Vector2((a[i].x + b[i + 1].x) * .5, (a[i].z + b[i + 1].z) * .5))
		_col(k, a[i], b[i], a[i + 1])
		_col(k, b[i], b[i + 1], a[i + 1])

## Grade regular (terreno): linhas de pontos (todas com o mesmo tamanho), cores por ponto; o filtro diz se o
## quad (i, j) entra (buracos dos túneis) e para qual camada vai (a tampa do túnel é camada à parte).
func grade(camada: String, k: Vector2i, linhas: Array, cores: Array, normais: Array, camada_quad: Callable, colide: Callable) -> void:
	var nz := linhas.size()
	if nz < 2: return
	var nx: int = (linhas[0] as PackedVector3Array).size()
	var P := _parte(camada, k)
	var base: int = (P.v as PackedVector3Array).size()
	for j in nz:
		var L: PackedVector3Array = linhas[j]
		var C: PackedColorArray = cores[j]
		var N: PackedVector3Array = normais[j]
		for i in nx:
			P.v.append(L[i])
			P.n.append(N[i])
			P.c.append(C[i])
	for j in nz - 1:
		var L0: PackedVector3Array = linhas[j]
		var L1: PackedVector3Array = linhas[j + 1]
		for i in nx - 1:
			var cq: String = camada_quad.call(i, j)
			if cq == "": continue
			var a := base + j * nx + i
			var b := a + 1
			var c := a + nx
			var e := c + 1
			# Diagonal alternada pela altura (a que segue melhor o relevo).
			var dg1 := absf(L0[i].y - L1[i + 1].y)
			var dg2 := absf(L0[i + 1].y - L1[i].y)
			var t1: Array
			var t2: Array
			if dg1 <= dg2:   # (frente para cima: horário visto de cima, com x para a direita e z para baixo)
				t1 = [a, b, e]
				t2 = [a, e, c]
			else:
				t1 = [a, b, c]
				t2 = [b, e, c]
			if cq == camada:
				P.i.append_array(t1)
				P.i.append_array(t2)
				tris += 2
			else:
				var Q := _parte(cq, k)
				for tt in [t1, t2]:
					var bq: int = (Q.v as PackedVector3Array).size()
					for idx in tt:
						Q.v.append(P.v[idx])
						Q.n.append(P.n[idx])
						Q.c.append(P.c[idx])
					Q.i.append_array([bq, bq + 1, bq + 2])
					tris += 1
			if colide.call(i, j):
				for tt in [t1, t2]:
					_col(k, P.v[tt[0]], P.v[tt[1]], P.v[tt[2]])

## Monta os nós: um MeshInstance3D por chunk (uma superfície por camada, com o material da camada), as camadas
## avulsas como nós próprios e um StaticBody3D por chunk com a colisão.
func montar(raiz: Node3D, materiais: Dictionary, sombra: Dictionary) -> void:
	var por_chunk := {}
	for nome: String in partes:
		var cam := nome.get_slice("|", 0)
		var k := Vector2i(int(nome.get_slice("|", 1)), int(nome.get_slice("|", 2)))
		if not por_chunk.has(k): por_chunk[k] = []
		por_chunk[k].append(cam)
	var vis := Node3D.new()
	vis.name = "Visual"
	raiz.add_child(vis)
	vis.owner = raiz
	for k: Vector2i in por_chunk:
		var camadas: Array = por_chunk[k]
		camadas.sort()
		# Sombra por camada: terreno sem, obras com; um nó por grupo de sombra.
		for com_sombra in [false, true]:
			var mesh := ArrayMesh.new()
			for cam: String in camadas:
				if bool(sombra.get(cam, false)) != com_sombra: continue
				var P: Dictionary = partes["%s|%d|%d" % [cam, k.x, k.y]]
				if (P.i as PackedInt32Array).is_empty(): continue
				_superficie(mesh, P, materiais.get(cam))
			if mesh.get_surface_count() == 0: continue
			var mi := MeshInstance3D.new()
			mi.name = "C_%d_%d_%s" % [k.x, k.y, "s" if com_sombra else "n"]
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if com_sombra else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			vis.add_child(mi)
			mi.owner = raiz
	for nome: String in avulsas:
		var P: Dictionary = avulsas[nome]
		if (P.i as PackedInt32Array).is_empty(): continue
		var mesh := ArrayMesh.new()
		_superficie(mesh, P, materiais.get(nome.get_slice("_", 0), materiais.get("terreno")))
		var mi := MeshInstance3D.new()
		mi.name = nome
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		raiz.add_child(mi)
		mi.owner = raiz
	var col := Node3D.new()
	col.name = "Colisao"
	raiz.add_child(col)
	col.owner = raiz
	for k: Vector2i in colisao:
		var faces: PackedVector3Array = colisao[k]
		if faces.is_empty(): continue
		var body := StaticBody3D.new()
		body.name = "K_%d_%d" % [k.x, k.y]
		col.add_child(body)
		body.owner = raiz
		var shape := CollisionShape3D.new()
		var cps := ConcavePolygonShape3D.new()
		cps.set_faces(faces)
		cps.backface_collision = true
		shape.shape = cps
		body.add_child(shape)
		shape.owner = raiz

static func _superficie(mesh: ArrayMesh, P: Dictionary, mat: Material) -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = P.v
	arr[Mesh.ARRAY_NORMAL] = P.n
	arr[Mesh.ARRAY_COLOR] = P.c
	arr[Mesh.ARRAY_INDEX] = P.i
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if mat: mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
