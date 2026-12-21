extends SceneTree
## godot --path . --script res://tests/capture_volumetria.gd  (com janela) -> .qa/vol_*.png
## A volumetria para julgar a composição: a ilha de cima, cada bairro em perspectiva e a câmera do jogo com o herói na
## rua (e as edificações que o tapariam recolhidas). GTA_VISTAS=nome1,nome2 limita as vistas.
const VISTAS := {
	"ilha": {"pos": Vector3(1500, 1500, 2650), "alvo": Vector3(1500, 0, 1080), "fov": 62.0},
	"centro": {"pos": Vector3(2330, 170, 1010), "alvo": Vector3(2490, 15, 640)},
	"centro_baixo": {"pos": Vector3(2300, 60, 720), "alvo": Vector3(2480, 22, 610)},
	"central": {"pos": Vector3(2530, 95, 790), "alvo": Vector3(2455, 5, 640)},
	"praca_xv": {"pos": Vector3(2640, 80, 720), "alvo": Vector3(2730, 0, 590)},
	"suburbio": {"pos": Vector3(1230, 120, 800), "alvo": Vector3(1290, 0, 560)},
	"zona_norte": {"pos": Vector3(1950, 130, 860), "alvo": Vector3(1960, 0, 600)},
	"zona_sul": {"pos": Vector3(2380, 170, 1760), "alvo": Vector3(2400, 5, 1420)},
	"ipanema": {"pos": Vector3(1870, 190, 1860), "alvo": Vector3(1880, 0, 1530)},
	"favela": {"pos": Vector3(2330, 90, 1420), "alvo": Vector3(2370, 25, 1270)},
	"mare": {"pos": Vector3(1740, 90, 440), "alvo": Vector3(1750, 0, 290)},
	"barra": {"pos": Vector3(960, 210, 2010), "alvo": Vector3(980, 0, 1650)},
	"porto": {"pos": Vector3(2230, 130, 480), "alvo": Vector3(2300, 0, 260)},
	"industrial": {"pos": Vector3(1290, 120, 420), "alvo": Vector3(1330, 0, 230)},
	"rural": {"pos": Vector3(420, 140, 1020), "alvo": Vector3(330, 0, 720)}}
## A câmera do jogo com o herói nestes lugares (o ponto vai para a rua mais próxima).
const RUAS := {"jogo_centro": Vector2(2480, 560), "jogo_suburbio": Vector2(1300, 520), "jogo_copacabana": Vector2(2420, 1420), "jogo_favela": Vector2(1760, 300), "jogo_porto": Vector2(2300, 290)}
var city
var frames := 0
var fila: Array = []
var vez := -1
var espera := 0

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)
	var so := OS.get_environment("GTA_VISTAS")
	for k in RUAS.keys() + VISTAS.keys():
		if so == "" or k in so.split(","): fila.append(k)

func _process(_dt: float) -> bool:
	frames += 1
	if city.sim.state == "paused": city.sim.state = "playing"   # a janela sem foco pausa o jogo
	if frames < 60: return false
	for c in city.find_children("*", "CanvasLayer", true, false): c.visible = false
	if espera > 0:
		espera -= 1
		return false
	if vez >= 0:
		root.get_viewport().get_texture().get_image().save_png("res://.qa/vol_%s.png" % fila[vez])
		print("salvo .qa/vol_%s.png" % fila[vez])
	vez += 1
	if vez >= fila.size():
		quit()
		return false
	if RUAS.has(fila[vez]):
		_rua(RUAS[fila[vez]])
		espera = 70
	else:
		_vista(VISTAS[fila[vez]])
		espera = 6
	return false

func _rua(p: Vector2) -> void:
	var best := INF
	var q := p
	for dy in range(-40, 41, 2):
		for dx in range(-40, 41, 2):
			var a := p + Vector2(dx, dy)
			if not city.sim.blocked(a, 3.0) and a.distance_to(p) < best:
				best = a.distance_to(p)
				q = a
	city.sim.player.p = q
	city.world.alturas.erase(0)
	city.focus = Vector3(q.x, 0, q.y)

func _vista(v: Dictionary) -> void:
	city.set_process(false)
	city.set_physics_process(false)
	for env in city.find_children("*", "WorldEnvironment", true, false): env.environment.fog_enabled = false
	for sol in city.find_children("*", "DirectionalLight3D", true, false): sol.directional_shadow_max_distance = 900.0
	var cam: Camera3D = city.camera
	cam.h_offset = 0
	cam.v_offset = 0
	cam.fov = float(v.get("fov", 50.0))
	cam.near = 2.0
	cam.far = 5000.0
	cam.position = v.pos
	cam.look_at(v.alvo)
