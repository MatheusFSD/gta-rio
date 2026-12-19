extends SceneTree
## godot --path . --script res://tests/capture_drive.gd -> .qa/drive_*.png
const Layout = preload("res://scripts/city/city_layout.gd")
var city
var frames := 0
func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)
func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
func _physics_process(_dt: float) -> bool:
	frames += 1
	if frames == 100: _shot("drive_street")
	if frames == 101:
		var car = city.cars.cars[3]   # a taxi
		city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(Layout.spot("reta").x, .05, Layout.spot("reta").y)))
		city.sim.player.p = Layout.spot("reta") + Vector2(0, -1.9)
		city.cars.refresh()
		city.cars.toggle(city.sim.player.p)
	if frames > 101 and frames < 300: _key(KEY_W, true)
	if frames > 230 and frames < 262: _key(KEY_A, true)
	if frames == 262: _key(KEY_A, false)
	if frames == 220:
		var c = city.cars.driving
		print("speed ", c.forward_speed(), " state ", city.sim.state, " W ", Input.is_physical_key_pressed(KEY_W), " freeze ", c.freeze, " eng ", c.engine_force, " brake ", c.brake, " pos ", c.global_position, " in_car ", city.sim.player.get("in_car"))
		_shot("drive_moving")
	if frames == 300: _shot("drive_turn")
	if frames == 301: quit()
	return false
func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
