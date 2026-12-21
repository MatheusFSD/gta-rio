extends Node3D
## O jogo no mapa V3 (scripts/city/mapa3d): o protagonista anda, mira e atira com as regras do Hard Boyled
## (scripts/core) e dirige os carros parados. A simulação tem todas as regras; este nó lê a entrada, desenha os
## atores (scripts/personagens), segue com a câmera de cima ou em terceira pessoa (V, ou o botão do HUD), a solta no modo
## deus (Tab, a partir das duas) e mostra o HUD.
const CitySim = preload("res://scripts/city/city_sim.gd")
const CityWorld = preload("res://scripts/city/city_world.gd")
const Minimap = preload("res://scripts/city/city_minimap.gd")
const CityGente = preload("res://scripts/city/city_gente.gd")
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
const GENTE_EVERY := 20         # e entre duas voltas de reaproveitar pedestres
const WAKE_MARGIN := 140.0      # pixels beyond the screen where people are still awake
const CAR_WAKE_MARGIN := 280.0  # and cars, which cover ground faster
## O protagonista: o que não estiver aqui sai da semente (Pessoa.definida). Cores de Aparencia; corte de Cabelo.
const HEROI := {"semente": 1979, "corte": "lateral", "barba": "bigode",
	"aparencia": {"pele": Color("8d5a3b"), "cabelo": Color("1a1412"), "camisa": Color("c98a2b"), "gola": Color("ece7da"), "calca": Color("2f4058"), "manga": .36, "barra": -1.0}}
const ARMA_NA_MAO := 1.6      # s que a arma fica na mão depois de escolhida ou usada; depois ele a guarda
const CAMERA_OFFSET := Vector3(0, 22.0, 11.0)   # above and behind (south of) the protagonist
const CAMERA_FOV := 46.0
const ZOOM_MIN := .55
const ZOOM_MAX := 1.9
const LOOK_AHEAD := .3        # while aiming the view slides toward the aim, this fraction of the way
const LOOK_AHEAD_MAX := 5.0
const HEAR_RANGE := 34.0      # sounds farther than this from him are not played
const HIT_STOP := {"katana": .07, "shotgun": .06, "car": .02}
const HIT_STOP_BULLET := .045
const DEATH_SLOW := .3
const DEATH_SLOW_TIME := 1.4
const RESPAWN_AFTER := 4.5
const FONT := preload("res://assets/fonts/VT323-Regular.ttf")
const TITLE_FONT := preload("res://assets/fonts/Bungee-Regular.ttf")
const FIREARMS := ["pistol", "smg", "shotgun", "rifle"]
const HINT := "WASD ANDAR  SHIFT CORRER  ESQ. SOCO  DIR.+ESQ. ATIRAR  R RECARREGAR  1-4 ARMAS  F KATANA  E CARRO  V CÂMERA  RODA ZOOM  G INVENCÍVEL  TAB MODO DEUS  ESC PAUSA"
const HINT_DEUS := "WASD MOVER   SHIFT RÁPIDO   RODA OU +/- ZOOM   Q/E GIRAR   R/F INCLINAR   ARRASTAR: ESQUERDO MOVE, DIREITO GIRA   HOME VOLTA AO HERÓI   TAB OU ESC SAIR"
## Modo deus (Tab): a câmera se solta do herói e sobrevoa o mapa. O mundo segue rodando; o herói fica parado (o carro
## dele, freado) até a câmera voltar.
const DEUS_DIST := Vector2(8.0, 4500.0)   # distância da câmera ao ponto olhado, m
const DEUS_INCL := Vector2(20.0, 89.0)    # inclinação da câmera, graus (90 = de cima)
## Terceira pessoa (V): a câmera atrás do ombro, girada pelo mouse. A simulação é a mesma (no plano): a mira é o ponto do
## mundo sob o retículo, no meio da tela.
const TP_PIVO := 1.55         # m do chão ao ponto em volta do qual ela gira
const TP_OMBRO := .45         # m para a direita dele
const TP_DIST := 3.6
const TP_DIST_MIRA := 1.9
const TP_DIST_LIM := Vector2(2.2, 9.0)   # a roda do mouse
const TP_CARRO := 7.5
const TP_FOV := 62.0
const TP_FOV_MIRA := 48.0
const TP_INCL := Vector2(-50.0, 70.0)    # graus: para cima (negativo) e para baixo
const TP_SENS := .0026        # rad por pixel
const TP_TREMOR := .35         # a câmera está perto: o mesmo tremor em metros enche a tela
const TP_RAIO := .22          # m da câmera contra as paredes
const TP_VOLTA := 1.2         # s sem mexer o mouse até ela voltar para trás do carro
const TP_ACORDA := 95.0       # m do herói onde as pessoas (e os carros) seguem acordados
const TROCA_T := .45          # s de uma vista à outra
const MIRA_LONGE := 80.0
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
var terceira := false
var tp_yaw := 0.0               # 0 = olhando para o norte, como deus_yaw
var tp_incl := 14.0             # graus para baixo
var tp_dist := TP_DIST
var tp_dist_alvo := TP_DIST
var tp_braco := TP_DIST         # a distância de verdade, encurtada pelas paredes
var tp_parado := 0.0            # s desde que o mouse mexeu
var tp_pivo := Vector3.ZERO
var tp_mirando := 0.0           # 0..1
var troca_t := 1.0              # 0..1: a câmera indo de uma vista à outra
var troca_de := Transform3D()
var troca_fov := CAMERA_FOV
var botao_vista: Button
var reticulo: Control
var prende_mouse := true        # os testes com janela desligam, para não tomar o cursor de quem está no computador
var gente: CityGente
var pessoas_gangue: Array[Pessoa] = []
var heroi: Pessoa
var arma_t := 0.0               # s que a arma ainda fica na mão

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
	effects.mat_manchas.set_shader_parameter("rumo_sol", Vector2(sol.basis.z.x, sol.basis.z.z).normalized())   # o brilho da poça vem do sol
	sound = SoundBoard.new()
	add_child(sound)
	gente = CityGente.new(sim)
	_setup_cursor()
	_spawn_actors()
	_build_ui()
	respawn()
	focus = Vector3(sim.player.p.x, chao_y, sim.player.p.y)
	_update_camera(1.0, true)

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
	heroi = Pessoa.definida(int(HEROI.semente), HEROI.aparencia, HEROI.corte, HEROI.barba)
	actors.append(_pessoa("Protagonist", heroi))
	for i in sim.enemies.size():
		pessoas_gangue.append(Pessoa.sortear(gente.rng))
		actors.append(_pessoa("Gang%d" % i, pessoas_gangue[i]))
	for i in gente.pessoas.size(): guests.append(_pessoa("Pedestrian%d" % i, gente.pessoas[i]))

func _pessoa(nome: String, quem: Pessoa) -> ActorVisual:
	var visual := ActorVisual.new()
	visual.name = nome
	add_child(visual)
	visual.setup(quem)
	return visual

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
	sim.player["soco"] = heroi.soco()
	arma_t = 0.0
	for i in actors.size():
		var visual := actors[i] as ActorVisual
		visual.visible = true
		visual.renascer()
		var quem: Dictionary = sim.player if i == 0 else sim.enemies[i - 1]
		if i > 0: quem.massa = pessoas_gangue[i - 1].massa()
		quem.z = world.lift(i, quem.p)
		visual.sync(quem, 0.0, false, _arma_na_mao() if i == 0 else String(quem.weapon))
	for i in gente.povoar(): _vestir(i)
	tp_yaw = _yaw_de(sim.player.angle)
	fire_armed = false
	tick = -1

## Um pedestre reaproveitado: outra pessoa, de pé e inteira, na altura da calçada onde ela apareceu.
func _vestir(i: int) -> void:
	var visual := guests[i] as ActorVisual
	var c: Dictionary = sim.civilians[i]
	visual.renascer()
	visual.vestir(gente.pessoas[i])
	world.alturas.erase(10000 + i)
	c.z = world.lift(10000 + i, c.p)
	c.dormant = false
	visual.visible = true
	visual.sync(c, 0.0, false, "fists")

## O que ele tem na mão: a katana; a arma enquanto mira, atira ou recarrega (e logo depois); senão, nada.
func _arma_na_mao() -> String:
	if sim.melee: return "katana"
	if sim.player.get("golpe", "") == "fists" and sim.player.swing >= 0.0: return "fists"
	return sim.weapon if arma_t > 0.0 or sim.player.aiming or sim.player.reload > 0.0 else "fists"

func _show_hero_weapon() -> void:
	arma_t = ARMA_NA_MAO
	(actors[0] as ActorVisual).set_weapon(_arma_na_mao())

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
	if terceira and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := TP_SENS * lerpf(1.0, .6, tp_mirando)
		tp_yaw = wrapf(tp_yaw - event.relative.x * sens, -PI, PI)
		tp_incl = clampf(tp_incl + rad_to_deg(event.relative.y * sens), TP_INCL.x, TP_INCL.y)
		tp_parado = 0.0
		return
	if event is InputEventMouseButton and event.pressed:
		var roda := .9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else (1.0 / .9 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else 1.0)
		if terceira: tp_dist_alvo = clampf(tp_dist_alvo * roda, TP_DIST_LIM.x, TP_DIST_LIM.y)
		else: zoom_target = clampf(zoom_target * roda, ZOOM_MIN, ZOOM_MAX)
	if not (event is InputEventKey and event.pressed and not event.echo): return
	var code: int = event.physical_keycode
	if code == KEY_E and sim.state == "playing" and sim.player.alive: cars.toggle(sim.player.p)
	elif code == KEY_V: alternar_vista()
	elif code == KEY_H: cars.honk()
	elif sim.player.get("in_car", false) and code in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_F]: return   # hands on the wheel
	elif code >= KEY_1 and code <= KEY_4: select_firearm(code - KEY_1)
	elif code == KEY_F and sim.state == "playing":
		sim.switch_weapon()
		_show_hero_weapon()
	elif code == KEY_G: sim.toggle_god()
	elif code == KEY_ESCAPE and sim.state in ["playing", "paused"]:
		sim.state = "paused" if sim.state == "playing" else "playing"
	elif code in [KEY_ENTER, KEY_KP_ENTER, KEY_R] and sim.state == "dead" and death_time > 1.0: pede_renascer = true
	elif code == KEY_BACKSPACE and sim.state != "dead": pede_renascer = true

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and sim and sim.state == "playing": sim.state = "paused"

func _held(a: Key, b: Key) -> bool:
	return Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b)

## The rules, at a fixed 60 Hz: input in, simulation and cars out, events turned into sound and effects.
## Everything that only draws (animation, camera, HUD) is in _process, so a slow frame never makes
## the world run several expensive ticks to catch up.
func _physics_process(dt: float) -> void:
	if pede_renascer:
		pede_renascer = false
		respawn()
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): fire_armed = true
	var movement := Vector2(float(_held(KEY_D, KEY_RIGHT)) - float(_held(KEY_A, KEY_LEFT)), float(_held(KEY_S, KEY_DOWN)) - float(_held(KEY_W, KEY_UP)))
	var maos := not deus   # no modo deus as teclas e o mouse são da câmera
	if deus: movement = Vector2.ZERO
	var volante := movement   # no carro, as teclas são as do carro, para onde a câmera estiver virada
	if terceira: movement = movement.rotated(-tp_yaw)   # a pé, W é para onde a câmera olha
	var aim := aim_position()
	var held := hit_stop > 0.0
	hit_stop = maxf(0.0, hit_stop - dt)
	var world_dt := 0.0 if held else dt
	if death_time >= 0.0 and death_time < DEATH_SLOW_TIME: world_dt *= DEATH_SLOW
	world_scale = world_dt / maxf(dt, .0001)
	var frozen := sim.state == "paused"
	var in_car: bool = sim.player.get("in_car", false)
	# In a car WASD drive (W gas, S brake/reverse, A/D steer, Space handbrake); on foot they walk.
	cars.update(dt, -volante.y if in_car else 0.0, -volante.x if in_car else 0.0, in_car and (deus or Input.is_physical_key_pressed(KEY_SPACE)), frozen or sim.state != "playing")
	in_car = sim.player.get("in_car", false)
	if not held:
		var ataca: bool = maos and fire_armed and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not in_car
		var entrada := {"move": Vector2.ZERO if in_car else movement, "mira": aim,
			"aiming": maos and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not in_car, "sprint": maos and Input.is_physical_key_pressed(KEY_SHIFT) and not in_car,
			"attack": ataca,
			"reload": maos and Input.is_physical_key_pressed(KEY_R) and sim.state == "playing" and not in_car}
		# Em terceira pessoa, com a katana na mão, ele só se vira para a mira no golpe; andando, olha para onde vai.
		if not terceira or not sim.melee or ataca or entrada.aiming or (sim.player.swing >= 0.0 and sim.player.swing < Simulation.KATANA.cooldown): entrada["aim"] = aim
		sim.update(world_dt, entrada)
	arma_t = maxf(0.0, arma_t - world_dt)
	if sim.player.aiming or sim.player.reload > 0.0: arma_t = ARMA_NA_MAO * .5
	Ragdoll.passo(dt, 0.0 if frozen else world_scale)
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
	if tick % GENTE_EVERY == 0 and not frozen:
		for i in gente.atualizar(func(p: Vector2) -> bool: return _on_screen(p, get_viewport().get_visible_rect())): _vestir(i)

## What only draws: the skeletons of whoever is awake, the camera, the aim and the HUD.
func _process(delta: float) -> void:
	var frozen := sim.state == "paused"
	var vdt := delta * world_scale
	# Encostada numa parede, a câmera em terceira pessoa entra nele: some.
	actors[0].visible = not sim.player.get("in_car", false) and (not terceira or deus or troca_t < 1.0 or tp_braco > .5)
	for i in actors.size():
		if i > 0 and sim.enemies[i - 1].get("dormant", false): continue
		var who: Dictionary = sim.player if i == 0 else sim.enemies[i - 1]
		if who.alive: who.z = world.lift(i, who.p)   # na passarela, lá em cima
		(actors[i] as ActorVisual).sync(who, vdt, frozen, _arma_na_mao() if i == 0 else String(who.weapon), 2 if i == 0 else _detalhe(who.p))
	for i in guests.size():
		var c: Dictionary = sim.civilians[i]
		if c.get("dormant", false): continue
		if c.alive: c.z = world.lift(10000 + i, c.p)
		(guests[i] as ActorVisual).sync(c, vdt, frozen, "fists", _detalhe(c.p))
	# O relevo: câmera, mira e efeitos acompanham a altura do chão do herói (ou do carro dele).
	if cars.driving:
		chao_y = cars.driving.global_position.y - CAR_BASE
		world.definir_altura(0, chao_y)
	else: chao_y = actors[0].position.y
	effects.y_heroi = chao_y
	effects.rumo = tp_yaw if terceira and not deus else 0.0
	effects.tremor = TP_TREMOR if terceira and not deus else 1.0
	effects.update(vdt, frozen)
	_mouse_preso(terceira and not deus and sim.state != "paused")
	if deus: _update_camera_deus(delta)
	elif terceira: _update_camera_tp(delta)
	else: _update_camera(delta)
	_update_cursor(aim_position(), delta)
	world.see_through(camera.global_position, Vector3(sim.player.p.x, .2 + chao_y, sim.player.p.y), deus or terceira, terceira and not deus)
	_update_ui(delta)

# ---------------------------------------------------------------- what is awake

## Is this ground point inside `rect` (screen pixels) when looked at through the camera?
func _on_screen(p: Vector2, rect: Rect2) -> bool:
	var at := Vector3(p.x, 1.0 + chao_y, p.y)
	return not camera.is_position_behind(at) and rect.has_point(camera.unproject_position(at))

## Off screen and unaware, nobody thinks, walks, searches or animates and cars sit frozen; they pick up
## where they were when the view comes back. Alerted gang members keep chasing wherever they are.
## Em terceira pessoa a câmera se vira num instante: vale a distância, não a tela.
func _update_activity() -> void:
	if terceira and not deus:
		var h: Vector2 = sim.player.p
		for i in sim.enemies.size(): _set_dormant(sim.enemies[i], actors[i + 1], not sim.enemies[i].alerted and (sim.enemies[i].p as Vector2).distance_to(h) > TP_ACORDA)
		for i in sim.civilians.size(): _set_dormant(sim.civilians[i], guests[i], (sim.civilians[i].p as Vector2).distance_to(h) > TP_ACORDA)
		for car in cars.cars: cars.set_awake(car, Vector2(car.global_position.x, car.global_position.z).distance_to(h) < TP_ACORDA)
		return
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

## Quanto animar (ActorVisual.sync): tudo de perto, quadros alternados de longe, nada atrás da câmera.
func _detalhe(p: Vector2) -> int:
	var at := Vector3(p.x, 1.0 + chao_y, p.y)
	if camera.is_position_behind(at): return 0
	return 2 if at.distance_squared_to(camera.global_position) < 36.0 * 36.0 else 1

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
			(actors[i + 1] as ActorVisual).alert_flash()
			if (e.p as Vector2).distance_to(sim.player.p) <= HEAR_RANGE: sound.alert()
		alerted_before[i] = now

func aim_position() -> Vector2:
	if terceira and not deus: return _mira_tp()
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
## Congelar ou soltar um carro fora do passo da física pode deixá-lo com posição inválida (NaN): as teclas só pedem, e quem
## faz (renascer, _update_activity) é o _physics_process.
var pede_renascer := false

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
	camera.fov = CAMERA_FOV
	_misturar_vista(dt, snap)

# ---------------------------------------------------------------- terceira pessoa

## O botão do HUD e a tecla V: da câmera de cima para trás do ombro dele, e de volta. No modo deus não muda nada.
func alternar_vista() -> void:
	if deus: return
	troca_de = camera.global_transform
	troca_fov = camera.fov
	troca_t = 0.0
	terceira = not terceira
	if terceira:
		tp_yaw = _yaw_de(cars.driving.heading() if cars.driving else float(sim.player.angle))
		tp_incl = 14.0
		tp_parado = 0.0
		tp_braco = tp_dist
		tp_pivo = _pivo()
	else: focus = Vector3(sim.player.p.x, chao_y, sim.player.p.y)
	_lente()
	tick = -1   # quem dorme muda: revisto já no próximo passo da física

## O alcance da câmera, a neblina e a sombra da vista atual (o modo deus mexe em tudo isso).
func _lente() -> void:
	camera.near = .12 if terceira else .5
	camera.far = 1500.0 if terceira else 400.0
	ambiente.fog_density = .0025
	ambiente.background_color = CEU
	ambiente.fog_sky_affect = 1.0
	sol.directional_shadow_max_distance = 90.0 if terceira else 75.0

func _mouse_preso(preso: bool) -> void:
	if not prende_mouse: return
	var modo := Input.MOUSE_MODE_CAPTURED if preso else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != modo: Input.mouse_mode = modo

## O giro da câmera (0 = norte) que olha para o ângulo a da simulação.
static func _yaw_de(a: float) -> float:
	return atan2(-cos(a), -sin(a))

func _pivo() -> Vector3:
	if cars.driving: return cars.driving.global_position + Vector3(0, 1.3, 0)
	if not sim.player.alive: return (actors[0] as ActorVisual).centro() + Vector3(0, .5, 0)
	return Vector3(sim.player.p.x, chao_y + TP_PIVO, sim.player.p.y)

func _tp_base() -> Basis:
	return Basis.from_euler(Vector3(-deg_to_rad(tp_incl), tp_yaw, 0))

func _update_camera_tp(dt: float, snap := false) -> void:
	var carro: Node3D = cars.driving
	var mirando: bool = sim.player.aiming and sim.state == "playing"
	tp_mirando = move_toward(tp_mirando, 1.0 if mirando else 0.0, dt * 6.0)
	tp_parado += dt
	if carro and tp_parado > TP_VOLTA:
		# Volta para trás do carro; de ré, para a frente dele.
		var v: float = cars.driving.forward_speed()
		if absf(v) > 1.5: tp_yaw = lerp_angle(tp_yaw, _yaw_de(cars.driving.heading()) + (PI if v < 0.0 else 0.0), 1.0 - exp(-2.5 * dt))
		tp_incl = lerpf(tp_incl, 14.0, 1.0 - exp(-2.0 * dt))
	var pivo := _pivo()
	if snap or tp_pivo.distance_to(pivo) > 6.0: tp_pivo = pivo
	else:
		# No plano ela vai junto; o degrau do meio-fio e a suspensão do carro são amaciados.
		tp_pivo.x = pivo.x
		tp_pivo.z = pivo.z
		tp_pivo.y = lerpf(tp_pivo.y, pivo.y, 1.0 - exp(-12.0 * dt))
	var quer := tp_dist_alvo
	if carro: quer = maxf(TP_CARRO, tp_dist_alvo) + absf(cars.driving.forward_speed()) * .06
	quer = lerpf(quer, minf(TP_DIST_MIRA, quer), smoothstep(0.0, 1.0, tp_mirando))
	tp_dist = quer if snap else lerpf(tp_dist, quer, 1.0 - exp(-8.0 * dt))
	var base := _tp_base()
	var fora: Array[RID] = []
	if carro: fora.append(cars.driving.get_rid())
	var ombro := base.x * (0.0 if carro or not sim.player.alive else lerpf(TP_OMBRO, .55, tp_mirando))
	var origem := tp_pivo + ombro * _livre(tp_pivo, ombro, fora)
	var livre := tp_dist * _livre(origem, base.z * tp_dist, fora)
	tp_braco = livre if snap or livre < tp_braco else lerpf(tp_braco, livre, 1.0 - exp(-6.0 * dt))
	camera.global_transform = Transform3D(base, origem + base.z * tp_braco)
	camera.fov = lerpf(TP_FOV, TP_FOV_MIRA, smoothstep(0.0, 1.0, tp_mirando))
	focus = Vector3(tp_pivo.x, chao_y, tp_pivo.z)   # de onde o modo deus e a vista de cima partem
	_misturar_vista(dt, snap)

## Quanto (0..1) do caminho de `de` a `de + ate` uma bola do tamanho da câmera anda sem bater em nada.
func _livre(de: Vector3, ate: Vector3, fora: Array[RID]) -> float:
	if ate.length_squared() < .0001: return 1.0
	var q := PhysicsShapeQueryParameters3D.new()
	var bola := SphereShape3D.new()
	bola.radius = TP_RAIO
	q.shape = bola
	q.transform = Transform3D(Basis.IDENTITY, de)
	q.motion = ate
	q.collision_mask = 1 | world.camada_mapa
	q.exclude = fora
	return get_world_3d().direct_space_state.cast_motion(q)[0]

func _misturar_vista(dt: float, snap: bool) -> void:
	if snap: troca_t = 1.0
	if troca_t >= 1.0: return
	troca_t = minf(1.0, troca_t + dt / TROCA_T)
	var k := smoothstep(0.0, 1.0, troca_t)
	camera.global_transform = troca_de.interpolate_with(camera.global_transform, k)
	camera.fov = lerpf(troca_fov, camera.fov, k)

## O ponto (no plano) sob o retículo: a primeira pessoa que o raio do meio da tela atravessa ou, sem ninguém, o que ele
## toca do mundo. Perto demais dele (o chão aos pés), vale a direção da câmera.
func _mira_tp() -> Vector2:
	var base := _tp_base()
	var frente := -base.z
	var h: Vector2 = sim.player.p
	var no_plano := Vector2(-sin(tp_yaw), -cos(tp_yaw))
	var de := camera.global_position if troca_t >= 1.0 else tp_pivo
	de += frente * maxf(0.0, (tp_pivo - de).dot(frente))   # o que está entre a câmera e ele não conta
	var ate := de + frente * MIRA_LONGE
	var q := PhysicsRayQueryParameters3D.create(de, ate, 1 | world.camada_mapa)
	if cars.driving: q.exclude = [cars.driving.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty(): ate = hit.position
	var a := Vector2(de.x, de.z)
	var b := Vector2(ate.x, ate.z)
	var alvo := b
	var melhor := 1.0
	for quem in sim.enemies + sim.civilians:
		if not quem.alive or quem.get("dormant", false): continue
		var t := Simulation.segment_circle(a, b, quem.p, .36)
		if t >= melhor: continue
		var y := lerpf(de.y, ate.y, t) - float(quem.get("z", 0.0))
		if y < -.1 or y > 1.95: continue
		melhor = t
		alvo = quem.p
	return alvo if (alvo - h).dot(no_plano) > 1.5 or (melhor < 1.0 and alvo.distance_to(h) > .3) else h + no_plano * 10.0

# ---------------------------------------------------------------- modo deus

## Liga ou desliga a câmera solta, das duas vistas. Ao ligar ela parte de cima do herói; ao desligar volta à vista em que
## estava, e a neblina, o alcance da câmera e a sombra voltam aos valores do jogo.
func alternar_deus() -> void:
	deus = not deus
	botao_vista.visible = not deus
	if deus:
		troca_t = 1.0
		camera.fov = CAMERA_FOV
		deus_foco = focus
		deus_dist = CAMERA_OFFSET.length() if terceira else (CAMERA_OFFSET * zoom * drive_pull).length()
		deus_alvo_dist = deus_dist
		deus_yaw = tp_yaw if terceira else 0.0
		deus_incl = rad_to_deg(atan2(CAMERA_OFFSET.y, CAMERA_OFFSET.z))
		return
	_lente()
	minimap.foco_livre = Vector2.INF
	minimap.alcance_livre = 0.0
	if terceira: _update_camera_tp(0.0, true)
	else: _update_camera(1.0, true)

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
	aim_marker.position = Vector3(aim.x, 1.15 + chao_y, aim.y)
	aim_marker.scale = Vector3.ONE * (1.0 + .7 * aim_kick)
	reticulo.visible = terceira and not deus and sim.state == "playing" and not cars.driving
	if reticulo.visible: reticulo.queue_redraw()
	aim_marker.visible = sim.state == "playing" and not deus and not terceira and (sim.player.aiming or sim.player.melee)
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
	sub.text = "PROTÓTIPO  ·  MAPA V3 (VOLUMETRIA)"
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
	reticulo = Control.new()
	reticulo.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	reticulo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticulo.draw.connect(_draw_reticulo)
	ui.add_child(reticulo)
	botao_vista = Button.new()
	botao_vista.focus_mode = Control.FOCUS_NONE   # espaço e enter são do jogo
	botao_vista.add_theme_font_override("font", FONT)
	botao_vista.add_theme_font_size_override("font_size", 24)
	botao_vista.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	botao_vista.offset_left = -254
	botao_vista.offset_right = -24
	botao_vista.offset_top = -132
	botao_vista.offset_bottom = -90
	for par in [["normal", "14161ab0"], ["hover", "2c3038e0"], ["pressed", "f6d98b"]]:
		var fundo := StyleBoxFlat.new()
		fundo.bg_color = Color(par[1])
		fundo.border_color = Color("f6d98b")
		fundo.set_border_width_all(2)
		fundo.set_corner_radius_all(4)
		botao_vista.add_theme_stylebox_override(par[0], fundo)
	botao_vista.add_theme_color_override("font_color", Color("f6d98b"))
	botao_vista.add_theme_color_override("font_pressed_color", Color("14161a"))
	botao_vista.button_down.connect(func(): fire_armed = false)   # o clique nele não é um soco
	botao_vista.pressed.connect(alternar_vista)
	ui.add_child(botao_vista)

func _draw_reticulo() -> void:
	var mirando: bool = sim.player.aiming
	var cor := Color("ffd23f") if mirando else Color(1, 1, 1, .8)
	var abre := 5.0 + 9.0 * aim_kick + (0.0 if mirando else 3.0)
	reticulo.draw_circle(Vector2.ZERO, 3.8, Color(0, 0, 0, .5))
	reticulo.draw_circle(Vector2.ZERO, 2.4, cor)
	if not mirando: return
	for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		reticulo.draw_line(d * (abre - 1.0), d * (abre + 9.0), Color(0, 0, 0, .5), 4.0)
		reticulo.draw_line(d * abre, d * (abre + 8.0), cor, 2.0)

func _update_ui(dt: float) -> void:
	var gun := sim.stats()
	var p: Dictionary = sim.player
	weapon_label.text = Simulation.KATANA.name if p.melee else gun.name
	botao_vista.text = "[V]  VISTA DE CIMA" if terceira else "[V]  TERCEIRA PESSOA"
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
	score_label.text = ("GANGUE %d/%d DE PÉ   ·   " % [alive, sim.enemies.size()] if sim.enemies.size() > 0 else "") + "CIVIS ATINGIDOS %d" % sim.civilians_killed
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
