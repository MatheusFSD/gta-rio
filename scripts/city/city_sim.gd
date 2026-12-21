extends "res://scripts/core/simulation.gd"
## The Hard Boyled simulation, unchanged in its rules (movement, stamina, aim, guns, katana, enemy
## sight/reaction/patrol/chase, bullets, gore), running on the city instead of a level file.
## Additions for an open city: a navigation grid sized to the map, health for the protagonist,
## pedestrians walking their sidewalk loops, and panic that only spreads around the noise.
##
## Cost control (the map is ~25x the area the rules were written for):
##  - solids live in a spatial hash, so a collision or sight query looks at a handful of boxes, not all;
##  - whoever the game marks `dormant` (off screen, unaware) is skipped entirely: no move, no sight, no search;
##  - path searches are rationed: one per tick for the whole world, rarely repeated, never over MAX_PATH;
##  - no mapa grande a grade de A* não cobre o mapa: é uma janela de JANELA m em volta do herói (ver _janela_montar).
##
## Sólidos girados: um sólido do layout pode trazer "yaw" (radianos, como Basis(Vector3.UP, yaw) gira o desenho): o retângulo
## "r" girado em torno do próprio centro. Vira uma caixa orientada no formato das dos carros (c, half, right, fwd), e entra
## em blocked(), wall_hit(), surface_at() e na grade de A*; sólido sem "yaw" segue exatamente o caminho de sempre.
## Edificações: as partes convexas da volumetria (layout.edificacoes.partes: p, n, d = lados, normais para fora e as
## distâncias) que tocam o chão. Mesma grade espacial, mesmas consultas; as células de A* de cada uma são calculadas na
## primeira vez em que ela entra na janela.
## O mapa é o V3 (scripts/city/mapa3d: a planta V3 em 3D, com relevo, vias com greide, pontes e túneis).
const MapaV3 = preload("res://scripts/city/mapa3d/mapa_v3.gd")
const HP_MAX := 6
const HP_REGEN_DELAY := 6.0     # seconds without a hit before health starts coming back
const HP_REGEN_EVERY := 2.0     # one point every this many seconds after that
const PANIC_RADIUS := 24.0      # a shot only scares the people who can hear it
const PED_FLEE_SPEED := 3.6
const PED_FLEE_TIME := 8.0
const PED_ARRIVE := .3
const MAX_PATH := 45.0          # metres: an enemy farther than this from where it wants to go does not search
const REPATH_NEAR := 1.0        # seconds between searches for a chaser at the hero's side...
const REPATH_FAR := 2.5         # ...and for one this far or more
const REPATH_FAR_AT := 30.0
const HASH := 8.0               # spatial hash cell, metres
const HASH_PAD := 1.0           # each solid also registers this far around itself, so a body's radius never leaves its cell
const NO_RECTS: Array = []
const JANELA := 224.0           # m: o lado da grade de A* em volta do herói (mapa grande; layout "grade": "janela"). 256 m custava ~5,5 ms só no grid.update()
const JANELA_FOLGA := 56.0      # m: quanto o herói se afasta do centro da janela antes de ela ser refeita (sobram 56 m até a borda)
const MARGEM_GRADE := RADIUS + .09   # um sólido inchado disto enche as células de A* (o corpo cabe no centro da célula livre)
var noise_at := Vector2.ZERO
var searches := 0               # path searches started so far (for the tests and for profiling)
## The cars, as oriented boxes (CityCar.footprint(), updated in place by the car): they move, so they
## stay out of the navigation grid but stop bodies, sight and bullets like any wall. The car he drives
## does not hide him: whoever sees the car sees him, and shots at it reach him.
var cars: Array[Dictionary] = []
var hash_all := {}              # Vector2i -> Array[Rect2]: every solid
var hash_opaque := {}           # the same without what can be seen over
var hash_giro := {}             # Vector2i -> Array[Dictionary]: os sólidos com yaw (caixas orientadas), todos
var hash_giro_opaque := {}      # e os mesmos sem o que se vê por cima
var giros: Array[Dictionary] = []   # os sólidos com yaw, na ordem do layout
var hash_poly := {}             # Vector2i -> Array[Dictionary]: as partes convexas das edificações que tocam o chão
var janela := false             # a grade de A* é só uma janela em volta do herói
var janela_centro := Vector2.INF   # o centro da última janela montada
var janela_montagens := 0       # quantas vezes a janela foi montada (para os testes)
var janela_us := 0              # quanto levou a última montagem (microssegundos)

static func car_local(car: Dictionary, p: Vector2) -> Vector2:
	var d: Vector2 = p - car.c
	return Vector2(d.dot(car.right), d.dot(car.fwd))

static func in_car(car: Dictionary, p: Vector2, radius: float) -> bool:
	var l := car_local(car, p)
	var h: Vector2 = car.half
	return l.distance_squared_to(l.clamp(-h, h)) < radius * radius

static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / HASH), floori(p.y / HASH))

## item: o que fica na tabela (o próprio retângulo; para um sólido girado, a caixa orientada, e r é a envolvente dele).
func _bucket(table: Dictionary, r: Rect2, item: Variant = null) -> void:
	var g := r.grow(HASH_PAD)
	for x in range(floori(g.position.x / HASH), floori(g.end.x / HASH) + 1):
		for y in range(floori(g.position.y / HASH), floori(g.end.y / HASH) + 1):
			var key := Vector2i(x, y)
			if not table.has(key): table[key] = []
			table[key].append(r if item == null else item)

## A caixa orientada de um sólido com yaw: c, half, right e fwd como as dos carros (car_local e in_car servem), "bb" é a caixa
## alinhada aos eixos que a contém e "ret" as corridas de células de A* que ela enche (ver _corridas).
## Basis(Vector3.UP, yaw) leva o eixo x do desenho (a largura de r) a (cos, -sin) e o z (a profundidade) a (sin, cos) no plano (x, z).
static func orientado(r: Rect2, yaw: float) -> Dictionary:
	var o := {"c": r.get_center(), "half": r.size * .5, "right": Vector2(cos(yaw), -sin(yaw)), "fwd": Vector2(sin(yaw), cos(yaw)), "bb": LapaSimulation.solid_box({"r": [r.position.x, r.position.y, r.size.x, r.size.y], "yaw": yaw})}
	o["ret"] = _corridas(o)
	return o

## As células de A* (o centro da célula (x, z) fica em (x, z) * CELL) dentro da caixa inchada de MARGEM_GRADE, em retângulos de
## células [x, z, largura, altura]: uma corrida por linha, e linhas seguidas de mesma corrida viram um retângulo só.
static func _corridas(o: Dictionary) -> PackedInt32Array:
	var h: Vector2 = (o.half as Vector2) + Vector2.ONE * MARGEM_GRADE
	var bb: Rect2 = (o.bb as Rect2).grow(MARGEM_GRADE)
	var c: Vector2 = o.c
	var out := PackedInt32Array()
	var n := 0                # linhas da corrida aberta (0: nenhuma)
	var run_x0 := 0
	var run_x1 := 0
	var run_z := 0
	for z in range(ceili(bb.position.y / CELL), floori(bb.end.y / CELL) + 1):
		var dz := float(z) * CELL - c.y
		var lo := -INF
		var hi := INF
		var vazio := false
		for axis in 2:
			var a: Vector2 = o.right if axis == 0 else o.fwd
			var meio: float = h.x if axis == 0 else h.y
			var resto := a.y * dz   # a.x * (x - c.x) + resto fica em [-meio, meio]
			if absf(a.x) < .000001:
				if absf(resto) > meio: vazio = true
				continue
			var t0 := (-meio - resto) / a.x
			var t1 := (meio - resto) / a.x
			lo = maxf(lo, minf(t0, t1))
			hi = minf(hi, maxf(t0, t1))
		var x0 := ceili((c.x + lo) / CELL)
		var x1 := floori((c.x + hi) / CELL)
		if vazio or hi < lo or x1 < x0:
			if n > 0: out.append_array([run_x0, run_z, run_x1 - run_x0 + 1, n])
			n = 0
		elif n > 0 and x0 == run_x0 and x1 == run_x1:
			n += 1
		else:
			if n > 0: out.append_array([run_x0, run_z, run_x1 - run_x0 + 1, n])
			run_x0 = x0
			run_x1 = x1
			run_z = z
			n = 1
	if n > 0: out.append_array([run_x0, run_z, run_x1 - run_x0 + 1, n])
	return out

func blocked(p: Vector2, radius := RADIUS) -> bool:
	if not bounds.grow(-radius).has_point(p): return true
	var r2 := radius * radius
	var cell := _cell(p)
	for r in hash_all.get(cell, NO_RECTS):
		var q := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
		if p.distance_squared_to(q) < r2: return true
	for o in hash_giro.get(cell, NO_RECTS):
		if in_car(o, p, radius): return true
	for o in hash_poly.get(cell, NO_RECTS):
		if no_convexo(o, p, radius): return true
	for car in cars:
		if ((car.c as Vector2) - p).length_squared() > car.reach2: continue
		if in_car(car, p, radius): return true
	return false

func wall_hit(a: Vector2, b: Vector2, margin := 0.0, glass := false) -> float:
	var t := INF
	var table := hash_all if glass else hash_opaque
	var table_giro := hash_giro if glass else hash_giro_opaque
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE * margin
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE * margin
	for x in range(floori(lo.x / HASH), floori(hi.x / HASH) + 1):
		for y in range(floori(lo.y / HASH), floori(hi.y / HASH) + 1):
			var key := Vector2i(x, y)
			for r in table.get(key, NO_RECTS):
				t = minf(t, segment_box(a, b, r.grow(margin)))
			for o in table_giro.get(key, NO_RECTS):   # no referencial da caixa a linha é a mesma (t não muda) e a caixa fica alinhada
				var h: Vector2 = (o.half as Vector2) + Vector2.ONE * margin
				t = minf(t, segment_box(car_local(o, a), car_local(o, b), Rect2(-h, h * 2.0)))
			for o in hash_poly.get(key, NO_RECTS):
				var c := no_trecho(o, a, b - a, margin)
				if c.x <= c.y: t = minf(t, c.x)
	for car in cars:
		if car.driven and player.get("in_car", false): continue
		var near := Geometry2D.get_closest_point_to_segment(car.c, a, b)
		if near.distance_squared_to(car.c) > car.reach2: continue
		var h: Vector2 = car.half
		t = minf(t, segment_box(car_local(car, a), car_local(car, b), Rect2(-h - Vector2.ONE * margin, (h + Vector2.ONE * margin) * 2)))
	return t

## O corpo de raio r em p toca o convexo? Fora de um lado por mais que r: não. Senão, a distância exata aos lados (cantos).
static func no_convexo(o: Dictionary, p: Vector2, r: float) -> bool:
	if not (o.bb as Rect2).grow(r).has_point(p): return false
	var n: PackedVector2Array = o.n
	var d: PackedFloat32Array = o.d
	var fora := -INF
	for i in n.size():
		fora = maxf(fora, n[i].dot(p) - d[i])
		if fora >= r: return false
	if fora <= 0.0: return true
	var q: PackedVector2Array = o.p
	for i in q.size():
		if Geometry2D.get_closest_point_to_segment(p, q[i], q[(i + 1) % q.size()]).distance_squared_to(p) < r * r: return true
	return false

## O trecho [t0, t1] de a + v·t dentro do convexo inchado de folga (Cyrus-Beck); t0 > t1: não passa por ele.
static func no_trecho(o: Dictionary, a: Vector2, v: Vector2, folga: float) -> Vector2:
	var t0 := 0.0
	var t1 := 1.0
	var n: PackedVector2Array = o.n
	var d: PackedFloat32Array = o.d
	for i in n.size():
		var den := n[i].dot(v)
		var num := d[i] + folga - n[i].dot(a)
		if absf(den) < .000001:
			if num < 0.0: return Vector2(1, 0)
		elif den > 0.0: t1 = minf(t1, num / den)
		else: t0 = maxf(t0, num / den)
		if t0 > t1: return Vector2(1, 0)
	return Vector2(t0, t1)

func surface_at(p: Vector2) -> Dictionary:
	for car in cars:
		if in_car(car, p, .06): return {"surface": "metal"}
	for o in hash_giro.get(_cell(p), NO_RECTS):   # o buraco de bala usa "rect": para um sólido girado vai a caixa envolvente
		if in_car(o, p, .03): return {"surface": SURFACES.get(String(o.type), "stone"), "rect": o.bb, "h": float(o.h)}
	for o in hash_poly.get(_cell(p), NO_RECTS):
		if no_convexo(o, p, .05): return {"surface": "stone", "rect": o.bb, "h": float(o.h)}
	return super.surface_at(p)   # (pula os girados: ver Simulation.surface_at)

## A search across the whole map is a frame's worth of work: past MAX_PATH it is not started. No mapa grande, só há grade na
## janela do herói: fora dela (os dois pontos precisam estar dentro) o resultado é vazio, sem erro.
func path(a: Vector2, b: Vector2) -> PackedVector2Array:
	if a.distance_to(b) > MAX_PATH: return PackedVector2Array()
	_janela_em_dia()   # um teleporte do herói refaz a janela aqui mesmo, antes de procurar
	searches += 1
	return super.path(a, b)

func repath_delay(e: Dictionary) -> float:
	var far := clampf((e.p as Vector2).distance_to(player.p) / REPATH_FAR_AT, 0.0, 1.0)
	return lerpf(REPATH_NEAR, REPATH_FAR, far) + float(int(e.id) % 4) * .15   # staggered, so they do not queue up together

func load_level(index: int) -> void:
	level = index
	layout = MapaV3.layout()
	bounds = rect(layout.bounds)
	exit_rect = rect(layout.exit)
	solids.clear()
	opaque.clear()
	panes.clear()
	hash_all.clear()
	hash_opaque.clear()
	hash_giro.clear()
	hash_giro_opaque.clear()
	hash_poly.clear()
	giros.clear()
	for o in (layout.get("edificacoes", {}) as Dictionary).get("partes", []):
		if o.solo: _bucket(hash_poly, o.bb, o)
	for entry in layout.solids:
		var r := rect(entry.r)
		# Benches and the fountain stop a body but not a look over them.
		var sees_over := float(entry.h) < 1.0
		if entry.has("yaw"):
			var o := orientado(r, float(entry.yaw))
			o["type"] = String(entry.type)
			o["h"] = float(entry.h)
			giros.append(o)
			solids.append(o.bb)   # quem ainda lê `solids` (Rect2) vê a envolvente
			_bucket(hash_giro, o.bb, o)
			if not sees_over:
				opaque.append(o.bb)
				_bucket(hash_giro_opaque, o.bb, o)
			continue
		solids.append(r)
		_bucket(hash_all, r)
		if not sees_over:
			opaque.append(r)
			_bucket(hash_opaque, r)
	var grade: Variant = layout.get("grade", true)
	janela = grade is String and grade == "janela"
	janela_centro = Vector2.INF
	if not janela:   # (a janela é montada em reset(), que é onde o herói passa a existir)
		if grade: _build_grid()
		else: _sem_grade()
	attempt = 0
	reset(false)

## Sem grade de A*: grade e janela desligadas, só a região mínima, que deixa todo ponto fora dela: path() devolve vazio.
func _sem_grade() -> void:
	grid.region = Rect2i(0, 0, 2, 2)
	grid.update()

## AStarGrid over the whole map: each solid, grown by a body's radius, fills its cells.
func _build_grid() -> void:
	var lo := Vector2i(floori(bounds.position.x / CELL) - 1, floori(bounds.position.y / CELL) - 1)
	var hi := Vector2i(ceili(bounds.end.x / CELL) + 1, ceili(bounds.end.y / CELL) + 1)
	grid.region = Rect2i(lo, hi - lo)
	grid.update()
	var inside := bounds.grow(-MARGEM_GRADE)
	for x in range(lo.x, hi.x):
		for z in range(lo.y, hi.y):
			if not inside.has_point(Vector2(x, z) * CELL): grid.set_point_solid(Vector2i(x, z), true)
	for r in solids:
		_encher(r.grow(MARGEM_GRADE))
	for o in giros: _encher_giro(o)

## As células cujo centro cai em g (a caixa de um sólido já inchada) viram sólidas.
func _encher(g: Rect2) -> void:
	var a := Vector2i(ceili(g.position.x / CELL), ceili(g.position.y / CELL))
	var b := Vector2i(floori(g.end.x / CELL), floori(g.end.y / CELL))
	if b.x < a.x or b.y < a.y: return
	grid.fill_solid_region(Rect2i(a, b - a + Vector2i.ONE), true)

## As corridas de células de A* dentro de um convexo inchado de MARGEM_GRADE: uma por linha da grade.
static func _corridas_poly(o: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	var bb: Rect2 = (o.bb as Rect2).grow(MARGEM_GRADE)
	for z in range(ceili(bb.position.y / CELL), floori(bb.end.y / CELL) + 1):
		var c := no_trecho(o, Vector2(bb.position.x, z * CELL), Vector2(bb.size.x, 0), MARGEM_GRADE)
		if c.x > c.y: continue
		var x0 := ceili((bb.position.x + bb.size.x * c.x) / CELL)
		var x1 := floori((bb.position.x + bb.size.x * c.y) / CELL)
		if x1 >= x0: out.append_array([x0, z, x1 - x0 + 1, 1])
	return out

func _encher_giro(o: Dictionary) -> void:
	if not o.has("ret"): o["ret"] = _corridas_poly(o)
	var c: PackedInt32Array = o.ret
	for i in range(0, c.size(), 4): grid.fill_solid_region(Rect2i(c[i], c[i + 1], c[i + 2], c[i + 3]), true)

# ------------------------------------------------------------------------------------ a janela de A*
## No mapa de ~3 x 2 km uma grade de 0,8 m sobre o mapa todo seriam 9,4 milhões de células e ~835 MB (medido). A grade é só um quadrado de JANELA m em volta do herói, nas mesmas células de sempre (múltiplos de CELL), enchido
## a partir da grade espacial dos sólidos. Ela é refeita quando o herói passa de JANELA_FOLGA m do centro, e nunca por quadro:
## a pé são uns 30 s de caminhada entre duas montagens. path() com um ponto fora da janela devolve vazio.
## Quem está longe do herói não procura caminho: a gangue só procura a menos de MAX_PATH m do seu destino (que é o herói, ou o
## último lugar onde o viu) e a pé fora da tela fica dormente (city.gd, _update_activity); os pedestres andam em laços
## (_update_civilians), sem A*. Com folga de 56 m sobram 56 m de janela depois do herói: um bandido a 45 m do destino cabe nela.
func _janela_em_dia() -> void:
	if not janela: return
	var d: Vector2 = ((player.p as Vector2) - janela_centro).abs()
	if maxf(d.x, d.y) > JANELA_FOLGA: _janela_montar(player.p)

func _janela_montar(centro: Vector2) -> void:
	var t0 := Time.get_ticks_usec()
	var meia := ceili(JANELA / CELL * .5)
	var c := Vector2i((centro / CELL).round())
	var reg := Rect2i(c - Vector2i(meia, meia), Vector2i(meia, meia) * 2)
	grid.region = reg
	grid.update()
	janela_centro = Vector2(c) * CELL
	# O que fica fora do mapa é sólido: as quatro faixas das células cujo centro sai de bounds (menos a margem do corpo).
	var dentro := bounds.grow(-MARGEM_GRADE)
	var x_min := ceili(dentro.position.x / CELL)
	var x_max := ceili(dentro.end.x / CELL) - 1
	var z_min := ceili(dentro.position.y / CELL)
	var z_max := ceili(dentro.end.y / CELL) - 1
	if reg.position.x < x_min: grid.fill_solid_region(Rect2i(reg.position.x, reg.position.y, x_min - reg.position.x, reg.size.y), true)
	if reg.end.x > x_max + 1: grid.fill_solid_region(Rect2i(x_max + 1, reg.position.y, reg.end.x - x_max - 1, reg.size.y), true)
	if reg.position.y < z_min: grid.fill_solid_region(Rect2i(reg.position.x, reg.position.y, reg.size.x, z_min - reg.position.y), true)
	if reg.end.y > z_max + 1: grid.fill_solid_region(Rect2i(reg.position.x, z_max + 1, reg.size.x, reg.end.y - z_max - 1), true)
	# Os sólidos que tocam a janela, cada um uma vez: só vale na primeira célula da grade espacial (dentro da janela) em que ele aparece.
	var h0 := Vector2i(floori(float(reg.position.x) * CELL / HASH), floori(float(reg.position.y) * CELL / HASH))
	var h1 := Vector2i(floori(float(reg.end.x) * CELL / HASH), floori(float(reg.end.y) * CELL / HASH))
	for cx in range(h0.x, h1.x + 1):
		for cy in range(h0.y, h1.y + 1):
			var key := Vector2i(cx, cy)
			for r: Rect2 in hash_all.get(key, NO_RECTS):
				var g := r.grow(HASH_PAD)
				if maxi(floori(g.position.x / HASH), h0.x) == cx and maxi(floori(g.position.y / HASH), h0.y) == cy: _encher(r.grow(MARGEM_GRADE))
			for o: Dictionary in hash_giro.get(key, NO_RECTS):
				var g: Rect2 = (o.bb as Rect2).grow(HASH_PAD)
				if maxi(floori(g.position.x / HASH), h0.x) == cx and maxi(floori(g.position.y / HASH), h0.y) == cy: _encher_giro(o)
			for o: Dictionary in hash_poly.get(key, NO_RECTS):
				var g: Rect2 = (o.bb as Rect2).grow(HASH_PAD)
				if maxi(floori(g.position.x / HASH), h0.x) == cx and maxi(floori(g.position.y / HASH), h0.y) == cy: _encher_giro(o)
	janela_montagens += 1
	janela_us = Time.get_ticks_usec() - t0

func reset(play := true) -> void:
	super.reset(play)
	player.merge({"hp": HP_MAX, "hurt_t": 99.0, "regen_t": 0.0}, true)
	_janela_em_dia()   # o herói voltou ao início: a janela vai junto (a primeira vez, monta)
	for c in civilians:
		var entry: Dictionary = layout.civilians[c.id]
		var loop := PackedVector2Array()
		for q in entry.route: loop.append(point(q))
		c.merge({"loop": loop, "leg": int(entry.leg), "dir": int(entry.dir), "flee_t": 0.0, "speed": float(entry.get("speed", 1.1)),
			"model": String(entry.get("model", "guest_a")), "anim": "explore/Walk_Loop"}, true)
		var to: Vector2 = loop[c.leg] - c.p
		if to.length_squared() > .001: c.angle = to.angle()

func update(dt: float, input: Dictionary = {}) -> void:
	# Split here as the parent does, so health regenerates once per substep and not twice.
	if state == "playing" and dt > 1.0 / 60.0 + .00001:
		var count := ceili(dt * 60)
		for i in count: update(dt / count, input)
		return
	path_budget = 1
	_janela_em_dia()
	super.update(dt, input)
	if state != "playing" or not player.alive: return
	player.hurt_t += dt
	if player.hp < HP_MAX and player.hurt_t >= HP_REGEN_DELAY:
		player.regen_t += dt
		if player.regen_t >= HP_REGEN_EVERY:
			player.regen_t = 0.0
			player.hp += 1

## A hit takes a point of health; only the last one kills (Simulation.die keeps the death rules).
func die(direction := Vector2.ZERO, gun := "pistol") -> void:
	if state != "playing" or player.phasing or god: return
	if direction != Vector2.ZERO and int(player.hp) > 1:
		player.hp -= 1
		player.hurt_t = 0.0
		player.regen_t = 0.0
		events.append({"type": "hurt", "p": player.p, "direction": direction, "hp": player.hp})
		return
	player.hp = 0
	super.die(direction, gun)

func shoot(a: Dictionary, team: String, gun: Dictionary = ENEMY_GUN) -> void:
	noise_at = a.p
	super.shoot(a, team, gun)

func _startle(p: Vector2) -> void:
	noise_at = p
	super._startle(p)

## Only the calm pedestrians within earshot of the last shot run.
func panic() -> void:
	var any := false
	for c in civilians:
		if c.alive and c.state == "calm" and not c.get("dormant", false) and (c.p as Vector2).distance_to(noise_at) <= PANIC_RADIUS:
			_flee(c)
			any = true
	if any: events.append({"type": "panic"})

## Running away: along their own loop, in whichever direction leads away from the noise, for a while.
func _flee(c: Dictionary) -> void:
	if c.vip != "": return
	if c.state == "calm":
		var loop: PackedVector2Array = c.loop
		var ahead: Vector2 = loop[c.leg]
		var behind: Vector2 = loop[posmod(c.leg - c.dir, loop.size())]
		if behind.distance_to(noise_at) > ahead.distance_to(noise_at):
			c.leg = posmod(c.leg - c.dir, loop.size())
			c.dir = -c.dir
	c.state = "flee"
	c.alerted = true
	c.flee_t = PED_FLEE_TIME

func _update_civilians(dt: float) -> void:
	for c in civilians:
		# Off screen: standing still, thinking of nothing (the game sets this, and clears moving/velocity).
		if c.get("dormant", false): continue
		c.moving = false
		c.velocity = Vector2.ZERO
		if not c.alive:
			if c.state == "dead": c.death_age += dt
			continue
		var speed: float = c.speed
		if c.state == "flee":
			c.flee_t -= dt
			speed = PED_FLEE_SPEED
			if c.flee_t <= 0.0:
				c.state = "calm"
				c.alerted = false
		var loop: PackedVector2Array = c.loop
		var to: Vector2 = loop[c.leg] - c.p
		if to.length() < PED_ARRIVE:
			c.leg = posmod(c.leg + c.dir, loop.size())
			to = loop[c.leg] - c.p
		var old: Vector2 = c.p
		move(c, to.limit_length(speed * dt))
		c.velocity = (c.p - old) / maxf(dt, .000001)
		c.moving = old.distance_squared_to(c.p) > .000001
		if c.moving: c.angle = lerp_angle(c.angle, to.angle(), 1.0 - exp(-10.0 * dt))
		c.anim = ("explore/Jog_Fwd_Loop" if c.state == "flee" else "explore/Walk_Loop") if c.moving else "explore/Idle_Loop"
