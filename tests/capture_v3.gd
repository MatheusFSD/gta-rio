extends SceneTree
## godot --path . --script res://tests/capture_v3.gd  (com janela) -> .qa/v3_*.png
## O jogo no mapa V3: a câmera do jogo no começo e depois câmeras soltas (sem neblina) sobre pontos da planta.
## GTA_VISTAS=nome1,nome2 limita as vistas.
var city
var frames := 0
var fila: Array = []
const VISTAS := {
	"geral": {"orto": 3100.0, "pos": Vector3(1500, 1500, 1000)},
	"oeste": {"orto": 1100.0, "pos": Vector3(700, 900, 1250)},
	"leste": {"orto": 1100.0, "pos": Vector3(2350, 900, 900)},
	"serra": {"pos": Vector3(1150, 260, 1500), "alvo": Vector3(1330, 30, 1150)},
	"tunel_reboucas": {"pos": Vector3(2080, 70, 930), "alvo": Vector3(2035, 20, 1000)},
	"tunel_novo": {"pos": Vector3(2520, 60, 1120), "alvo": Vector3(2478, 15, 1175)},
	"ponte_rn": {"pos": Vector3(2700, 120, 520), "alvo": Vector3(2850, 5, 380)},
	"viaduto": {"pos": Vector3(1990, 60, 400), "alvo": Vector3(2050, 8, 343)},
	"cruzamento": {"pos": Vector3(1140, 45, 710), "alvo": Vector3(1102, 6, 662)},
	"centro": {"pos": Vector3(2380, 80, 700), "alvo": Vector3(2420, 5, 600)},
	"praia": {"pos": Vector3(2300, 70, 1700), "alvo": Vector3(2380, 0, 1600)},
	"estacao": {"pos": Vector3(2440, 50, 640), "alvo": Vector3(2440, 6, 568)},
	"trem_perto": {"pos": Vector3(2400, 22, 600), "alvo": Vector3(2440, 6, 565)},
	"lagoa": {"pos": Vector3(1850, 160, 1700), "alvo": Vector3(1850, 0, 1470)},
	"esquina_arterial": {"orto": 160.0, "pos": Vector3(2618, 400, 1470)},
	"esquina_local": {"orto": 160.0, "pos": Vector3(1594, 400, 1563)},
	"esquina_coletora": {"orto": 160.0, "pos": Vector3(2037, 400, 152)}}

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)
	var so := OS.get_environment("GTA_VISTAS")
	for k in VISTAS:
		if so == "" or k in so.split(","): fila.append(k)

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 120: _shot("v3_inicio")
	if frames == 121:
		city.set_process(false)
		city.set_physics_process(false)
		for env in city.find_children("*", "WorldEnvironment", true, false): env.environment.fog_enabled = false
		if OS.get_environment("GTA_SEM_SOMBRA") == "1":
			for sol in city.find_children("*", "DirectionalLight3D", true, false): sol.shadow_enabled = false
	var k := frames - 122
	if k >= 0 and k % 6 == 0:
		var i := k / 6
		if i > 0: _shot("v3_" + fila[i - 1])
		if i >= fila.size():
			quit()
			return false
		_camera(VISTAS[fila[i]])
	return false

func _camera(v: Dictionary) -> void:
	var cam: Camera3D = city.camera
	cam.h_offset = 0
	cam.v_offset = 0
	if v.has("orto"):
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = v.orto
		cam.near = 10.0
		cam.far = 4000.0
		cam.position = v.pos
		cam.rotation_degrees = Vector3(-90, 0, 0)
	else:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 55.0
		cam.near = .5
		cam.far = 2500.0
		cam.position = v.pos
		cam.look_at(v.alvo)

func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
	print("salvo .qa/%s.png" % name)
