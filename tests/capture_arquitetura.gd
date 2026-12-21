extends SceneTree
## godot --path . --script res://tests/capture_arquitetura.gd  (com janela) -> .qa/arq_*.png
## A arquitetura para julgar por imagem: cada bairro do alto e da calçada (câmera na altura da terceira pessoa, FOV 62).
## GTA_VISTAS=nome1,nome2 limita as vistas; GTA_SEM_ARQUITETURA=1 mostra os volumes brancos.
const ALTO := {
	"ilha": [Vector3(1500, 1500, 2650), Vector3(1500, 0, 1080), 62.0], "centro": [Vector3(2330, 170, 1010), Vector3(2490, 15, 640)], "centro_baixo": [Vector3(2300, 60, 720), Vector3(2480, 22, 610)],
	"central": [Vector3(2530, 95, 790), Vector3(2455, 5, 640)], "praca_xv": [Vector3(2640, 80, 720), Vector3(2730, 0, 590)], "suburbio": [Vector3(1230, 90, 760), Vector3(1290, 0, 600)], "zona_norte": [Vector3(1950, 90, 780), Vector3(1960, 0, 630)],
	"copacabana": [Vector3(2440, 110, 1660), Vector3(2400, 5, 1440)], "ipanema": [Vector3(1870, 130, 1800), Vector3(1880, 0, 1580)], "favela": [Vector3(2330, 70, 1390), Vector3(2370, 25, 1270)], "mare": [Vector3(1740, 60, 390), Vector3(1750, 0, 290)],
	"barra": [Vector3(960, 140, 1900), Vector3(960, 0, 1660)], "porto": [Vector3(2230, 90, 420), Vector3(2300, 0, 270)], "industrial": [Vector3(1290, 90, 370), Vector3(1330, 0, 230)], "rural": [Vector3(400, 60, 900), Vector3(360, 0, 780)],
	"estadio": [Vector3(1560, 90, 640), Vector3(1560, 0, 520)], "refinaria": [Vector3(1130, 70, 330), Vector3(1130, 0, 230)], "botafogo": [Vector3(2330, 110, 1160), Vector3(2380, 0, 1000)]}
## Da calçada: o lugar (vai para o eixo de rua mais próximo) e o giro em relação à rua (graus).
const RUA := {"r_centro": [2480, 560, 28], "r_centro2": [2560, 780, -30], "r_pvargas": [2600, 590, 30], "r_copacabana": [2420, 1420, 30], "r_copa2": [2330, 1460, -28], "r_ipanema": [1850, 1560, 30], "r_botafogo": [2380, 1020, 28],
	"r_suburbio": [1300, 520, 30], "r_suburbio2": [1240, 640, -30], "r_zonanorte": [1960, 640, 30], "r_zonanorte2": [1480, 660, -30], "r_periferia": [900, 560, 30], "r_mare": [1760, 300, 30], "r_favela": [2370, 1290, 20], "r_porto": [2300, 290, 30], "r_industrial": [1330, 260, 30],
	"r_barra": [950, 1690, 30], "r_rural": [400, 780, 30], "r_vila": [440, 860, 30], "r_urca": [2640, 1150, 30]}
const Volumetria = preload("res://scripts/city/volumetria/volumetria.gd")
const Geo = preload("res://scripts/city/planning/geo.gd")
var city
var frames := 0
var fila: Array = []
var vez := -1
var espera := 0
var ctx: Dictionary

func _initialize() -> void:
	ctx = Volumetria.contexto()
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)
	var so := OS.get_environment("GTA_VISTAS")
	for k in ALTO.keys() + RUA.keys():
		if so == "" or k in so.split(",") or so == "rua" and RUA.has(k) or so == "alto" and ALTO.has(k): fila.append(k)

func _process(_dt: float) -> bool:
	frames += 1
	if city.sim.state == "paused": city.sim.state = "playing"
	if frames < 20: return false
	if frames == 20:
		for c in city.find_children("*", "CanvasLayer", true, false): c.visible = false
		city.set_process(false)
		city.set_physics_process(false)
	if espera > 0:
		espera -= 1
		return false
	if vez >= 0: root.get_viewport().get_texture().get_image().save_png("res://.qa/arq_%s.png" % fila[vez])
	vez += 1
	if vez >= fila.size():
		print("%d vistas em .qa/arq_*.png" % fila.size())
		quit()
		return false
	_vista(fila[vez])
	espera = 8
	return false

func _vista(k: String) -> void:
	var cam: Camera3D = city.camera
	cam.h_offset = 0
	cam.v_offset = 0
	cam.near = .3
	cam.far = 5000.0
	var alto := ALTO.has(k)
	for env in city.find_children("*", "WorldEnvironment", true, false):
		env.environment.fog_enabled = not alto
		env.environment.fog_density = .0012
	for sol in city.find_children("*", "DirectionalLight3D", true, false): sol.directional_shadow_max_distance = 700.0 if alto else 110.0
	if alto:
		var v: Array = ALTO[k]
		cam.fov = v[2] if v.size() > 2 else 50.0
		cam.near = 2.0
		cam.position = v[0]
		cam.look_at(v[1])
		return
	var q := Vector2(RUA[k][0], RUA[k][1])
	var best := INF
	var p := q
	var t := Vector2.RIGHT
	for v in ctx.vias:
		if not v.tunel.is_empty() or not v.elevado.is_empty() or v.cat in ["ponte", "expressa"]: continue
		var a: PackedVector2Array = v.pts
		for i in a.size() - 1:
			if a[i].distance_to(a[i + 1]) < 14.0: continue
			var c := Geometry2D.get_closest_point_to_segment(q, a[i], a[i + 1])
			if c.distance_to(q) < best:
				best = c.distance_to(q)
				p = c
				t = (a[i + 1] - a[i]).normalized()
	cam.fov = 62.0
	var y: float = city.world.chao(99, p)
	city.world.alturas.erase(99)
	cam.position = Vector3(p.x, y + 2.3, p.y)
	var d := t.rotated(deg_to_rad(float(RUA[k][2])))
	cam.look_at(cam.position + Vector3(d.x, .10, d.y))
