extends SceneTree
## godot --headless --path . --script res://tests/city_test.gd
## Loads the real city scene and checks layout, navigation, pedestrians, shooting and health.
var city: Node3D
var frames := 0
var failures := 0
var checks := 0
var phase := "boot"
var ped_start: Array = []
var ped_woke := {}
const Layout = preload("res://scripts/city/city_layout.gd")
var phys_start := 0

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("FALHOU: ", what)
	else: print("ok: ", what)

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _process(_dt: float) -> bool:
	frames += 1
	var sim = city.sim
	match phase:
		"boot":
			if frames < 3: return false
			ok(sim.state == "playing", "simulação começa jogando")
			ok(not sim.blocked(sim.player.p), "início do protagonista livre")
			var bad := 0
			for e in sim.layout.enemies:
				for q in e.patrol:
					if sim.blocked(Vector2(q[0], q[1])):
						bad += 1
						print("   bloqueado: ", q)
			ok(bad == 0, "pontos de patrulha livres (%d bloqueados)" % bad)
			bad = 0
			for c in sim.civilians:
				for i in c.loop.size():
					var a: Vector2 = c.loop[i]
					var b: Vector2 = c.loop[(i + 1) % c.loop.size()]
					for s in 21:
						if sim.blocked(a.lerp(b, s / 20.0)): bad += 1
			ok(bad == 0, "calçadas dos pedestres livres (%d pontos bloqueados)" % bad)
			var near_goal: Vector2 = sim.nearest_free(sim.player.p + Vector2(30, -20))
			ok(sim.path(sim.player.p, near_goal).size() > 10, "caminho de 36 m pelas ruas")
			var boca: Vector2 = sim.enemies[3].p
			ok(sim.player.p.distance_to(boca) > sim.MAX_PATH and sim.path(sim.player.p, boca).is_empty(), "além de %.0f m ninguém procura caminho" % sim.MAX_PATH)
			ok(city.actors.size() == sim.enemies.size() + 1 and city.guests.size() == sim.civilians.size(), "um visual por ator (%d gangue, %d pedestres)" % [sim.enemies.size(), sim.civilians.size()])
			ok(city.world.buildings.size() > 20, "prédios construídos (%d)" % city.world.buildings.size())
			var lots: Array = sim.layout.get("houses", [])
			var houses: Array = lots.filter(func(h): return String(h.model).begins_with("casa_"))
			var shacks: Array = lots.filter(func(h): return String(h.model).begins_with("barraco_"))
			var brick: Array = lots.filter(func(h): return String(h.model).begins_with("casebre_"))
			var largos: Array = lots.filter(func(h): return h.model == "largo")
			var models := {}
			for h in houses: models[h.model] = true
			var bodies: int = city.world.find_children("*_casa", "MeshInstance3D", true, false).size()
			ok(houses.size() >= 100 and models.size() == 8 and bodies >= lots.size(), "subúrbio e Zona Sul: %d casas, %d modelos, %d corpos desenhados" % [houses.size(), models.size(), bodies])
			var favela_models := {}
			for h in shacks + brick: favela_models[h.model] = true
			ok(shacks.size() + brick.size() >= 120 and brick.size() > shacks.size() and favela_models.size() == 16 and largos.size() == 2,
				"favela: %d barracos e %d casebres de alvenaria, %d modelos diferentes, %d largos" % [shacks.size(), brick.size(), favela_models.size(), largos.size()])
			var plan: Dictionary = sim.layout.favela
			# Da rua mais perto até a bica de cada largo (pelo campo ou pelo beco).
			var reached := 0
			for l in largos:
				var target: Vector2 = Vector2(l.p[0], l.p[1]) + Vector2(-1.6, 0).rotated(-float(l.angle))
				var from := Vector2.INF
				for rua in plan.ruas:
					for q: Vector2 in rua.pts:
						if q.distance_to(target) < from.distance_to(target) and not sim.blocked(q): from = q
				if from.distance_to(target) < sim.MAX_PATH and not sim.path(from, target).is_empty(): reached += 1
			ok(reached == largos.size(), "largo da bica alcançável a partir da rua (%d/%d)" % [reached, largos.size()])
			# Cada beco, da boca (na beira do caminho de onde sai) até o fim, tem passagem.
			var open := 0
			for beco in plan.becos:
				var pts: PackedVector2Array = beco.pts
				var a: Vector2 = sim.nearest_free(pts[1])
				var b: Vector2 = sim.nearest_free(pts[pts.size() - 1])
				if a.distance_to(pts[1]) < .8 and b.distance_to(pts[pts.size() - 1]) < .8 and not sim.path(a, b).is_empty(): open += 1
			ok(open == plan.becos.size(), "becos com passagem de ponta a ponta (%d/%d)" % [open, plan.becos.size()])
			# Nada construído no leito das ruas (os carros parados ficam de fora: eles saem do lugar).
			var rects: Array = sim.layout.solids.map(func(e): return Rect2(e.r[0], e.r[1], e.r[2], e.r[3]).grow(sim.RADIUS))
			var in_road := 0
			var road_pts := 0
			for rua in plan.ruas:
				for q: Vector2 in rua.pts:
					if not Layout.FAVELA_RECT.grow(-1.0).has_point(q): continue
					road_pts += 1
					if rects.any(func(r: Rect2): return r.has_point(q)): in_road += 1
			ok(in_road == 0 and road_pts > 200, "ruas da favela desimpedidas (%d de %d pontos com sólido)" % [in_road, road_pts])
			ok(sim.layout.solids.filter(func(e): return e.type == "vala").size() > 50, "canal e valão viram sólidos baixos")
			# A linha do trem separa a cidade: por baixo de cada passarela se atravessa; longe dela, só dando a volta.
			var across := 0
			for x in Layout.PASSARELAS_TREM:
				var n: PackedVector2Array = sim.path(Vector2(x, Layout.TREM.x - 6.0), Vector2(x, Layout.TREM.y + 6.0))
				if not n.is_empty() and _length(n) < 45.0: across += 1
			ok(across == Layout.PASSARELAS_TREM.size(), "passarelas atravessam a linha do trem (%d/%d)" % [across, Layout.PASSARELAS_TREM.size()])
			var walled: PackedVector2Array = sim.path(Vector2(-110, Layout.TREM.x - 6.0), Vector2(-110, Layout.TREM.y + 6.0))
			ok(walled.is_empty() or _length(walled) > 60.0, "longe da passarela o muro do trem não deixa passar (%.0f m de volta)" % _length(walled))
			var avb := 0
			for x in Layout.PASSARELAS_AVB:
				if not sim.path(Vector2(x, Layout.AVB.x - 3.0), Vector2(x, Layout.AVB.y + 3.0)).is_empty(): avb += 1
			ok(avb == Layout.PASSARELAS_AVB.size(), "passarelas da Av. Brasil atravessam a mureta (%d/%d)" % [avb, Layout.PASSARELAS_AVB.size()])
			var decks: int = sim.layout.physics.size()
			ok(decks == Layout.VIADUTOS.size() * 5 + 5, "viadutos e ponte com tabuleiro, guarda-corpo e rampa para os carros (%d peças)" % decks)
			# As ruas curvas de Botafogo: nada construído no asfalto.
			var curvy := 0
			var curvy_hit := 0
			for line in sim.layout.lines:
				for q: Vector2 in line.pts:
					if not sim.bounds.grow(-1.0).has_point(q): continue
					curvy += 1
					if rects.any(func(r: Rect2): return r.has_point(q)): curvy_hit += 1
			ok(curvy > 300 and curvy_hit == 0, "ruas curvas de Botafogo desimpedidas (%d de %d pontos com sólido)" % [curvy_hit, curvy])
			var central: int = sim.layout.solids.filter(func(e): return e.type == "building" and Layout.CENTRAL.grow(1.0).encloses(Rect2(e.r[0], e.r[1], e.r[2], e.r[3]))).size()
			ok(central == 2 and sim.layout.solids.filter(func(e): return e.type == "onibus").size() > 4, "Central do Brasil (prédio e torre) e terminal de ônibus")
			var zones := {}
			for e in sim.layout.solids:
				if e.type == "building": zones[Layout.kind_mid(float(e.r[0]), float(e.r[1]))] = true
			ok(zones.has("centro") and zones.has("transicao"), "prédios no Centro e na transição")
			# Do meio-fio da calçada até o quintal da frente, passando pelo portão (e por nenhum outro lugar).
			var reach := 0
			for h in houses:
				var gate := float(Layout.house_specs()[h.model].gate)
				var c := cos(float(h.angle))
				var s := sin(float(h.angle))
				var centre := Vector2(h.p[0], h.p[1])
				var yard := centre + Vector2(gate * c + 4.1 * s, -gate * s + 4.1 * c)
				# Na rua em frente ao portão (se há um carro parado bem ali, logo ao lado dele).
				var street: Vector2 = sim.nearest_free(centre + Vector2(gate * c + 9.0 * s, -gate * s + 9.0 * c))
				if not sim.blocked(yard) and not sim.blocked(street) and not sim.path(street, yard).is_empty(): reach += 1
			ok(reach == houses.size(), "quintal alcançável pelo portão (%d/%d casas)" % [reach, houses.size()])
			ped_start = sim.civilians.map(func(c): return c.p)
			phys_start = Engine.get_physics_frames()
			phase = "walk"
			frames = 0
		"walk":
			# Quem acordou em algum momento (andou até a beira da tela e dormiu de novo) não conta como dormindo.
			for i in sim.civilians.size():
				if not sim.civilians[i].get("dormant", false): ped_woke[i] = true
			if Engine.get_physics_frames() - phys_start < 150: return false   # game time, not frames: headless draws faster than 60 Hz
			var awake := 0
			var walked := 0
			var dormant_moved := 0
			for i in sim.civilians.size():
				var c: Dictionary = sim.civilians[i]
				var d: float = (c.p as Vector2).distance_to(ped_start[i])
				if c.get("dormant", false):
					if d > .01 and not ped_woke.has(i): dormant_moved += 1
				else:
					awake += 1
					if d > 1.0: walked += 1
			ok(awake > 0 and walked == awake, "pedestres em tela andando (%d/%d)" % [walked, awake])
			ok(awake < sim.civilians.size() and dormant_moved == 0, "os %d fora da tela ficaram parados" % (sim.civilians.size() - awake))
			# Shoot the first street patroller from close range, through the real rules.
			var target: Dictionary = sim.enemies[7]
			sim.player.p = sim.nearest_free(target.p + Vector2(-3.0, 0.0))
			city.set_physics_process(false)   # the test drives the simulation itself
			phase = "shoot"
			frames = 0
		"shoot":
			var target: Dictionary = sim.enemies[7]
			sim.god = true
			sim.player.god = true
			sim.update(1.0 / 60.0, {"aim": target.p, "aiming": true, "attack": frames > 15})
			if not target.alive or frames > 120:
				ok(not target.alive, "pistola mata o patrulheiro em %d quadros" % frames)
				ok(sim.kills >= 1, "baixa contada")
				var fled: int = sim.civilians.filter(func(c): return c.state == "flee").size()
				print("   pedestres em fuga após o tiro: ", fled)
				sim.god = false
				sim.player.god = false
				var hp: int = sim.player.hp
				sim.die(Vector2.RIGHT, "pistol")
				ok(sim.player.alive and int(sim.player.hp) == hp - 1, "um tiro tira 1 de vida e não mata (%d -> %d)" % [hp, sim.player.hp])
				sim.player.hp = 1
				sim.die(Vector2.RIGHT, "pistol")
				ok(sim.state == "dead", "o último ponto de vida mata")
				phase = "respawn"
				frames = 0
		"respawn":
			if frames < 10: return false
			city.set_physics_process(true)
			city.respawn()
			ok(sim.state == "playing" and int(sim.player.hp) == sim.HP_MAX and sim.enemies.all(func(e): return e.alive), "renascer restaura vida e gangues")
			for i in 4: city.select_firearm(i)
			ok(sim.weapon == "rifle" and city.actors[0].weapon == "rifle", "troca de armas 1-4")
			print("\n%d verificações, %d falhas" % [checks, failures])
			quit(1 if failures else 0)
	return false

func _length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, pts.size()): total += pts[i].distance_to(pts[i - 1])
	return total
