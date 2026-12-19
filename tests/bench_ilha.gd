extends SceneTree
## godot --path . --script res://tests/bench_ilha.gd [-- idle|car|zoom|centro]   (precisa de janela: mede o desenho)
## Como tests/bench.gd, mas na ilha. "idle": parado no início (que fica no Centro); "car": um táxi a toda pela Av. Brasil (o teste
## aperta A/D para seguir o eixo da via); "zoom": o mesmo com a câmera aberta ao máximo; "centro": o sedã do início a toda pela
## Presidente Vargas, no meio dos prédios (com Engine.time_scale 3 e 600 quadros: a 300 FPS uns 60 quadros são um segundo de jogo,
## e sem isso o carro mal sairia do lugar).
const Ilha = preload("res://scripts/city/city_ilha.gd")
const WARM := 120
var MEASURE := 360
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
var eixo := PackedVector2Array()

func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for a in OS.get_cmdline_user_args(): mode = a
	if mode == "centro":
		MEASURE = 600
		Engine.time_scale = 3.0
	var t0 := Time.get_ticks_msec()
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)
	print("cena carregada em %d ms" % (Time.get_ticks_msec() - t0))
	eixo = (Ilha.plano().vias["PRES. VARGAS" if mode == "centro" else "AV. BRASIL"] as PackedVector2Array).duplicate()   # (duplicate: o vetor é o do plano, e o laço abaixo o mexe)
	if mode == "centro":   # o carro segue a pista (a 5,5 m do eixo), não o canteiro, que tem árvore
		for i in eixo.size():
			var t := (eixo[mini(i + 1, eixo.size() - 1)] - eixo[maxi(i - 1, 0)]).normalized()
			eixo[i] += Vector2(-t.y, t.x) * 5.5

func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func _process(_dt: float) -> bool:
	frames += 1
	if mode != "idle" and frames == 5:
		var l := Ilha._na_via("PRES. VARGAS", 25.0) if mode == "centro" else Ilha.lugar("reta")
		if mode == "centro": l.p += Vector2(-l.dir.y, l.dir.x) * 5.5
		var car = city.cars.cars[0 if mode == "centro" else 1]
		city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2 - l.dir.angle()), Vector3(l.p.x, .05, l.p.y)))
		city.sim.player.p = l.p + Vector2(-l.dir.y, l.dir.x) * 2.0
		city.cars.refresh()
		city.cars.toggle(city.sim.player.p)
		if mode == "zoom": city.zoom_target = city.ZOOM_MAX
	if mode != "idle" and city.cars.driving:
		var car = city.cars.driving
		var p := Vector2(car.global_position.x, car.global_position.z)
		var perto := 1
		for i in range(1, eixo.size() - 1):
			if eixo[i].distance_squared_to(p) < eixo[perto].distance_squared_to(p): perto = i
		var alvo := (eixo[mini(perto + 4, eixo.size() - 1)] - p).normalized()
		var fwd := Vector2(car.global_basis.z.x, car.global_basis.z.z).normalized()
		var vira := -fwd.cross(alvo)   # positivo: virar à esquerda (A)
		_key(KEY_W, true)
		_key(KEY_A, vira > .08)
		_key(KEY_D, vira < -.08)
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
		var car_speed := 0.0
		var car_at := Vector2.ZERO
		if city.cars.driving:
			car_speed = absf(city.cars.driving.forward_speed())
			car_at = Vector2(city.cars.driving.global_position.x, city.cars.driving.global_position.z)
		print("MODO %s  quadros=%d" % [mode, samples.size()])
		print("  média %.2f ms (%.1f FPS)   pior 1%%: %.2f ms (%.1f FPS)" % [total / n, 1000.0 / (total / n), sorted[int(n * .99)], 1000.0 / sorted[int(n * .99)]])
		print("  process %.2f ms   physics %.2f ms" % [proc / n * 1000.0, phys / n * 1000.0])
		print("  draw calls %.0f   objetos %.0f   primitivas %.0fk" % [calls / n, objects / n, prims / n / 1000.0])
		print("  nós na árvore: %d   carros %d   no fim: %.1f m/s em (%.0f, %.0f)" % [root.get_child_count() + city.get_child_count(), city.cars.cars.size(), car_speed, car_at.x, car_at.y])
		var lentos := 0
		for x in samples: if x > 8.0: lentos += 1
		print("  quadros acima de 8 ms: %d;  janela de A* montada %d vezes (a última em %.1f ms)" % [lentos, city.sim.janela_montagens, city.sim.janela_us / 1000.0])
		print("  memória estática %.0f MB (pico %.0f MB)" % [OS.get_static_memory_usage() / 1048576.0, OS.get_static_memory_peak_usage() / 1048576.0])
		quit()
	return false
