extends SceneTree
## godot --path . --script res://tests/profile_parts.gd   (window needed)
## Runs the city with its own _physics_process switched off and times each piece of one tick by hand,
## while the physics server steps on its own, so the two costs can be told apart.
const WARM := 90
const N := 240
var city
var frames := 0
var acc := {}

func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _t(label: String, f: Callable) -> void:
	var a := Time.get_ticks_usec()
	f.call()
	acc[label] = acc.get(label, 0.0) + (Time.get_ticks_usec() - a) / 1000.0

func _process(dt: float) -> bool:
	frames += 1
	if frames == 2:
		city.set_physics_process(false)
		city.set_process(false)
	if frames < WARM: return false
	var d := 1.0 / 60.0
	var sim = city.sim
	_t("sim.update", func(): sim.update(d, {}))
	_t("cars.update", func(): city.cars.update(d, 0.0, 0.0, false, false))
	_t("actors.sync (gangue)", func(): for i in city.actors.size(): city.actors[i].sync(sim.player if i == 0 else sim.enemies[i - 1], d, false, "fists"))
	_t("guests.sync (pedestres)", func(): for i in city.guests.size(): city.guests[i].sync(sim.civilians[i], d, false, "fists", city._detalhe(sim.civilians[i].p)))
	_t("effects.update", func(): city.effects.update(d, false))
	_t("see_through", func(): city.world.see_through(city.camera.global_position, Vector3(sim.player.p.x, .2, sim.player.p.y)))
	_t("camera+ui", func(): city._update_camera(d); city._update_ui(d))
	acc["physics server (tick)"] = acc.get("physics server (tick)", 0.0) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	acc["frame"] = acc.get("frame", 0.0) + dt * 1000.0
	if frames == WARM + N:
		var keys := acc.keys()
		keys.sort_custom(func(a, b): return acc[a] > acc[b])
		for k in keys: print("%-28s %7.2f ms/quadro" % [k, acc[k] / N])
		quit()
	return false
