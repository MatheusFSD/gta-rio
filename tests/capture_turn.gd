extends SceneTree
## godot --path . --script res://tests/capture_turn.gd -> .qa/turn_*.png : a taxi makes a 90° turn at the crossroads.
const Layout = preload("res://scripts/city/city_layout.gd")
var city
var frames := 0
var tilt := 0.0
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
	var car = city.cars.cars[3]
	if frames == 60:
		city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(Layout.spot("reta").x, .05, Layout.spot("reta").y)))
		city.sim.player.p = Layout.spot("reta") + Vector2(0, -1.9)
		city.cars.toggle(city.sim.player.p)
		car.linear_velocity = car.global_basis.z * 12.0
	if frames > 60 and frames < 150: _key(KEY_W, frames < 100)
	if frames == 98: _key(KEY_S, true)   # brake a little before the turn
	if frames == 104: _key(KEY_S, false)
	if frames == 100: _key(KEY_A, true)
	if frames > 100: tilt = maxf(tilt, rad_to_deg(acos(clampf(car.global_basis.y.y, -1, 1))))
	if frames == 118: _shot("turn_mid")
	if frames == 150:
		print("inclinação máxima na curva: %.1f°  velocidade %.0f km/h" % [tilt, car.forward_speed() * 3.6])
		_shot("turn_end")
		quit()
	return false
func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
