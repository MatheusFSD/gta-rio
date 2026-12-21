extends SceneTree
## godot --headless --fixed-fps 60 --path . --script res://tests/volumetria_test.gd   (~20 s)
## As edificações no jogo: desenho, física, simulação e câmera contam a mesma história. A geometria (invasões,
## sobreposição, terreno) é conferida por tests/volumetria_bake.gd.
const Sim = preload("res://scripts/city/city_sim.gd")
var city
var frames := 0
var falhas := 0
var car
var alvo_car := Vector2.ZERO
var dir_car := Vector2.ZERO
var v_max := 0.0

func _ok(nome: String, certo: bool, extra := "") -> void:
	if not certo: falhas += 1
	print("%s %s %s" % ["ok   " if certo else "FALHA", nome, extra])

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 20: _estaticos()
	if frames == 24: _camera()
	if frames == 40: _camera_fim()
	if frames == 45: _lancar()
	if frames > 45:
		var v: float = car.linear_velocity.length()
		v_max = maxf(v_max, v)
		if frames < 75: car.linear_velocity = Vector3(dir_car.x * 14.0, car.linear_velocity.y, dir_car.y * 14.0)
	if frames == 230:
		var p := Vector2(car.global_position.x, car.global_position.z)
		_ok("carro a 50 km/h para na parede", (p - alvo_car).dot(dir_car) < -.5 and car.global_position.y > city.world.chao(99, p) - 1.0, "parou a %.1f m do muro (centro do carro), v máx %.1f m/s" % [-(p - alvo_car).dot(dir_car), v_max])
		print("volumetria_test: %d falhas" % falhas)
		quit(falhas)
	return false

func _estaticos() -> void:
	var L: Dictionary = city.sim.layout.edificacoes
	var sim = city.sim
	var space: PhysicsDirectSpaceState3D = city.world.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var solo: Array = L.partes.filter(func(p): return p.solo and float(p.h) > 2.2)
	var n := 400
	var dentro := 0
	var parede := 0
	var visao := 0
	var fisica := 0
	var chao := 0
	var fora := 0
	var colados := 0
	for k in n:
		var P: Dictionary = solo[rng.randi() % solo.size()]
		var q: PackedVector2Array = P.p
		var c := Vector2.ZERO
		for v in q: c += v / q.size()
		if sim.blocked(c): dentro += 1
		# Um segmento que atravessa a parte: visão e tiro param nela, e a física diz o mesmo à mesma altura.
		var m := (q[0] + q[1]) * .5
		var nrm := (P.n as PackedVector2Array)[0]
		var a := m + nrm * 1.0
		if sim.blocked(a, .02):   # lado interno (corte entre partes, ou parede colada na vizinha): não há fachada aqui
			colados += 1
			continue
		if sim.wall_hit(a, c) <= 1.0: visao += 1
		else: print("  não parou: ", a, " ", c, " ", P)
		if sim.blocked(m + nrm * .2): parede += 1
		if not sim.no_convexo(P, m + nrm * .5, .35): fora += 1
		var y: float = P.y0 + 1.6
		var r := PhysicsRayQueryParameters3D.create(Vector3(a.x, y + .0, a.y), Vector3(c.x, y, c.y), 1)
		r.hit_from_inside = true
		if not space.intersect_ray(r).is_empty(): fisica += 1
		# O raio do chão ignora o telhado: sai a altura do terreno, não a da laje.
		if city.world.chao(5000 + k, c) < float(P.y1) - 1.5: chao += 1
	_ok("o centro das edificações bloqueia o corpo", dentro == n, "%d/%d" % [dentro, n])
	_ok("a parede bloqueia a 0,2 m", parede == n - colados, "%d/%d" % [parede, n - colados])
	_ok("a 0,5 m da parede o corpo passa por ela", fora == n - colados, "%d/%d" % [fora, n - colados])
	_ok("visão e tiro param na parede", visao == n - colados, "%d/%d" % [visao, n - colados])
	_ok("a física tem a mesma parede", fisica == n - colados, "%d/%d (%d lados colados)" % [fisica, n - colados, colados])
	_ok("o raio do chão não pousa no telhado", chao == n - colados, "%d/%d" % [chao, n - colados])
	# Nenhuma via fica bloqueada: anda-se pelo meio de todas as ruas de superfície.
	var ctx: Dictionary = load("res://scripts/city/volumetria/volumetria.gd").contexto()
	var presos := 0
	var total := 0
	for v in ctx.vias:
		if not v.tunel.is_empty(): continue
		var pts: PackedVector2Array = v.pts
		for i in pts.size() - 1:
			var d := (pts[i + 1] - pts[i]).normalized()
			for t in maxi(1, int(pts[i].distance_to(pts[i + 1]) / 4.0)):
				for u in [-1.0, 0.0, 1.0]:
					var p := pts[i] + d * 4.0 * t + Vector2(-d.y, d.x) * float(u) * (float(v.ext) - .5)
					total += 1
					for o in sim.hash_poly.get(sim._cell(p), []):
						if sim.no_convexo(o, p, .35):
							presos += 1
							break
	_ok("ruas e calçadas livres para andar", presos == 0, "%d de %d pontos presos" % [presos, total])
	# Contornar uma quadra do Centro com o A*.
	var livres: Array = []
	for t in 4000:
		var p := Vector2(2440, 560) + Vector2(rng.randf_range(-40, 40), rng.randf_range(-40, 40))
		if not sim.blocked(p, .5): livres.append(p)
		if livres.size() > 80: break
	sim.player.p = livres[0]
	var achou := 0
	var tentou := 0
	for k in range(1, livres.size()):
		var b: Vector2 = livres[k]
		if b.distance_to(livres[0]) < 12.0 or b.distance_to(livres[0]) > 42.0: continue
		tentou += 1
		var c: PackedVector2Array = sim.path(livres[0], b)
		if c.size() > 1: achou += 1
	_ok("caminho entre pontos livres do Centro", achou > tentou * .6, "%d de %d; janela montada em %.1f ms" % [achou, tentou, sim.janela_us / 1000.0])

## O herói colado ao norte de um prédio alto: a edificação entre ele e a câmera tem de se recolher.
var predio := -1
func _camera() -> void:
	var sim = city.sim
	for P in city.sim.layout.edificacoes.partes:
		if not P.solo or float(P.h) < 25.0 or (P.bb as Rect2).get_center().distance_to(Vector2(2480, 600)) > 160.0: continue
		var bb: Rect2 = P.bb
		var p := Vector2(bb.get_center().x, bb.position.y - 1.2)
		if sim.blocked(p, .5): continue
		predio = int(P.id)
		sim.player.p = p
		city.world.alturas.erase(0)
		city.focus = Vector3(p.x, 2.0, p.y)
		break

func _camera_fim() -> void:
	var q: Array = city.world.oculto.get(predio, [0, 0.0])
	_ok("o prédio que tapa o herói se recolhe", predio >= 0 and float(q[1]) > .5, "prédio %d recolhido %.2f; %d recolhidos ao todo" % [predio, q[1], city.world.oculto.size()])

## Um carro lançado contra uma fachada, a partir do meio da rua dela.
func _lancar() -> void:
	var sim = city.sim
	for P in sim.layout.edificacoes.partes:
		if not P.solo or float(P.h) < 6.0 or (P.bb as Rect2).get_center().distance_to(Vector2(1960, 640)) > 260.0: continue
		var q: PackedVector2Array = P.p
		for i in q.size():
			var a := q[i]
			var b := q[(i + 1) % q.size()]
			if a.distance_to(b) < 8.0: continue
			var n: Vector2 = Vector2((b - a).y, -(b - a).x).normalized()
			var m := (a + b) * .5
			var o := m + n * 9.0
			if sim.blocked(o, 2.6) or sim.wall_hit(o, m + n * .6) < INF: continue
			alvo_car = m
			dir_car = -n
			car = city.cars.cars[1]
			var y: float = city.world.chao(77, o)
			city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2 - dir_car.angle()), Vector3(o.x, y + .5, o.y)))
			car.sleeping = false
			sim.player.p = o + dir_car.orthogonal() * 3.0
			return
