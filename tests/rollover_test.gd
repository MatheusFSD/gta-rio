extends SceneTree
## godot --headless --path . --script res://tests/rollover_test.gd
## Curvas de 90°: cada modelo acelera até uma velocidade, vira o volante todo para a esquerda e segura
## até completar 90° de giro. Mede a inclinação máxima (graus, 0 = nivelado) e se tombou. Numa pista de testes plana
## (uma caixa de 1,2 km criada pelo teste, 300 m acima do mapa): mede o carro, não o relevo nem o meio-fio.
const PISTA := Vector3(1500.0, 300.0, 1000.0)   # o topo da pista de testes
const SPEEDS := [8.0, 14.0, 20.0, 28.0]
const MAX_TILT := 12.0       # graus: mais que isso numa curva normal é inclinação demais
var city
var frames := 0
var failures := 0
var checks := 0
var jobs: Array = []
var job := -1
var phase := "boot"
var car
var t0 := 0
var heading0 := 0.0
var worst := 0.0
var turned := 0.0
var rolled := false
var results := {}

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func tilt(c) -> float:
	return rad_to_deg(acos(clampf(c.global_basis.y.y, -1.0, 1.0)))

func start_job() -> void:
	job += 1
	if job >= jobs.size():
		report()
		return
	var spec: Array = jobs[job]
	car = city.cars.cars.filter(func(c): return c.kind == spec[0])[0]
	var heading := Basis(Vector3.UP, PI / 2)
	city.cars.teleport(car, Transform3D(heading, PISTA + Vector3(0, .05, 0)))
	car.global_position = PISTA + Vector3(0, .05, 0)
	city.sim.player.p = Vector2(PISTA.x, PISTA.z) + Vector2(0, -1.9)
	city.cars.refresh()
	if city.cars.driving: city.cars.leave(false)
	city.cars.enter(car)
	car.linear_velocity = car.global_basis.z * float(spec[1])
	phase = "speed"
	t0 = Engine.get_physics_frames()
	worst = 0.0
	rolled = false

func step(throttle: float, steer: float, handbrake := false) -> void:
	city.cars.update(1.0 / 60.0, throttle, steer, handbrake, false)
	city.sim.update(1.0 / 60.0, {})

func report() -> void:
	print("\n%-9s %s" % ["modelo", "  ".join(SPEEDS.map(func(s): return "%4.0f m/s" % s))])
	var kinds := []
	for j in jobs:
		if not kinds.has(j[0]): kinds.append(j[0])
	for k in kinds:
		var row := []
		for s in SPEEDS:
			var r: Dictionary = results.get("%s@%s" % [k, s], {})
			row.append("%5.1f°%s" % [r.get("tilt", 0.0), "T" if r.get("rolled", false) else " "])
		print("%-9s %s" % [k, "  ".join(row)])
	print("(T = tombou)")
	for key in results:
		var r: Dictionary = results[key]
		checks += 1
		if r.rolled or r.tilt > MAX_TILT:
			failures += 1
			print("FALHOU: %s inclinou %.1f°%s" % [key, r.tilt, " e tombou" if r.rolled else ""])
		checks += 1
		if r.turned < 85.0:
			failures += 1
			print("FALHOU: %s não completou a curva de 90° (girou %.0f°)" % [key, r.turned])
	print("\n%d verificações, %d falhas" % [checks, failures])
	quit(1 if failures else 0)

func _physics_process(_dt: float) -> bool:
	frames += 1
	if phase == "boot":
		if frames < 3: return false
		city.set_physics_process(false)
		Engine.time_scale = 4.0
		# A pista de testes: chão plano e largo (uma curva de 90° em velocidade precisa de mais espaço que uma rua).
		var pista := StaticBody3D.new()
		var forma := CollisionShape3D.new()
		var caixa := BoxShape3D.new()
		caixa.size = Vector3(1200.0, 2.0, 1200.0)
		forma.shape = caixa
		pista.add_child(forma)
		city.add_child(pista)
		pista.global_position = PISTA - Vector3(0, 1.0, 0)
		for kind in ["hatch", "sedan", "cruiser", "wagon", "taxi", "police"]:
			for s in SPEEDS: jobs.append([kind, s, false])
		for kind in ["hatch", "wagon", "taxi"]:
			for s in [10.0, 18.0]: jobs.append([kind, s, true])   # handbrake: the tail steps out
		start_job()
		return false
	var spec: Array = jobs[job]
	match phase:
		"speed":
			# Hold the speed: gas below it, coast above, wheels straight.
			var v: float = car.forward_speed()
			step(1.0 if v < spec[1] else 0.0, 0.0)
			if Engine.get_physics_frames() - t0 > 40:
				phase = "turn"
				heading0 = car.heading()
				t0 = Engine.get_physics_frames()
				turned = 0.0
				worst = 0.0
		"turn":
			var v: float = car.forward_speed()
			step(.35 if v < spec[1] else 0.0, 1.0, spec[2])   # steering all the way left, light throttle
			worst = maxf(worst, tilt(car))
			turned = absf(rad_to_deg(angle_difference(heading0, car.heading())))
			if tilt(car) > 60.0: rolled = true
			if turned >= 90.0 or rolled or Engine.get_physics_frames() - t0 > 400:
				print("  %s @ %.0f m/s%s: inclinação %.1f°  giro %.0f°%s" % [spec[0], spec[1], " (freio de mão)" if spec[2] else "", worst, turned, "  TOMBOU" if rolled else ""])
				results["%s@%s%s" % [spec[0], spec[1], "+freio" if spec[2] else ""]] = {"tilt": worst, "rolled": rolled, "turned": turned}
				start_job()
	return false
