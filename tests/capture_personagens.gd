extends SceneTree
## godot --path . --script res://tests/capture_personagens.gd  (com janela, ~30 s) -> .qa/gente_*.png
## Sem janela (--headless --fixed-fps 60) só confere, em poucos segundos.
## Os personagens novos em ação, pelas teclas de verdade: pessoas sorteadas, soco, tiro, katana, atropelamento, a troca
## para a terceira pessoa (V) e o modo deus saindo das duas vistas. Imprime conferências e salva uma imagem por cena.
const LIMITE := 75000   # ms: um erro no meio não deixa a janela aberta
var city
var sim
var passos: Array = []   # [espera em 1/60 s, o que fazer]
var espera := 90.0
var falhas := 0
var conferidas := 0
var retrato: Camera3D
var antes := {}
var nan_em := ""

func ok(cond: bool, o_que: String) -> void:
	conferidas += 1
	if not cond: falhas += 1
	print(("ok: " if cond else "FALHOU: ") + o_que)

func tecla(k: Key, aperta: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.pressed = aperta
	Input.parse_input_event(e)

func toque(k: Key) -> void:
	tecla(k, true)
	tecla(k, false)

func botao(b: MouseButton, aperta: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = aperta
	e.position = Vector2(root.size) * .5
	Input.parse_input_event(e)

func clicar(p: Vector2, aperta: bool) -> void:
	p = root.get_final_transform() * p   # sem janela a tela tem 64 x 64
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	Input.parse_input_event(m)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = aperta
	e.position = p
	e.global_position = p
	Input.parse_input_event(e)

func foto(nome: String) -> void:
	if DisplayServer.get_name() == "headless": return
	root.get_viewport().get_texture().get_image().save_png("res://.qa/gente_%s.png" % nome)

func frente() -> Vector2:
	return Vector2(-sin(city.tp_yaw), -cos(city.tp_yaw))

## Põe o pedestre i parado em p, de frente para o ângulo a.
func parado(i: int, p: Vector2, a: float) -> Dictionary:
	var c: Dictionary = sim.civilians[i]
	c.merge({"p": p, "loop": PackedVector2Array([p]), "leg": 0, "angle": a, "alive": true, "state": "calm", "down": 0.0, "rising": 0.0, "surra": 0.0, "speed": 0.0, "fuga": 0.0}, true)
	city._vestir(i)
	return c

## Gira a câmera até o meio da tela cair em p.
func apontar(p: Vector2) -> void:
	var cam := Vector2(city.camera.global_position.x, city.camera.global_position.z)
	city.tp_yaw = city._yaw_de((p - cam).angle())

## Tira do caminho quem estiver passando a menos de 14 m (a cena é só com quem ela põe).
func limpar_rua() -> void:
	for c in sim.civilians:
		if (c.p as Vector2).distance_to(sim.player.p) < 14.0 and c.alive: c.p = sim.player.p + Vector2(300, 300)

func invalido() -> String:
	if not city.camera.global_transform.is_finite(): return "câmera"
	for c in city.cars.cars:
		if not c.global_transform.is_finite(): return "carro %s" % c.name
	for v in city.actors + city.guests:
		if not v.centro().is_finite() or not v.global_transform.is_finite(): return "corpo de %s" % v.name
	return ""

func vivos_perto() -> int:
	return sim.civilians.filter(func(c): return c.alive and (c.p as Vector2).distance_to(sim.player.p) < 95.0).size()

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	city.prende_mouse = false
	root.add_child(city)
	var h := func() -> Vector2: return sim.player.p
	passos = [
		[60, func():
			ok(vivos_perto() == city.gente.QUANTOS, "%d pedestres em volta do herói" % vivos_perto())
			var presos: int = sim.civilians.filter(func(c): return sim.blocked(c.p, .2)).size()
			ok(presos == 0, "nenhum dentro de parede ou carro (%d)" % presos)
			var andam: int = sim.civilians.filter(func(c): return c.moving or c.get("dormant", false)).size()
			ok(andam >= city.gente.QUANTOS - 1, "andando ou dormindo fora da tela: %d" % andam)
			foto("1_cima")
			# Retrato: ele e seis pessoas em fila, com a câmera à altura do peito.
			for i in 6: parado(i, h.call() + Vector2(1.0 + i * .95, 0.0), PI / 2)
			sim.player.angle = PI / 2
			retrato = Camera3D.new()
			retrato.fov = 40.0
			root.add_child(retrato)
			retrato.global_position = Vector3(h.call().x + 2.8, city.chao_y + 1.3, h.call().y + 5.6)
			retrato.look_at(Vector3(h.call().x + 2.8, city.chao_y + .95, h.call().y))
			retrato.current = true],
		[40, func():
			foto("2_retrato")
			city.camera.current = true
			retrato.queue_free()
			for i in 6: sim.civilians[i].p = h.call() + Vector2(0, 60 + i * 4)
			toque(KEY_V)],
		[50, func():
			ok(city.terceira and city.camera.global_position.distance_to(city.actors[0].position) < 6.0, "V põe a câmera atrás dele (%.1f m)" % city.camera.global_position.distance_to(city.actors[0].position))
			antes.p = h.call()
			tecla(KEY_W, true)
			tecla(KEY_SHIFT, true)],
		[60, func():
			var andou: Vector2 = h.call() - antes.p
			ok(andou.dot(frente()) > 2.0 and absf(andou.normalized().dot(frente().orthogonal())) < .3, "W anda para onde a câmera olha (%.1f m)" % andou.length())
			foto("3_terceira")
			tecla(KEY_W, false)
			tecla(KEY_SHIFT, false)
			# Soco em alguém à frente.
			limpar_rua()
			antes.c = parado(0, h.call() + frente() * .95, (-frente()).angle())],
		[20, func(): botao(MOUSE_BUTTON_LEFT, true)],
		[5, func(): botao(MOUSE_BUTTON_LEFT, false)],
		[14, func():
			ok(antes.c.down > 0.0 and antes.c.alive, "o soco derruba e não mata")
			foto("4_soco")],
		[70, func():
			foto("5_caido")
			antes.y = city.guests[0].centro().y - city.chao_y
			ok(antes.y > -.1 and antes.y < .6, "corpo mole no chão (quadril a %.2f m)" % antes.y)],
		[190, func():
			ok(antes.c.alive and antes.c.down <= 0.0 and antes.c.rising <= 0.0, "ele se levanta")
			# Escopeta em alguém a 4 m, mirando com o retículo.
			limpar_rua()
			antes.c = parado(1, h.call() + frente() * 4.0 + frente().orthogonal() * 1.5, (-frente()).angle())
			antes.outro = parado(2, h.call() + frente() * 4.0 - frente().orthogonal() * 2.5, (-frente()).angle())
			toque(KEY_3)
			city.tp_incl = 6.0
			botao(MOUSE_BUTTON_RIGHT, true)],
		[30, func(): apontar(antes.c.p)],
		[10, func(): apontar(antes.c.p)],
		[10, func():
			ok(city.aim_position().distance_to(antes.c.p) < .05, "o retículo em cima dele aponta para ele")
			foto("6_mira")
			botao(MOUSE_BUTTON_LEFT, true)],
		[12, func():
			botao(MOUSE_BUTTON_LEFT, false)
			ok(not antes.c.alive and antes.outro.alive, "a bala vai aonde o retículo aponta, e só")
			ok(antes.c.gore != "", "a escopeta desmembra: %s" % antes.c.gore)
			ok(city.effects.gotas.size() > 0 or city.effects.manchas_usadas > 0, "gotas no ar %d, manchas %d" % [city.effects.gotas.size(), city.effects.manchas_usadas])
			foto("7_tiro")],
		[110, func():
			botao(MOUSE_BUTTON_RIGHT, false)
			foto("8_sangue")
			# Uma volta de tiros de fuzil para o corpo mole: ninguém voa nem afunda.
			for i in range(2, 6):
				parado(i, h.call() + frente().rotated(-.7 + .45 * i) * 5.0, 0.0)
				sim.kill_civilian(sim.civilians[i], frente().rotated(-.7 + .45 * i), "pistol")],
		[150, func():
			var pior := 0.0
			for i in range(2, 6):
				var c: Vector3 = city.guests[i].centro()
				if city.guests[i].body_parts.wounds.size() > 1: continue
				pior = maxf(pior, maxf(absf(c.y - city.chao_y - .15), Vector2(c.x, c.z).distance_to(sim.civilians[i].p) * .25))
			ok(pior < .8, "corpos assentados (pior desvio %.2f)" % pior)
			toque(KEY_V)],
		[50, func():
			ok(not city.terceira, "V volta à vista de cima")
			foto("9_cima_sangue")
			toque(KEY_F)],
		[40, func():
			# Na vista de cima ele se vira para o cursor: a vítima vai para lá.
			limpar_rua()
			var d: Vector2 = (city.aim_position() - h.call()).normalized()
			antes.c = parado(6, h.call() + d * 1.5, (-d).angle())
			botao(MOUSE_BUTTON_LEFT, true)],
		[8, func(): botao(MOUSE_BUTTON_LEFT, false)],
		[25, func():
			ok(not antes.c.alive and antes.c.gore != "", "katana: %s" % antes.c.gore)
			foto("10_katana")
			toque(KEY_F)
			# De carro, em terceira pessoa.
			var carro = city.cars.cars[0]
			sim.player.p = Vector2(carro.global_position.x, carro.global_position.z) + (carro.foot.right as Vector2) * 1.7
			toque(KEY_E)
			toque(KEY_V)],
		[50, func():
			ok(city.cars.driving != null and city.terceira, "no carro, em terceira pessoa")
			var pe: Dictionary = city.cars.driving.foot
			antes.c = parado(7, pe.c + pe.fwd * 22.0, 0.0)
			tecla(KEY_W, true)],
		[70, func(): foto("11_carro")],
		[60, func():
			tecla(KEY_W, false)
			ok(not antes.c.alive or antes.c.down > 0.0, "atropelado (vivo: %s, carro a %.0f km/h)" % [antes.c.alive, city.cars.driving.forward_speed() * 3.6])
			foto("12_atropelado")
			tecla(KEY_S, true)],
		[60, func():
			tecla(KEY_S, false)
			toque(KEY_TAB)],
		[20, func():
			city.deus_alvo_dist = 160.0],
		[50, func():
			ok(city.deus and city.camera.global_position.y > city.chao_y + 60.0, "Tab solta a câmera a partir da terceira pessoa")
			foto("13_deus")
			toque(KEY_V)
			toque(KEY_TAB)],
		[10, func():
			ok(not city.deus and city.terceira and city.camera.far > 1000.0, "e volta para a terceira pessoa")
			toque(KEY_V)],
		[50, func():
			toque(KEY_TAB)],
		[10, func():
			ok(city.deus, "Tab da vista de cima")
			toque(KEY_TAB)],
		[10, func():
			ok(not city.deus and not city.terceira and city.camera.far < 500.0, "e volta para a vista de cima")
			toque(KEY_E)],
		[30, func():
			ok(city.cars.driving == null, "desce do carro")
			# O botão do HUD: troca a vista, e o clique nele não é um soco.
			antes.swings = sim.player.swings
			clicar(city.botao_vista.get_global_rect().get_center(), true)],
		[8, func(): clicar(city.botao_vista.get_global_rect().get_center(), false)],
		[40, func():
			ok(city.terceira and sim.player.swings == antes.swings, "o botão do HUD troca a vista sem dar soco")
			sim.player.hp = 1
			sim.die(frente(), "shotgun")],
		[60, func():
			ok(sim.state == "dead" and city.camera.global_position.distance_to(city.actors[0].centro()) < 8.0, "ele morre em terceira pessoa e a câmera fica com o corpo")
			foto("14_morte")
			toque(KEY_ENTER)],
		[20, func():
			ok(sim.state == "playing" and city.terceira, "renasce na mesma vista")
			toque(KEY_V)],
		[40, func(): toque(KEY_BACKSPACE)],
		[30, func():
			ok(vivos_perto() == city.gente.QUANTOS and city.effects.manchas_usadas == 0 and Ragdoll.ativos.is_empty(), "renascer limpa o sangue e põe todos de pé")
			print("FPS %d" % Engine.get_frames_per_second())
			print("\n%d conferências, %d falhas" % [conferidas, falhas])
			quit(1 if falhas else 0)]]

func _process(dt: float) -> bool:
	sim = city.sim
	if Time.get_ticks_msec() > LIMITE:
		print("passou do tempo com %d cenas por fazer" % passos.size())
		quit(1)
		return true
	if nan_em.is_empty():
		nan_em = invalido()
		if nan_em != "": ok(false, "tudo com posição válida: %s (faltavam %d cenas)" % [nan_em, passos.size()])
		if nan_em != "":
			quit(1)
			return true
	if sim.state == "paused": sim.state = "playing"   # a janela sem foco pausa o jogo
	espera -= dt * 60.0
	if espera > 0.0 or passos.is_empty(): return false
	var p: Array = passos.pop_front()
	(p[1] as Callable).call()
	espera = float(passos[0][0]) if not passos.is_empty() else 0.0
	return false
