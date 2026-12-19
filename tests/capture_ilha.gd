extends SceneTree
## godot --path . --script res://tests/capture_ilha.gd  (com janela) -> .qa/ilha_perto.png e .qa/ilha_longe.png
## Duas capturas da ilha: uma no início (câmera do jogo) e uma de cima, de longe (câmera solta, sem neblina).
var city
var frames := 0

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 90: _shot("ilha_perto")
	if frames == 91:
		city.set_process(false)   # a câmera do jogo para de seguir o protagonista
		city.set_physics_process(false)
		for env in city.find_children("*", "WorldEnvironment", true, false): env.environment.fog_enabled = false
		var cam: Camera3D = city.camera
		cam.near = 200.0
		cam.far = 6000.0
		cam.fov = 46.0
		cam.position = Vector3(1500, 2900, 1000)
		cam.rotation_degrees = Vector3(-90, 0, 0)
	if frames == 100:
		_shot("ilha_longe")
		quit()
	return false

func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
	print("salvo .qa/%s.png" % name)
