extends Node3D
## O que se vê da cidade, a partir do mesmo layout que a simulação usa. Nada aqui decide colisão de gente:
## todo sólido já é um retângulo na CitySimulation. A física dos carros (chão, sólidos, viadutos) sim.
##
## Desenho em lote: chão, faixas, árvores, postes, muros, morros e estruturas (trem, viaduto, passarela)
## são caixas de uma malha só, juntadas em MultiMesh com a cor por instância, um por pedaço de BATCH_CHUNK m
## (e com ou sem sombra). Cada pedaço é uma chamada de desenho e sai da tela inteiro. O que precisa sumir
## sozinho quando tapa o herói (prédios, casas, o teto do túnel) continua como nó próprio.
##
## Sólidos com "yaw" (a malha do Centro da ilha é girada): o desenho gira junto (prédio, caixas, banco...) e a colisão dos carros
## também (_static_box). Os prédios com a mesma chave "grupo" (os lotes de uma quadra) viram UMA malha só, com a cor por vértice
## (shaders/building.gdshader com vertex_color), e somem juntos quando tapam o herói: uma chamada de desenho por quadra.
const CityLayout = preload("res://scripts/city/city_layout.gd")
const CityFavela = preload("res://scripts/city/city_favela.gd")
const BUILDING_SHADER := preload("res://shaders/building.gdshader")
const ATLAS_SHADER := preload("res://shaders/atlas.gdshader")
const CURB := Color("9d978b")
const BATCH_CHUNK := 64.0
var buildings: Array[Dictionary] = []   # {parts, ghost, aabb, faded} para a transparência na frente da câmera
var materials := {}
var house_scenes := {}
var scatter := {}   # "modelo|sombra|cx|cz" -> [Transform3D] do cenário, desenhado em MultiMesh por _flush_scatter
var batches := {}   # "cx|cz|sombra" -> {"xf": [Transform3D], "col": [Color]}, desenhado por _flush_batches
var grupos := {}    # "grupo" de prédio (uma quadra) -> [{r, h, color, yaw}], desenhado por _flush_grupos
var decks: Array = []   # passarelas e escadas: quem está nelas é desenhado lá em cima (lift)
var lifted := {}
var fade_material: StandardMaterial3D
var batch_material: StandardMaterial3D
var unit_box := BoxMesh.new()
## Mapa V3 (relevo, vias com greide, pontes, túneis): a cena vem pronta de assets/mapa_v3 (scripts/city/mapa3d) e
## a altura do chão de quem anda a pé sai de um raio para baixo contra a colisão do mapa (camada própria, sem carros).
var v3 := false
var camada_mapa := 0
var tampas: Array = []    # {node, poly, amostras: [[x, z, y da via]], oculta}: o relevo sobre um túnel
var alturas := {}         # quem -> última altura do chão (o raio parte dela + RAIO_ACIMA)
const RAIO_ACIMA := 2.5

func build(layout: Dictionary) -> void:
	if layout.get("v3", false):
		_v3(layout)
		return
	fade_material = StandardMaterial3D.new()
	fade_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fade_material.albedo_color = Color(.85, .9, 1.0, .18)
	fade_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fade_material.cull_mode = BaseMaterial3D.CULL_BACK
	batch_material = StandardMaterial3D.new()
	batch_material.vertex_color_use_as_albedo = true
	batch_material.vertex_color_is_srgb = false   # a cor por instância não passa por essa conversão: vai linear (_flush_batches)
	batch_material.roughness = .95
	for g in layout.get("ground", []):
		var top := float(g[4])
		_bbox(Vector3(float(g[0]) + float(g[2]) * .5, top - .02, float(g[1]) + float(g[3]) * .5), Vector3(float(g[2]), .04, float(g[3])), Color(String(g[5])), false, Basis(), bool(g[6]))
	for m in layout.get("marks", []):
		_bbox(Vector3(float(m[0]), .1 if absf(float(m[1]) - CityLayout.ATLANTICA.y) < 8.0 else .072, float(m[1])), Vector3(float(m[2]), .01, float(m[3])), Color(String(m[4])), false, Basis(), float(m[2]) < 60.0)
	for b in layout.get("boxes", []):
		var basis := Basis(Vector3.UP, float(b.yaw)) * Basis(Vector3.RIGHT, float(b.pitch))
		_bbox(b.c, b.s, Color(String(b.color)), bool(b.shadow), basis, (b.s as Vector3).length() < 90.0)
	decks = layout.get("decks", []).filter(func(d): return d.kind != "rampa")
	if layout.has("favela"): _favela(layout.favela)
	_ribbons(layout.get("ribbons", []))
	_polys(layout.get("polys", []))
	for p in layout.get("prisms", []): _prisma(p.pts, float(p.h), Color(String(p.top)), Color(String(p.side)))
	if layout.has("agua"): _agua(layout.agua)
	for entry in layout.solids:
		var r := Rect2(float(entry.r[0]), float(entry.r[1]), float(entry.r[2]), float(entry.r[3]))
		var h := float(entry.h)
		var yaw := float(entry.get("yaw", 0.0))
		match String(entry.type):
			"building":
				if entry.has("grupo"): _agrupar(String(entry.grupo), r, h, Color(String(entry.color)), yaw)
				else: _building(r, h, Color(String(entry.color)), yaw)
			"wreck": _wreck(r)
			"lamp": _lamp(r, entry.facing, h)
			"tree": _tree(r, float(entry.crown))
			"bench": _bench(r, yaw)
			"fountain": _fountain(r, yaw)
			"kiosk": _kiosk(r, yaw)
			"morro": _hill(r, h)
			"house", "muro", "barraco", "bica", "poste": pass   # desenhados pelo modelo do lote, em _house()
			"vala", "bloco": pass   # o canal, o valão e os muros dos quintais vêm na malha da favela (_favela)
			"rampa": pass           # a rampa do viaduto já vem inclinada nas caixas do layout
			"agua": pass            # a água vem pintada no chão
			"mar", "mata": pass     # sólidos de varredura da ilha (para quem anda a pé): o mar e a serra vêm de _agua e _prisma
			_: _bbox(Vector3(r.get_center().x, h * .5, r.get_center().y), Vector3(r.size.x, h, r.size.y), Color(String(entry.color)) if String(entry.color) != "" else Color("9b7a52"), true, Basis(Vector3.UP, yaw))
	for house in layout.get("houses", []):
		_house(String(house.model), Vector2(float(house.p[0]), float(house.p[1])), float(house.angle))
	for roof in layout.get("roofs", []): _roof(roof)
	if not layout.get("sem_cenario", false): _backdrop(layout)   # a ilha é o mundo inteiro: sem cenário fora do mapa
	_flush_scatter()
	_flush_batches()
	_flush_flat()
	_flush_grupos()
	_physics(layout)

## Uma caixa no lote: centro, tamanho, cor, sombra, giro. chunked false: vai num lote só seu (grande demais
## para um pedaço, como o asfalto do mapa inteiro ou um trilho de ponta a ponta).
func _bbox(c: Vector3, size: Vector3, color: Color, shadow := true, basis := Basis(), chunked := true) -> void:
	var key := "%d|%d|%s" % [floori(c.x / BATCH_CHUNK), floori(c.z / BATCH_CHUNK), shadow] if chunked else "big_%d|%s" % [floori(c.z / 200.0), shadow]
	if not batches.has(key): batches[key] = {"xf": [], "col": []}
	batches[key].xf.append(Transform3D(basis * Basis.from_scale(size), c))
	batches[key].col.append(color)

func _flush_batches() -> void:
	for key: String in batches:
		var b: Dictionary = batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = unit_box
		mm.instance_count = b.xf.size()
		for k in mm.instance_count:
			mm.set_instance_transform(k, b.xf[k])
			mm.set_instance_color(k, (b.col[k] as Color).srgb_to_linear())
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Lote_" + key.replace("|", "_")
		mmi.multimesh = mm
		mmi.material_override = batch_material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.ends_with("true") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	batches.clear()

## Altura em que um personagem em p deve ser desenhado: na passarela, lá em cima; na escada, no degrau.
## Quem só passa por baixo da passarela (sem ter subido pela escada) continua no chão. key: quem é.
func lift(key: int, p: Vector2) -> float:
	if v3: return chao(key, p)
	var up: bool = lifted.get(key, false)
	var h := 0.0
	var inside := false
	for d in decks:
		var r := Rect2(float(d.r[0]), float(d.r[1]), float(d.r[2]), float(d.r[3]))
		if not r.grow(.05).has_point(p): continue
		inside = true
		if d.kind == "escada":
			var top := Vector2(d.top[0], d.top[1])
			var bottom := Vector2(d.bottom[0], d.bottom[1])
			var t := clampf((p - top).dot(bottom - top) / top.distance_squared_to(bottom), 0.0, 1.0)
			h = maxf(h, float(d.h) * (1.0 - t))
			up = true
		elif up:
			h = maxf(h, float(d.h))
	if not inside: up = false
	lifted[key] = up
	return h

func _house_scene(model: String) -> PackedScene:
	if not house_scenes.has(model):
		var spec: Dictionary = CityLayout.house_specs().get(model, {})
		var scene: PackedScene = load(String(spec.dir) + model + ".glb") if spec.has("dir") else null
		if scene:   # as malhas são do recurso importado (compartilhadas): trocar o material uma vez vale para todas
			var probe := scene.instantiate()
			for mesh: MeshInstance3D in probe.find_children("*", "MeshInstance3D", true, false):
				for i in mesh.mesh.get_surface_count():
					var mat := mesh.mesh.surface_get_material(i) as BaseMaterial3D
					if mat == null: continue
					if mat.albedo_texture and mesh.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_TEX_UV2:
						mesh.mesh.surface_set_material(i, _atlas_material(mat.albedo_texture))
					else:   # modelo antigo, sem atlas: texturas em pixel, como os carros PSX
						mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			probe.free()
		house_scenes[model] = scene
	return house_scenes[model]

## O atlas do modelo (uma célula de 64 px por material do Blender) desenhado pelo shaders/atlas.gdshader.
func _atlas_material(texture: Texture2D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = ATLAS_SHADER
	mat.set_shader_parameter("atlas", texture)
	mat.set_shader_parameter("cells", float(texture.get_width()) / 64.0)
	return mat

## Um modelo de lote do Blender dentro do mapa: "<modelo>_casa" fica transparente quando tapa o herói,
## "<modelo>_lote" (piso, muros, plantas, tralha) nunca.
func _house(model: String, at: Vector2, angle: float) -> void:
	var scene := _house_scene(model)
	if scene == null: return
	var node: Node3D = scene.instantiate()
	node.position = Vector3(at.x, 0, at.y)
	node.rotation.y = angle
	add_child(node)
	var body: Array[MeshInstance3D] = []
	var spec: Dictionary = CityLayout.house_specs()[model]
	var favela := String(spec.get("dir", "")).contains("favela")
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if mesh.name.ends_with("_casa"): body.append(mesh)
		# O lote dos barracos e casebres é só tralha miúda (latas, vasos, degrau): a sombra dela não se vê
		# de cima e custaria uma chamada a mais por casa no passe de sombra. Os muros do subúrbio fazem sombra.
		elif favela: mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if body.is_empty(): return
	var r: Array = spec.body
	var local := Rect2(Vector2(r[0], r[1]), Vector2(float(r[2]) - float(r[0]), float(r[3]) - float(r[1])))
	var foot := CityLayout._turn(local, angle, at)
	var top := float(spec.top)
	var ghost := MeshInstance3D.new()
	ghost.mesh = unit_box
	ghost.scale = Vector3(foot.size.x, top, foot.size.y)
	ghost.position = Vector3(foot.get_center().x, top * .5, foot.get_center().y)
	ghost.material_override = fade_material
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false
	add_child(ghost)
	buildings.append({"parts": body, "ghost": ghost, "aabb": AABB(Vector3(foot.position.x, 0, foot.position.y), Vector3(foot.size.x, top, foot.size.y)), "faded": false})

## Fora do mapa (só cenário): junta as instâncias de cada modelo e desenha com MultiMesh, uma chamada de
## desenho por superfície do modelo em vez de uma por instância. Agrupado em pedaços de SCATTER_CHUNK m:
## um MultiMesh do tamanho do cenário inteiro nunca sai da tela e seria desenhado (com sombra) sempre.
const SCATTER_CHUNK := 30.0
func _scatter(model: String, at: Vector3, angle: float, shadows := true) -> void:
	if _house_scene(model) == null: return
	var key := "%s|%s|%d|%d" % [model, shadows, floori(at.x / SCATTER_CHUNK), floori(at.z / SCATTER_CHUNK)]
	if not scatter.has(key): scatter[key] = []
	scatter[key].append(Transform3D(Basis(Vector3.UP, angle), at))

func _flush_scatter() -> void:
	for key: String in scatter:
		var model := key.get_slice("|", 0)
		var shadows := key.get_slice("|", 1) == "true"
		var probe: Node3D = _house_scene(model).instantiate()
		for mesh: MeshInstance3D in probe.find_children("*", "MeshInstance3D", true, false):
			var local := Transform3D.IDENTITY   # posição da malha dentro da cena do GLB
			var n: Node = mesh
			while n != probe:
				local = (n as Node3D).transform * local
				n = n.get_parent()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh.mesh
			mm.instance_count = scatter[key].size()
			for k in mm.instance_count:
				mm.set_instance_transform(k, scatter[key][k] * local)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Cenario_" + String(mesh.name)
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
		probe.free()
	scatter.clear()

func material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = .95
		materials[key] = mat
	return materials[key]

func _box(center2: Vector2, size: Vector3, y: float, color: Color, shadow := true, parent: Node3D = self, yaw := 0.0) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = unit_box
	mesh.scale = size
	mesh.position = Vector3(center2.x, y, center2.y)
	mesh.rotation.y = yaw
	mesh.material_override = material(color)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	return mesh

## Um prédio com colisão em retângulo (yaw: girado em torno do centro, como Basis(Vector3.UP, yaw)).
func _building(r: Rect2, h: float, color: Color, yaw := 0.0) -> void:
	var root := Node3D.new()
	root.name = "Building"
	add_child(root)
	var mesh := MeshInstance3D.new()
	mesh.mesh = unit_box
	mesh.scale = Vector3(r.size.x, h, r.size.y)
	mesh.position = Vector3(r.get_center().x, h * .5, r.get_center().y)
	mesh.rotation.y = yaw
	var mat := ShaderMaterial.new()
	mat.shader = BUILDING_SHADER
	mat.set_shader_parameter("base_color", color)
	mesh.material_override = mat
	root.add_child(mesh)
	# Roof parapet and a water tank on taller ones, to break the silhouettes a little.
	var basis := Basis(Vector3.UP, yaw)
	_box(r.get_center(), Vector3(r.size.x + .2, .35, r.size.y + .2), h + .1, color.darkened(.25), true, root, yaw)
	if h > 9.0 and r.size.x > 4.0 and r.size.y > 4.0:
		var tank := basis * Vector3(r.size.x * .2, 0, -r.size.y * .2)
		_box(r.get_center() + Vector2(tank.x, tank.z), Vector3(1.6, 1.4, 1.6), h + .7, Color("4a6d8c"), true, root, yaw)
	# Shown instead while the building stands between the camera and the protagonist.
	var ghost := MeshInstance3D.new()
	ghost.mesh = unit_box
	ghost.scale = mesh.scale
	ghost.position = mesh.position
	ghost.rotation.y = yaw
	ghost.material_override = fade_material
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false
	add_child(ghost)
	var solid: Array[MeshInstance3D] = []
	for child in root.get_children(): solid.append(child)
	var bb := LapaSimulation.solid_box({"r": [r.position.x, r.position.y, r.size.x, r.size.y], "yaw": yaw})
	buildings.append({"parts": solid, "ghost": ghost, "aabb": AABB(Vector3(bb.position.x, 0, bb.position.y), Vector3(bb.size.x, h, bb.size.y)), "faded": false})

# ------------------------------------------------------------------------- prédios por quadra
## Os prédios de uma mesma quadra numa malha só: as paredes e o topo de cada lote (girado), a cor da fachada por vértice (já em
## linear: o shader não converte) e uma caixa-d'água de cor chapada (alfa 0) nos altos. Um MeshInstance3D por quadra, não um
## por lote nem um por bairro: sai da tela inteiro e custa uma chamada de desenho. A malha serve também de fantasma (com o
## material transparente) e some quando QUALQUER lote tapa o herói, como o prédio solto de _building.
func _agrupar(grupo: String, r: Rect2, h: float, color: Color, yaw: float) -> void:
	if not grupos.has(grupo): grupos[grupo] = []
	grupos[grupo].append({"r": r, "h": h, "color": color, "yaw": yaw})

func _flush_grupos() -> void:
	if grupos.is_empty(): return
	var mat := ShaderMaterial.new()
	mat.shader = BUILDING_SHADER
	mat.set_shader_parameter("vertex_color", true)
	for grupo: String in grupos:
		var m := {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray()}
		var lots: Array[AABB] = []
		var todo := AABB()
		var first := true
		for lot in grupos[grupo]:
			var r: Rect2 = lot.r
			var c := r.get_center()
			var h: float = lot.h
			var yaw: float = lot.yaw
			var base: Color = (lot.color as Color).srgb_to_linear()
			_caixa(m, Vector3(c.x, 0, c.y), Vector3(r.size.x, h, r.size.y), yaw, Color(base, 1.0))
			if h > 9.0 and r.size.x > 4.0 and r.size.y > 4.0:
				var tank := Basis(Vector3.UP, yaw) * Vector3(r.size.x * .2, 0, -r.size.y * .2)
				_caixa(m, Vector3(c.x + tank.x, h, c.y + tank.z), Vector3(1.6, 1.4, 1.6), yaw, Color(Color("4a6d8c").srgb_to_linear(), 0.0))
			var bb := LapaSimulation.solid_box({"r": [r.position.x, r.position.y, r.size.x, r.size.y], "yaw": yaw})
			var box := AABB(Vector3(bb.position.x, 0, bb.position.y), Vector3(bb.size.x, h, bb.size.y))
			lots.append(box)
			todo = box if first else todo.merge(box)
			first = false
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = m.v
		arrays[Mesh.ARRAY_NORMAL] = m.n
		arrays[Mesh.ARRAY_COLOR] = m.c
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var body := MeshInstance3D.new()
		body.name = "Predios_" + grupo
		body.mesh = mesh
		body.material_override = mat
		add_child(body)
		var ghost := MeshInstance3D.new()
		ghost.name = "Fantasma_" + grupo
		ghost.mesh = mesh
		ghost.material_override = fade_material
		ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ghost.visible = false
		add_child(ghost)
		var parts: Array[MeshInstance3D] = [body]
		buildings.append({"parts": parts, "ghost": ghost, "aabb": todo, "lots": lots, "faded": false})
	grupos.clear()

## As quatro paredes e o topo de uma caixa de baixo (centro do chão em at, tamanho x, altura, z), girada em yaw, nos vetores da malha.
func _caixa(m: Dictionary, at: Vector3, size: Vector3, yaw: float, color: Color) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var hx := size.x * .5
	var hz := size.z * .5
	var up := Vector3(0, size.y, 0)
	for side in [[Vector3.RIGHT, hx, hz], [Vector3.LEFT, hx, hz], [Vector3.BACK, hz, hx], [Vector3.FORWARD, hz, hx]]:
		var n: Vector3 = side[0]
		var t := Vector3.UP.cross(n) * float(side[2])
		var p0 := n * float(side[1]) - t
		var p1 := n * float(side[1]) + t
		_quad_m(m, at + basis * p0, at + basis * p1, at + basis * (p1 + up), at + basis * (p0 + up), basis * n, color)
	var corners := [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)]
	_quad_m(m, at + basis * (corners[0] + up), at + basis * (corners[1] + up), at + basis * (corners[2] + up), at + basis * (corners[3] + up), Vector3.UP, color)

func _quad_m(m: Dictionary, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, color: Color) -> void:
	for tri in [[a, b, c], [a, c, d]]:
		var p: Array = tri
		if (p[1] - p[0]).cross(p[2] - p[0]).dot(n) > 0.0: p = [p[0], p[2], p[1]]   # a face de frente é a horária (ver _tri_front)
		for v in p:
			m.v.append(v)
			m.n.append(n)
			m.c.append(color)

## The burnt-out car06 lying in the boca's yard, along z like its footprint.
func _wreck(r: Rect2) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = load("res://assets/cars/car06/Car6.obj")
	var box := mesh.mesh.get_aabb()
	var s := r.size.y / box.size.z
	mesh.scale = Vector3.ONE * s
	mesh.position = Vector3(r.get_center().x - (box.position.x + box.size.x * .5) * s, 0, r.get_center().y - (box.position.z + box.size.z * .5) * s)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/cars/car06/car6.png")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mesh.material_override = mat
	add_child(mesh)


## Física dos carros: o chão, cada sólido como caixa (menos a rampa do viaduto, que vem inclinada em
## "physics"), as peças do viaduto e paredes em volta do mapa. Tudo num StaticBody3D só ("Solids").
func _physics(layout: Dictionary) -> void:
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	ground.add_child(plane)
	add_child(ground)
	var statics := StaticBody3D.new()
	statics.name = "Solids"
	add_child(statics)
	for entry in layout.solids:
		if String(entry.type) in ["rampa", "mar", "mata"]: continue   # a água e a serra do carro são os muros de "physics"
		var r := Rect2(float(entry.r[0]), float(entry.r[1]), float(entry.r[2]), float(entry.r[3]))
		_static_box(statics, r, float(entry.h), float(entry.get("yaw", 0.0)))
	for p in layout.get("physics", []):
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = p.s
		shape.shape = box
		shape.transform = Transform3D(Basis(Vector3.UP, float(p.get("yaw", 0.0))) * Basis(Vector3.RIGHT, float(p.pitch)), p.c)
		statics.add_child(shape)
	var b := Rect2(float(layout.bounds[0]), float(layout.bounds[1]), float(layout.bounds[2]), float(layout.bounds[3]))
	for edge in [Rect2(b.position.x - 1, b.position.y - 1, b.size.x + 2, 1), Rect2(b.position.x - 1, b.end.y, b.size.x + 2, 1),
			Rect2(b.position.x - 1, b.position.y, 1, b.size.y), Rect2(b.end.x, b.position.y, 1, b.size.y)]:
		_static_box(statics, edge, 4.0)

func _static_box(body: StaticBody3D, r: Rect2, h: float, yaw := 0.0) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(r.size.x, maxf(h, .5), r.size.y)
	shape.shape = box
	shape.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(r.get_center().x, box.size.y * .5, r.get_center().y))
	body.add_child(shape)

## Poste: coluna, braço sobre a rua e luminária (h 9: os postes altos da Av. Brasil). facing é a direção do braço: os eixos
## (mapa antigo) ou qualquer vetor unitário (a malha girada do Centro: o braço gira com a rua).
func _lamp(r: Rect2, facing: Array, h := 5.0) -> void:
	var at := r.get_center()
	var out := Vector2(float(facing[0]), float(facing[1]))
	var arm := 1.4 if h < 7.0 else 2.4
	var pole := Color("3c4247")
	_bbox(Vector3(at.x, h * .5, at.y), Vector3(.14, h, .14), pole)
	if absf(out.x) > .999 or absf(out.y) > .999:
		_bbox(Vector3(at.x + out.x * arm * .5, h - .05, at.y + out.y * arm * .5), Vector3(.1 + absf(out.x) * arm, .1, .1 + absf(out.y) * arm), pole)
	else:
		_bbox(Vector3(at.x + out.x * arm * .5, h - .05, at.y + out.y * arm * .5), Vector3(arm, .1, .1), pole, true, Basis(Vector3.UP, -out.angle()))
	_bbox(Vector3(at.x + out.x * arm, h - .15, at.y + out.y * arm), Vector3(.45, .14, .45), Color("fff1c1"), false, Basis(Vector3.UP, -out.angle()))

func _tree(r: Rect2, crown: float) -> void:
	var at := r.get_center()
	_bbox(Vector3(at.x, 1.5, at.y), Vector3(.35, 3.0, .35), Color("6b4a2f"))
	var green := Color("3f7d3a").lerp(Color("6aa84f"), fmod(absf(at.x * 7.3 + at.y * 3.1), 1.0))
	_bbox(Vector3(at.x, 3.0 + crown * .4, at.y), Vector3(crown, crown * .8, crown), green)
	_bbox(Vector3(at.x + .3, 3.4 + crown * .7, at.y - .2), Vector3(crown * .7, crown * .5, crown * .7), green.lightened(.08))

## Mobiliário com yaw: as posições relativas ao centro (x ao longo da largura, z da profundidade) giram com a peça.
func _rel(at: Vector2, off: Vector3, yaw: float) -> Vector3:
	var o := Basis(Vector3.UP, yaw) * off
	return Vector3(at.x + o.x, off.y, at.y + o.z)

func _bench(r: Rect2, yaw := 0.0) -> void:
	var at := r.get_center()
	var wood := Color("8a5a32")
	var basis := Basis(Vector3.UP, yaw)
	_bbox(_rel(at, Vector3(0, .45, 0), yaw), Vector3(r.size.x, .1, r.size.y), wood, true, basis)
	_bbox(_rel(at, Vector3(0, .72, r.size.y * .45), yaw), Vector3(r.size.x, .45, .08), wood, true, basis)
	for sx in [-.75, .75]: _bbox(_rel(at, Vector3(sx, .2, 0), yaw), Vector3(.08, .4, r.size.y * .8), Color("2f2f2f"), true, basis)

func _fountain(r: Rect2, yaw := 0.0) -> void:
	var at := r.get_center()
	var basis := Basis(Vector3.UP, yaw)
	_bbox(Vector3(at.x, .275, at.y), Vector3(r.size.x, .55, r.size.y), Color("d8d2c4"), true, basis)
	_bbox(Vector3(at.x, .53, at.y), Vector3(r.size.x - .4, .05, r.size.y - .4), Color("4aa3c9"), false, basis)
	_bbox(Vector3(at.x, .8, at.y), Vector3(.4, 1.6, .4), Color("d8d2c4"), true, basis)

func _kiosk(r: Rect2, yaw := 0.0) -> void:
	var at := r.get_center()
	var basis := Basis(Vector3.UP, yaw)
	_bbox(Vector3(at.x, 1.15, at.y), Vector3(r.size.x, 2.3, r.size.y), Color("2e7d4f"), true, basis)
	_bbox(_rel(at, Vector3(0, 2.4, r.size.y * .55), yaw), Vector3(r.size.x + .4, .1, 1.0), Color("f4d03f"), true, basis)
	_bbox(Vector3(at.x, 2.45, at.y), Vector3(r.size.x + .2, .3, r.size.y + .2), Color("1f5a38"), true, basis)

## Um morro do maciço: três degraus de verde, cada um mais estreito, com umas árvores em cima.
func _hill(r: Rect2, h: float) -> void:
	var c := r.get_center()
	for k in 3:
		var shrink := Vector2(r.size.x * .14 * k, r.size.y * .16 * k)
		var top := h * (k + 1) / 3.0
		var green := Color("3d6b35").lerp(Color("2f5a2b"), k / 3.0)
		_bbox(Vector3(c.x, top * .5, c.y), Vector3(r.size.x - shrink.x, top, r.size.y - shrink.y), green)
	var n := int(r.size.x / 9.0)
	for k in n:
		var at := Vector2(r.position.x + (k + .5) * r.size.x / n, c.y + sin(k * 2.1 + r.position.x) * r.size.y * .25)
		_bbox(Vector3(at.x, h + 1.0, at.y), Vector3(3.5, 2.6, 3.5), Color("2f6a2c"))

## O teto do túnel: a montanha por cima da rua, que some quando tapa o herói (como um prédio).
func _roof(roof: Dictionary) -> void:
	var r := Rect2(float(roof.r[0]), float(roof.r[1]), float(roof.r[2]), float(roof.r[3]))
	var y0 := float(roof.y0)
	var y1 := float(roof.y1)
	var mesh := _box(r.get_center(), Vector3(r.size.x, y1 - y0, r.size.y), (y0 + y1) * .5, Color(String(roof.color)))
	var ghost := MeshInstance3D.new()
	ghost.mesh = unit_box
	ghost.scale = mesh.scale
	ghost.position = mesh.position
	ghost.material_override = fade_material
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false
	add_child(ghost)
	buildings.append({"parts": [mesh], "ghost": ghost, "aabb": AABB(Vector3(r.position.x, 0, r.position.y), Vector3(r.size.x, y1, r.size.y)), "faded": false})

## Fora do mapa (só cenário): ao norte a baía e a serra do outro lado; a oeste a favela continua; a leste
## e a oeste, o resto da cidade em caixas baixas, faixa por faixa; morros continuando o maciço; ao sul o mar.
func _backdrop(layout: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var b := CityLayout.bounds()
	var shacks := CityLayout.models_with_prefix("barraco_")
	var brick := CityLayout.models_with_prefix("casebre_")
	var casas := CityLayout.models_with_prefix("casa_")
	_bbox(Vector3(0, -.07, 0), Vector3(1400, .1, 1400), Color("4d5a3f"), false, Basis(), false)
	_bbox(Vector3(0, .01, b.position.y - 300.0), Vector3(1400, .05, 600.0), Color("3e6f86"), false, Basis(), false)   # baía
	_bbox(Vector3(0, .01, b.end.y + 300.0), Vector3(1400, .05, 600.0), Color("2f7fa8"), false, Basis(), false)        # mar
	for k in 9:   # a serra do outro lado da baía
		var x := -600.0 + k * 150.0 + rng.randf_range(-30, 30)
		for step in 3:
			var size := 260.0 - step * 70.0
			_bbox(Vector3(x, 15.0 + step * 30.0, b.position.y - 420.0 - step * 20.0), Vector3(size, 30.0 + step * 60.0, 120.0), Color("3a5f45").lerp(Color("4f6f7f"), .4), false, Basis(), false)
	# Cidade dos lados, faixa por faixa, em caixas sem janela (só silhueta e cor).
	var bands := [[Vector2(CityLayout.AVB.y, CityLayout.TREM.x - 12.0), 4.0, 12.0, CityLayout.FACADES], [Vector2(CityLayout.TREM.y + 12.0, CityLayout.MORRO.x), 4.0, 14.0, CityLayout.FACADES],
		[Vector2(CityLayout.NOBRE.x, CityLayout.ATLANTICA.x), 12.0, 50.0, CityLayout.NOBRE_FACADES]]
	for side in [-1.0]:   # a leste é a baía
		for bi in bands.size():
			var band: Array = bands[bi]
			var zr: Vector2 = band[0]
			var z := zr.x + 2.0
			while z < zr.y - 4.0:
				# A oeste, as duas primeiras faixas começam com uma fileira de casas (_scatter, mais abaixo).
				var x: float = (b.position.x if side < 0 else b.end.x) + side * (16.0 if side < 0 and bi < 2 else 4.0)
				while absf(x) < absf(b.position.x) + 150.0:
					var w := rng.randf_range(8.0, 16.0)
					var d := minf(rng.randf_range(8.0, 16.0), zr.y - z)
					var h := rng.randf_range(float(band[1]), float(band[2]))
					var facades: Array = band[3]
					_bbox(Vector3(x + side * w * .5, h * .5, z + d * .5), Vector3(w, h, d), Color(String(facades[rng.randi() % facades.size()])), absf(x) < absf(b.position.x) + 30.0)
					x += side * (w + rng.randf_range(2.0, 6.0))
				z += rng.randf_range(16.0, 24.0)
		# O maciço continua.
		var mx: float = (b.position.x if side < 0 else b.end.x) + side * 60.0
		_hill(Rect2(mx - 60.0, CityLayout.MORRO.x, 120.0, CityLayout.MORRO.y - CityLayout.MORRO.x), 38.0)
	# Do outro lado da baía, Niterói: prédios baixos e morros; e o Pão de Açúcar com a Urca, na entrada da enseada.
	var nx := b.end.x + 420.0
	var nz := -500.0
	while nz < 260.0:
		var hgt := rng.randf_range(6.0, 30.0)
		_bbox(Vector3(nx + rng.randf_range(-20, 20), hgt * .5, nz), Vector3(rng.randf_range(10, 22), hgt, rng.randf_range(10, 22)), Color(String(CityLayout.NOBRE_FACADES[rng.randi() % CityLayout.NOBRE_FACADES.size()])), false, Basis(), false)
		nz += rng.randf_range(14.0, 26.0)
	for k in 6:
		_bbox(Vector3(nx + 120.0, 20.0 + k * 4.0, -450.0 + k * 140.0), Vector3(160.0, 40.0 + k * 8.0, 120.0), Color("3a5f45").lerp(Color("4f6f7f"), .4), false, Basis(), false)
	for hill in [[Vector3(640, 0, 196), 30.0, 70.0], [Vector3(598, 0, 226), 40.0, 26.0]]:
		var at: Vector3 = hill[0]
		for k in 4:
			var s: float = float(hill[1]) * (1.0 - k * .2)
			var top: float = float(hill[2]) * (k + 1) / 4.0
			_bbox(at + Vector3(0, top * .5, 0), Vector3(s, top, s * 1.2), Color("4a6a45").lerp(Color("7a7a6a"), k / 4.0), true, Basis(), false)
	# A oeste da favela, mais favela; a leste do porto, mais galpão.
	if not shacks.is_empty():
		var fz := CityLayout.FAVELA_RECT
		for row in 3:
			var z := fz.position.y + 3.0
			while z < fz.end.y - 3.0:
				var p := Vector3(b.position.x - 3.0 - row * 5.6, 0, z)
				var pool := brick if (not brick.is_empty() and rng.randf() < .6) else shacks
				_scatter(String(pool[rng.randi() % pool.size()]), p, PI / 2 + rng.randf_range(-.05, .05), row == 0)
				z += 5.6
	if not casas.is_empty():
		for zr in [Vector2(CityLayout.AVB.y + 6.0, CityLayout.TREM.x - 16.0), Vector2(CityLayout.TREM.y + 16.0, CityLayout.MORRO.x - 6.0)]:
			var z: float = zr.x
			while z < zr.y:
				_scatter(String(casas[rng.randi() % casas.size()]), Vector3(b.position.x - 6.0, 0, z), PI / 2)
				z += 10.4

## O chão da favela numa malha só (cor por vértice): terra batida em placas de tons diferentes, a estrada
## de asfalto remendado, as ruas de barro com marca de pneu e poça, os becos com a valinha no meio, o
## canal com muretas e manilhas por baixo das ruas, o valão com pinguela, o meio-fio do asfalto e o campo.
## Três malhas no total: o chão plano (sem sombra), a água (outro material, com brilho) e o relevo
## (muretas, traves, bocas de manilha), que faz sombra. Custa três chamadas de desenho para a favela toda.
func _favela(plan: Dictionary) -> void:
	var ground := SurfaceTool.new()
	var water := SurfaceTool.new()
	var relief := SurfaceTool.new()
	for st: SurfaceTool in [ground, water, relief]: st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := CityFavela.origin()
	# Terra batida: a zona inteira, e uma faixa além da borda oeste, por baixo do cenário.
	var areas: Array = plan.zone.duplicate()
	areas.append(Rect2(CityLayout.X0 - 40, o.y, 40, (plan.zone[0] as Rect2).size.y))
	for r: Rect2 in areas:
		var tile := 3.0
		var y := r.position.y
		while y < r.end.y - .01:
			var x := r.position.x
			var th := minf(tile, r.end.y - y)
			while x < r.end.x - .01:
				var tw := minf(tile, r.end.x - x)
				var n := _noise(x * .37 + y * .11, y * .29 - x * .07)
				var col := Color("6c5944").lerp(Color("675541"), n) if n < .93 else Color("5f4f3d")
				_flat(ground, Rect2(x, y, tw, th), .02, col)
				x += tile
			y += tile
	# Ruas: acostamento de terra mais escura, o leito e, no barro, as marcas de pneu e as poças.
	var cross: Array = plan.cross
	for i in plan.ruas.size():
		var rua: Dictionary = plan.ruas[i]
		var pts := _kept_run(rua.pts)   # a rua de barro para na beira da favela: não invade o asfalto
		if pts.size() < 2: continue
		var lift: float = i * .0015
		_ribbon(ground, pts, float(rua.r), .023 + lift, Color("5f4d3b"), .03)
		if rua.kind == CityFavela.ASFALTO:
			_ribbon(ground, pts, float(rua.w) * .5, .036, Color("4f4d49"), .05)
			_patches(ground, pts, float(rua.w) * .5 - .4, .038, Color("3e3d3a"), 7, i)   # remendos
			_patches(ground, pts, float(rua.w) * .5 + .1, .039, Color("6f5a44"), 11, i + 50)   # buracos com terra
		else:
			_ribbon(ground, pts, float(rua.w) * .5, .03 + lift, Color("86694b"), .03)
			for side in [-.85, .85]:
				_ribbon(ground, CityFavela._offset(pts, side), .2, .032 + lift, Color("6f573f"), .03)
			_patches(ground, pts, float(rua.w) * .35, .034 + lift, Color("4a4f50"), 13, i + 100)   # poças
	# Becos: chão pisado e, em parte deles, a valinha de esgoto a céu aberto no meio.
	for beco: Dictionary in plan.becos:
		var pts: PackedVector2Array = beco.pts
		if beco.get("vala", false):   # cimentado, com a valinha no meio
			_ribbon(ground, pts, CityFavela.BECO_R, .027, Color("8a857a"), .15)
			_ribbon(ground, pts, .14, .029, Color("34312a"), .2)
		else:
			_ribbon(ground, pts, CityFavela.BECO_R, .027, Color("7d6a52"), .12)
	# Muros de bloco fechando os quintais entre as casas: bloco cru, tijolo, caiado ou pintado.
	for pts: PackedVector2Array in plan.get("muros", []):
		var tone := _noise(pts[0].x, pts[0].y)
		var col := Color("9a968e") if tone < .45 else (Color("b5643f") if tone < .7 else (Color("d8cfb8") if tone < .88 else Color("c9a46a")))
		_wall_strip(relief, pts, CityFavela.WALL_T * .5, CityFavela.WALL_H, col)
	# Meio-fio na beira do asfalto.
	_ribbon(ground, CityFavela._offset(plan.borda.pts, -.17), .17, .03, CURB, .05)
	# Calçada de cimento na beira do canal (cortada onde a rua passa).
	var calcada: Dictionary = plan.calcada
	_channel(ground, water, relief, plan.canal, cross, 1.1, .25, .45, Color("3d4a36"), Color("9a968c"), Color("5f5c55"))
	_channel(ground, water, relief, plan.valao, cross, .45, .2, .3, Color("3a3f2e"), Color("7d7468"), Color("4f4a40"))
	var cpts: PackedVector2Array = calcada.pts
	for k in cpts.size() - 1:
		if CityFavela.crossing(calcada, k, plan.ruas) or not _kept((cpts[k] + cpts[k + 1]) * .5): continue
		_ribbon(ground, PackedVector2Array([cpts[k], cpts[k + 1]]), CityFavela.CALCADA_R, .033, Color("8f8b82"), .08)
	# O campo de terra: chão mais claro, linhas de cal, traves de madeira pintada.
	var campo: Rect2 = plan.campinho
	_flat(ground, campo, .029, Color("94754f"))
	var lw := .1
	for line in [Rect2(campo.position + Vector2(.6, .6), Vector2(campo.size.x - 1.2, lw)), Rect2(campo.position + Vector2(.6, campo.size.y - .6 - lw), Vector2(campo.size.x - 1.2, lw)),
			Rect2(campo.position + Vector2(.6, .6), Vector2(lw, campo.size.y - 1.2)), Rect2(campo.position + Vector2(campo.size.x - .6 - lw, .6), Vector2(lw, campo.size.y - 1.2)),
			Rect2(campo.get_center() - Vector2(lw * .5, campo.size.y * .5 - .6), Vector2(lw, campo.size.y - 1.2))]:
		_flat(ground, line, .031, Color("e6e0cf"))
	for k in 20:
		var a := campo.get_center() + Vector2.from_angle(TAU * k / 20.0) * 1.8
		var b := campo.get_center() + Vector2.from_angle(TAU * (k + 1) / 20.0) * 1.8
		_ribbon(ground, PackedVector2Array([a, b]), lw * .5, .031, Color("e6e0cf"), 0.0)
	for end in [campo.position.x + .6, campo.end.x - .6]:
		var cz := campo.get_center().y
		for dz in [-1.5, 1.5]: _prism(relief, Rect2(Vector2(end - .06, cz + dz - .06), Vector2(.12, .12)), 0.0, 2.0, Color("e8e4d8"))
		_prism(relief, Rect2(Vector2(end - .06, cz - 1.56), Vector2(.12, 3.12)), 1.9, 2.02, Color("e8e4d8"))
	var mesh := ArrayMesh.new()
	ground.commit(mesh)
	water.commit(mesh)
	var flat := StandardMaterial3D.new()
	flat.vertex_color_use_as_albedo = true
	flat.vertex_color_is_srgb = true
	flat.roughness = 1.0
	flat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var wet := StandardMaterial3D.new()
	wet.vertex_color_use_as_albedo = true
	wet.vertex_color_is_srgb = true
	wet.roughness = .15
	wet.metallic_specular = .9
	wet.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, flat)
	if mesh.get_surface_count() > 1: mesh.surface_set_material(1, wet)
	var flat_mi := MeshInstance3D.new()
	flat_mi.name = "ChaoFavela"
	flat_mi.mesh = mesh
	flat_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flat_mi)
	var bumps := MeshInstance3D.new()
	bumps.name = "RelevoFavela"
	bumps.mesh = relief.commit()
	bumps.material_override = flat
	add_child(bumps)

## Valor de 0 a 1 que muda devagar pelo plano (para as manchas do chão saírem sempre iguais).
static func _noise(x: float, y: float) -> float:
	return fposmod(sin(x * 12.9898 + y * 78.233) * 43758.5453, 1.0)

func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, n: Vector3) -> void:
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, n := Vector3.UP) -> void:
	_tri(st, a, b, c, col, n)
	_tri(st, a, c, d, col, n)

func _flat(st: SurfaceTool, r: Rect2, y: float, col: Color) -> void:
	_quad(st, Vector3(r.position.x, y, r.position.y), Vector3(r.end.x, y, r.position.y), Vector3(r.end.x, y, r.end.y), Vector3(r.position.x, y, r.end.y), col)

## Uma fita de meia largura half ao longo dos pontos, em quadros de cor levemente variada.
func _ribbon(st: SurfaceTool, pts: PackedVector2Array, half: float, y: float, col: Color, vary: float) -> void:
	for i in pts.size() - 1:
		var na := CityFavela.normal_at(pts, i) * half
		var nb := CityFavela.normal_at(pts, i + 1) * half
		var c := col.darkened(_noise(pts[i].x, pts[i].y) * vary) if vary > 0.0 else col
		_quad(st, Vector3(pts[i].x - na.x, y, pts[i].y - na.y), Vector3(pts[i + 1].x - nb.x, y, pts[i + 1].y - nb.y),
			Vector3(pts[i + 1].x + nb.x, y, pts[i + 1].y + nb.y), Vector3(pts[i].x + na.x, y, pts[i].y + na.y), c)

## Manchas soltas sobre uma fita: remendos, buracos, poças. Uma a cada `every` pontos, de lado sorteado.
func _patches(st: SurfaceTool, pts: PackedVector2Array, spread: float, y: float, col: Color, every: int, salt: int) -> void:
	for i in range(2, pts.size() - 2):
		if (i + salt) % every != 0: continue
		var n := CityFavela.normal_at(pts, i)
		var c: Vector2 = pts[i] + n * spread * (_noise(i, salt) * 2.0 - 1.0)
		var t := (pts[i + 1] - pts[i - 1]).normalized()
		var a := .5 + _noise(salt, i) * .9
		var b := .35 + _noise(i * 3, salt) * .5
		var poly := PackedVector2Array()
		for k in 7: poly.append(c + t * cos(TAU * k / 7.0) * a + n * sin(TAU * k / 7.0) * b)
		for k in 7: _tri(st, Vector3(c.x, y, c.y), Vector3(poly[k].x, y, poly[k].y), Vector3(poly[(k + 1) % 7].x, y, poly[(k + 1) % 7].y), col, Vector3.UP)

## Parede fina ao longo dos pontos: topo e as duas faces, com as pontas fechadas.
func _wall_strip(st: SurfaceTool, pts: PackedVector2Array, half: float, h: float, col: Color) -> void:
	for i in pts.size() - 1:
		var n := (pts[i + 1] - pts[i]).normalized().orthogonal() * half
		var a1 := pts[i] - n
		var a2 := pts[i] + n
		var b1 := pts[i + 1] - n
		var b2 := pts[i + 1] + n
		var c := col.darkened(_noise(pts[i].y, pts[i].x) * .12)
		_quad(st, Vector3(a1.x, h, a1.y), Vector3(b1.x, h, b1.y), Vector3(b2.x, h, b2.y), Vector3(a2.x, h, a2.y), c.darkened(.2))
		_quad(st, Vector3(a1.x, 0, a1.y), Vector3(b1.x, 0, b1.y), Vector3(b1.x, h, b1.y), Vector3(a1.x, h, a1.y), c, Vector3(-n.x, 0, -n.y).normalized())
		_quad(st, Vector3(a2.x, 0, a2.y), Vector3(b2.x, 0, b2.y), Vector3(b2.x, h, b2.y), Vector3(a2.x, h, a2.y), c.darkened(.08), Vector3(n.x, 0, n.y).normalized())
		for cap in ([[a1, a2]] if i == 0 else []) + ([[b1, b2]] if i == pts.size() - 2 else []):
			var e1: Vector2 = cap[0]
			var e2: Vector2 = cap[1]
			_quad(st, Vector3(e1.x, 0, e1.y), Vector3(e2.x, 0, e2.y), Vector3(e2.x, h, e2.y), Vector3(e1.x, h, e1.y), c.darkened(.15))

## Caixa de y0 a y1 sobre o retângulo (só os lados e o topo).
func _prism(st: SurfaceTool, r: Rect2, y0: float, y1: float, col: Color) -> void:
	var a := r.position
	var b := r.end
	_flat(st, r, y1, col)
	_quad(st, Vector3(a.x, y0, a.y), Vector3(b.x, y0, a.y), Vector3(b.x, y1, a.y), Vector3(a.x, y1, a.y), col.darkened(.15), Vector3.FORWARD)
	_quad(st, Vector3(a.x, y0, b.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, b.y), col.darkened(.05), Vector3.BACK)
	_quad(st, Vector3(a.x, y0, a.y), Vector3(a.x, y0, b.y), Vector3(a.x, y1, b.y), Vector3(a.x, y1, a.y), col.darkened(.2), Vector3.LEFT)
	_quad(st, Vector3(b.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(b.x, y1, a.y), col.darkened(.1), Vector3.RIGHT)

## Canal ou valão: água entre duas muretas. Onde uma rua passa por cima, a vala some numa manilha (a boca
## escura na mureta); onde passa um beco, uma pinguela de tábuas.
func _channel(ground: SurfaceTool, water: SurfaceTool, relief: SurfaceTool, f: Dictionary, cross: Array, half: float, wall: float, top: float, wet: Color, stone: Color, inner: Color) -> void:
	var pts: PackedVector2Array = f.pts
	var level := .1
	var was_open := false
	for i in pts.size() - 1:
		if not _kept((pts[i] + pts[i + 1]) * .5):
			was_open = false
			continue
		var open := not CityFavela.crossing(f, i, cross)
		var under_road := not open and CityFavela.crossing(f, i, cross.filter(func(c): return c.kind != "beco"))
		var a := pts[i]
		var b := pts[i + 1]
		var na := CityFavela.normal_at(pts, i)
		var nb := CityFavela.normal_at(pts, i + 1)
		if i > 0 and open != was_open:   # boca da manilha (ou cabeceira da pinguela)
			var m := a
			var n := na
			_quad(relief, Vector3(m.x - n.x * (half + wall), .02, m.y - n.y * (half + wall)), Vector3(m.x + n.x * (half + wall), .02, m.y + n.y * (half + wall)),
				Vector3(m.x + n.x * (half + wall), top, m.y + n.y * (half + wall)), Vector3(m.x - n.x * (half + wall), top, m.y - n.y * (half + wall)), Color("1f1e1b") if under_road or not was_open else stone, Vector3(n.y, 0, -n.x))
		was_open = open
		if not open:
			if not under_road:   # pinguela de tábuas
				_quad(relief, Vector3(a.x - na.x * (half + wall + .2), top - .08, a.y - na.y * (half + wall + .2)), Vector3(b.x - nb.x * (half + wall + .2), top - .08, b.y - nb.y * (half + wall + .2)),
					Vector3(b.x + nb.x * (half + wall + .2), top - .08, b.y + nb.y * (half + wall + .2)), Vector3(a.x + na.x * (half + wall + .2), top - .08, a.y + na.y * (half + wall + .2)), Color("7a5a3c"))
			continue
		var murk := wet.lerp(Color("4d5a3a"), _noise(a.x, a.y) * .5)
		_quad(water, Vector3(a.x - na.x * half, level, a.y - na.y * half), Vector3(b.x - nb.x * half, level, b.y - nb.y * half),
			Vector3(b.x + nb.x * half, level, b.y + nb.y * half), Vector3(a.x + na.x * half, level, a.y + na.y * half), murk)
		for side in [-1.0, 1.0]:
			var ia: Vector2 = a + na * half * side
			var ib: Vector2 = b + nb * half * side
			var oa: Vector2 = a + na * (half + wall) * side
			var ob: Vector2 = b + nb * (half + wall) * side
			var lip := stone.darkened(_noise(a.y, a.x) * .15)
			_quad(relief, Vector3(ia.x, top, ia.y), Vector3(ib.x, top, ib.y), Vector3(ob.x, top, ob.y), Vector3(oa.x, top, oa.y), lip)
			_quad(relief, Vector3(ia.x, level - .05, ia.y), Vector3(ib.x, level - .05, ib.y), Vector3(ib.x, top, ib.y), Vector3(ia.x, top, ia.y), inner.lerp(Color("3a3a2c"), _noise(b.x, b.y) * .4), Vector3(-na.x * side, 0, -na.y * side))
			_quad(relief, Vector3(oa.x, .02, oa.y), Vector3(ob.x, .02, ob.y), Vector3(ob.x, top, ob.y), Vector3(oa.x, top, oa.y), lip.darkened(.1), Vector3(na.x * side, 0, na.y * side))

## O que da favela se desenha: o que fica dentro dela, e a continuação para oeste, fora do mapa.
static func _kept(p: Vector2) -> bool:
	return CityLayout.FAVELA_RECT.grow(.3).has_point(p) or p.x < CityLayout.X0

## O maior trecho seguido de pontos que se desenham (as ruas só saem da favela pelas pontas).
static func _kept_run(pts: PackedVector2Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var run := PackedVector2Array()
	for p in pts:
		if _kept(p): run.append(p)
		else:
			if run.size() > best.size(): best = run
			run = PackedVector2Array()
	return run if run.size() > best.size() else best

## Some com os prédios (e casas, e o teto do túnel) que ficam entre a câmera e o protagonista.
func see_through(camera_at: Vector3, target: Vector3) -> void:
	if v3: _tampas(target)
	for b in buildings:
		var box: AABB = b.aabb
		# Longe do herói não tapa nada: nem testa (a cidade tem centenas de prédios).
		if not b.faded and absf(box.get_center().x - target.x) > box.size.x * .5 + 40.0: continue
		var hidden := false
		if b.has("lots"):   # uma quadra de prédios numa malha só: some quando qualquer lote tapa o herói
			for lot: AABB in b.lots:
				if lot.grow(.4).intersects_segment(camera_at, target) != null or lot.grow(.4).intersects_segment(camera_at, target + Vector3(0, 1.0, 0)) != null:
					hidden = true
					break
		else: hidden = box.grow(.4).intersects_segment(camera_at, target) != null or box.grow(.4).intersects_segment(camera_at, target + Vector3(0, 1.0, 0)) != null
		if hidden == b.faded: continue
		b.faded = hidden
		b.ghost.visible = hidden
		# A sombra continua na rua; só não é desenhado.
		for part in b.parts:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hidden else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

## O chão plano (polígonos, fitas, topos e lados de serra) em pedaços de FLAT_CHUNK m: uma malha por pedaço,
## com a cor por vértice, sem sombra. Cada pedaço é uma chamada de desenho e sai da tela inteiro; uma malha só
## para a ilha toda (3 x 2 km) nunca sairia, e o chão dela é quase todo o que existe na etapa 2.
const FLAT_CHUNK := 128.0
var flat := {}   # Vector2i -> SurfaceTool, desenhado por _flush_flat
var flat_falhas := 0   # polígonos que o Geometry2D não soube triangular (para os testes)

func _flat_st(at: Vector2) -> SurfaceTool:
	var key := Vector2i(floori(at.x / FLAT_CHUNK), floori(at.y / FLAT_CHUNK))
	if not flat.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		flat[key] = st
	return flat[key]

func _flush_flat() -> void:
	if flat.is_empty(): return
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true   # as cores do layout são hex sRGB
	mat.roughness = .95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for key: Vector2i in flat:
		var mi := MeshInstance3D.new()
		mi.name = "Chao_%d_%d" % [key.x, key.y]
		mi.mesh = (flat[key] as SurfaceTool).commit()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	flat.clear()

## Um triângulo virado para fora: o Godot chama de frente a face em sentido horário vista de frente, e o
## material de dupla face inverte a normal de quem aparece por trás (ficaria escuro).
func _tri_front(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, n: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	st.set_color(col)
	st.set_normal(n)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

## As fitas (ruas curvas de Botafogo; ruas, vias, trem e trilhos da ilha): asfalto, meio-fio e tracejado, cada
## segmento no pedaço do seu meio. dash: um pedaço sim, um não, cada um um retângulo.
func _ribbons(list: Array) -> void:
	for r in list:
		var pts: PackedVector2Array = r.pts
		var half := float(r.half)
		var y := float(r.y)
		var col := Color(String(r.color))
		var dash := bool(r.dash)
		for i in pts.size() - 1:
			if dash and i % 2 == 1: continue
			var na := CityFavela.normal_at(pts, i) * half
			var nb := CityFavela.normal_at(pts, i + 1) * half
			if dash: nb = na
			_quad(_flat_st((pts[i] + pts[i + 1]) * .5), Vector3(pts[i].x - na.x, y, pts[i].y - na.y), Vector3(pts[i + 1].x - nb.x, y, pts[i + 1].y - nb.y),
				Vector3(pts[i + 1].x + nb.x, y, pts[i + 1].y + nb.y), Vector3(pts[i].x + na.x, y, pts[i].y + na.y), col)

func _polys(list: Array) -> void:
	for p in list: _poly(p.pts, float(p.y), Color(String(p.color)))

## Um polígono plano em y. Passando de um pedaço é recortado nas células de FLAT_CHUNK m; os pequenos vão
## inteiros para o pedaço do centro.
func _poly(pts: PackedVector2Array, y: float, color: Color) -> void:
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts: box = box.expand(p)
	if box.size.x <= FLAT_CHUNK and box.size.y <= FLAT_CHUNK:
		_poly_piece(pts, box.get_center(), y, color)
		return
	for cx in range(floori(box.position.x / FLAT_CHUNK), floori(box.end.x / FLAT_CHUNK) + 1):
		for cz in range(floori(box.position.y / FLAT_CHUNK), floori(box.end.y / FLAT_CHUNK) + 1):
			var cell := Rect2(cx * FLAT_CHUNK, cz * FLAT_CHUNK, FLAT_CHUNK, FLAT_CHUNK)
			var corners := PackedVector2Array([cell.position, Vector2(cell.end.x, cell.position.y), cell.end, Vector2(cell.position.x, cell.end.y)])
			for part in Geometry2D.intersect_polygons(pts, corners):
				if not Geometry2D.is_polygon_clockwise(part): _poly_piece(part, cell.get_center(), y, color)   # os furos (horários) ficam de fora

func _poly_piece(pts: PackedVector2Array, at: Vector2, y: float, color: Color) -> void:
	var idx := Geometry2D.triangulate_polygon(pts)
	if idx.is_empty():
		flat_falhas += 1
		return
	var st := _flat_st(at)
	for k in range(0, idx.size(), 3):
		_tri_front(st, Vector3(pts[idx[k]].x, y, pts[idx[k]].y), Vector3(pts[idx[k + 1]].x, y, pts[idx[k + 1]].y), Vector3(pts[idx[k + 2]].x, y, pts[idx[k + 2]].y), color, Vector3.UP)

## Um volume simples (serra, morro): o prisma do polígono, de 0 a h. Topo recortado em células, lados em
## quadras de parede, cada um no pedaço do seu meio.
func _prisma(pts: PackedVector2Array, h: float, top: Color, side: Color) -> void:
	_poly(pts, h, top)
	var area := 0.0
	for i in pts.size(): area += pts[i].cross(pts[(i + 1) % pts.size()])
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if a.distance_squared_to(b) < .0001: continue
		var out := (b - a).orthogonal().normalized() * (1.0 if area > 0.0 else -1.0)   # para fora do polígono
		var col := side.darkened(_noise(a.x, a.y) * .18)
		var n := Vector3(out.x, 0, out.y)
		var st := _flat_st((a + b) * .5)
		_tri_front(st, Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), Vector3(b.x, h, b.y), col, n)
		_tri_front(st, Vector3(a.x, 0, a.y), Vector3(b.x, h, b.y), Vector3(a.x, h, a.y), col, n)

## O mar: um plano só, abaixo do chão, bem maior que o mapa (a câmera nunca vê a borda dele).
func _agua(a: Dictionary) -> void:
	var r: Array = a.r
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(float(r[2]), float(r[3]))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(String(a.color))
	mat.roughness = .35
	mat.metallic_specular = .8
	var mi := MeshInstance3D.new()
	mi.name = "Mar"
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = Vector3(float(r[0]) + float(r[2]) * .5, float(a.y), float(r[1]) + float(r[3]) * .5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# ------------------------------------------------------------------------------------------------ mapa V3
## A cena do mapa V3 (terreno, vias, obras, água e a colisão por pedaço) e a física que não vem nela: os limites
## do mapa (paredes altas, o relevo passa de 40 m) e um chão de segurança bem abaixo do fundo do mar.
func _v3(layout: Dictionary) -> void:
	v3 = true
	camada_mapa = int(layout.get("camada_mapa", 1))
	var cena := load(String(layout.cena_v3)) as PackedScene
	var mapa := cena.instantiate()
	add_child(mapa)
	for t in layout.get("tampas", []):
		var no := mapa.get_node_or_null(String(t.no))
		if no: tampas.append({"node": no, "poly": t.poly, "amostras": t.amostras, "oculta": false})
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	var plane := CollisionShape3D.new()
	var fundo := WorldBoundaryShape3D.new()
	fundo.plane = Plane(Vector3.UP, -30.0)
	plane.shape = fundo
	ground.add_child(plane)
	add_child(ground)
	var statics := StaticBody3D.new()
	statics.name = "Solids"
	add_child(statics)
	var b := Rect2(float(layout.bounds[0]), float(layout.bounds[1]), float(layout.bounds[2]), float(layout.bounds[3]))
	for edge in [Rect2(b.position.x - 2, b.position.y - 2, b.size.x + 4, 2), Rect2(b.position.x - 2, b.end.y, b.size.x + 4, 2),
			Rect2(b.position.x - 2, b.position.y, 2, b.size.y), Rect2(b.end.x, b.position.y, 2, b.size.y)]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(edge.size.x, 300.0, edge.size.y)
		shape.shape = box
		shape.position = Vector3(edge.get_center().x, 110.0, edge.get_center().y)
		statics.add_child(shape)

## Altura do chão em p para quem (key) anda a pé: um raio de cima (da última altura + RAIO_ACIMA, para não subir
## num tabuleiro que passa por cima) até bem abaixo, só contra a colisão do mapa.
func chao(key: int, p: Vector2) -> float:
	var y0: float = alturas.get(key, NAN)
	var de := 400.0 if is_nan(y0) else y0 + RAIO_ACIMA
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, de, p.y), Vector3(p.x, -40.0, p.y), camada_mapa)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var y := float(hit.position.y) if not hit.is_empty() else (0.0 if is_nan(y0) else y0)
	alturas[key] = y
	return y

## Quem entra num carro ou volta ao começo leva a altura junto (o raio do próximo quadro parte dela).
func definir_altura(key: int, y: float) -> void:
	alturas[key] = y

## O relevo sobre o túnel (e o teto do tubo, e o topo dos portais) some quando o herói está lá dentro: dentro do
## polígono da tampa e abaixo da via mais próxima + 4 m.
func _tampas(alvo: Vector3) -> void:
	var p := Vector2(alvo.x, alvo.z)
	for t in tampas:
		var dentro := false
		if Geometry2D.is_point_in_polygon(p, t.poly):
			var best := INF
			var yv := 0.0
			for a in t.amostras:
				var dd := p.distance_squared_to(Vector2(a[0], a[1]))
				if dd < best:
					best = dd
					yv = float(a[2])
			dentro = alvo.y < yv + 4.0
		if dentro == t.oculta: continue
		t.oculta = dentro
		(t.node as Node3D).visible = not dentro
