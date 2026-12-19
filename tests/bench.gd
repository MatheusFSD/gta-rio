extends SceneTree
## godot --path . --script res://tests/bench.gd [-- idle|car|favela]   (needs a window: it measures rendering)
## Prints average frame time, FPS, draw calls and the engine's own process/physics times.
## "view" mode flies the protagonist along a street; "car" mode drives a taxi at full throttle.
const Layout = preload("res://scripts/city/city_layout.gd")
const WARM := 120
const MEASURE := 360
var city
var frames := 0
var mode := "idle"
var last := 0
var samples := PackedFloat64Array()
var proc := 0.0
var phys := 0.0
var calls := 0.0
var objects := 0.0
var prims := 0.0
var started := false

func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for a in OS.get_cmdline_user_args(): mode = a
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func _process(_dt: float) -> bool:
	frames += 1
	if mode == "car" and frames == 5:
		var car = city.cars.cars[3]
		city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(Layout.spot("reta").x, .05, Layout.spot("reta").y)))
		city.sim.player.p = Layout.spot("reta") + Vector2(0, -1.9)
		city.cars.refresh()
		city.cars.toggle(city.sim.player.p)
	if mode == "favela" and frames == 5:   # dentro da favela, com a câmera aberta ao máximo
		city.sim.player.p = city.sim.nearest_free(Layout.spot("favela"))
		city.zoom_target = city.ZOOM_MAX
	if mode == "car": _key(KEY_W, frames % 400 < 330)
	if mode == "car" and frames % 400 == 399: _key(KEY_A, true)
	if mode == "car" and frames % 400 == 20: _key(KEY_A, false)
	if frames == WARM:
		started = true
		last = Time.get_ticks_usec()
		return false
	if not started: return false
	var now := Time.get_ticks_usec()
	samples.append((now - last) / 1000.0)
	last = now
	proc += Performance.get_monitor(Performance.TIME_PROCESS)
	phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	objects += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	if frames == WARM + MEASURE:
		var n := float(samples.size())
		var total := 0.0
		for s in samples: total += s
		var sorted := samples.duplicate()
		sorted.sort()
		print("MODO %s  quadros=%d" % [mode, samples.size()])
		print("  média %.2f ms (%.1f FPS)   pior 1%%: %.2f ms (%.1f FPS)" % [total / n, 1000.0 / (total / n), sorted[int(n * .99)], 1000.0 / sorted[int(n * .99)]])
		print("  process %.2f ms   physics %.2f ms" % [proc / n * 1000.0, phys / n * 1000.0])
		print("  draw calls %.0f   objetos %.0f   primitivas %.0fk" % [calls / n, objects / n, prims / n / 1000.0])
		print("  nós na árvore: %d   pedestres %d   gangue %d   carros %d" % [root.get_child_count() + city.get_child_count(), city.guests.size(), city.actors.size() - 1, city.cars.cars.size()])
		quit()
	return false
