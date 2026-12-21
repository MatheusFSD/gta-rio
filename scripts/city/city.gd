extends Node3D
## O jogo no mapa V3 (scripts/city/mapa3d): o protagonista anda, mira e atira com as regras do Hard Boyled
## (scripts/core) e dirige os carros parados. A simulação tem todas as regras; este nó lê a entrada, desenha os
## atores, segue com a câmera (ou a solta no modo deus, Tab) e mostra o HUD.
const CitySim = preload("res://scripts/city/city_sim.gd")
const CityWorld = preload("res://scripts/city/city_world.gd")
const Minimap = preload("res://scripts/city/city_minimap.gd")
const ActorVisual = preload("res://scripts/core/actor_visual.gd")
const CombatEffects = preload("res://scripts/core/combat_effects.gd")
const SoundBoard = preload("res://scripts/core/sound_board.gd")
const Simulation = preload("res://scripts/core/simulation.gd")
const CityDriving = preload("res://scripts/city/city_driving.gd")
const CAR_NAMES := {"wagon": "PERUA", "sedan": "SEDÃ", "hatch": "HATCH", "van": "VAN", "cruiser": "SEDÃ GRANDE", "taxi": "TÁXI",
	"police": "VIATURA", "classic": "CALHAMBEQUE", "truck": "FURGÃO"}
const DRIVE_ZOOM := 1.2         # the view pulls back in a car, and more with speed
const DRIVE_ZOOM_SPEED := 40.0  # m/s that adds one more whole zoom
const DRIVE_LEAD := .5          # seconds of travel the view looks ahead
const ACTIVITY_EVERY := 4       # physics ticks between checks of what is on screen
const WAKE_MARGIN := 140.0      # pixels beyond the screen where people are still awake
const CAR_WAKE_MARGIN := 280.0  # and cars, which cover ground faster
## Any model in assets/characters works; "hero" also wears the detective's overcoat.
const HERO_MODEL := "tenant"
const GANG_MODELS := ["enemy_a", "enemy_b"]
const CAMERA_OFFSET := Vector3(0, 22.0, 11.0)   # above and behind (south of) the protagonist
const CAMERA_FOV := 46.0
const ZOOM_MIN := .55
const ZOOM_MAX := 1.9
const LOOK_AHEAD := .3        # while aiming the view slides toward the aim, this fraction of the way
const LOOK_AHEAD_MAX := 5.0
const HEAR_RANGE := 34.0      # sounds farther than this from him are not played
const HIT_STOP := {"katana": .07, "shotgun": .06}
const HIT_STOP_BULLET := .045
const DEATH_SLOW := .3
const DEATH_SLOW_TIME := 1.4
const RESPAWN_AFTER := 4.5
const FONT := preload("res://assets/fonts/VT323-Regular.ttf")
const TITLE_FONT := preload("res://assets/fonts/Bungee-Regular.ttf")
const FIREARMS := ["pistol", "smg", "shotgun", "rifle"]
const HINT := "WASD ANDAR   SHIFT CORRER   DIREITO MIRAR   ESQUERDO ATIRAR   R RECARREGAR   1-4 ARMAS   F KATANA   E CARRO   RODA ZOOM   G INVENCÍVEL   TAB MODO DEUS   ESC PAUSA"
const HINT_DEUS := "WASD MOVER   SHIFT RÁPIDO   RODA OU +/- ZOOM   Q/E GIRAR   R/F INCLINAR   ARRASTAR: ESQUERDO MOVE, DIREITO GIRA   HOME VOLTA AO HERÓI   TAB OU ESC SAIR"
## Modo deus (Tab): a câmera se solta do herói e sobrevoa o mapa. O mundo segue rodando; o herói fica parado (o carro
## dele, freado) até a câmera voltar.
const DEUS_DIST := Vector2(8.0, 4500.0)   # distância da câmera ao ponto olhado, m
const DEUS_INCL := Vector2(20.0, 89.0)    # inclinação da câmera, graus (90 = de cima)
const CEU := Color("9cc9e8")
const MAR_AO_LONGE := Color("5896b6")     # o fundo visto do alto: o mar continua além da borda da água do mapa

var sim: CitySim
var world: CityWorld
var camera: Camera3D
var effects: CombatEffects
var sound: SoundBoard
var actors: Array[Node3D] = []   # [protagonist] + one per gang member, in sim.enemies order
var guests: Array[Node3D] = []   # one per pedestrian, in sim.civilians order
var zoom := 1.0
var zoom_target := 1.0
var focus := Vector3.ZERO
var fire_armed := true
var hit_stop := 0.0
var death_time := -1.0
var alerted_before: Array[bool] = []
var hurt_flash := 0.0
var aim_marker: MeshInstance3D
var aim_kick := 0.0
# HUD
var weapon_label: Label
var ammo_label: Label
var health_label: Label
var stamina_fill: ColorRect
var score_label: Label
var center_label: Label
var hint_label: Label
var vignette: ColorRect
var minimap: Control
var god_label: Label
var prompt_label: Label
var cars: CityDriving
var ambiente: Environment
var sol: DirectionalLight3D
var deus := false
var deus_foco := Vector3.ZERO   # o ponto do chão para onde a câmera solta olha
var deus_dist := 25.0
var deus_alvo_dist := 25.0
var deus_yaw := 0.0             # 0 = olhando para o norte
var deus_incl := 63.0

func _ready() -> void:
	sim = CitySim.new()
	_setup_environment()
	world = CityWorld.new()
	world.name = "CityWorld"
	add_child(world)
	world.build(sim.layout)
	cars = CityDriving.new()
	cars.name = "Cars"
	add_child(cars)
	cars.setup(sim)
	cars.crashed.connect(func(strength: float):
		effects.shake = minf(.9, effects.shake + strength * .06)
		sound.play(load("res://assets/audio/sfx/metal_hit.ogg"), .7, .05, minf(6.0, strength - 6.0)))
	camera = Camera3D.new()
	camera.name = "CityCamera"
	camera.fov = CAMERA_FOV
	camera.near = .5
	camera.far = 400.0
	camera.current = true
	add_child(camera)
	effects = CombatEffects.new()
	effects.name = "Effects"
	add_child(effects)
	effects.setup(camera, sim)
	effects.chao = func(_p: Vector2) -> float: return chao_y
	sound = SoundBoard.new()
	add_child(sound)
	_setup_cursor()
	_spawn_actors()
	_build_ui()
	respawn()
	focus = Vector3(sim.player.p.x, chao_y, sim.player.p.y)
	_update_camera(1.0, true)
	_update_activity()

func _setup_environment() -> void:
	var holder := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = CEU
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d5dceb")
	env.ambient_light_energy = .35
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = .85
	env.fog_enabled = true
	env.fog_light_color = Color("b9d3e6")
	env.fog_density = .0025
	holder.environment = env
	ambiente = env
	add_child(holder)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-54, -36, 0)
	sun.light_color = Color("fff0d4")
	sun.light_energy = .8
	sun.shadow_enabled = true
	sun.shadow_bias = .05
	sun.directional_shadow_max_distance = 75.0
	add_child(sun)
	sol = sun

func _spawn_actors() -> void:
	var hero := ActorVisual.new()
	hero.name = "Protagonist"
	hero.wear_coat = HERO_MODEL == "hero"
	add_child(hero)
	hero.setup("res://assets/characters/%s.glb" % HERO_MODEL)
	actors.append(hero)
	for i in sim.enemies.size():
		var visual := ActorVisual.new()
		visual.name = "Gang%d" % i
		add_child(visual)
		visual.setup("res://assets/characters/%s.glb" % GANG_MODELS[i % GANG_MODELS.size()])
		if sim.enemies[i].weapon == "rifle": visual.set_weapon("rifle")
		actors.append(visual)
	for c in sim.civilians:
		var visual := ActorVisual.new()
		visual.name = "Pedestrian%d" % c.id
		add_child(visual)
		visual.setup("res://assets/characters/%s.glb" % c.model)
		visual.guest = true
		guests.append(visual)

## Everyone back at their start, the dead standing again (also the first start).
func respawn() -> void:
	sim.reset()
	cars.reset()
	effects.clear()
	sound.silence()
	death_time = -1.0
	hit_stop = 0.0
	hurt_flash = 0.0
	alerted_before.clear()
	# De volta ao começo: o raio da altura do chão parte da calçada do começo.
	world.alturas.clear()
	chao_y = float(sim.layout.get("inicio_y", 0.0))
	world.definir_altura(0, chao_y)
	for i in actors.size():
		var visual = actors[i]
		visual.visible = true
		visual.reset_animation()
		visual.clear_effects()
		visual.reset_damage()
		visual.sync(sim.player if i == 0 else sim.enemies[i - 1], 0.0, false)
	for i in guests.size():
		guests[i].visible = true
		guests[i].reset_animation()
		guests[i].clear_effects()
		guests[i].reset_damage()
		guests[i].sync(sim.civilians[i], 0.0, false)
	_show_hero_weapon()
	fire_armed = false
	_update_activity()

func _show_hero_weapon() -> void:
	var held := "katana" if sim.melee else sim.weapon
	if actors[0].weapon != held: actors[0].set_weapon(held)

func select_firearm(index: int) -> void:
	if sim.state != "playing" or index < 0 or index >= FIREARMS.size(): return
	if sim.weapon == FIREARMS[index] and not sim.melee: return
	sim.weapon = FIREARMS[index]
	sim.melee = false
	sim.player.melee = false
	sim.player.ammo = sim.stats().magazine
	sim.player.reload = 0.0
	sim.player.cooldown = Simulation.KATANA.swap
	sim.player.swing = -1.0
	sim.player.struck = true
	sim.events.append({"type": "switch", "melee": false})
	_show_hero_weapon()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_TAB:
		alternar_deus()
		return
	if deus:
		_input_deus(event)
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP: zoom_target = clampf(zoom_target * .9, ZOOM_MIN, ZOOM_MAX)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: zoom_target = clampf(zoom_target / .9, ZOOM_MIN, ZOOM_MAX)
	if not (event is InputEventKey and event.pressed and not event.echo): return
	var code: int = event.physical_keycode
	if code == KEY_E and sim.state == "playing" and sim.player.alive: cars.toggle(sim.player.p)
	elif code == KEY_H: cars.honk()
	elif sim.player.get("in_car", false) and code in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_F]: return   # hands on the wheel
	elif code >= KEY_1 and code <= KEY_4: select_firearm(code - KEY_1)
	elif code == KEY_F and sim.state == "playing":
		sim.switch_weapon()
		_show_hero_weapon()
	elif code == KEY_G: sim.toggle_god()
	elif code == KEY_ESCAPE and sim.state in ["playing", "paused"]:
		sim.state = "paused" if sim.state == "playing" else "playing"
	elif code in [KEY_ENTER, KEY_KP_ENTER, KEY_R] and sim.state == "dead" and death_time > 1.0: respawn()
	elif code == KEY_BACKSPACE and sim.state != "dead": respawn()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and sim and sim.state == "playing": sim.state = "paused"

func _held(a: Key, b: Key) -> bool:
	return Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b)

## The rules, at a fixed 60 Hz: input in, simulation and cars out, events turned into sound and effects.
## Everything that only draws (animation, camera, HUD) is in _process, so a slow frame never makes
## the world run several expensive ticks to catch up.
func _physics_process(dt: float) -> void:
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): fire_armed = true
	var movement := Vector2(float(_held(KEY_D, KEY_RIGHT)) - float(_held(KEY_A, KEY_LEFT)), float(_held(KEY_S, KEY_DOWN)) - float(_held(KEY_W, KEY_UP)))
	var maos := not deus   # no modo deus as teclas e o mouse são da câmera
	if deus: movement = Vector2.ZERO
	var aim := aim_position()
	var held := hit_stop > 0.0
	hit_stop = maxf(0.0, hit_stop - dt)
	var world_dt := 0.0 if held else dt
	if death_time >= 0.0 and death_time < DEATH_SLOW_TIME: world_dt *= DEATH_SLOW
	world_scale = world_dt / maxf(dt, .0001)
	var frozen := sim.state == "paused"
	var in_car: bool = sim.player.get("in_car", false)
	# In a car WASD drive (W gas, S brake/reverse, A/D steer, Space handbrake); on foot they walk.
	cars.update(dt, -movement.y if in_car else 0.0, -movement.x if in_car else 0.0, in_car and (deus or Input.is_physical_key_pressed(KEY_SPACE)), frozen or sim.state != "playing")
	in_car = sim.player.get("in_car", false)
	if not held:
		sim.update(world_dt, {"move": Vector2.ZERO if in_car else movement, "aim": aim,
			"aiming": maos and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not in_car, "sprint": maos and Input.is_physical_key_pressed(KEY_SHIFT) and not in_car,
			"attack": maos and fire_armed and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not in_car,
			"reload": maos and Input.is_physical_key_pressed(KEY_R) and sim.state == "playing" and not in_car})
	sound.set_time(clampf(world_scale, DEATH_SLOW, 1.0))   # a hit stop holds the pitch
	sound.follow_reload(sim.player, sim.weapon)
	sound.advance(world_dt, sim.player, sim.state == "playing" and not in_car)
	for event in sim.events:
		if _audible(event): sound.hear(event)
		match String(event.type):
			"blood":
				if not event.player and event.gore_allowed: hit_stop = HIT_STOP.get(event.get("weapon", ""), HIT_STOP_BULLET)
			"hurt":
				hurt_flash = 1.0
				sound.play(SoundBoard.FLESH, 1.1, .05, -4.0)
				effects.shake = minf(.8, effects.shake + .45)
			"shot":
				if event.team == "player": aim_kick = 1.0
	_watch_alerts()
	effects.consume(sim.events, actors, guests)
	if sim.state == "dead":
		if death_time < 0.0: death_time = 0.0
		death_time += dt
		if death_time >= RESPAWN_AFTER: respawn()
	tick += 1
	if tick % ACTIVITY_EVERY == 0: _update_activity()

## What only draws: the skeletons of whoever is awake, the camera, the aim and the HUD.
func _process(delta: float) -> void:
	var frozen := sim.state == "paused"
	var vdt := delta * world_scale
	actors[0].visible = not sim.player.get("in_car", false)
	for i in actors.size():
		if i > 0 and sim.enemies[i - 1].get("dormant", false): continue
		var who: Dictionary = sim.player if i == 0 else sim.enemies[i - 1]
		actors[i].sync(who, vdt, frozen)
		actors[i].position.y = world.lift(i, who.p)   # na passarela, lá em cima
	for i in guests.size():
		if sim.civilians[i].get("dormant", false): continue
		guests[i].sync(sim.civilians[i], vdt, frozen)
		guests[i].position.y = world.lift(10000 + i, sim.civilians[i].p)
	# O relevo: câmera, mira e efeitos acompanham a altura do chão do herói (ou do carro dele).
	if cars.driving:
		chao_y = cars.driving.global_position.y - CAR_BASE
		world.definir_altura(0, chao_y)
	else: chao_y = actors[0].position.y
	effects.update(vdt, frozen)
	if deus: _update_camera_deus(delta)
	else: _update_camera(delta)
	_update_cursor(aim_position(), delta)
	world.see_through(camera.global_position, Vector3(sim.player.p.x, .2 + chao_y, sim.player.p.y))
	_update_ui(delta)

# ---------------------------------------------------------------- what is awake

## Is this ground point inside `rect` (screen pixels) when looked at through the camera?
func _on_screen(p: Vector2, rect: Rect2) -> bool:
	var at := Vector3(p.x, 1.0 + chao_y, p.y)
	return not camera.is_position_behind(at) and rect.has_point(camera.unproject_position(at))

## Off screen and unaware, nobody thinks, walks, searches or animates and cars sit frozen; they pick up
## where they were when the view comes back. Alerted gang members keep chasing wherever they are.
func _update_activity() -> void:
	var view := get_viewport().get_visible_rect()
	var near := view.grow(WAKE_MARGIN)
	var far := view.grow(CAR_WAKE_MARGIN)
	for i in sim.enemies.size():
		var e: Dictionary = sim.enemies[i]
		_set_dormant(e, actors[i + 1], not e.alerted and not _on_screen(e.p, near))
	for i in sim.civilians.size():
		var c: Dictionary = sim.civilians[i]
		_set_dormant(c, guests[i], not _on_screen(c.p, near))
	for car in cars.cars:
		cars.set_awake(car, _on_screen(Vector2(car.global_position.x, car.global_position.z), far))

func _set_dormant(data: Dictionary, visual: Node3D, dormant: bool) -> void:
	if bool(data.get("dormant", false)) == dormant: return
	data.dormant = dormant
	visual.visible = not dormant
	if dormant:
		data.moving = false
		data.velocity = Vector2.ZERO

func _audible(event: Dictionary) -> bool:
	if not event.has("p") or event.type == "trace": return event.type != "trace"
	return (event.p as Vector2).distance_to(sim.player.p) <= HEAR_RANGE

## An enemy turning on him: a "!" over the head and a sting, as in the bar.
func _watch_alerts() -> void:
	if alerted_before.size() != sim.enemies.size():
		alerted_before.resize(sim.enemies.size())
		for i in sim.enemies.size(): alerted_before[i] = bool(sim.enemies[i].alerted)
	for i in sim.enemies.size():
		var e: Dictionary = sim.enemies[i]
		var now: bool = e.alive and e.alerted
		if now and not alerted_before[i] and sim.state == "playing" and i + 1 < actors.size():
			actors[i + 1].alert_flash()
			if (e.p as Vector2).distance_to(sim.player.p) <= HEAR_RANGE: sound.alert()
		alerted_before[i] = now

func aim_position() -> Vector2:
	var mouse := get_viewport().get_mouse_position()
	# Shake moves only the picture; the aim reads the steady camera.
	var offset := Vector2(camera.h_offset, camera.v_offset)
	camera.h_offset = 0
	camera.v_offset = 0
	var origin := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	camera.h_offset = offset.x
	camera.v_offset = offset.y
	var hit: Variant = Plane(Vector3.UP, 1.15 + chao_y).intersects_ray(origin, direction)
	return Vector2(hit.x, hit.z) if hit != null else sim.player.p

var drive_pull := 1.0
var chao_y := 0.0               # altura do chão do herói (o relevo do mapa)
const CAR_BASE := .4            # do centro do carro ao chão, parado
var world_scale := 1.0          # the world clock on the last tick: 0 in a hit stop, slowed as he dies
var tick := 0

func _update_camera(dt: float, snap := false) -> void:
	zoom = zoom_target if snap else lerpf(zoom, zoom_target, 1.0 - exp(-8.0 * dt))
	var target := Vector3(sim.player.p.x, chao_y, sim.player.p.y)
	if sim.player.aiming and sim.state == "playing":
		var ahead: Vector2 = (aim_position() - sim.player.p) * LOOK_AHEAD
		ahead = ahead.limit_length(LOOK_AHEAD_MAX)
		target += Vector3(ahead.x, 0, ahead.y)
	if death_time >= 0.0: zoom = lerpf(zoom, ZOOM_MIN, 1.0 - exp(-2.0 * dt))
	var pull := 1.0
	if cars.driving:
		var v: Vector2 = cars.driving.footprint().v
		var lead := (v * DRIVE_LEAD).limit_length(10.0)
		target += Vector3(lead.x, 0, lead.y)
		pull = DRIVE_ZOOM + v.length() / DRIVE_ZOOM_SPEED
	drive_pull = pull if snap else lerpf(drive_pull, pull, 1.0 - exp(-2.5 * dt))
	focus = target if snap else focus.lerp(target, 1.0 - exp(-6.0 * dt))
	camera.position = focus + CAMERA_OFFSET * zoom * drive_pull
	camera.look_at(focus + Vector3(0, .8, 0))

# ---------------------------------------------------------------- modo deus

## Liga ou desliga a câmera solta. Ao ligar ela parte de onde a câmera do jogo está; ao desligar volta ao herói, e a
## neblina, o alcance da câmera e a sombra voltam aos valores do jogo.
func alternar_deus() -> void:
	deus = not deus
	if deus:
		deus_foco = focus
		deus_dist = (CAMERA_OFFSET * zoom * drive_pull).length()
		deus_alvo_dist = deus_dist
		deus_yaw = 0.0
		deus_incl = rad_to_deg(atan2(CAMERA_OFFSET.y, CAMERA_OFFSET.z))
		return
	camera.near = .5
	camera.far = 400.0
	ambiente.fog_density = .0025
	ambiente.background_color = CEU
	ambiente.fog_sky_affect = 1.0
	sol.directional_shadow_max_distance = 75.0
	minimap.foco_livre = Vector2.INF
	minimap.alcance_livre = 0.0
	_update_camera(1.0, true)

## Para onde a câmera solta olha, no chão, e a direita dela.
func _deus_frente() -> Vector3:
	return Vector3(-sin(deus_yaw), 0, -cos(deus_yaw))

func _deus_direita() -> Vector3:
	return Vector3(cos(deus_yaw), 0, -sin(deus_yaw))

func _input_deus(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP: deus_alvo_dist = clampf(deus_alvo_dist * .85, DEUS_DIST.x, DEUS_DIST.y)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: deus_alvo_dist = clampf(deus_alvo_dist / .85, DEUS_DIST.x, DEUS_DIST.y)
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if m.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			deus_yaw -= m.relative.x * .006
			deus_incl = clampf(deus_incl + m.relative.y * .25, DEUS_INCL.x, DEUS_INCL.y)
		elif m.button_mask & MOUSE_BUTTON_MASK_LEFT:
			# Arrastar o chão: o ponto sob o cursor acompanha o mouse (na tela de cima, a escala é a do ponto olhado).
			var s := 2.0 * deus_dist * tan(deg_to_rad(camera.fov) * .5) / get_viewport().get_visible_rect().size.y
			deus_foco -= (_deus_direita() * m.relative.x - _deus_frente() * m.relative.y / sin(deg_to_rad(deus_incl))) * s
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE: alternar_deus()
			KEY_HOME: deus_foco = Vector3(sim.player.p.x, chao_y, sim.player.p.y)

## A câmera solta: WASD move (mais rápido quanto mais alta), Q/E gira, R/F inclina, +/- e a roda aproximam.
func _update_camera_deus(dt: float) -> void:
	var mov := Vector2(float(_held(KEY_D, KEY_RIGHT)) - float(_held(KEY_A, KEY_LEFT)), float(_held(KEY_S, KEY_DOWN)) - float(_held(KEY_W, KEY_UP)))
	deus_yaw += (float(_held(KEY_Q, KEY_COMMA)) - float(_held(KEY_E, KEY_PERIOD))) * 1.6 * dt
	deus_incl = clampf(deus_incl + (float(_held(KEY_R, KEY_PAGEUP)) - float(_held(KEY_F, KEY_PAGEDOWN))) * 45.0 * dt, DEUS_INCL.x, DEUS_INCL.y)
	var afasta := float(_held(KEY_MINUS, KEY_KP_SUBTRACT)) - float(_held(KEY_EQUAL, KEY_KP_ADD))
	if afasta != 0.0: deus_alvo_dist = clampf(deus_alvo_dist * exp(afasta * 1.5 * dt), DEUS_DIST.x, DEUS_DIST.y)
	deus_dist = exp(lerpf(log(deus_dist), log(deus_alvo_dist), 1.0 - exp(-10.0 * dt)))
	var vel := maxf(deus_dist, 10.0) * (3.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	if mov != Vector2.ZERO: deus_foco += (_deus_direita() * mov.x - _deus_frente() * mov.y).normalized() * vel * dt
	var area: Rect2 = sim.bounds.grow(600.0)
	deus_foco.x = clampf(deus_foco.x, area.position.x, area.end.x)
	deus_foco.z = clampf(deus_foco.z, area.position.y, area.end.y)
	deus_foco.y = lerpf(deus_foco.y, _chao_alto(Vector2(deus_foco.x, deus_foco.z), deus_foco.y), 1.0 - exp(-4.0 * dt))
	var inc := deg_to_rad(deus_incl)
	camera.position = deus_foco + Vector3(sin(deus_yaw) * cos(inc), sin(inc), cos(deus_yaw) * cos(inc)) * deus_dist
	camera.look_at(deus_foco)
	# De longe: a neblina rareia, a câmera enxerga até o fim do mapa e a sombra cobre o que se vê.
	camera.near = maxf(.5, deus_dist * .01)
	camera.far = maxf(400.0, deus_dist * 4.0 + 2000.0)
	ambiente.fog_density = .0025 * clampf(40.0 / deus_dist, .02, 1.0)
	var mar := clampf((deus_dist - 600.0) / 1400.0, 0.0, 1.0) * smoothstep(30.0, 60.0, deus_incl)
	ambiente.background_color = CEU.lerp(MAR_AO_LONGE, mar)
	ambiente.fog_sky_affect = 1.0 - mar
	sol.directional_shadow_max_distance = clampf(deus_dist * 2.5, 75.0, 2500.0)
	minimap.foco_livre = Vector2(deus_foco.x, deus_foco.z)
	minimap.alcance_livre = deus_dist * tan(deg_to_rad(camera.fov) * .5) * 1.4

## A altura do chão mais alto em p (tabuleiro, relevo), com um raio de cima contra a colisão do mapa.
func _chao_alto(p: Vector2, senao: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 2000.0, p.y), Vector3(p.x, -60.0, p.y), world.camada_mapa)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit.position.y) if not hit.is_empty() else senao

func _setup_cursor() -> void:
	aim_marker = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(.3, .02, .06)
	aim_marker.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("ffd23f")
	mat.no_depth_test = true
	aim_marker.material_override = mat
	aim_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(aim_marker)
	var cross := MeshInstance3D.new()
	cross.mesh = mesh
	cross.rotation.y = PI / 2
	cross.material_override = mat
	cross.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aim_marker.add_child(cross)

func _update_cursor(aim: Vector2, dt: float) -> void:
	aim_kick *= exp(-14.0 * dt)
	aim_marker.position = Vector3(aim.x, 1.15, aim.y)
	aim_marker.scale = Vector3.ONE * (1.0 + .7 * aim_kick)
	aim_marker.visible = sim.state == "playing" and not deus and (sim.player.aiming or sim.player.melee)
	if sim.player.reload > 0 and not sim.player.melee: aim_marker.rotation.y += dt * TAU * 1.2
	else: aim_marker.rotation.y = lerp_angle(aim_marker.rotation.y, 0.0, 1.0 - exp(-18.0 * dt))

# ---------------------------------------------------------------- HUD

func _label(parent: Control, size: int, color: Color, font: Font = FONT) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("0b0a09"))
	label.add_theme_constant_override("outline_size", 6)
	parent.add_child(label)
	return label

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "HUD"
	add_child(canvas)
	var ui := Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ui)
	vignette = ColorRect.new()
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.color = Color(.75, 0, 0, 0)
	ui.add_child(vignette)
	var title := _label(ui, 22, Color("f6d98b"), TITLE_FONT)
	title.text = "RIO DE JANEIRO"
	title.position = Vector2(24, 16)
	var sub := _label(ui, 20, Color("e9e4d6"))
	sub.text = "PROTÓTIPO  ·  MAPA V3 (INFRAESTRUTURA)"
	sub.position = Vector2(26, 46)
	score_label = _label(ui, 22, Color("e9e4d6"))
	score_label.position = Vector2(26, 70)
	god_label = _label(ui, 20, Color("41d1ff"))
	god_label.position = Vector2(26, 94)
	var right := VBoxContainer.new()
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -360
	right.offset_right = -24
	right.offset_top = 14
	right.alignment = BoxContainer.ALIGNMENT_BEGIN
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(right)
	weapon_label = _label(right, 30, Color("f6d98b"), TITLE_FONT)
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_label = _label(right, 30, Color("e9e4d6"))
	ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	health_label = _label(right, 30, Color("ff4a4a"))
	health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var bar := ColorRect.new()
	bar.color = Color(0, 0, 0, .55)
	bar.custom_minimum_size = Vector2(200, 10)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(bar)
	stamina_fill = ColorRect.new()
	stamina_fill.color = Color("41d1ff")
	stamina_fill.size = Vector2(200, 10)
	stamina_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(stamina_fill)
	center_label = _label(ui, 64, Color("ff4a4a"), TITLE_FONT)
	center_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint_label = _label(ui, 20, Color("e9e4d6"))
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint_label.offset_top = -34
	hint_label.offset_bottom = -8
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.text = HINT
	prompt_label = _label(ui, 26, Color("f6d98b"))
	prompt_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	prompt_label.offset_top = -80
	prompt_label.offset_bottom = -44
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	minimap = Minimap.new()
	minimap.sim = sim
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	minimap.offset_left = 20
	minimap.offset_right = 220
	minimap.offset_top = -250
	minimap.offset_bottom = -50
	ui.add_child(minimap)

func _update_ui(dt: float) -> void:
	var gun := sim.stats()
	var p: Dictionary = sim.player
	weapon_label.text = Simulation.KATANA.name if p.melee else gun.name
	prompt_label.text = ""
	if cars.driving:
		weapon_label.text = CAR_NAMES.get(cars.driving.kind, "CARRO")
		ammo_label.text = "%d KM/H" % roundi(absf(cars.driving.forward_speed()) * 3.6)
		prompt_label.text = "W ACELERAR   S FREAR/RÉ   A/D VIRAR   ESPAÇO FREIO DE MÃO   H BUZINA   E SAIR"
	elif p.alive and sim.state == "playing" and cars.nearest(p.p):
		prompt_label.text = "[ E ]  ENTRAR: %s" % CAR_NAMES.get(cars.nearest(p.p).kind, "CARRO")
	if cars.driving: pass
	elif p.melee: ammo_label.text = "LÂMINA"
	elif p.reload > 0: ammo_label.text = "RECARREGANDO"
	else: ammo_label.text = "%d / %d" % [p.ammo, gun.magazine]
	health_label.text = "♥ " + "■".repeat(int(p.hp)) + "□".repeat(CitySim.HP_MAX - int(p.hp))
	stamina_fill.size.x = 200.0 * float(p.stamina) / Simulation.STAMINA_MAX
	stamina_fill.color = Color("ff8a3d") if p.sprint_exhausted else Color("41d1ff")
	var alive := sim.enemies.filter(func(e): return e.alive).size()
	score_label.text = "GANGUE %d/%d DE PÉ   ·   CIVIS ATINGIDOS %d" % [alive, sim.enemies.size(), sim.civilians_killed]
	god_label.text = "INVENCÍVEL" if sim.god else ""
	hint_label.text = HINT_DEUS if deus else HINT
	if deus:
		prompt_label.text = ""
		god_label.text = ("INVENCÍVEL\n" if sim.god else "") + "MODO DEUS   ALTURA %d m   X %d   Z %d" % [roundi(camera.position.y - deus_foco.y), roundi(deus_foco.x), roundi(deus_foco.z)]
		if sim.state == "paused": god_label.text += "   (JOGO PAUSADO)"
	hurt_flash = maxf(0.0, hurt_flash - dt * 2.2)
	var low := .12 if int(p.hp) <= 2 and p.alive else 0.0
	vignette.color.a = maxf(hurt_flash * .35, low * (.6 + .4 * sin(Time.get_ticks_msec() * .008)))
	if sim.state == "dead":
		center_label.add_theme_color_override("font_color", Color("ff4a4a"))
		center_label.text = "VOCÊ MORREU" + ("\n\n[ENTER] RENASCER" if death_time > 1.0 else "")
	elif sim.state == "paused" and deus: center_label.text = ""
	elif sim.state == "paused":
		center_label.add_theme_color_override("font_color", Color("f6d98b"))
		center_label.text = "PAUSADO\n\n[ESC] CONTINUAR"
	elif alive == 0 and sim.enemies.size() > 0:
		center_label.add_theme_color_override("font_color", Color("f6d98b"))
		center_label.text = "AS DUAS GANGUES CAÍRAM\n\n[BACKSPACE] DE NOVO"
	else: center_label.text = ""
