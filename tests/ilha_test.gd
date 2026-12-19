extends SceneTree
## godot --headless --path . --script res://tests/ilha_test.gd
## A ilha (scripts/city/city_ilha.gd, etapa 3: o Centro): o layout monta (e quanto leva), as contagens, o início e os
## lugares em terra livre, quadras e prédios fora do asfalto, sólidos girados (colisão e linha de tiro), a grade de A* em janela
## em volta do herói (caminho a pé contornando um prédio, vazio fora da janela, janela refeita no teleporte, custo da montagem),
## e o carro de verdade (cena real) parado pela costa, pela serra e pelo bloqueio da ponte.
const Ilha = preload("res://scripts/city/city_ilha.gd")
const Plan = preload("res://scripts/city/city_plan.gd")
const LUGARES := ["start", "reta", "centro", "suburbio", "zona_norte", "periferia", "barra", "rural", "serra", "copacabana", "ponte"]
## O que um sólido da ilha pode ser agora: mar e serra (varredura), e o que o Centro põe.
const TIPOS_ILHA := ["mar", "mata", "building", "tree", "lamp", "bench", "fountain", "kiosk", "plataforma", "trem", "onibus"]
var city: Node3D
var frames := 0
var failures := 0
var checks := 0
var phase := "boot"
var car
var from := Vector2.ZERO
var boot_ms := 0

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond: failures += 1
	print(("ok: " if cond else "FALHOU: ") + what)

func _initialize() -> void:
	var m0 := OS.get_static_memory_usage()
	var t0 := Time.get_ticks_msec()
	var plano := Ilha.plano()
	var t1 := Time.get_ticks_msec()
	var layout := Ilha.build()
	var t2 := Time.get_ticks_msec()
	print("   malha (ruas e quadras) + vias: %d ms;  build() do layout (com o Centro, que sozinho levou %.0f ms): %d ms;  memória do layout +%d MB" % [t1 - t0, layout.centro.ms, t2 - t1, (OS.get_static_memory_usage() - m0) / 1048576])
	ok(t2 - t1 < 5000, "layout monta em %d ms (< 5 s)" % (t2 - t1))
	var tipos := {}
	for s in layout.solids: tipos[s.type] = int(tipos.get(s.type, 0)) + 1
	print("   ruas %d (linhas) · quadras %d · sólidos %s · polys %d · prismas %d · fitas %d · caixas de colisão %d · caixas desenhadas %d · carros %d · pedestres %d" % [plano.malha.ruas.size(),
		plano.malha.quadras.size(), tipos, layout.polys.size(), layout.prisms.size(), layout.ribbons.size(), layout.physics.size(), layout.boxes.size(), layout.cars.size(), layout.civilians.size()])
	print("   o Centro: ", layout.centro)
	ok(plano.malha.ruas.size() > 300 and plano.malha.quadras.size() > 300, "há ruas e quadras (%d, %d)" % [plano.malha.ruas.size(), plano.malha.quadras.size()])
	# ANTES: "só água e serra de sólidos; nenhum prédio, casa, gente ou gangue". Agora o Centro tem prédios, árvores, postes e gente; gangue e casas do mapa antigo seguem de fora.
	ok(layout.enemies.is_empty() and layout.houses.is_empty() and layout.solids.all(func(s): return s.type in TIPOS_ILHA), "sem gangue nem casas do mapa antigo; os sólidos são mar, serra e o que o Centro põe %s" % [TIPOS_ILHA])
	# ANTES: "seis carros parados". Agora seis nos lugares fixos e mais os do Centro (cada um é um VehicleBody3D: no máximo ~40 no bairro).
	var do_centro: int = layout.cars.size() - 6
	ok(do_centro >= 15 and do_centro <= 40, "seis carros dos lugares fixos e %d parados no Centro (entre 15 e 40)" % do_centro)
	var predios: Array = layout.solids.filter(func(s): return s.type == "building")
	var lotes: Array = predios.filter(func(s): return s.has("grupo"))
	var grupos := {}
	for s in lotes: grupos[s.grupo] = true
	ok(lotes.size() >= 120 and predios.size() == lotes.size() + 4, "%d prédios no Centro: %d lotes em %d quadras, o prédio da Central e a torre, o Paço e a estação das barcas" % [predios.size(), lotes.size(), grupos.size()])
	ok(lotes.all(func(s): return s.has("yaw") and s.h >= 12.0 and s.h <= 49.0), "todo lote é girado (yaw) e tem de 12 a 48 m")
	ok(layout.civilians.size() == 15, "15 pedestres nas calçadas do Centro (%d)" % layout.civilians.size())
	# Cada quadra tem bairro e direção unitária.
	ok(plano.malha.quadras.all(func(q): return q.id != "" and absf(q.dir.length() - 1.0) < .01), "toda quadra guarda o bairro e a direção local da malha")
	# As quadras não invadem as vias nem as ruas locais.
	var vias: Array = Plan.corredores(-.3)
	var invade_via := 0
	for q in plano.malha.quadras:
		var box := Plan._box(q.pts)
		var dentro := 0.0
		for c in vias:
			if (c.box as Rect2).intersects(box):
				for p in Geometry2D.intersect_polygons(q.pts, c.poly): dentro += Plan._area(p)
		if dentro > .5: invade_via += 1
	ok(invade_via == 0, "nenhuma quadra invade o asfalto das vias (%d de %d)" % [invade_via, plano.malha.quadras.size()])
	var ruas: Array = []   # o asfalto de cada rua, em pedaços de 16 pontos (o anel de contorno fecharia um furo)
	for r in plano.malha.ruas:
		var pts: PackedVector2Array = r.pts
		for i in range(0, pts.size() - 1, 15):
			for p in Geometry2D.offset_polyline(pts.slice(i, mini(i + 16, pts.size())), float(r.larg) * .5 - .4, Geometry2D.JOIN_SQUARE, Geometry2D.END_BUTT): ruas.append({"box": Plan._box(p), "poly": p})
	var invade_rua := 0
	for q in plano.malha.quadras:
		var box := Plan._box(q.pts)
		var dentro := 0.0
		for c in ruas:
			if (c.box as Rect2).intersects(box):
				for p in Geometry2D.intersect_polygons(q.pts, c.poly): dentro += Plan._area(p)
		if dentro > 1.0: invade_rua += 1
	ok(invade_rua == 0, "nenhuma quadra invade uma rua local (%d de %d)" % [invade_rua, plano.malha.quadras.size()])
	# Nenhum prédio do Centro sobre asfalto: o retângulo girado de cada um contra as vias e as ruas locais.
	var sobre := 0
	for s in predios:
		var poli := _poligono(s)
		var box := Plan._box(poli)
		var dentro := 0.0
		for c in vias + ruas:
			if (c.box as Rect2).intersects(box):
				for p in Geometry2D.intersect_polygons(poli, c.poly): dentro += Plan._area(p)
		if dentro > .5:
			sobre += 1
			print("   prédio sobre asfalto: centro ", _centro(s), " %.1f m2" % dentro)
	ok(sobre == 0, "nenhum dos %d prédios do Centro fica sobre asfalto (%d)" % [predios.size(), sobre])
	# O jogo de verdade: a cena carrega a ilha por padrão.
	var m1 := OS.get_static_memory_usage()
	var t3 := Time.get_ticks_msec()
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)
	boot_ms = Time.get_ticks_msec() - t3
	print("   cena inteira (sim + mundo + carros + HUD): %d ms;  memória +%d MB" % [boot_ms, (OS.get_static_memory_usage() - m1) / 1048576])
	ok(boot_ms < 5000, "a cena da ilha carrega em %d ms (< 5 s)" % boot_ms)

func _step(throttle: float, steer: float, handbrake := false) -> void:
	city.cars.update(1.0 / 60.0, throttle, steer, handbrake, false)
	city.sim.update(1.0 / 60.0, {})

## Entra no carro 0 já posto em p, virado para dir (Vector2), e solta o acelerador na fase seguinte.
func _prepare(p: Vector2, dir: Vector2) -> void:
	car = city.cars.cars[0]
	city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2 - dir.angle()), Vector3(p.x, .05, p.y)))
	car.sleeping = false   # um carro que dormiu encostado na costa não acorda só por ser teletransportado
	city.sim.player.p = p - dir * 2.5
	city.cars.refresh()
	if not city.sim.player.get("in_car", false):
		city.sim.player.p = p + Vector2(-dir.y, dir.x) * 1.4
		city.cars.toggle(city.sim.player.p)
	from = p

func _physics_process(_dt: float) -> bool:
	frames += 1
	var sim = city.sim
	var cars = city.cars
	var plano := Ilha.plano()
	match phase:
		"boot":
			if frames == 2: city.set_physics_process(false)
			if frames < 3: return false
			ok(sim.state == "playing", "simulação começa jogando")
			ok(sim.bounds.size == Plan.SIZE, "o mapa é a ilha: %.0f x %.0f m" % [sim.bounds.size.x, sim.bounds.size.y])
			ok(not sim.blocked(sim.player.p) and Geometry2D.is_point_in_polygon(sim.player.p, plano.ilha), "início do protagonista livre e em terra (%.0f, %.0f)" % [sim.player.p.x, sim.player.p.y])
			var maus := []
			for nome in LUGARES:
				var p := Ilha.spot(nome)
				if p == Vector2.ZERO or sim.blocked(p) or not Geometry2D.is_point_in_polygon(p, plano.ilha): maus.append(nome)
			ok(maus.is_empty(), "os %d lugares estão em terra livre %s" % [LUGARES.size(), "" if maus.is_empty() else str(maus)])
			var perto := {}
			for nome in LUGARES: perto[nome] = Ilha.dist_asfalto(Ilha.spot(nome))
			print("   distância de cada lugar à borda do asfalto (m, negativa = em cima): ", perto.keys().map(func(k): return "%s %.1f" % [k, perto[k]]))
			# O oráculo de caminho: uma grade só da janela em volta dos dois pontos, montada com o blocked() da simulação.
			var l := Ilha.lugar("zona_norte")
			var a: Vector2 = l.p
			var b: Vector2 = l.p + l.dir * 36.0
			ok(_caminho_a_pe(a, b), "caminho a pé de 36 m entre dois pontos de rua da Zona Norte (grade local de teste, o oráculo)")
			_janela(sim, l)
			_girados(sim)
			_desenho(sim)
			_bulevar(sim, plano)
			_gente(sim)
			var no_asfalto := 0
			for c in sim.layout.cars:
				if Ilha.dist_asfalto(Vector2(c.p[0], c.p[1])) < -.5: no_asfalto += 1
			ok(no_asfalto == sim.layout.cars.size(), "os pontos de carro estão sobre asfalto (%d/%d)" % [no_asfalto, sim.layout.cars.size()])
			ok(cars.cars.size() == sim.layout.cars.size(), "%d carros criados na cena (um VehicleBody3D cada)" % cars.cars.size())
			ok(sim.civilians.size() == 15 and city.guests.size() == 15, "15 pedestres na simulação e 15 visuais")
			var calcadas := 0
			for c in sim.civilians:
				for i in c.loop.size():
					var p0: Vector2 = c.loop[i]
					var p1: Vector2 = c.loop[(i + 1) % c.loop.size()]
					for k in 21:
						if sim.blocked(p0.lerp(p1, k / 20.0)): calcadas += 1
			ok(calcadas == 0, "as calçadas dos pedestres estão livres (%d pontos bloqueados)" % calcadas)
			var chaos: int = city.world.get_children().filter(func(n): return String(n.name).begins_with("Chao_")).size()
			var malhas: int = city.world.get_children().filter(func(n): return String(n.name).begins_with("Predios_")).size()
			print("   malhas de chão no mundo: %d pedaços; polígonos que não triangularam: %d; malhas de prédio (uma por quadra): %d" % [chaos, city.world.flat_falhas, malhas])
			ok(chaos > 100 and city.world.flat_falhas < 5, "o chão vem em pedaços (%d malhas), quase todo polígono triangulou (%d falhas)" % [chaos, city.world.flat_falhas])
			ok(malhas == _grupos(sim.layout) and malhas > 40, "os prédios vêm numa malha por quadra (%d malhas), não um nó por lote" % malhas)
			ok(city.world.find_child("Mar", false, false) != null, "o plano do mar existe")
			# A água e a serra viram sólidos de quem anda a pé.
			var costa: Vector2 = Plan.smooth(Plan.ILHA, true)[20]
			ok(sim.blocked(costa + (costa - Vector2(1500, 1000)).normalized() * 15.0), "15 m mar adentro é sólido (a pé)")
			var meio_serra := Vector2(900, 1200)
			ok(sim.blocked(meio_serra), "o miolo da serra é sólido (a pé)")
			var serra := Ilha.lugar("serra")
			ok(not sim.blocked(serra.p) and not sim.blocked(serra.p + Vector2(-serra.dir.y, serra.dir.x) * 4.0), "a faixa da Estrada da Serra (corte da serra) está livre a pé")
			# Carro 0 na Atlântica, de frente para o mar: a costa o segura.
			var atl: Dictionary = Ilha._na_via("AV. ATLANTICA", 300.0)
			var sul := Vector2(-atl.dir.y, atl.dir.x)
			if sul.y < 0.0: sul = -sul
			_prepare(atl.p, sul)
			ok(cars.driving == car and sim.player.in_car, "entrou no carro (Av. Atlântica)")
			phase = "costa"
			frames = 0
		"costa":
			_step(1.0, 0.0)
			if frames < 480: return false
			var p := Vector2(car.global_position.x, car.global_position.z)
			print("   costa: carro em (%.0f, %.0f), partiu de (%.0f, %.0f), velocidade %.1f m/s, y %.2f" % [p.x, p.y, from.x, from.y, car.linear_velocity.length(), car.global_position.y])
			ok(Geometry2D.is_point_in_polygon(p, plano.ilha) and car.global_position.y > -.3, "de frente para o mar a toda a velocidade, o carro fica em terra (andou %.0f m)" % p.distance_to(from))
			ok(p.distance_to(from) > 8.0, "e andou até a costa (não ficou preso na partida)")
			from = p
			phase = "re"
			frames = 0
		"re":
			_step(-1.0, 0.0)
			if frames < 120: return false
			var p := Vector2(car.global_position.x, car.global_position.z)
			ok(p.distance_to(from) > 3.0, "encostado no muro, a ré tira o carro dali (recuou %.1f m)" % p.distance_to(from))
			# Agora a serra: na Estrada da Serra, atravessado, contra o paredão do corte.
			var s := Ilha._na_via("ESTRADA DA SERRA", Ilha._comprimento(Ilha.plano().vias["ESTRADA DA SERRA"]) * .5 + 45.0)   # longe do carro parado do lugar "serra"
			var lado := Vector2(-s.dir.y, s.dir.x)
			_prepare(s.p, lado)
			phase = "serra"
			frames = 0
		"serra":
			_step(1.0, 0.0)
			if frames < 420: return false
			var p := Vector2(car.global_position.x, car.global_position.z)
			var dentro := plano_prismas_contem(p)
			print("   serra: carro em (%.0f, %.0f), partiu de (%.0f, %.0f)" % [p.x, p.y, from.x, from.y])
			ok(p.distance_to(from) > 4.0, "atravessado na Estrada da Serra, o carro anda até o paredão do corte (%.0f m)" % p.distance_to(from))
			ok(not dentro and p.distance_to(from) < 30.0, "e o paredão não o deixa entrar na serra (%.0f m do ponto de partida)" % p.distance_to(from))
			# A ponte: desde o pé dela, ao longo do eixo, até a barreira.
			var pt := Ilha.lugar("ponte")
			_prepare(pt.p, pt.dir)
			phase = "ponte"
			frames = 0
		"ponte":
			_step(1.0, 0.0)
			# Mantém o rumo do eixo da ponte (o volante só corrige o que a curva suave desvia).
			var eixo: PackedVector2Array = plano.vias["PONTE RIO-NITEROI"]
			var p := Vector2(car.global_position.x, car.global_position.z)
			var perto := 1
			for i in range(1, eixo.size() - 1):
				if eixo[i].distance_squared_to(p) < eixo[perto].distance_squared_to(p): perto = i
			var alvo := (eixo[mini(perto + 3, eixo.size() - 1)] - p).normalized()
			var fwd := Vector2(car.global_basis.z.x, car.global_basis.z.z).normalized()
			cars.update(1.0 / 60.0, 1.0, clampf(-fwd.cross(alvo) * 3.0, -1.0, 1.0), false, false)   # positivo vira à esquerda
			if frames < 1500: return false
			var fim: Vector2 = eixo[-1]
			var parado: bool = car.linear_velocity.length() < 3.0
			print("   ponte: carro em (%.0f, %.0f); fim da ponte em (%.0f, %.0f); a %.1f m dele; velocidade %.1f m/s; y %.2f" % [p.x, p.y, fim.x, fim.y, p.distance_to(fim), car.linear_velocity.length(), car.global_position.y])
			ok(car.global_position.y > -.3 and car.global_position.y < 1.0, "o carro atravessou a ponte no nível do chão, sem cair (y %.2f)" % car.global_position.y)
			ok(parado and p.distance_to(fim) < 8.0, "e a barreira o parou a %.1f m do fim da ponte" % p.distance_to(fim))
			print("\n%d verificações, %d falhas" % [checks, failures])
			quit(1 if failures else 0)
	return false

func plano_prismas_contem(p: Vector2) -> bool:
	for pr in city.sim.layout.prisms:
		if Geometry2D.is_point_in_polygon(p, pr.pts): return true
	return false

# ------------------------------------------------------------------------------ sólidos girados (oráculo próprio)
func _centro(s: Dictionary) -> Vector2:
	return Vector2(float(s.r[0]) + float(s.r[2]) * .5, float(s.r[1]) + float(s.r[3]) * .5)

## O retângulo do sólido (girado de yaw em torno do centro) como polígono, pela Basis do desenho: o oráculo não usa o código da sim.
func _poligono(s: Dictionary) -> PackedVector2Array:
	var c := _centro(s)
	var b := Basis(Vector3.UP, float(s.get("yaw", 0.0)))
	var hx := float(s.r[2]) * .5
	var hz := float(s.r[3]) * .5
	var out := PackedVector2Array()
	for k in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
		var w := b * Vector3(k.x, 0, k.y)
		out.append(c + Vector2(w.x, w.z))
	return out

## O ponto p está no sólido s? folga > 0 engorda o sólido, < 0 encolhe. Leva p ao referencial do sólido pela Basis inversa.
func _dentro(s: Dictionary, p: Vector2, folga: float) -> bool:
	var d := p - _centro(s)
	var l := Basis(Vector3.UP, float(s.get("yaw", 0.0))).inverse() * Vector3(d.x, 0, d.y)
	return absf(l.x) <= float(s.r[2]) * .5 + folga and absf(l.z) <= float(s.r[3]) * .5 + folga

func _grupos(layout: Dictionary) -> int:
	var g := {}
	for s in layout.solids:
		if s.type == "building" and s.has("grupo"): g[s.grupo] = true
	return g.size()

## Os lotes (prédios de quadra) a menos de raio do ponto.
func _lotes_perto(sim, centro: Vector2, raio: float) -> Array:
	return sim.layout.solids.filter(func(s): return s.type == "building" and s.has("grupo") and _centro(s).distance_to(centro) < raio)

## Linha de tiro e colisão contra os prédios girados.
func _girados(sim) -> void:
	var inicio: Vector2 = sim.player.p
	var lotes: Array = _lotes_perto(sim, inicio, 150.0)
	ok(lotes.size() > 40, "há prédios de sobra em volta do início (%d a menos de 150 m)" % lotes.size())
	ok(sim.giros.size() >= sim.layout.solids.filter(func(s): return s.has("yaw")).size() and sim.giros.size() > 150, "a simulação guarda %d caixas orientadas (sólidos com yaw)" % sim.giros.size())
	# O centro de todo lote é bloqueado; a calçada na frente e atrás (a 2 m da fachada) é livre (salvo poste ou árvore).
	var todos: Array = sim.layout.solids.filter(func(s): return s.type == "building" and s.has("grupo"))
	var dentro := 0
	var livres := 0
	var total := 0
	for s in todos:
		var c := _centro(s)
		if sim.blocked(c): dentro += 1
		var y := float(s.yaw)
		var fwd := Vector2(sin(y), cos(y))
		for lado in [-1.0, 1.0]:
			total += 1
			if not sim.blocked(c + fwd * lado * (float(s.r[3]) * .5 + 2.0)): livres += 1
	ok(dentro == todos.size(), "o centro de cada um dos %d lotes girados é bloqueado" % todos.size())
	ok(livres >= total * .93, "a calçada a 2 m da fachada, na frente e atrás de cada lote, é livre (%d de %d; o resto é poste ou árvore)" % [livres, total])
	# Contra um oráculo independente (Basis inversa), sobre pontos ao redor dos lotes perto do herói: bloqueado == dentro de algum sólido.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var vizinhos: Array = sim.layout.solids.filter(func(s): return not (s.type in ["mar", "mata"]) and _centro(s).distance_to(inicio) < 200.0)
	var cajas: Array = vizinhos.map(func(t): return sim.solid_box(t))   # as envolventes, para só olhar o que está por perto
	var certos := 0
	var errados := 0
	var alinhada_erraria := 0
	for i in 900:
		var s: Dictionary = lotes[rng.randi() % lotes.size()]
		var folga := maxf(float(s.r[2]), float(s.r[3])) * .5 + 4.0
		var p := _centro(s) + Vector2(rng.randf_range(-folga, folga), rng.randf_range(-folga, folga))
		if sim.cars.any(func(car): return sim.in_car(car, p, .2)): continue   # os carros não estão em layout.solids
		var perto: Array = []
		for k in vizinhos.size():
			if (cajas[k] as Rect2).grow(.1).has_point(p): perto.append(vizinhos[k])
		var certo_dentro := perto.any(func(t): return _dentro(t, p, -.03))
		var certo_fora := not perto.any(func(t): return _dentro(t, p, .03))
		if not certo_dentro and not certo_fora: continue   # a menos de 3 cm de uma borda: não vale
		certos += 1
		if sim.blocked(p, .001) != certo_dentro: errados += 1
		var alinhada := perto.any(func(t): return Rect2(t.r[0], t.r[1], t.r[2], t.r[3]).has_point(p))   # o que o retângulo sem yaw diria
		if alinhada != certo_dentro: alinhada_erraria += 1
	ok(certos > 400 and errados == 0, "blocked() de pontos ao redor dos prédios girados bate com o oráculo em %d de %d pontos decisivos (a caixa sem yaw erraria %d deles)" % [certos - errados, certos, alinhada_erraria])
	ok(alinhada_erraria > 20, "o teste discrimina: a caixa alinhada, sem yaw, erraria em %d pontos" % alinhada_erraria)
	# Linha de tiro: atravessar um lote de frente para trás é barrado na fachada, a 3 m do início; ao longo da fachada, livre.
	var barrados := 0
	var exatos := 0
	var livres_ao_longo := 0
	var provados := 0
	for s in lotes:
		var c := _centro(s)
		var y := float(s.yaw)
		var fwd := Vector2(sin(y), cos(y))
		var rgt := Vector2(cos(y), -sin(y))
		var hd := float(s.r[3]) * .5
		var hw := float(s.r[2]) * .5
		var a := c - fwd * (hd + 3.0)
		var b := c + fwd * (hd + 3.0)
		if sim.blocked(a) or sim.blocked(b): continue
		provados += 1
		var t: float = sim.wall_hit(a, b)
		if t != INF and t < 1.0: barrados += 1
		if absf(t - 3.0 / (2.0 * hd + 6.0)) < .01: exatos += 1
		var r1 := c + fwd * (hd + 1.5) - rgt * (hw + 3.0)
		var r2 := c + fwd * (hd + 1.5) + rgt * (hw + 3.0)
		if sim.wall_hit(r1, r2) == INF: livres_ao_longo += 1
	ok(provados > 40 and barrados == provados, "a linha de tiro de frente para trás por um prédio girado é barrada em %d de %d lotes" % [barrados, provados])
	ok(exatos >= provados * .9, "e barrada na fachada girada, não na caixa alinhada: t = 3 m / comprimento em %d de %d (o resto bate num poste)" % [exatos, provados])
	ok(livres_ao_longo >= provados * .9, "a linha ao longo da fachada, a 1,5 m dela, passa livre em %d de %d lotes" % [livres_ao_longo, provados])
	# Segmentos soltos contra o mesmo oráculo (amostrando o segmento de 5 em 5 cm).
	var definidos := 0
	var divergentes := 0
	for i in 200:
		var s: Dictionary = lotes[rng.randi() % lotes.size()]
		var c := _centro(s)
		var a := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(4.0, 18.0)
		var b := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(4.0, 18.0)
		var caixa := Rect2(a, Vector2.ZERO).expand(b).grow(.2)
		var perto: Array = []
		for k in vizinhos.size():
			if float(vizinhos[k].h) >= 1.0 and (cajas[k] as Rect2).intersects(caixa): perto.append(vizinhos[k])
		var passos := ceili(a.distance_to(b) / .06)
		var bate := false
		var livre := true
		for k in passos + 1:
			var q := a.lerp(b, float(k) / passos)
			if perto.any(func(t): return _dentro(t, q, -.05)): bate = true
			if perto.any(func(t): return _dentro(t, q, .05)): livre = false
		if not bate and livre:
			definidos += 1
			if sim.wall_hit(a, b) != INF: divergentes += 1
		elif bate:
			definidos += 1
			if sim.wall_hit(a, b) == INF: divergentes += 1
	ok(definidos > 100 and divergentes == 0, "wall_hit() de segmentos soltos bate com o oráculo em %d de %d casos decisivos" % [definidos - divergentes, definidos])

## O desenho e a física dos carros respeitam o yaw, e a malha de uma quadra some quando um lote tapa o herói.
func _desenho(sim) -> void:
	var w = city.world
	var lotes: Array = _lotes_perto(sim, sim.player.p, 150.0)
	# Os quatro cantos de cada lote (pelo oráculo) são vértices da malha da quadra, ao centímetro.
	var checados := 0
	var faltam := 0
	var vertices := {}   # grupo -> {canto arredondado a 5 cm: true}
	for s in lotes.slice(0, 40):
		var g := String(s.grupo)
		if not vertices.has(g):
			var mi: MeshInstance3D = w.get_node_or_null("Predios_" + g)
			var d := {}
			if mi != null:
				for v: Vector3 in (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]: d[Vector2i((Vector2(v.x, v.z) * 20.0).round())] = true
			vertices[g] = d
		for c in _poligono(s):
			checados += 1
			var k := Vector2i((c * 20.0).round())
			var achou := false
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					if vertices[g].has(k + Vector2i(dx, dz)): achou = true
			if not achou: faltam += 1
	ok(checados > 100 and faltam == 0, "os cantos girados de %d lotes são vértices da malha da quadra (%d de %d faltando)" % [lotes.slice(0, 40).size(), faltam, checados])
	# A colisão dos carros: a caixa do lote na StaticBody3D "Solids" tem o mesmo giro.
	var formas: Array = w.get_node("Solids").get_children()
	var certas := 0
	var amostra: Array = lotes.slice(0, 30)
	for s in amostra:
		var c := _centro(s)
		for f: CollisionShape3D in formas:
			if absf(f.position.x - c.x) < .01 and absf(f.position.z - c.y) < .01 and absf((f.shape as BoxShape3D).size.y - float(s.h)) < .01:
				if f.transform.basis.is_equal_approx(Basis(Vector3.UP, float(s.yaw))): certas += 1
				break
	ok(certas == amostra.size(), "a caixa de colisão dos carros de cada um de %d lotes tem o giro do lote (%d)" % [amostra.size(), certas])
	# Os prédios soltos (a Central, a torre, o Paço, a estação) giram no desenho.
	var soltos := 0
	var girados_ok := 0
	for s in sim.layout.solids:
		if s.type != "building" or s.has("grupo"): continue
		soltos += 1
		var c := _centro(s)
		for b in w.buildings:
			if b.has("lots"): continue
			var m: MeshInstance3D = b.parts[0]
			if absf(m.position.x - c.x) < .01 and absf(m.position.z - c.y) < .01 and absf(m.position.y - float(s.h) * .5) < .01:
				if absf(angle_difference(m.rotation.y, float(s.yaw))) < .001: girados_ok += 1
				break
	ok(soltos == 4 and girados_ok == soltos, "os %d prédios soltos (Central, torre, Paço, estação) são desenhados girados (%d)" % [soltos, girados_ok])
	# Um lote entre a câmera e o herói: a malha da quadra vira fantasma (e só faz sombra); longe dele, volta.
	var entrada: Dictionary = {}
	for b in w.buildings:
		if b.has("lots") and (b.lots[0] as AABB).get_center().distance_to(Vector3(sim.player.p.x, 0, sim.player.p.y)) < 120.0: entrada = b
	var alvo: Vector3 = (entrada.lots[0] as AABB).get_center() * Vector3(1, 0, 1) + Vector3(0, .2, 0)
	w.see_through(alvo + Vector3(0, 60, 25), alvo)
	var some: bool = entrada.faded and entrada.ghost.visible and (entrada.parts[0] as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	w.see_through(alvo + Vector3(0, 60, 25), alvo + Vector3(300, 0, 300))
	var volta: bool = not entrada.faded and not entrada.ghost.visible and (entrada.parts[0] as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	ok(some and volta, "um lote entre a câmera e o herói esconde a malha da quadra (fantasma + sombra) e ela volta quando sai da frente")

## A Presidente Vargas em bulevar: canteiro com árvores só onde não cruza rua.
func _bulevar(sim, plano: Dictionary) -> void:
	var pv: PackedVector2Array = plano.vias["PRES. VARGAS"]
	var cruz: Array = sim.layout.centro.cruzamentos_pv
	var no_canteiro := 0
	var mais_perto := INF
	for s in sim.layout.solids:
		if s.type != "tree": continue
		var c := _centro(s)
		var d := INF
		for i in pv.size() - 1: d = minf(d, Geometry2D.get_closest_point_to_segment(c, pv[i], pv[i + 1]).distance_to(c))
		if d > 2.2: continue   # fora do canteiro (de 4 m)
		no_canteiro += 1
		for x: Vector2 in cruz: mais_perto = minf(mais_perto, x.distance_to(c))
	var tracejados: int = sim.layout.ribbons.filter(func(r): return absf(float(r.y) - .06) < .003 and r.dash and r.half < .1).size()
	print("   Presidente Vargas: %d árvores no canteiro, %d cruzamentos com ruas locais, a árvore mais perto de um cruzamento a %.1f m" % [no_canteiro, cruz.size(), mais_perto])
	ok(no_canteiro >= 25 and cruz.size() >= 8 and mais_perto >= 8.0, "o canteiro da Presidente Vargas tem %d árvores e abre nos %d cruzamentos (nenhuma árvore a menos de 8 m de um: %.1f m)" % [no_canteiro, cruz.size(), mais_perto])
	ok(tracejados >= 6, "as pistas têm o tracejado das faixas, em pedaços entre os cruzamentos (%d)" % tracejados)

## Os 15 pedestres andam pelas calçadas (acordados à força: fora da tela a simulação os deixa parados): cada um sai do lugar e
## nenhum fica preso (30 s de jogo, laços de 100 m a ~1,1 m/s).
func _gente(sim) -> void:
	var p0: Array = []
	var dormiam: Array = []
	for c in sim.civilians:
		dormiam.append(c.get("dormant", false))
		c.dormant = false
		p0.append(c.p)
	for i in 1800: sim.update(1.0 / 60.0, {})
	var parados := 0
	var menor := INF
	for i in sim.civilians.size():
		var c: Dictionary = sim.civilians[i]
		var d: float = (c.p as Vector2).distance_to(p0[i])
		menor = minf(menor, d)
		if d < 8.0: parados += 1
	ok(parados == 0, "depois de 30 s os 15 pedestres andaram pelas calçadas, nenhum preso (o que andou menos saiu %.0f m do lugar)" % menor)
	for i in sim.civilians.size(): sim.civilians[i].dormant = dormiam[i]

# ------------------------------------------------------------------------------------ a janela de A*
## A grade de A* é uma janela em volta do herói: tamanho, caminho contornando um prédio, vazio fora, janela refeita no teleporte,
## nada de refazer por quadro, e o custo de montar.
func _janela(sim, zn: Dictionary) -> void:
	var inicio: Vector2 = sim.player.p
	# ANTES: "a grade de A* do jogo está desligada na ilha: path() devolve vazio (9,4 milhões de células, ~835 MB)".
	ok(sim.janela and sim.layout.grade == "janela", "a ilha usa a grade de A* em janela (antes: desligada, path() sempre vazio)")
	var reg: Rect2i = sim.grid.region
	var cobre := Rect2(Vector2(reg.position) * sim.CELL, Vector2(reg.size) * sim.CELL)
	ok(reg.size == Vector2i(280, 280) and cobre.has_point(inicio) and absf(cobre.get_center().x - inicio.x) <= 1.0 and absf(cobre.get_center().y - inicio.y) <= 1.0, "a janela tem %d x %d células de %.1f m (%.0f m) e está centrada no herói" % [reg.size.x, reg.size.y, sim.CELL, sim.JANELA])
	# Entre dois pontos de calçada, de lados opostos de um prédio: a linha reta é barrada e o A* do jogo dá a volta.
	var achado := false
	for s in _lotes_perto(sim, inicio, 60.0):
		var c := _centro(s)
		var y := float(s.yaw)
		var fwd := Vector2(sin(y), cos(y))
		var hd := float(s.r[3]) * .5
		var a := c - fwd * (hd + 2.0)
		var b := c + fwd * (hd + 2.0)
		if sim.blocked(a) or sim.blocked(b) or sim.wall_hit(a, b, sim.RADIUS, true) == INF: continue
		var p: PackedVector2Array = sim.path(a, b)
		if p.is_empty(): continue
		var comp := 0.0
		var livre := true
		for i in p.size():
			if sim.blocked(p[i]): livre = false
			if i > 0:
				comp += p[i - 1].distance_to(p[i])
				if sim.wall_hit(p[i - 1], p[i], sim.RADIUS, true) != INF: livre = false
		achado = true
		print("   caminho a pé em volta de um prédio girado de %.0f x %.0f m: reta %.1f m, caminho %.1f m com %d pontos" % [s.r[2], s.r[3], a.distance_to(b), comp, p.size()])
		ok(livre and comp > a.distance_to(b) * 1.3 and p[p.size() - 1].distance_to(b) < 1.0, "caminho a pé pelo A* do jogo entre dois pontos de calçada do Centro, contornando o prédio (%.0f m para uma reta de %.0f m), sem tocar em nada" % [comp, a.distance_to(b)])
		break
	ok(achado, "há um prédio do Centro perto do herói com caminho a pé de um lado ao outro")
	# Fora da janela: vazio, sem erro e sem refazer a janela.
	var m0: int = sim.janela_montagens
	ok(sim.path(zn.p, zn.p + zn.dir * 36.0).is_empty() and sim.janela_montagens == m0, "path() com os dois pontos fora da janela (Zona Norte, com o herói no Centro) devolve vazio, sem refazer a janela")
	var borda: Vector2 = cobre.get_center() + Vector2(sim.JANELA * .5, 0)
	ok(sim.path(borda - Vector2(10, 0), borda + Vector2(10, 0)).is_empty() and sim.path(borda + Vector2(10, 0), borda + Vector2(30, 0)).is_empty(), "path() com um ponto na borda e outro fora da janela devolve vazio")
	# Teleporte: o herói salta para outro bairro e a janela vai atrás, na hora (dentro do próprio path()).
	sim.player.p = zn.p
	var m1: int = sim.janela_montagens
	var pz: PackedVector2Array = sim.path(zn.p, zn.p + zn.dir * 36.0)
	var reg2: Rect2i = sim.grid.region
	var cobre2 := Rect2(Vector2(reg2.position) * sim.CELL, Vector2(reg2.size) * sim.CELL)
	ok(sim.janela_montagens == m1 + 1 and cobre2.has_point(zn.p) and not cobre2.has_point(inicio) and pz.size() > 20, "teleportado para a Zona Norte, a janela é refeita na hora (%d -> %d montagens) e há caminho a pé lá (%d pontos)" % [m1, sim.janela_montagens, pz.size()])
	sim.player.p = inicio
	var volta := false
	for s in _lotes_perto(sim, inicio, 60.0):
		var c := _centro(s)
		var fwd := Vector2(sin(float(s.yaw)), cos(float(s.yaw)))
		var a := c - fwd * (float(s.r[3]) * .5 + 2.0)
		var b := c + fwd * (float(s.r[3]) * .5 + 2.0)
		if not sim.blocked(a) and not sim.blocked(b) and not (sim.path(a, b) as PackedVector2Array).is_empty():
			volta = true
			break
	ok(volta and sim.janela_montagens == m1 + 2, "de volta ao Centro a janela volta junto e o caminho existe de novo (%d montagens)" % sim.janela_montagens)
	# Nunca por quadro: parado (ou andando dentro da folga) nada é refeito; ao passar da folga, uma vez só.
	var m2: int = sim.janela_montagens
	for i in 180: sim.update(1.0 / 60.0, {})
	ok(sim.janela_montagens == m2, "180 ticks com o herói parado não refazem a janela")
	sim.player.p = sim.janela_centro + Vector2(sim.JANELA_FOLGA - 4.0, 0)
	for i in 5: sim.update(1.0 / 60.0, {})
	ok(sim.janela_montagens == m2, "a %.0f m do centro (dentro da folga de %.0f m) a janela fica como está" % [sim.JANELA_FOLGA - 4.0, sim.JANELA_FOLGA])
	sim.player.p = sim.janela_centro + Vector2(sim.JANELA_FOLGA + 4.0, 0)
	for i in 5: sim.update(1.0 / 60.0, {})
	ok(sim.janela_montagens == m2 + 1, "passando da folga, a janela é refeita uma vez só (%d -> %d, em 5 ticks)" % [m2, sim.janela_montagens])
	# Custo: 12 montagens alternando dois bairros (a primeira de cada par é a "fria"); o que vale é o pior caso por tick.
	var custos: Array = []
	for i in 12:
		sim.player.p = (zn.p if i % 2 == 0 else inicio) + Vector2(i, 0)
		sim._janela_em_dia()
		custos.append(sim.janela_us)
	custos.sort()
	print("   montagem da janela de %.0f m: %s us" % [sim.JANELA, str(custos)])
	ok(custos[6] < 8000, "montar a janela leva %.1f ms de mediana (pior %.1f ms), abaixo dos 8 ms: tudo num tick só, sem fatiar" % [custos[6] / 1000.0, custos[-1] / 1000.0])
	sim.player.p = inicio
	sim._janela_em_dia()

## Há caminho a pé de a a b? Uma grade só da janela em volta dos dois pontos, montada com o blocked() da simulação.
func _caminho_a_pe(a: Vector2, b: Vector2) -> bool:
	var sim = city.sim
	var g := AStarGrid2D.new()
	var lo := Vector2i(((a.min(b) - Vector2(30, 30)) / sim.CELL).floor())
	var hi := Vector2i(((a.max(b) + Vector2(30, 30)) / sim.CELL).ceil())
	g.region = Rect2i(lo, hi - lo)
	g.cell_size = Vector2.ONE * sim.CELL
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.update()
	for x in range(lo.x, hi.x):
		for z in range(lo.y, hi.y):
			if sim.blocked(Vector2(x, z) * sim.CELL, sim.RADIUS + .09): g.set_point_solid(Vector2i(x, z), true)
	var path := g.get_point_path(Vector2i((a / sim.CELL).round()), Vector2i((b / sim.CELL).round()))
	return path.size() > 20 and Vector2(path[path.size() - 1]).distance_to(b) < 1.0
