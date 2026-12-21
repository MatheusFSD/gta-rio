extends Node3D
## Cars in the city: spawns the parked ones from the layout, gets the protagonist in and out (E),
## drives with W/S/A/D + Space (handbrake) + H (horn), plays the engine, and turns the cars into
## something the simulation respects: oriented boxes that block, and that run people over.
##
## Cost control: a car off screen is frozen (set_awake), costing the physics server nothing; each car
## keeps one footprint dictionary that the simulation shares, refreshed only if the car moved; and
## only cars that are actually moving are tested against the people around them.
const CityCar = preload("res://scripts/city/city_car.gd")
const ENTER_REACH := 1.6        # metres from the car's side to get in
const RUN_OVER_SPEED := 4.5     # m/s: faster than this a car kills whoever it hits
const DERRUBA_SPEED := 2.2      # m/s: acima disto (e abaixo do outro) o carro derruba
const SHOVE_SPEED := .25        # m/s: faster than this a car pushes whoever it overlaps
const CRASH_DROP := 5.0         # m/s of speed lost in one frame = a crash
const FREEZE_BELOW := 2.0       # m/s: a car off screen only freezes once it has nearly stopped
const SFX := "res://assets/cars/sfx/"
var sim
var cars: Array = []            # CityCar nodes, in layout.cars order
var starts: Array[Transform3D] = []
var driving: CityCar = null
var last_speed := 0.0
var paused := false
var engine: AudioStreamPlayer
var oneshot: AudioStreamPlayer
var horn: AudioStreamPlayer
signal crashed(strength: float)
signal ran_over(p: Vector2)

func setup(simulation) -> void:
	sim = simulation
	for entry in sim.layout.cars:
		var car := CityCar.new()
		car.name = "Car%d" % cars.size()
		add_child(car)
		car.setup(String(entry.kind), int(entry.paint))
		var angle := float(entry.angle)
		var t := Transform3D(Basis(Vector3.UP, PI / 2 - angle), Vector3(float(entry.p[0]), float(entry.get("y", .05)), float(entry.p[1])))
		car.global_transform = t
		starts.append(t)
		cars.append(car)
		sim.cars.append(car.footprint())   # the same dictionary for good: the car updates it in place
	engine = _player("Car_Engine_Loop.ogg", -8.0, true)
	oneshot = _player("Car_Door_Open.ogg", -6.0, false)
	horn = _player("Car_Horn.ogg", -4.0, false)

func _player(file: String, db: float, loop: bool) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var stream := load(SFX + file) as AudioStreamOggVorbis
	if loop:
		stream = stream.duplicate()
		stream.loop = true
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p

func _play(file: String) -> void:
	if DisplayServer.get_name() == "headless": return
	oneshot.stream = load(SFX + file)
	oneshot.play()

## Every car back where it was parked, at rest; nobody at the wheel.
func reset() -> void:
	if driving: leave(false)
	for i in cars.size():
		var car: CityCar = cars[i]
		car.dormant = false
		car.freeze = paused
		car.global_transform = starts[i]
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		car.park()
		car.footprint()

## Puts a car somewhere else, at rest and awake (a frozen car would otherwise keep its old footprint).
func teleport(car: CityCar, t: Transform3D) -> void:
	car.dormant = false
	car.freeze = paused
	car.global_transform = t
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.footprint()

## Brings the footprints of the cars that can have moved up to date. Frozen ones cannot have.
func refresh() -> void:
	for car in cars:
		if not car.freeze: car.footprint()

## A car off screen is frozen where it stands, and woken when it comes near the view. The one he drives
## and any still moving fast are left alone: they freeze when they have slowed down.
func set_awake(car: CityCar, awake: bool) -> void:
	if not awake and (car == driving or car.foot.get("speed", 0.0) > FREEZE_BELOW): return
	if car.dormant == not awake: return
	car.dormant = not awake
	car.freeze = car.dormant or paused
	if car.dormant:
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		car.foot.speed = 0.0
		car.foot.v = Vector2.ZERO

## The car within reach of him, if any.
func nearest(p: Vector2) -> CityCar:
	var best: CityCar = null
	var best_d := ENTER_REACH
	for car in cars:
		var foot: Dictionary = car.foot
		if ((foot.c as Vector2) - p).length_squared() > foot.reach2: continue
		var l: Vector2 = sim.car_local(foot, p)
		var d := l.distance_to(l.clamp(-foot.half, foot.half))
		if d < best_d and car.global_basis.y.y > .5:   # not one lying on its roof
			best = car
			best_d = d
	return best

func enter(car: CityCar) -> void:
	driving = car
	car.driven = true
	car.dormant = false
	car.freeze = paused
	sim.player.in_car = true
	sim.player.aiming = false
	sim.player.reload = 0.0
	sim.player.moving = false
	_play("Car_Door_Close.ogg")
	if DisplayServer.get_name() != "headless":
		engine.play()

## Out on the driver's side (his left), else the other side, else front or back.
func leave(on_foot := true) -> void:
	if not driving: return
	var car := driving
	var foot: Dictionary = car.footprint()
	var spot: Vector2 = foot.c
	for offset in [-foot.right * (foot.half.x + .55), foot.right * (foot.half.x + .55), foot.fwd * (foot.half.y + .6), -foot.fwd * (foot.half.y + .6)]:
		var q: Vector2 = foot.c + offset
		if not sim.blocked(q):
			spot = q
			break
	car.park()
	car.footprint()
	driving = null
	sim.player.in_car = false
	if on_foot:
		sim.player.p = sim.nearest_free(spot) if sim.blocked(spot) else spot
		sim.player.velocity = Vector2.ZERO
		_play("Car_Door_Open.ogg")
	engine.stop()

func toggle(p: Vector2) -> void:
	if driving: leave()
	else:
		var car := nearest(p)
		if car: enter(car)

func honk() -> void:
	if driving and DisplayServer.get_name() != "headless": horn.play()

## Each physics frame: steer the car he drives, keep him in it, and let the cars hit people.
func update(dt: float, throttle: float, steer: float, handbrake: bool, frozen: bool) -> void:
	if frozen != paused:
		paused = frozen
		for car in cars: car.freeze = paused or car.dormant
	if driving and not frozen:
		if not sim.player.alive:
			leave()
		else:
			driving.drive(throttle, steer, handbrake, dt)
			var speed := absf(driving.forward_speed())
			if last_speed - speed > CRASH_DROP: crashed.emit(last_speed - speed)
			last_speed = speed
			engine.pitch_scale = .7 + clampf(speed / float(driving.spec.top), 0, 1) * 1.3 + (.15 if throttle != 0.0 else 0.0)
	refresh()
	if driving:
		var foot: Dictionary = driving.foot
		sim.player.p = foot.c
		sim.player.angle = driving.heading()
		sim.player.velocity = foot.v
		sim.player.moving = false
		sim.player.sprinting = false
	if not frozen: _hit_people()

## A moving car through a body: fast, it kills and the body flies with its speed; medium, it knocks down; slow, it shoves.
## Parked cars are skipped outright, which is nearly all of them nearly always.
func _hit_people() -> void:
	var movers: Array[Dictionary] = []
	for foot in sim.cars:
		if foot.speed > SHOVE_SPEED: movers.append(foot)
	if movers.is_empty(): return
	for foot in movers:
		var fast: bool = foot.speed > RUN_OVER_SPEED
		var heading: Vector2 = (foot.v as Vector2).normalized()
		for group in [sim.enemies, sim.civilians]:
			for body in group:
				if not body.alive or body.get("dormant", false): continue
				if ((body.p as Vector2) - (foot.c as Vector2)).length_squared() > foot.reach2 or not sim.in_car(foot, body.p, .32): continue
				if fast:
					sim.impulso_carro = minf(foot.speed * .8, 13.0)
					if body.has("civilian"): sim.kill_civilian(body, heading, "car")
					else: sim.kill(body, heading, "car")
					ran_over.emit(body.p)
				else:
					if foot.speed > DERRUBA_SPEED and sim._de_pe(body): sim.derrubar(body, heading, foot.speed + 1.0, "car")
					body.p = sim.nearest_free(body.p)
		# Him on foot in front of a car that is not his.
		if not sim.player.get("in_car", false) and sim.player.alive and sim.in_car(foot, sim.player.p, .32):
			if fast and foot.speed > 9.0:
				sim.impulso_carro = minf(foot.speed * .8, 13.0)
				sim.die(heading, "car")
			sim.player.p = sim.nearest_free(sim.player.p)
