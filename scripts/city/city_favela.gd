extends RefCounted
## A favela da zona norte, como dados: ruas tortas (uma de asfalto gasto, o resto de barro), o canal
## de concreto com a calçada na beira, o valão que desce do morro, os becos e os barracos e casebres
## já modelados, colados uns nos outros ao longo de tudo isso.
##
## Nada aqui é quadriculado: as ruas são curvas suaves por pontos de controle (Catmull-Rom), os becos
## são passeios aleatórios que saem das ruas e terminam quando encontram outro caminho (ou morrem num
## beco sem saída), e as casas se encaixam primeiro de frente para os caminhos e depois no miolo que
## sobra. A colisão continua sendo de retângulos alinhados (CitySimulation): casas giram só uns graus
## em torno do eixo mais próximo, para a caixa de colisão não engordar.
##
## Coordenadas do traçado: metros a partir do canto noroeste da zona (u para leste, v para o sul).
const CityLayout = preload("res://scripts/city/city_layout.gd")

const PAD := .08            # folga de cada lado da casa (as latas e vasos do lote cabem nela)
const FRONT_PAD := .2       # e na frente (degrau, soleira)
const BECO_R := 1.0         # meia largura do beco: 2 m de passagem, acima do mínimo de 1,7 m da navegação
const ROW := 4.9            # uma fileira de casas: becos lado a lado ficam pelo menos isto afastados
const HASH := 6.0
const JITTER := .06         # radianos de desalinhamento das casas
const SHOULDER := .35       # acostamento de terra entre a rua e as casas
const WALL_T := .18         # muro de bloco dos quintais: espessura e altura
const WALL_H := 1.8

const ASFALTO := "asfalto"
const BARRO := "barro"
## As ruas. A primeira é a estrada de asfalto gasto que liga a rua de baixo (rua 1) à rua 3, as outras
## são de barro. Pontos fora da zona levam a rua para fora do mapa (morro acima, ou para o oeste).
const RUAS := [
	{"kind": ASFALTO, "w": 6.0, "pts": [[41, 77], [41, 68], [44, 61], [50, 54], [60, 50], [70, 52], [80, 48], [88, 40], [98, 37], [106, 38], [114, 41], [130, 46], [160, 50]]},
	{"kind": BARRO, "w": 4.6, "pts": [[60, 50], [57, 42], [52, 34], [54, 26], [50, 18], [46, 10], [48, 2], [46, -16]]},
	{"kind": BARRO, "w": 4.4, "pts": [[77, 77], [78, 68], [75, 62], [72, 55], [70, 52]]},
	{"kind": BARRO, "w": 4.4, "pts": [[45, 59], [36, 57], [28, 60], [19, 57], [11, 50], [6, 42], [4, 34], [1, 28], [-16, 26]]},
	{"kind": BARRO, "w": 4.0, "pts": [[88, 40], [90, 32], [95, 24], [93, 16], [97, 8], [95, -16]]},
	{"kind": BARRO, "w": 4.0, "pts": [[93, 16], [104, 18], [116, 22], [126, 20], [136, 26], [140, 36], [132, 46.3]]},
]
## O canal de concreto (2,2 m de água entre muretas), atravessando a favela de oeste para leste perto da
## rua de baixo, com uma calçada de 2,2 m do lado norte. Passa por baixo das ruas em manilhas.
const CANAL := [[-8, 63.5], [10, 64.2], [22, 63.8], [32, 64.2], [41, 63.5], [52, 64.2], [62, 63.8], [70, 64.2], [78, 64.5], [88, 62.5], [98, 59], [104, 57], [112, 57.5], [130, 60], [160, 61]]
const CANAL_R := 1.35       # meia largura com as muretas
const CALCADA_OFF := 2.5    # do eixo do canal ao eixo da calçada
const CALCADA_R := 1.1
## O valão: vala estreita que desce do morro até a estrada, sem calçada.
const VALAO := [[66, -16], [68, 6], [72, 16], [70, 26], [74, 36], [71, 49]]
const VALAO_R := .7
## Becos traçados à mão: o que leva ao largo da bica, ao lado do canal, e o da pinguela sobre o valão.
const BECOS := [
	[[84, 43.5], [84.5, 50], [83.6, 55], [84, 60.5]],
	[[52, 22], [60, 21], [66, 23], [72, 22], [80, 24], [87, 22], [93.5, 23]],
]
const CAMPINHO := [31.0, 23.0, 17.0, 10.0]   # u, v, largura, altura: o campo de terra
const LARGOS := [[27.4, 28.0], [87.6, 54.0]]

## A zona em coordenadas do mapa: a faixa norte do mapa (mais os 36 m acrescentados acima dela) até a
## rua 3, e acima do quarteirão do subúrbio do nordeste.
static func zone_rects() -> Array:
	return [CityLayout.FAVELA_RECT]

static func contains(p: Vector2, grow := 0.0) -> bool:
	for r: Rect2 in zone_rects():
		if r.grow(grow).has_point(p): return true
	return false

static func origin() -> Vector2:
	return CityLayout.FAVELA_RECT.position

## Gera a favela: põe sólidos, casas, carros e moradores nas listas do layout e devolve o traçado
## (para o desenho do chão em CityWorld e para os testes).
static func build(solids: Array, houses: Array, cars: Array, civilians: Array, rng: RandomNumberGenerator) -> Dictionary:
	var o := origin()
	var g := {"feats": [], "hash": {}, "rects": [], "houses": {}, "walls": []}
	var ruas: Array = []
	for spec in RUAS:
		var f := _feature(String(spec.kind), _smooth(spec.pts, o), float(spec.w) * .5 + SHOULDER, float(spec.w))
		ruas.append(f)
		_register(g, f)
	var canal_pts := _smooth(CANAL, o)
	var canal := _feature("canal", canal_pts, CANAL_R, CANAL_R * 2)
	var calcada := _feature("calcada", _offset(canal_pts, -CALCADA_OFF), CALCADA_R, CALCADA_R * 2)
	var valao := _feature("valao", _smooth(VALAO, o), VALAO_R, VALAO_R * 2)
	for f in [canal, calcada, valao]: _register(g, f)
	var hand: Array = []
	for pts in BECOS:
		var f := _feature("beco", _smooth(pts, o), BECO_R, BECO_R * 2)
		f["vala"] = true
		hand.append(f)
		_register(g, f)
	# A beira das ruas de asfalto (rua 1 embaixo, rua 3 a leste, rua 0 do subúrbio): meio-fio e frente das casas.
	var za: Rect2 = zone_rects()[0]
	var borda := _feature("borda", _linear([Vector2(za.position.x - 1, za.end.y), Vector2(za.end.x, za.end.y), Vector2(za.end.x, za.position.y - 1)]), SHOULDER, .35)
	_register(g, borda)
	var campinho := Rect2(o + Vector2(CAMPINHO[0], CAMPINHO[1]), Vector2(CAMPINHO[2], CAMPINHO[3]))
	g.rects.append(campinho)
	for at in LARGOS:
		g.rects.append(Rect2(o + Vector2(at[0], at[1]) - Vector2.ONE * CityLayout.FAVELA_LOT * .5, Vector2.ONE * CityLayout.FAVELA_LOT))
	# Becos: saem das ruas, da calçada do canal, da beira do asfalto e dos becos feitos à mão.
	var becos: Array = hand.duplicate()
	var sources: Array = []
	for f in ruas: sources.append_array([[f, 1], [f, -1]])
	sources.append_array([[calcada, -1], [borda, -1]])
	for f in hand: sources.append_array([[f, 1], [f, -1]])
	for src in sources:
		var f: Dictionary = src[0]
		var s := rng.randf_range(3.0, 9.0)
		while s < f.len - 3.0:
			var at := _at(f, s)
			if contains(at[0], -1.5):
				var out: Vector2 = Vector2(-at[1].y, at[1].x) * src[1]
				var b := _walk(g, f, at[0] + out * float(f.r), out.rotated(rng.randf_range(-.35, .35)), rng, rng.randf_range(10.0, 34.0))
				if not b.is_empty(): becos.append(b)
			s += rng.randf_range(7.0, 12.0)
	# Becos que saem de becos (dois níveis): é o que faz o labirinto.
	var k := hand.size()
	while k < becos.size():
		var parent: Dictionary = becos[k]
		k += 1
		if parent.get("depth", 0) >= 2 or parent.pts.size() < 5 or rng.randf() > .7: continue
		var i := rng.randi_range(2, parent.pts.size() - 3)
		var t: Vector2 = (parent.pts[i + 1] - parent.pts[i - 1]).normalized()
		var side := 1.0 if rng.randf() < .5 else -1.0
		var b := _walk(g, parent, parent.pts[i] + Vector2(-t.y, t.x) * side * BECO_R, Vector2(-t.y, t.x) * side, rng, rng.randf_range(8.0, 22.0))
		if not b.is_empty():
			b["depth"] = int(parent.get("depth", 0)) + 1
			becos.append(b)
	# Casas: primeiro de frente para cada caminho (ruas, beira do asfalto, calçada, becos), depois o miolo.
	var models := _model_bag()
	var lots: Array = []
	if not models.barraco.is_empty():
		for at in LARGOS:
			var c := o + Vector2(at[0], at[1])
			CityLayout.add_house("largo", c, [Vector2(0, 1), Vector2(1, 0), Vector2(-1, 0)][rng.randi() % 3], solids, houses)
		var fronts: Array = []
		for f in ruas: fronts.append_array([[f, 1], [f, -1]])
		fronts.append_array([[borda, -1], [calcada, -1]])
		for f in becos: fronts.append_array([[f, 1], [f, -1]])
		for front in fronts: _frontage(g, front[0], front[1], models, rng, lots)
		_fill(g, models, rng, lots)
		for lot in lots: CityLayout.add_house(lot.model, lot.c, lot.front, solids, houses)
		_wall_solids(g.walls, solids)
	# O canal e o valão são sólidos baixos: param gente e carro, mas não tapam a visão nem a bala.
	var cross: Array = ruas + hand
	_channel_solids(canal, cross, solids)
	_channel_solids(valao, cross, solids)
	var lamps := _lamps(ruas, solids, rng)
	_parked(ruas, cross, lamps, cars, rng)
	_dwellers(becos, calcada, civilians, rng)
	return {"zone": zone_rects(), "ruas": ruas, "canal": canal, "calcada": calcada, "valao": valao, "becos": becos, "borda": borda,
		"campinho": campinho, "cross": cross, "lots": lots.size(), "muros": g.walls}

# ------------------------------------------------------------------------------------------- traçado
static func _feature(kind: String, pts: PackedVector2Array, r: float, w: float) -> Dictionary:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()): cum.append(cum[i - 1] + pts[i].distance_to(pts[i - 1]))
	return {"kind": kind, "pts": pts, "r": r, "w": w, "cum": cum, "len": cum[cum.size() - 1]}

static func _smooth(raw: Array, o: Vector2, step := 1.5) -> PackedVector2Array:
	var p: Array = raw.map(func(q): return o + Vector2(q[0], q[1]))
	var out := PackedVector2Array()
	for i in p.size() - 1:
		var p0: Vector2 = p[maxi(i - 1, 0)]
		var p1: Vector2 = p[i]
		var p2: Vector2 = p[i + 1]
		var p3: Vector2 = p[mini(i + 2, p.size() - 1)]
		var n := maxi(1, ceili(p1.distance_to(p2) / step))
		for k in n: out.append(p1.cubic_interpolate(p2, p0, p3, float(k) / n))
	out.append(p.back())
	return out

static func _linear(p: Array, step := 1.5) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in p.size() - 1:
		var n := maxi(1, ceili((p[i] as Vector2).distance_to(p[i + 1]) / step))
		for k in n: out.append((p[i] as Vector2).lerp(p[i + 1], float(k) / n))
	out.append(p.back())
	return out

## Normal "à direita" de quem anda pelo caminho (no plano x, z: para o sul quando se anda para o leste).
static func normal_at(pts: PackedVector2Array, i: int) -> Vector2:
	var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
	return Vector2(-t.y, t.x)

static func _offset(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size(): out.append(pts[i] + normal_at(pts, i) * d)
	return out

## Ponto e tangente a s metros do começo do caminho.
static func _at(f: Dictionary, s: float) -> Array:
	var pts: PackedVector2Array = f.pts
	var cum: PackedFloat32Array = f.cum
	s = clampf(s, 0.0, f.len)
	var i := 0
	while i < cum.size() - 2 and cum[i + 1] < s: i += 1
	var seg := maxf(cum[i + 1] - cum[i], .0001)
	return [pts[i].lerp(pts[i + 1], (s - cum[i]) / seg), (pts[i + 1] - pts[i]).normalized()]

static func _register(g: Dictionary, f: Dictionary) -> void:
	g.feats.append(f)
	var pts: PackedVector2Array = f.pts
	for i in pts.size() - 1:
		var e := {"a": pts[i], "b": pts[i + 1], "r": float(f.r), "f": f}
		var lo: Vector2 = pts[i].min(pts[i + 1]) - Vector2.ONE * f.r
		var hi: Vector2 = pts[i].max(pts[i + 1]) + Vector2.ONE * f.r
		for x in range(floori(lo.x / HASH), floori(hi.x / HASH) + 1):
			for y in range(floori(lo.y / HASH), floori(hi.y / HASH) + 1):
				var key := Vector2i(x, y)
				if not g.hash.has(key): g.hash[key] = []
				g.hash[key].append(e)

static func _near(g: Dictionary, lo: Vector2, hi: Vector2) -> Array:
	var out: Array = []
	for x in range(floori(lo.x / HASH), floori(hi.x / HASH) + 1):
		for y in range(floori(lo.y / HASH), floori(hi.y / HASH) + 1):
			out.append_array(g.hash.get(Vector2i(x, y), []))
	return out

# --------------------------------------------------------------------------------------- geometria
static func _point_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

static func _seg_seg(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null: return 0.0
	return minf(minf(_point_seg(a, c, d), _point_seg(b, c, d)), minf(_point_seg(c, a, b), _point_seg(d, a, b)))

static func _rect_seg(r: Rect2, a: Vector2, b: Vector2) -> float:
	if r.has_point(a) or r.has_point(b): return 0.0
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var best := INF
	for k in 4:
		best = minf(best, _seg_seg(a, b, corners[k], corners[(k + 1) % 4]))
		if best == 0.0: return 0.0
	return best

static func _inside_zone(r: Rect2) -> bool:
	for p in [r.position, r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y)]:
		if not contains(p, .01): return false
	return true

## A caixa (já no mapa) não encosta em rua, canal, beco, largo, campo nem em outra casa.
static func _free(g: Dictionary, r: Rect2) -> bool:
	if _hits_house(g, r) or not _inside_zone(r): return false
	for q: Rect2 in g.rects:
		if q.intersects(r): return false
	var c := r.get_center()
	var half_diag := r.size.length() * .5
	for e in _near(g, r.position - Vector2.ONE * 3.5, r.end + Vector2.ONE * 3.5):
		var dc := _point_seg(c, e.a, e.b)   # recusa rápida: longe demais do centro, ou o centro já dentro
		if dc - half_diag >= e.r: continue
		if dc < e.r or _rect_seg(r, e.a, e.b) < e.r: return false
	return true

static func _hits_house(g: Dictionary, r: Rect2) -> bool:
	for x in range(floori(r.position.x / HASH), floori(r.end.x / HASH) + 1):
		for y in range(floori(r.position.y / HASH), floori(r.end.y / HASH) + 1):
			for q: Rect2 in g.houses.get(Vector2i(x, y), []):
				if q.intersects(r): return true
	return false

static func _claim(g: Dictionary, r: Rect2) -> void:
	for x in range(floori(r.position.x / HASH), floori(r.end.x / HASH) + 1):
		for y in range(floori(r.position.y / HASH), floori(r.end.y / HASH) + 1):
			var key := Vector2i(x, y)
			if not g.houses.has(key): g.houses[key] = []
			g.houses[key].append(r)

# -------------------------------------------------------------------------------------------- becos
## Um beco anda a passos de 2 m, virando um pouco a cada passo. Termina quando encosta noutro caminho
## (vira cruzamento), quando ia correr colado a outro sem deixar lugar para casa (beco sem saída), na
## beira da zona ou no comprimento sorteado. Becos curtos demais são descartados.
static func _walk(g: Dictionary, origin_f: Dictionary, start: Vector2, dir: Vector2, rng: RandomNumberGenerator, length: float) -> Dictionary:
	var pts := PackedVector2Array([start])
	var base := dir
	var p := start
	var travelled := 0.0
	var leave := 2.5   # sai da beira do caminho de origem; até se afastar dele, ele não conta
	var joined := false
	while travelled < length:
		# Trechos retos com uma dobra de vez em quando: casa enfileirada em beco reto fica colada na vizinha.
		if rng.randf() < .3: dir = (dir.rotated(rng.randf_range(-.5, .5)) + base * .3).normalized()
		var q := p + dir * 2.0
		if not contains(q, -BECO_R): break
		var stop := false
		for e in _near(g, p.min(q) - Vector2.ONE * 9.0, p.max(q) + Vector2.ONE * 9.0):
			if is_same(e.f, origin_f) and travelled < leave: continue
			var d := _seg_seg(p, q, e.a, e.b)
			if d < e.r + BECO_R - .2:
				joined = true
				break
			# O caminho de onde ele saiu fica para trás: só conta se o beco der a volta e encostar nele.
			if not is_same(e.f, origin_f) and travelled > leave and d < e.r + BECO_R + ROW:
				var toward: Vector2 = Geometry2D.get_closest_point_to_segment(q, e.a, e.b) - q
				if toward.length() > .01 and absf(dir.angle_to(toward)) > 1.0 and absf(dir.angle_to(toward)) < 2.0:   # correndo ao lado dele
					stop = true
					break
		if not joined:
			for r: Rect2 in g.rects:
				if _rect_seg(r, p, q) < BECO_R:
					joined = true
					break
		if stop: break
		pts.append(q)
		travelled += 2.0
		p = q
		if joined: break
	if travelled < leave + 3.0: return {}
	var f := _feature("beco", pts, BECO_R, BECO_R * 2)
	f["vala"] = rng.randf() < .55
	f["joined"] = joined
	_register(g, f)
	return f

# -------------------------------------------------------------------------------------------- casas
## Os modelos de favela por tipo; o casebre de alvenaria é a maioria, como nos morros de verdade.
static func _model_bag() -> Dictionary:
	return {"barraco": CityLayout.models_with_prefix("barraco_"), "casebre": CityLayout.models_with_prefix("casebre_"), "last": ""}

static func _pick(models: Dictionary, rng: RandomNumberGenerator, at: Vector2) -> String:
	# Mais barraco de madeira lá no alto (perto do morro), mais alvenaria perto do asfalto.
	var height := clampf((at.y - origin().y) / 72.0, 0.0, 1.0)
	var brick_share := lerpf(.7, .9, height)
	var used: Dictionary = models.get("used", {})
	for tries in 4:
		var pool: Array = models.casebre if (not models.casebre.is_empty() and rng.randf() < brick_share) else models.barraco
		# Dois sorteados, fica o que apareceu menos: assim todos os modelos aparecem, mesmo os largos,
		# que muitas vezes não cabem e cedem a vez a um menor.
		var m := String(pool[rng.randi() % pool.size()])
		var other := String(pool[rng.randi() % pool.size()])
		if int(used.get(other, 0)) < int(used.get(m, 0)): m = other
		if m != models.last:
			models.last = m
			return m
	return String(models.last)

## O retângulo que a casa ocupa no espaço do lote (frente em +y): o corpo, os sólidos extras (cerca) e a folga.
static func _pack_local(model: String) -> Rect2:
	var spec: Dictionary = CityLayout.house_specs()[model]
	var b: Array = spec.body
	var lo := Vector2(b[0], b[1])
	var hi := Vector2(b[2], b[3])
	for e in spec.get("solids", []):
		lo = lo.min(Vector2(e[0], e[1]))
		hi = hi.max(Vector2(e[2], e[3]))
	return Rect2(lo - Vector2(PAD, PAD), hi - lo + Vector2(PAD * 2, PAD + FRONT_PAD))

static func _axis(v: Vector2) -> Vector2:
	return Vector2(signf(v.x), 0) if absf(v.x) > absf(v.y) else Vector2(0, signf(v.y))

static func _corners(r: Rect2) -> Array:
	return [r.position, r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y)]

## Casas enfileiradas de um lado do caminho, de frente para ele, coladas umas nas outras (de vez em
## quando um vão: um quintalzinho, uma escada, uma laje vazia).
static func _frontage(g: Dictionary, f: Dictionary, side: float, models: Dictionary, rng: RandomNumberGenerator, lots: Array) -> void:
	var cursor := rng.randf_range(0.0, 1.5)
	var last_end := -1.0
	while cursor < f.len - 1.0:
		var at := _at(f, cursor + 2.0)
		var span := _front_house(g, f, side, cursor, _pick(models, rng, at[0]), models, rng, lots)
		if span.y < 0.0: span = _front_house(g, f, side, cursor, _small(models, rng), models, rng, lots)   # no vão, cabe um barraquinho
		if span.y >= 0.0:
			# O vão entre esta casa e a anterior vira quintal: um muro de bloco alinhado com as fachadas
			# (de vez em quando fica aberto, uma viela).
			var gap := span.x - last_end
			if last_end >= 0.0 and gap > .35 and gap < 6.0 and rng.randf() < .85: _wall(g, f, side, last_end, span.x)
			last_end = span.y
			var end := span.y
			cursor = end + (rng.randf_range(1.0, 2.4) if rng.randf() < .1 else 0.0)
		else:
			cursor += .7

## Uma casa a cursor metros do começo do caminho, de frente para ele; devolve onde ela começa e termina
## ao longo do caminho (ou -1, -1).
static func _front_house(g: Dictionary, f: Dictionary, side: float, cursor: float, model: String, models: Dictionary, rng: RandomNumberGenerator, lots: Array) -> Vector2:
	var probe := _at(f, cursor + 2.0)
	var out: Vector2 = Vector2(-probe[1].y, probe[1].x) * side
	var front := (-_axis(out)).rotated(rng.randf_range(-JITTER, JITTER))
	var local := CityLayout._turn(_pack_local(model), atan2(front.x, front.y), Vector2.ZERO)
	var t: Vector2 = probe[1]
	var ts := _corners(local).map(func(c): return (c as Vector2).dot(t))
	var width: float = ts.max() - ts.min()
	var s := cursor + width * .5
	if s > f.len: return Vector2(-1, -1)
	var at := _at(f, s)
	out = Vector2(-at[1].y, at[1].x) * side
	var ext: float = _corners(local).map(func(c): return (c as Vector2).dot(-out)).max()
	var c: Vector2 = at[0] + out * (float(f.r) + ext + .02)
	for push in 4:
		var r := Rect2(local.position + c, local.size)
		if _free(g, r):
			_claim(g, r)
			lots.append({"model": model, "c": c, "front": front})
			_count(models, model)
			return Vector2(s - width * .5, s + width * .5)
		c += out * .35
	return Vector2(-1, -1)

## Muro de bloco de 1,8 m de a até b metros do começo do caminho, na linha das fachadas.
static func _wall(g: Dictionary, f: Dictionary, side: float, a: float, b: float) -> void:
	var pts := PackedVector2Array()
	var n := maxi(1, ceili((b - a) / .8))
	for k in n + 1:
		var at := _at(f, lerpf(a, b, float(k) / n))
		var p: Vector2 = at[0] + Vector2(-at[1].y, at[1].x) * side * (float(f.r) + .3)
		if _blocks_way(g, f, p):   # a boca de um beco ou de outro caminho: o muro para ali
			if pts.size() > 1: g.walls.append(pts)
			pts = PackedVector2Array()
			continue
		pts.append(p)
	if pts.size() > 1: g.walls.append(pts)

static func _blocks_way(g: Dictionary, f: Dictionary, p: Vector2) -> bool:
	for e in _near(g, p - Vector2.ONE * 4.0, p + Vector2.ONE * 4.0):
		if not is_same(e.f, f) and _point_seg(p, e.a, e.b) < float(e.r) + .5: return true
	for r: Rect2 in g.rects:
		if r.grow(.5).has_point(p): return true
	return false

## Um dos modelos menores (dois barracos, quatro casebres estreitos), para os vãos onde a casa sorteada não cabe.
static func _small(models: Dictionary, rng: RandomNumberGenerator) -> String:
	if not models.has("small"):
		var by_area := func(a, b): return _pack_local(a).get_area() < _pack_local(b).get_area()
		var wood: Array = models.barraco.duplicate()
		var brick: Array = models.casebre.duplicate()
		wood.sort_custom(by_area)
		brick.sort_custom(by_area)
		models["small"] = wood.slice(0, 2) + brick.slice(0, 4) + brick.slice(0, 2)   # três de cada quatro de alvenaria
	return String(models.small[rng.randi() % models.small.size()])

## O miolo: o que sobrou entre as fileiras recebe mais casas, viradas para o caminho mais perto e
## empurradas na direção dele até encostar no vizinho (é isso que deixa tudo colado).
static func _fill(g: Dictionary, models: Dictionary, rng: RandomNumberGenerator, lots: Array) -> void:
	var spots: Array = []
	for z: Rect2 in zone_rects():
		var y := z.position.y + .6
		while y < z.end.y:
			var x := z.position.x + .6
			while x < z.end.x:
				spots.append(Vector2(x, y) + Vector2(rng.randf_range(-.4, .4), rng.randf_range(-.4, .4)))
				x += 1.2
			y += 1.2
	CityLayout._shuffle(spots, rng)
	for p: Vector2 in spots:
		# Nem a menor casa (3,4 m) caberia aqui: nem sorteia, nem procura caminho.
		if _hits_house(g, Rect2(p - Vector2.ONE * 1.0, Vector2.ONE * 2.0)) or not _free(g, Rect2(p - Vector2.ONE * 1.7, Vector2.ONE * 3.4)): continue
		var model := _pick(models, rng, p)
		var toward := Vector2.ZERO
		var best := 7.0
		for e in _near(g, p - Vector2.ONE * 7.0, p + Vector2.ONE * 7.0):
			var q := Geometry2D.get_closest_point_to_segment(p, e.a, e.b)
			var d := p.distance_to(q) - float(e.r)
			if d < best:
				best = d
				toward = q - p
		var axis: Vector2 = _axis(toward) if toward != Vector2.ZERO else [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)][rng.randi() % 4]
		# O sorteado e, se não couber, um dos menores.
		var tries: Array = [model]
		var small: Array = models.get("small", [])
		if small.is_empty():
			_small(models, rng)
			small = models.small
		tries.append(small[rng.randi() % small.size()])
		tries.append(small[rng.randi() % small.size()])
		var front := Vector2.ZERO
		var local := Rect2()
		var found := false
		var c := p
		for m: String in tries:
			front = axis.rotated(rng.randf_range(-JITTER, JITTER))
			local = CityLayout._turn(_pack_local(m), atan2(front.x, front.y), Vector2.ZERO)
			found = _free(g, Rect2(local.position + c, local.size))
			if found:
				model = m
				break
		if not found: continue
		var slide := 1.0 if rng.randf() < .5 else -1.0
		for dir: Vector2 in [axis, axis.orthogonal() * slide]:   # anda para a frente, depois de lado, enquanto couber
			for k in 8:
				var next := c + dir * .3
				if not _free(g, Rect2(local.position + next, local.size)): break
				c = next
		var r := Rect2(local.position + c, local.size)
		_claim(g, r)
		lots.append({"model": model, "c": c, "front": front})
		_count(models, model)

# ------------------------------------------------------------------------------------- canal, postes
## Um trecho do canal ou do valão cruza uma rua (ou a pinguela de um beco): ali ele passa por baixo.
static func crossing(f: Dictionary, i: int, cross: Array) -> bool:
	var m: Vector2 = (f.pts[i] + f.pts[i + 1]) * .5
	for c in cross:
		var pts: PackedVector2Array = c.pts
		for k in pts.size() - 1:
			if _point_seg(m, pts[k], pts[k + 1]) < float(c.r) + .4: return true
	return false

static func _channel_solids(f: Dictionary, cross: Array, solids: Array) -> void:
	var pts: PackedVector2Array = f.pts
	var half: float = f.r
	for i in pts.size() - 1:
		if crossing(f, i, cross): continue
		for k in 2:   # meio trecho por vez: a caixa do pedaço inclinado engorda menos
			var a := pts[i].lerp(pts[i + 1], k * .5)
			var b := pts[i].lerp(pts[i + 1], (k + 1) * .5)
			if not contains((a + b) * .5): continue
			var t := (b - a).normalized()
			var ext := Vector2(absf(t.x) * a.distance_to(b) * .5 + absf(t.y) * half, absf(t.y) * a.distance_to(b) * .5 + absf(t.x) * half)
			var c := (a + b) * .5
			CityLayout._solid(solids, Rect2(c - ext, ext * 2), .45, "vala")

## Postes ao longo das ruas, alternando os lados, longe dos cruzamentos.
static func _lamps(ruas: Array, solids: Array, rng: RandomNumberGenerator) -> Array:
	var placed: Array = []
	for f in ruas:
		var every := 17.0 if f.kind == ASFALTO else 24.0
		var s := rng.randf_range(4.0, 9.0)
		var side := 1.0
		while s < f.len - 3.0:
			var at := _at(f, s)
			var n := Vector2(-at[1].y, at[1].x) * side
			var p: Vector2 = at[0] + n * (float(f.r) - .12)
			if contains(p, -.5) and not _near_other(p, f, ruas, 2.0):
				var face := -_axis(n)
				CityLayout._solid(solids, Rect2(p - Vector2(.12, .12), Vector2(.24, .24)), 5.0, "lamp", "", {"facing": [face.x, face.y]})
				placed.append(p)
			s += every
			side = -side
	return placed

static func _near_other(p: Vector2, f: Dictionary, ruas: Array, margin: float) -> bool:
	for o in ruas:
		if is_same(o, f): continue
		var pts: PackedVector2Array = o.pts
		for k in pts.size() - 1:
			if _point_seg(p, pts[k], pts[k + 1]) < float(o.r) + margin: return true
	return false

## Carros parados na mão de direção, na estrada e um ou outro calhambeque nas ruas de barro.
static func _parked(ruas: Array, cross: Array, lamps: Array, cars: Array, rng: RandomNumberGenerator) -> void:
	for f in ruas:
		var asphalt: bool = f.kind == ASFALTO
		var s := rng.randf_range(6.0, 12.0)
		while s < f.len - 6.0:
			var at := _at(f, s)
			var t: Vector2 = at[1]
			var right := Vector2(-t.y, t.x)
			var p: Vector2 = at[0] + right * (float(f.w) * .5 - 1.05)
			var ok := contains(p, -2.5) and rng.randf() < (.45 if asphalt else .2)
			# Reta (o carro de 4,5 m não pode ficar atravessado numa curva), longe de cruzamento, poste e canal.
			var ahead: Array = _at(f, s + 2.5)
			var behind: Array = _at(f, s - 2.5)
			if ok and absf((ahead[1] as Vector2).angle_to(behind[1])) > .25: ok = false
			if ok and _near_other(p, f, ruas + cross, 4.0): ok = false
			for l: Vector2 in lamps:
				if ok and l.distance_to(p) < 3.6: ok = false
			if ok:
				var kind: String = (["wagon", "sedan", "hatch", "classic", "van", "taxi"] if asphalt else ["classic", "classic", "hatch", "truck"])[rng.randi() % (6 if asphalt else 4)]
				cars.append({"p": [p.x, p.y], "angle": t.angle(), "kind": kind, "paint": rng.randi() % 8})
				s += rng.randf_range(10.0, 20.0)
			else:
				s += 5.0

## Moradores indo e voltando por becos compridos e pela calçada do canal.
static func _dwellers(becos: Array, calcada: Dictionary, civilians: Array, rng: RandomNumberGenerator) -> void:
	var paths: Array = becos.filter(func(b): return b.len > 12.0)
	CityLayout._shuffle(paths, rng)
	paths = paths.slice(0, 9)
	paths.append(calcada)
	for f in paths:
		var a: float = 5.0 if f.kind == "beco" else f.len * .3
		var b: float = f.len - 1.0 if f.kind == "beco" else f.len * .65
		var go: Array = []
		var s: float = a
		while s <= b:
			var p: Vector2 = _at(f, s)[0]
			go.append([p.x, p.y])
			s += 2.5
		if go.size() < 3: continue
		var route: Array = go.duplicate()
		for i in range(go.size() - 2, 0, -1): route.append(go[i])
		var leg := rng.randi_range(1, route.size() - 1)
		var start: Array = route[leg - 1]
		civilians.append({"p": [start[0], start[1]], "angle": 0.0, "pose": "", "route": route, "leg": leg, "dir": 1,
			"model": CityLayout.PEDESTRIANS[civilians.size() % CityLayout.PEDESTRIANS.size()], "speed": rng.randf_range(.85, 1.2)})

## Os muros dos quintais como sólidos: um retângulo por trecho de 0,8 m (inclinado, a caixa engorda pouco).
static func _wall_solids(walls: Array, solids: Array) -> void:
	for pts: PackedVector2Array in walls:
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var t := (b - a).normalized()
			var half_len := a.distance_to(b) * .5
			var ext := Vector2(absf(t.x) * half_len + absf(t.y) * WALL_T * .5, absf(t.y) * half_len + absf(t.x) * WALL_T * .5)
			CityLayout._solid(solids, Rect2((a + b) * .5 - ext, ext * 2), WALL_H, "bloco")

static func _count(models: Dictionary, model: String) -> void:
	if not models.has("used"): models["used"] = {}
	models.used[model] = int(models.used.get(model, 0)) + 1
