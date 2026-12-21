extends Node3D
## O que se vê da cidade: a cena do mapa V3 (terreno, vias, obras, água e a colisão por pedaço, montada por
## scripts/city/mapa3d/mapa_v3.gd e guardada em assets/mapa_v3) e a física que não vem nela: os limites do mapa
## (paredes altas, o relevo passa de 40 m) e um chão de segurança bem abaixo do fundo do mar.
## A altura do chão de quem anda a pé sai de um raio para baixo contra a colisão do mapa (camada própria, sem carros).
var camada_mapa := 0
var tampas: Array = []    # {node, poly, amostras: [[x, z, y da via]], oculta}: o relevo sobre um túnel
var alturas := {}         # quem -> última altura do chão (o raio parte dela + RAIO_ACIMA)
const RAIO_ACIMA := 2.5
## O que tapa o herói: as partes convexas das edificações numa grade, o instante em que cada uma tapou alguém pela
## última vez e quanto está recolhida (0..1), escrito na textura que o shader delas lê (um texel por edificação).
const CEL_P := 32.0
const LARG_OC := 128
const SEGURA := 350           # ms: quem tapou há menos que isto segue recolhido (não pisca)
const RAIOS_POR_QUADRO := 4
const FAROL := [[0.0, 0], [3.5, 8], [8.0, 10]]   # m em volta do herói e quantos pontos em cada anel
var partes: Array = []
var grade_partes := {}
var oculto := {}              # id -> [instante, quanto]
var img_oc: Image
var tex_oc: ImageTexture
var alvos := PackedVector2Array()
var vez := 0

func build(layout: Dictionary) -> void:
	camada_mapa = int(layout.get("camada_mapa", 1))
	var cena := load(String(layout.cena_v3)) as PackedScene
	var mapa := cena.instantiate()
	add_child(mapa)
	for t in layout.get("tampas", []):
		var no := mapa.get_node_or_null(String(t.no))
		if no: tampas.append({"node": no, "poly": t.poly, "amostras": t.amostras, "oculta": false})
	_edificacoes(layout.get("edificacoes", {}), mapa)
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

## Altura do chão em p para quem (key) anda a pé (o herói é 0, os pedestres 10000 + i).
func lift(key: int, p: Vector2) -> float:
	return chao(key, p)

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

## O que tapa o herói some: o relevo sobre o túnel (e o teto do tubo, e o topo dos portais) quando ele está lá
## dentro, e as edificações entre a câmera e ele (ou a rua em volta dele), que se recolhem até 1,1 m do chão.
## Com a câmera solta (modo deus) a cidade fica inteira; em terceira pessoa (de_perto), também o relevo sobre o túnel.
func see_through(camera_at: Vector3, target: Vector3, solta := false, de_perto := false) -> void:
	_tampas(Vector3.INF if de_perto else target)
	if partes.is_empty(): return
	if not solta: _raios(camera_at, target)
	_recolher(get_process_delta_time())

func _edificacoes(dados: Dictionary, mapa: Node) -> void:
	if dados.is_empty(): return
	# A colisão é a dos volumes; o que se vê é a arquitetura (scripts/city/arquitetura), ou os volumes brancos sem ela.
	var casa := Node3D.new()
	casa.name = "Edificacoes"
	add_child(casa)
	casa.add_child((load(String(dados.colisao)) as PackedScene).instantiate())
	var arq: Dictionary = dados.get("arquitetura", {})
	var visual := (load(String(arq.get("cena", dados.cena))) as PackedScene).instantiate()
	casa.add_child(visual)
	partes = dados.partes
	for i in partes.size():
		var bb: Rect2 = partes[i].bb
		for y in range(floori(bb.position.y / CEL_P), floori(bb.end.y / CEL_P) + 1):
			for x in range(floori(bb.position.x / CEL_P), floori(bb.end.x / CEL_P) + 1):
				var k := Vector2i(x, y)
				if not grade_partes.has(k): grade_partes[k] = []
				grade_partes[k].append(i)
	img_oc = Image.create(LARG_OC, ceili(float(dados.n) / LARG_OC) + 1, false, Image.FORMAT_R8)
	tex_oc = ImageTexture.create_from_image(img_oc)
	if arq.is_empty(): ((visual.get_child(0) as MeshInstance3D).mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("ocultos", tex_oc)   # um material só
	else: visual.definir_ocultos(tex_oc)
	for a in FAROL:
		if int(a[1]) == 0: alvos.append(Vector2.ZERO)
		for k in int(a[1]): alvos.append(Vector2.from_angle(TAU * (k + .5) / int(a[1])) * float(a[0]))
	var solo := load(String(dados.solo)) as Texture2D
	for no in mapa.get_node("Visual").get_children():
		var m: Mesh = (no as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s) as ShaderMaterial
			if mat and mat.resource_name == "terreno_v3":
				mat.set_shader_parameter("solo", solo)
				mat.set_shader_parameter("solo_tam", dados.tam)
				return

## Alguns raios por quadro, da câmera ao herói (sempre) e a pontos do chão em volta dele: a edificação cujo volume um
## deles atravessa fica marcada. No plano, o trecho do raio dentro do convexo; nele, a altura do raio contra a da parte.
func _raios(cam: Vector3, alvo: Vector3) -> void:
	var agora := Time.get_ticks_msec()
	var o := Vector2(cam.x, cam.z)
	for r in RAIOS_POR_QUADRO:
		var q := Vector2.ZERO
		if r > 0:
			vez = (vez + 1) % alvos.size()
			q = alvos[vez]
		var ya := alvo.y + (1.0 if r == 0 else .4)
		var fim := Vector2(alvo.x, alvo.z) + q
		var d := fim - o
		var bb := Rect2(o, Vector2.ZERO).expand(fim)
		var vistos := {}
		var marcar := PackedInt32Array()
		var dentro := false
		for y in range(floori(bb.position.y / CEL_P), floori(bb.end.y / CEL_P) + 1):
			for x in range(floori(bb.position.x / CEL_P), floori(bb.end.x / CEL_P) + 1):
				for i in grade_partes.get(Vector2i(x, y), []):
					if vistos.has(i): continue
					vistos[i] = true
					var P: Dictionary = partes[i]
					if float(P.y1) < ya or not (P.bb as Rect2).intersects(bb, true): continue
					var t := recorte(P, o, d, 0.0)
					if t.x > t.y: continue
					if r > 0 and t.y >= 1.0:   # o ponto cai dentro de uma edificação: não é rua, não interessa vê-lo
						dentro = true
						continue
					if lerpf(cam.y, ya, t.y) < float(P.y1): marcar.append(int(P.id))
		if dentro: continue
		for id in marcar:
			if oculto.has(id): oculto[id][0] = agora
			else: oculto[id] = [agora, 0.0]

## O trecho [t0, t1] de o + d·t (t em 0..1) dentro do convexo P inchado de folga (Cyrus-Beck); t0 > t1: não passa.
static func recorte(P: Dictionary, o: Vector2, d: Vector2, folga: float) -> Vector2:
	var t0 := 0.0
	var t1 := 1.0
	var n: PackedVector2Array = P.n
	var c: PackedFloat32Array = P.d
	for i in n.size():
		var den := n[i].dot(d)
		var num := c[i] + folga - n[i].dot(o)
		if absf(den) < 1e-7:
			if num < 0.0: return Vector2(1, 0)
		elif den > 0.0: t1 = minf(t1, num / den)
		else: t0 = maxf(t0, num / den)
		if t0 > t1: return Vector2(1, 0)
	return Vector2(t0, t1)

func _recolher(dt: float) -> void:
	if oculto.is_empty(): return
	var agora := Time.get_ticks_msec()
	var mudou := false
	for id: int in oculto.keys():
		var e: Array = oculto[id]
		var para := 1.0 if agora - int(e[0]) < SEGURA else 0.0
		if e[1] != para:
			e[1] = move_toward(e[1], para, dt * 4.5)
			var s := smoothstep(0.0, 1.0, float(e[1]))
			img_oc.set_pixel(id % LARG_OC, id / LARG_OC, Color(s, 0, 0))
			mudou = true
		elif para == 0.0: oculto.erase(id)
	if mudou: tex_oc.update(img_oc)

## Dentro do polígono da tampa e abaixo da via mais próxima + 4 m: a tampa some.
func _tampas(alvo: Vector3) -> void:
	var p := Vector2(alvo.x, alvo.z)
	for t in tampas:
		var dentro := false
		if alvo.is_finite() and Geometry2D.is_point_in_polygon(p, t.poly):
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
