extends SceneTree
## godot --headless --path . --script res://tests/drive_test.gd
## Car physics and driving through the real scene: settle, enter, accelerate, steer, brake, run over, leave.
const Layout = preload("res://scripts/city/city_layout.gd")
var city: Node3D
var frames := 0
var failures := 0
var checks := 0
var phase := "settle"
var car
var mark := {}

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond: failures += 1
	print(("ok: " if cond else "FALHOU: ") + what)

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _step(throttle: float, steer: float, handbrake := false) -> void:
	city.cars.update(1.0 / 60.0, throttle, steer, handbrake, false)
	city.sim.update(1.0 / 60.0, {})

func _physics_process(_dt: float) -> bool:
	frames += 1
	var sim = city.sim
	var cars = city.cars
	match phase:
		"settle":
			if frames == 2: city.set_physics_process(false)
			if frames < 2: return false
			_step(0, 0)
			if frames < 90: return false
			ok(cars.cars.size() == sim.layout.cars.size() and cars.cars.size() > 20, "%d carros estacionados criados" % cars.cars.size())
			var upright := 0
			var still := 0
			for c in cars.cars:
				if c.global_basis.y.y > .95 and c.global_position.y < .6: upright += 1
				if c.linear_velocity.length() < .3: still += 1
			ok(upright == cars.cars.size(), "todos assentados nas rodas (%d/%d)" % [upright, cars.cars.size()])
			ok(still == cars.cars.size(), "todos parados depois de assentar (%d/%d)" % [still, cars.cars.size()])
			var kinds := {}
			for c in cars.cars: kinds[c.kind] = true
			print("   modelos: ", kinds.keys())
			# A taxi on the middle of a long street, heading east, with him beside it.
			car = cars.cars[0]
			cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(Layout.spot("reta").x, .05, Layout.spot("reta").y)))
			sim.player.p = Layout.spot("reta") + Vector2(0, -1.9)
			cars.refresh()
			ok(cars.nearest(sim.player.p) == car, "carro ao alcance para entrar")
			cars.toggle(sim.player.p)
			ok(cars.driving == car and sim.player.in_car, "entrou no carro")
			mark = {"x": car.global_position.x}
			phase = "gas"
			frames = 0
		"gas":
			_step(1.0, 0.0)
			if frames < 180: return false
			var speed: float = car.forward_speed()
			ok(speed > 12.0, "acelera: %.1f m/s (%.0f km/h) em 3 s" % [speed, speed * 3.6])
			ok(car.global_position.x - mark.x > 15.0, "andou %.1f m para a frente" % (car.global_position.x - mark.x))
			ok(sim.player.p.distance_to(Vector2(car.global_position.x, car.global_position.z)) < .01, "o protagonista vai junto")
			mark = {"heading": car.heading(), "z": car.global_position.z}
			phase = "steer"
			frames = 0
		"steer":
			_step(.4, 1.0)
			if frames < 30: return false
			var turn := angle_difference(mark.heading, car.heading())
			ok(turn < -.05, "A vira para a esquerda (norte): %.2f rad" % turn)
			phase = "brake"
			mark = {"speed": car.forward_speed()}
			frames = 0
		"brake":
			_step(-1.0, 0.0)
			if frames < 60: return false
			ok(car.forward_speed() < mark.speed * .5, "freia: %.1f -> %.1f m/s" % [mark.speed, car.forward_speed()])
			phase = "stop"
			frames = 0
		"stop":
			_step(-1.0, 0.0)
			if car.forward_speed() > .2 and frames < 240: return false
			ok(car.global_basis.y.y > .9, "continua de pé após curva e freada")
			# Run-over: a pedestrian on the line ahead, the car at speed toward them.
			var c: Dictionary = sim.civilians[0]
			cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(Layout.spot("reta").x + 10.0, .05, Layout.spot("reta").y)))
			car.linear_velocity = car.global_basis.z * 12.0
			c.p = Layout.spot("reta") + Vector2(20, 0)
			c.loop = PackedVector2Array([c.p, c.p, c.p, c.p])
			c.dormant = false   # near a car he drives he is on screen, so awake
			mark = {"c": c}
			phase = "runover"
			frames = 0
		"runover":
			_step(1.0, 0.0)
			if mark.c.alive and frames < 120: return false
			ok(not mark.c.alive, "atropelamento mata o pedestre")
			_step(-1.0, 0.0)
			phase = "leave"
			frames = 0
		"leave":
			_step(-1.0, 0.0)
			if frames < 120: return false
			cars.toggle(sim.player.p)
			ok(cars.driving == null and not sim.player.in_car, "saiu do carro")
			ok(not sim.blocked(sim.player.p), "saiu num lugar livre, ao lado da porta")
			var foot: Dictionary = car.footprint()
			var a: Vector2 = foot.c - foot.right * 5.0
			var b: Vector2 = foot.c + foot.right * 5.0
			ok(sim.wall_hit(a, b) != INF, "carro estacionado segura bala")
			print("\n%d verificações, %d falhas" % [checks, failures])
			quit(1 if failures else 0)
	return false
