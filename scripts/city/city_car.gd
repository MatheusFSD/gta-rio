extends VehicleBody3D
## A drivable car: Godot's raycast vehicle (suspension, tyre grip, mass) under a PSX model from
## assets/cars (GGBot, PSX Style Cars). The model's front is +Z; its wheels are part of the mesh, so
## the four VehicleWheel3D are invisible physics wheels placed under the model's wheel arches.
## The simulation sees the car as an oriented box (footprint()) for bodies, sight and bullets.
const SCALE := .68
## Per model: obj, its paint jobs, mass (kg), engine force, top speed (m/s), grip.
const MODELS := {
	"wagon": {"obj": "car01/Car.obj", "paints": ["car01/car.png", "car01/car_blue.png", "car01/car_gray.png", "car01/car_red.png"], "mass": 1150.0, "engine": 4200.0, "top": 30.0, "grip": 2.8},
	"sedan": {"obj": "car02/Car2.obj", "paints": ["car02/car2.png", "car02/car2_black.png", "car02/car2_red.png"], "mass": 1150.0, "engine": 4600.0, "top": 33.0, "grip": 2.9},
	"hatch": {"obj": "car03/Car3.obj", "paints": ["car03/car3.png", "car03/car3_red.png", "car03/car3_yellow.png"], "mass": 950.0, "engine": 4000.0, "top": 31.0, "grip": 3.0},
	"van": {"obj": "car04/Car4.obj", "paints": ["car04/car4.png", "car04/car4_grey.png", "car04/car4_lightgrey.png", "car04/car4_lightorange.png"], "mass": 1700.0, "engine": 5200.0, "top": 26.0, "grip": 2.6},
	"cruiser": {"obj": "car05/Car5.obj", "paints": ["car05/car5.png", "car05/car5_green.png", "car05/car5_grey.png"], "mass": 1500.0, "engine": 5600.0, "top": 34.0, "grip": 2.7},
	"taxi": {"obj": "car05/Car5_Taxi.obj", "paints": ["car05/car5_taxi.png"], "mass": 1500.0, "engine": 5400.0, "top": 33.0, "grip": 2.7},
	"police": {"obj": "car05/Car5_Police.obj", "paints": ["car05/car5_police.png"], "mass": 1550.0, "engine": 6400.0, "top": 38.0, "grip": 3.0},
	"classic": {"obj": "car07/Car7.obj", "paints": ["car07/car7.png", "car07/car7_black.png", "car07/car7_brown.png", "car07/car7_green.png", "car07/car7_grey.png", "car07/car7_red.png"], "mass": 1100.0, "engine": 3200.0, "top": 24.0, "grip": 2.5},
	"truck": {"obj": "car08/Car8.obj", "paints": ["car08/Car8.png", "car08/Car8_grey.png", "car08/Car8_mail.png", "car08/Car8_purple.png"], "mass": 2600.0, "engine": 7200.0, "top": 24.0, "grip": 2.5},
}
const WHEEL_RADIUS := .32
const STEER_MAX := .55          # radians at walking pace
const LAT_ACCEL := 22.0         # m/s²: the sideways pull the steering may ask for (arcade: tyres hold ~27)
const STEER_RATE := 3.2         # how fast the wheel turns, radians/second
## Godot applies the tyres' side force at the body origin's height (the ground, here), so a centre of mass
## above it turns every cornering force into a roll moment. Keeping it this low makes rolling over impossible.
const COM_HEIGHT := .1
const BRAKE := 40.0
const PARKED_BRAKE := 6.0       # a parked car can still be shoved
const HANDBRAKE_GRIP := .45     # rear grip multiplier with the handbrake: the tail steps out
const REVERSE_TOP := 8.0
const ENGINE_GAIN := 1.8        # one knob for every car's pull

var kind := ""
var spec: Dictionary
var half := Vector2.ONE         # half width (x) and half length (z), metres
var height := 1.5
var driven := false
var steer_now := 0.0
var wheelbase := 2.7
var wheels: Array[VehicleWheel3D] = []
var foot := {}                  # see footprint()
var foot_t := Transform3D()
var dormant := false            # off screen: frozen in place, costing nothing (CityDriving.set_awake)
var model: MeshInstance3D
static var meshes := {}

static func mesh_of(path: String) -> Mesh:
	if not meshes.has(path): meshes[path] = load("res://assets/cars/" + path)
	return meshes[path]

## Builds the car; `paint` picks one of the model's textures.
func setup(model_kind: String, paint: int) -> void:
	kind = model_kind
	spec = MODELS[kind]
	var mesh := mesh_of(spec.obj)
	var box := mesh.get_aabb()
	half = Vector2(box.size.x, box.size.z) * SCALE * .5
	height = box.size.y * SCALE
	model = MeshInstance3D.new()
	model.name = "Model"
	model.mesh = mesh
	model.scale = Vector3.ONE * SCALE
	model.position = Vector3(-(box.position.x + box.size.x * .5), 0, -(box.position.z + box.size.z * .5)) * SCALE
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/cars/" + String(spec.paints[paint % spec.paints.size()]))
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = .9
	model.material_override = mat
	add_child(model)
	# Chassis: from above the wheels' centres up to the roof, narrower than the mirrors.
	var shape := CollisionShape3D.new()
	var chassis := BoxShape3D.new()
	var bottom := WHEEL_RADIUS * .9
	chassis.size = Vector3(half.x * 1.9, height - bottom, half.y * 1.96)
	shape.shape = chassis
	shape.position.y = bottom + chassis.size.y * .5
	add_child(shape)
	mass = spec.mass
	# A low centre of mass keeps it on four wheels in hard corners.
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, COM_HEIGHT, 0)
	angular_damp = .6
	linear_damp = .05
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true
	var axle := half.y - maxf(.75, half.y * .3)
	wheelbase = axle * 2.0
	for front in [true, false]:
		for side in [-1.0, 1.0]:
			var wheel := VehicleWheel3D.new()
			wheel.position = Vector3(side * (half.x - .25), WHEEL_RADIUS + .22, axle if front else -axle)
			wheel.wheel_radius = WHEEL_RADIUS
			wheel.wheel_rest_length = .22
			wheel.suspension_travel = .2
			wheel.suspension_stiffness = 48.0
			wheel.suspension_max_force = mass * 12.0
			wheel.damping_compression = .9
			wheel.damping_relaxation = 1.1
			wheel.wheel_friction_slip = float(spec.grip)
			wheel.wheel_roll_influence = 0.0
			wheel.use_as_steering = front
			wheel.use_as_traction = not front
			add_child(wheel)
			wheels.append(wheel)
	park()

## Nobody at the wheel: engine off, brakes on.
func park() -> void:
	driven = false
	engine_force = 0.0
	steering = 0.0
	steer_now = 0.0
	brake = PARKED_BRAKE

## Forward speed in m/s (negative backing up).
func forward_speed() -> float:
	return linear_velocity.dot(global_basis.z)

## throttle -1..1 (S brakes, then reverses), steer -1..1 (positive = left), handbrake.
func drive(throttle: float, steer: float, handbrake: bool, dt: float) -> void:
	driven = true
	var speed := forward_speed()
	var top := float(spec.top)
	engine_force = 0.0
	brake = 0.0
	if throttle > 0.0:
		if speed < -1.0: brake = BRAKE * throttle            # stop backing up first
		elif speed < top: engine_force = float(spec.engine) * ENGINE_GAIN * throttle * (1.0 - .6 * clampf(speed / top, 0, 1))
	elif throttle < 0.0:
		if speed > 1.0: brake = BRAKE * -throttle             # braking
		elif speed > -REVERSE_TOP: engine_force = float(spec.engine) * ENGINE_GAIN * .6 * throttle
	else:
		brake = 1.5   # engine braking: it coasts down
	# Full lock only while slow: past that the angle is whatever gives LAT_ACCEL (a = v² tan(angle) / wheelbase),
	# so a fast car turns wide instead of spinning, and a slow one still gets round a corner.
	var limit := minf(STEER_MAX, atan(wheelbase * LAT_ACCEL / maxf(speed * speed, 1.0)))
	steer_now = move_toward(steer_now, steer * limit, STEER_RATE * dt)
	steering = steer_now
	for wheel in wheels:
		if wheel.use_as_traction:
			wheel.wheel_friction_slip = float(spec.grip) * (HANDBRAKE_GRIP if handbrake else 1.0)
			wheel.brake = BRAKE * .8 if handbrake else brake

## The oriented box the simulation uses: centre, half size, forward and right on the ground plane.
## One dictionary per car, kept for good and updated in place (the simulation holds the same object), and
## only when the car has moved: a parked car costs a transform comparison, not a new dictionary.
## `reach2` is the squared radius beyond which nothing can touch it, for a quick reject.
func footprint() -> Dictionary:
	var t := global_transform
	if foot.is_empty():
		foot = {"half": half, "car": self, "reach2": pow(half.length() + 1.0, 2.0), "driven": false, "speed": 0.0, "v": Vector2.ZERO}
		foot_t = Transform3D(Basis(), Vector3(1e9, 0, 0))
	if t != foot_t or not (freeze or sleeping):
		var f := Vector2(t.basis.z.x, t.basis.z.z).normalized()
		var v := Vector2(linear_velocity.x, linear_velocity.z)
		foot.c = Vector2(t.origin.x, t.origin.z)
		foot.fwd = f
		foot.right = Vector2(-f.y, f.x)
		foot.v = v
		foot.speed = v.length()
		foot_t = t
	foot.driven = driven
	return foot

## Heading as a Simulation angle (Vector2.from_angle(angle) is forward).
func heading() -> float:
	return Vector2(global_basis.z.x, global_basis.z.z).angle()
