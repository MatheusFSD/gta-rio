extends SceneTree
## godot --path . --script res://tests/capture_centro.gd  (com janela) -> .qa/centro_rua.png, centro_central.png, centro_longe.png
## Três capturas do Centro: uma rua de perto (a câmera do jogo), a Central do Brasil com a Presidente Vargas (câmera aberta) e o
## Centro de longe, de cima, com a câmera solta. Os lugares vêm de CityIlha.spot() e do próprio layout, nunca de coordenada solta.
const Ilha = preload("res://scripts/city/city_ilha.gd")
var city
var frames := 0

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _teleport(p: Vector2, zoom: float) -> void:
	city.sim.player.p = p
	city.zoom_target = zoom
	city.zoom = zoom

func _process(_dt: float) -> bool:
	frames += 1
	var sim = city.sim
	if frames == 5: _teleport(Ilha.spot("centro"), 1.0)   # o meio de uma rua local do Centro, com prédios dos dois lados
	if frames == 120: _shot("centro_rua")
	if frames == 121:
		# A Central: o prédio de 15 m com a torre, de frente para a Presidente Vargas; o herói na rua de baixo dela.
		var predio: Dictionary = {}
		for s in sim.layout.solids:
			if s.type == "building" and not s.has("grupo") and absf(float(s.h) - 15.4) < .01: predio = s
		var c := Vector2(float(predio.r[0]) + float(predio.r[2]) * .5, float(predio.r[1]) + float(predio.r[3]) * .5)
		var y := float(predio.yaw)
		_teleport(c + Vector2(sin(y), cos(y)) * (float(predio.r[3]) * .5 + 9.0), 1.75)
	if frames == 240: _shot("centro_central")
	if frames == 241:
		city.set_process(false)   # a câmera do jogo para de seguir o protagonista
		city.set_physics_process(false)
		for env in city.find_children("*", "WorldEnvironment", true, false): env.environment.fog_enabled = false
		var cam: Camera3D = city.camera
		cam.near = 20.0
		cam.far = 6000.0
		cam.fov = 46.0
		cam.position = Vector3(2540, 640, 1130)
		cam.rotation_degrees = Vector3(-52, 0, 0)
	if frames == 252:
		_shot("centro_longe")
		quit()
	return false

func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
	print("salvo .qa/%s.png" % name)
