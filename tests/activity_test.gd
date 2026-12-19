extends SceneTree
## godot --headless --path . --script res://tests/activity_test.gd
## Off screen and unaware means doing nothing: pedestrians, gang and cars. Back on screen they resume
## cleanly. Path searches are rationed. Runs the real scene with its own physics process on.
const Layout = preload("res://scripts/city/city_layout.gd")
var city
var failures := 0
var checks := 0
var phase := "boot"
var start_tick := 0
var snap := {}
var woke := {}

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond: failures += 1
	print(("ok: " if cond else "FALHOU: ") + what)

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func ticks() -> int:
	return Engine.get_physics_frames() - start_tick

func wait(n: int) -> bool:
	return ticks() < n

func go(next: String) -> void:
	phase = next
	start_tick = Engine.get_physics_frames()

func positions(list: Array) -> Array:
	return list.map(func(d): return d.p)

func _process(_dt: float) -> bool:
	var sim = city.sim
	var cars = city.cars
	match phase:
		"boot":
			if wait(20): return false
			var dormant_peds: int = sim.civilians.filter(func(c): return c.get("dormant", false)).size()
			var frozen: int = cars.cars.filter(func(c): return c.freeze).size()
			var asleep: int = sim.enemies.filter(func(e): return e.get("dormant", false)).size()
			ok(dormant_peds > 0 and dormant_peds < sim.civilians.size(), "pedestres: %d dormindo, %d acordados" % [dormant_peds, sim.civilians.size() - dormant_peds])
			ok(frozen > 0 and frozen < cars.cars.size(), "carros: %d congelados, %d acordados" % [frozen, cars.cars.size() - frozen])
			ok(asleep > 0, "gangue: %d dormindo, %d acordados" % [asleep, sim.enemies.size() - asleep])
			ok(sim.civilians.filter(func(c): return c.get("dormant", false) and not city.guests[c.id].visible).size() == dormant_peds, "quem dorme fica invisível (sem animar nem desenhar)")
			snap = {"peds": positions(sim.civilians), "enemies": positions(sim.enemies), "cars": cars.cars.map(func(c): return c.global_position)}
			go("still")
		"still":
			# Quem acordou em algum momento (andou até a beira da tela e dormiu de novo) não conta como dormindo.
			for i in sim.civilians.size():
				if not sim.civilians[i].get("dormant", false): woke[i] = true
			if wait(120): return false
			var moved := 0
			for i in sim.civilians.size():
				if sim.civilians[i].get("dormant", false) and not woke.has(i) and (sim.civilians[i].p as Vector2).distance_to(snap.peds[i]) > .001: moved += 1
			ok(moved == 0, "pedestres dormindo não saíram do lugar em 2 s")
			moved = 0
			for i in sim.enemies.size():
				if sim.enemies[i].get("dormant", false) and (sim.enemies[i].p as Vector2).distance_to(snap.enemies[i]) > .001: moved += 1
			ok(moved == 0, "gangue dormindo não saiu do lugar")
			moved = 0
			for i in cars.cars.size():
				if cars.cars[i].freeze and cars.cars[i].global_position.distance_to(snap.cars[i]) > .001: moved += 1
			ok(moved == 0, "carros congelados não saíram do lugar")
			# Fly the view to the far corner: what was awake goes to sleep and the other way round.
			snap = {"awake_cars": cars.cars.filter(func(c): return not c.freeze), "awake_peds": sim.civilians.filter(func(c): return not c.get("dormant", false))}
			var there: Vector2 = Layout.spot("transicao")
			sim.player.p = sim.nearest_free(there)
			city.focus = Vector3(there.x, 0, there.y)
			go("moved")
		"moved":
			if wait(90): return false
			var still_awake: int = snap.awake_cars.filter(func(c): return not c.freeze).size()
			ok(still_awake == 0, "os carros de onde ele saiu congelaram (%d de %d seguem acordados)" % [still_awake, snap.awake_cars.size()])
			var peds_awake: int = snap.awake_peds.filter(func(c): return not c.get("dormant", false)).size()
			ok(peds_awake == 0, "os pedestres de onde ele saiu dormiram")
			var woke: Array = cars.cars.filter(func(c): return not c.freeze)
			ok(woke.size() > 0, "carros do novo lugar acordaram (%d)" % woke.size())
			var steady := 0
			for c in woke:
				if c.global_basis.y.y > .95 and c.global_position.y > -.1 and c.global_position.y < .3: steady += 1
			ok(steady == woke.size(), "ao acordar nenhum deu solavanco nem tombou (%d/%d firmes)" % [steady, woke.size()])
			var walking: int = sim.civilians.filter(func(c): return not c.get("dormant", false) and c.moving).size()
			ok(walking > 0, "pedestres do novo lugar voltaram a andar (%d)" % walking)
			# An alerted man keeps going off screen: he is not put to sleep.
			var e: Dictionary = sim.enemies[0]
			e.alerted = true
			e.memory = 3.0
			go("alerted")
		"alerted":
			if wait(12): return false
			ok(not sim.enemies[0].get("dormant", false), "gangue alertado não dorme mesmo fora da tela")
			# Path search ration: many chasers who all need a route in one tick start one search.
			var picked := 0
			for i in sim.enemies.size():
				var e: Dictionary = sim.enemies[i]
				e.dormant = false
				e.alive = true
				e.alerted = true
				e.memory = 3.0
				e.p = sim.nearest_free(Layout.spot("rua_a") + Vector2(0, i * 12.0))
				e.last_seen = Vector2(Layout.spot("rua_b").x, e.p.y)
				e.route = PackedVector2Array()
				e.repath = 0.0
				e.windup = 0.0
				if sim.wall_hit(e.p, e.last_seen, sim.RADIUS + .04, true) != INF: picked += 1
			ok(picked >= 3, "%d perseguidores precisam de rota através de quarteirões" % picked)
			city.set_physics_process(false)
			var before: int = sim.searches
			sim.update(1.0 / 60.0, {})
			ok(sim.searches - before == 1, "um tick, no máximo uma busca (%d)" % (sim.searches - before))
			var all_before: int = sim.searches
			for i in 180: sim.update(1.0 / 60.0, {})
			var spent: int = sim.searches - all_before
			print("   %d buscas em 3 s com %d perseguidores" % [spent, picked])
			ok(spent <= picked * 3, "em 3 s no máximo %d buscas, sem repetir a cada quadro" % (picked * 3))
			print("\n%d verificações, %d falhas" % [checks, failures])
			quit(1 if failures else 0)
	return false
