extends RefCounted
## A cidade como dados: limites, sólidos (retângulo no chão + altura + tipo), início, gangue com patrulhas,
## pedestres com seus caminhos, carros, casas, e o que só se desenha (chão, faixas, estruturas, decks).
## Uma fonte só: CitySimulation lê os sólidos para colisão, visão e caminhos; CityWorld desenha tudo.
## Metros; Vector2(x, y) na planta é (x, z) em 3D. Norte é -z (a baía), sul é +z (o mar).
##
## Um Rio de Janeiro resumido, de norte a sul, em faixas:
##   baía | favela (Maré), subúrbio pobre, porto | Avenida Brasil | subúrbio, transição, Centro |
##   linha do trem entre muros | subúrbio, transição, Centro com a Presidente Vargas | maciço (passagem e
##   túnel) | Zona Sul (casas, prédios, torres na orla) | Av. Atlântica, calçadão, areia | mar
## Cada distrito tem a sua rua: Centro largo, subúrbio estreito, Zona Sul estreita e arborizada, favela de barro.
const CityFavela = preload("res://scripts/city/city_favela.gd")
const CityLeste = preload("res://scripts/city/city_leste.gd")
const SEED := 2026
## Fachadas por distrito: subúrbio e sobrado coloridos, Centro de concreto e pastilha, Zona Sul clara.
const FACADES := ["f2c6c2", "f4dfa0", "a9d3e8", "bfe0b5", "e4ddcf", "e8b98a", "d9c2e8", "f6a96b", "cfd8dc", "e6d3b3"]
const CENTRO_FACADES := ["e4ddcf", "cfd8dc", "d8d2c4", "bfb8a8", "e8e2d0", "a9b4bb", "c9c0ae", "b7a99a"]
const NOBRE_FACADES := ["f3efe6", "e4ddcf", "eae4d8", "d6c7a8", "c9d3d6", "efe3c8"]
const GALPAO_FACADES := ["9aa3a8", "b8b2a6", "7f8c8d", "a39b8b"]
const CAR_KINDS := ["wagon", "sedan", "hatch", "van", "cruiser", "classic", "sedan", "hatch", "wagon", "truck"]
const PEDESTRIANS := ["guest_a", "guest_b", "guest_c", "maid", "porter", "seamstress", "barman", "maitre"]
## Casas modeladas no Blender: cada uma num lote de 10 x 10 m (casas) ou 5,3 m (barracos e casebres), com
## a frente para +z. O JSON traz a pegada, o portão e as alturas dos muros.
const MODEL_SETS := {"res://assets/houses/": ["casas.json"], "res://assets/favela/": ["barracos.json", "casebres.json"]}
const LOT := 10.0
const FAVELA_LOT := 5.3

# ------------------------------------------------------------------------------------------- o mapa
const X0 := -320.0
const X1 := 560.0                       # a borda leste fica no meio da baía (a ponte vai até ela)
const LAND_X := 500.0                   # onde começa a avenida beira-mar do Centro
const COAST_X := 524.0                  # a beira do cais; dali para leste, água
const OESTE_X1 := 316.0                 # onde o maciço e a Zona Sul em quadras terminam e começa Botafogo
const Z0 := -300.0
const Z1 := 310.0
const FAVELA_RECT := Rect2(-320, -300, 154, 72)
const AVB := Vector2(-228, -196)        # Avenida Brasil, de z a z
const TREM := Vector2(-60, -36)         # a faixa da linha do trem, entre muros
const PV := Vector2(10, 43)             # Presidente Vargas: 3 faixas para cada lado e canteiro central
const PV_X0 := 49.0                     # a Presidente Vargas começa na rua da transição
const MORRO := Vector2(96, 150)
const NOBRE := Vector2(150, 248)
const ATLANTICA := Vector2(248, 262)
const AREIA := 268.0
const C_Z := Vector2(-196, -60)         # entre a Av. Brasil e o muro norte do trem
const F_Z := Vector2(-36, 96)           # entre o muro sul do trem e o maciço
## Ruas norte-sul do meio da cidade (centro x, largura): as mesmas dos dois lados do trem.
const NS := [[-262.0, 8.0], [-204.0, 8.0], [-150.0, 14.0], [-96.0, 8.0], [-42.0, 8.0], [0.0, 8.0], [44.0, 10.0],
	[82.0, 10.0], [122.0, 12.0], [172.0, 12.0], [222.0, 14.0], [272.0, 12.0], [322.0, 12.0], [384.0, 12.0], [446.0, 12.0], [508.0, 16.0]]
## Ruas leste-oeste: ao norte do trem (a última corre ao lado da linha) e ao sul (a primeira idem).
const EW_C := [[-164.0, 8.0], [-132.0, 8.0], [-100.0, 8.0], [-65.0, 10.0]]
const EW_F := [[-31.0, 10.0], [6.0, 8.0], [38.0, 8.0], [70.0, 8.0]]
## Faixa norte: a rua que separa a favela do subúrbio pobre e as ruas dele; o porto só tem a rua de -250.
const NORTE_NS := [[-162.0, 8.0], [-116.0, 7.0], [-72.0, 7.0], [-28.0, 7.0], [16.0, 7.0], [64.0, 8.0], [140.0, 10.0], [220.0, 10.0], [300.0, 10.0], [384.0, 10.0], [446.0, 10.0], [508.0, 16.0]]
const NORTE_EW := [[-280.0, 7.0], [-250.0, 8.0]]
const PORTO_X0 := 68.0
## Zona Sul: ruas de 9 m (as duas que atravessam o maciço, de 12).
const NOBRE_NS := [[-262.0, 9.0], [-204.0, 9.0], [-150.0, 12.0], [-96.0, 9.0], [-42.0, 9.0], [0.0, 9.0], [44.0, 9.0],
	[100.0, 9.0], [160.0, 9.0], [222.0, 12.0], [272.0, 9.0]]
const NOBRE_EW := [[180.0, 9.0], [214.0, 9.0]]
## Viadutos por cima do trem (e das duas ruas paralelas), passarelas e a estação.
const VIADUTOS := [-150.0, 222.0]
const VIADUTO_H := 6.0
const VIADUTO_W := 9.0
const RAMPA := 36.0
const PASSARELA_H := 6.5
const PASSARELAS_TREM := [-230.0, 10.0, 150.0]
const PASSARELAS_AVB := [-70.0, 150.0]
const AVB_CRUZAMENTOS := [-204.0, -42.0, 82.0, 172.0]   # onde a mureta do meio abre
const ESTACAO := Vector2(-35, 55)
const TRILHOS := [-55.0, -50.5, -46.0, -41.5]
## O Centro novo, a leste: a Central do Brasil no fim da linha, o terminal de ônibus ao lado, a Praça XV na
## beira da baía, a ponte saindo da Av. Brasil. Ver city_leste.gd.
const TREM_END := 390.0
const CENTRAL := Rect2(390, -70, 50, 44)
const RODOVIARIA := Rect2(390, -26, 50, 28)
const PRACA15 := Rect2(452, 43, 48, 53)
const PONTE_X0 := 420.0
const PONTE_H := 10.0
const PASSAGEM := -150.0                                # pelo maciço: a céu aberto...
const TUNEL := 222.0                                    # ...e em túnel
## Calçada de cada distrito (m).
const SIDEWALKS := {"suburbio": 2.0, "pobre": 1.5, "transicao": 3.0, "centro": 4.0, "praca": 4.0, "boca": 1.5,
	"casas_nobres": 3.5, "predios": 3.5, "torres": 3.5, "porto": 2.0, "armazem": 2.5}
static var _house_specs := {}

## Todos os modelos de lote (casas, barracos, largo) por nome; cada um sabe sua pasta em "dir".
static func house_specs() -> Dictionary:
	if _house_specs.is_empty():
		for dir in MODEL_SETS:
			for file in MODEL_SETS[dir]:
				var text := FileAccess.get_file_as_string(dir + file)
				var parsed = JSON.parse_string(text) if text != "" else null
				if not parsed is Dictionary: continue
				for model in parsed:
					parsed[model]["dir"] = dir
					_house_specs[model] = parsed[model]
	return _house_specs

static func models_with_prefix(prefix: String) -> Array:
	var names: Array = house_specs().keys().filter(func(m: String): return m.begins_with(prefix))
	names.sort()
	return names

## Lugares conhecidos, para os testes e capturas não dependerem de números soltos.
static func spot(name: String) -> Vector2:
	match name:
		"start": return Vector2(164, -12)                                     # calçada da praça, no Centro
		"reta": return Vector2(-50, -204.0)                                   # Av. Brasil, pista sul, sentido leste
		"reta2": return Vector2(150, 35.0)                                    # Presidente Vargas, pista sul
		"rua_a": return Vector2(-42, -190)                                    # duas ruas paralelas do subúrbio
		"rua_b": return Vector2(0, -190)
		"centro": return Vector2(200, 26.5)
		"praca": return Vector2(147, -12)
		"transicao": return Vector2(82, -120)
		"suburbio": return Vector2(-96, -150)
		"pobre": return Vector2(-72, -262)
		"porto": return Vector2(446, -150)
		"central": return Vector2(381, -48)
		"rodoviaria": return Vector2(415, -8)
		"praca15": return Vector2(470, 82)
		"barcas": return Vector2(508, 66)
		"ponte": return Vector2(440, -224)
		"botafogo": return Vector2(392, 160)
		"aterro": return Vector2(464, 196)
		"avenida": return Vector2(-120, -212)
		"estacao": return Vector2(10, -48)
		"passarela": return Vector2(-230, -48)
		"viaduto": return Vector2(-150, -80)
		"tunel": return Vector2(222, 92)
		"nobre": return Vector2(-42, 196)
		"orla": return Vector2(60, 265)
		"favela": return FAVELA_RECT.position + Vector2(60, 40)
	return Vector2.ZERO

static func bounds() -> Rect2:
	return Rect2(X0, Z0, X1 - X0, Z1 - Z0)

## Os pedaços de [a, b] que sobram entre as ruas (cada rua é [centro, largura]).
static func spans(a: float, b: float, lines: Array) -> Array:
	var out: Array = []
	var cur := a
	for l in lines:
		var s := float(l[0]) - float(l[1]) * .5
		var e := float(l[0]) + float(l[1]) * .5
		if e <= a or s >= b: continue
		if s > cur + .5: out.append(Vector2(cur, s))
		cur = maxf(cur, e)
	if b > cur + .5: out.append(Vector2(cur, b))
	return out

static func kind_mid(x: float, z: float) -> String:
	if x > 446.0 and z < TREM.x: return "armazem"   # o Centro termina no porto
	if x < 44.0: return "pobre" if (z < -164.0 and x < -100.0) else "suburbio"
	if x < 122.0: return "transicao"
	return "centro"

static func build() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var L := {"solids": [], "enemies": [], "civilians": [], "houses": [], "cars": [], "ground": [], "marks": [],
		"boxes": [], "decks": [], "physics": [], "roofs": [], "map": [], "ribbons": [], "lines": []}
	_paint(L, Rect2(X0 - 160, AVB.x, X1 - X0 + 320, Z1 - AVB.x), 0.0, "3b3e42", false)   # asfalto de tudo
	_paint(L, Rect2(FAVELA_RECT.end.x, Z0, X1 + 160 - FAVELA_RECT.end.x, AVB.x - Z0), 0.0, "3b3e42", false)
	# As duas quadras com gente armada vêm primeiro: a ordem da gangue (praça, boca, ruas) é a dos testes.
	var praca := Rect2(128, -26, 38, 28)
	var boca := Rect2(-158, -276.5, 38.5, 22.5)
	_block(L, praca, "praca", rng)
	_block(L, boca, "boca", rng)
	_avenida_brasil(L)
	_trem(L, rng)
	_middle(L, rng, [praca, CENTRAL, RODOVIARIA, PRACA15])
	_north(L, rng, [boca])
	_morro(L, rng)
	_nobre(L, rng)
	_orla(L, rng)
	CityLeste.build(L, rng)
	for x in VIADUTOS: _viaduto(L, x)
	for x in PASSARELAS_TREM: _passarela(L, x, -72.0, -24.0)
	for x in PASSARELAS_AVB: _passarela(L, x, AVB.x, AVB.y)
	_street_patrols(L.enemies)
	# A favela sorteia com a sua própria semente: mexer nela (traçado, modelos) não muda o resto da cidade.
	var favela_rng := RandomNumberGenerator.new()
	favela_rng.seed = SEED + 1
	var first_dweller: int = L.civilians.size()
	var first_car: int = L.cars.size()
	var favela := CityFavela.build(L.solids, L.houses, L.cars, L.civilians, favela_rng)
	_drop_blocked(L.civilians, first_dweller, L.cars, first_car, L.solids)
	L.map.push_front([FAVELA_RECT.position.x, FAVELA_RECT.position.y, FAVELA_RECT.size.x, FAVELA_RECT.size.y, "4a3f33"])
	var b := bounds()
	var start := spot("start")
	L.merge({"name": "Rio — cidade de teste", "bounds": [b.position.x, b.position.y, b.size.x, b.size.y], "favela": favela,
		"exit": [9999, 9999, 1, 1], "start": [start.x, start.y], "flee": [[X0 + 2, F_Z.x + 30]], "lamps": []})
	return L

# --------------------------------------------------------------------------------------------- base
static func _solid(solids: Array, r: Rect2, h: float, type: String, color := "", extra := {}) -> void:
	var entry := {"r": [r.position.x, r.position.y, r.size.x, r.size.y], "h": h, "type": type, "color": color}
	entry.merge(extra)
	solids.append(entry)

## Chão: uma laje fina (topo em top) da cor dada. chunked false: grande demais para um pedaço só do lote.
static func _paint(L: Dictionary, r: Rect2, top: float, color: String, chunked := true) -> void:
	L.ground.append([r.position.x, r.position.y, r.size.x, r.size.y, top, color, chunked])

## Uma caixa só de enfeite (sem colisão): centro, tamanho, cor, giro em y e inclinação em x.
static func _deco(L: Dictionary, c: Vector3, size: Vector3, color: String, shadow := true, yaw := 0.0, pitch := 0.0) -> void:
	L.boxes.append({"c": c, "s": size, "color": color, "shadow": shadow, "yaw": yaw, "pitch": pitch})

static func _mark(L: Dictionary, c: Vector2, size: Vector2, color := "e9e4d6") -> void:
	L.marks.append([c.x, c.y, size.x, size.y, color])

## Linha tracejada ao longo de x (axis 0) ou z (axis 1), pulando os cruzamentos com as ruas cross.
static func _dashes(L: Dictionary, axis: int, at: float, a: float, b: float, cross: Array, color := "e9e4d6", dash := 2.0, gap := 2.0, w := .15) -> void:
	var t := a + 1.0
	while t + dash < b - 1.0:
		var mid := t + dash * .5
		var skip := false
		for c in cross:
			if absf(mid - float(c[0])) < float(c[1]) * .5 + 1.5: skip = true
		if not skip:
			if axis == 0: _mark(L, Vector2(mid, at), Vector2(dash, w), color)
			else: _mark(L, Vector2(at, mid), Vector2(w, dash), color)
		t += dash + gap

# ------------------------------------------------------------------------------------------- quadras
## Uma quadra: meio-fio, calçada e chão de dentro com a cor do distrito, o conteúdo, os postes, as árvores,
## um pedestre de vez em quando e carros parados no meio-fio das ruas em volta.
static func _block(L: Dictionary, r: Rect2, kind: String, rng: RandomNumberGenerator) -> void:
	var sw: float = SIDEWALKS.get(kind, 2.0)
	var walk := {"suburbio": "aea795", "pobre": "9a958a", "transicao": "b9b2a2", "centro": "c9c3b4", "praca": "c9c3b4", "boca": "9a958a",
		"casas_nobres": "bcb6a8", "predios": "bcb6a8", "torres": "c4beb0", "porto": "8f8b82"}
	var inside := {"pobre": "8c8577", "centro": "b9b3a5", "transicao": "aea795", "casas_nobres": "5f8f4a", "predios": "5f8f4a",
		"torres": "6a9a52", "porto": "8a8781", "praca": "5f8f4a", "boca": "8c7356"}
	_paint(L, r, .05, "9d978b")
	_paint(L, r.grow(-.15), .055, walk.get(kind, "aea795"))
	var inner := r.grow(-sw)
	if inside.has(kind): _paint(L, inner, .06, inside[kind])
	L.map.append([r.position.x, r.position.y, r.size.x, r.size.y, {"centro": "8d9aa3", "praca": "5f8f4a", "transicao": "a08f7c", "torres": "9fb0a0",
		"predios": "8fa58a", "casas_nobres": "7f9a6f", "porto": "77807f"}.get(kind, "8a7a66")])
	match kind:
		"suburbio": _casas(L, inner, rng, 10.2)
		"casas_nobres": _casas(L, inner, rng, 12.5)
		"pobre": _casebres(L, inner, rng)
		"transicao": _lots(L, inner, rng, Vector2(5.0, 13.0), Vector2(6.0, 11.0), 0.0, FACADES)
		"centro": _lots(L, inner, rng, Vector2(12.0, 48.0), Vector2(9.0, 18.0), 0.0, CENTRO_FACADES)
		"predios": _lots(L, inner, rng, Vector2(12.0, 27.0), Vector2(11.0, 16.0), 3.5, NOBRE_FACADES)
		"torres": _lots(L, inner, rng, Vector2(30.0, 60.0), Vector2(13.0, 18.0), 4.0, NOBRE_FACADES)
		"porto", "armazem": _galpoes(L, inner, rng)
		"praca": _praca(L, inner, rng)
		"boca": _boca(L, inner)
	_lamps(L, r, 26.0)
	var treed := {"casas_nobres": 7.0, "predios": 7.0, "torres": 8.0, "suburbio": 30.0}
	if treed.has(kind): _trees(L, r, float(treed[kind]), rng, .9 if sw >= 3.0 else .55)
	var walkers := {"praca": 1.0, "centro": .9, "transicao": 1.0, "suburbio": .45, "pobre": .5, "predios": .45, "torres": .6, "casas_nobres": .3, "porto": .2}
	if rng.randf() < float(walkers.get(kind, 0.0)): _walker(L, r, sw, rng)
	_park_around(L, r, kind, rng)

## Casas do subúrbio (ou da Zona Sul) em lotes de 10 m, duas fileiras de costas uma para a outra, de frente
## para as ruas do lado comprido. pitch maior que 10: sobra jardim (com árvore) entre as casas.
static func _casas(L: Dictionary, inner: Rect2, rng: RandomNumberGenerator, pitch: float) -> void:
	var names := models_with_prefix("casa_")
	if names.is_empty(): return
	var along_x := inner.size.x >= inner.size.y
	var length := inner.size.x if along_x else inner.size.y
	var depth := inner.size.y if along_x else inner.size.x
	var count := floori((length + pitch - LOT) / pitch)
	if count < 1 or depth < LOT: return
	var start := (length - (count - 1) * pitch) * .5
	_shuffle(names, rng)
	var n := rng.randi() % names.size()
	for row in (2 if depth >= LOT * 2 else 1):
		for k in count:
			var t := start + k * pitch
			var d := LOT * .5 if row == 0 else depth - LOT * .5
			var centre := inner.position + (Vector2(t, d) if along_x else Vector2(d, t))
			var front := (Vector2(0, -1) if row == 0 else Vector2(0, 1)) if along_x else (Vector2(-1, 0) if row == 0 else Vector2(1, 0))
			add_house(String(names[n % names.size()]), centre, front, L.solids, L.houses)
			n += 1
			if pitch > 11.0 and k < count - 1:
				_tree_at(L, centre + (Vector2(pitch * .5, 0) if along_x else Vector2(0, pitch * .5)) + front * 3.0, rng)

## Subúrbio pobre: casebres e barracos em fileira, colados, de frente para a rua; se a quadra é funda,
## uma terceira fileira de casas de fundos.
static func _casebres(L: Dictionary, inner: Rect2, rng: RandomNumberGenerator) -> void:
	var brick := models_with_prefix("casebre_")
	var wood := models_with_prefix("barraco_")
	if brick.is_empty(): return
	var pitch := FAVELA_LOT + .25
	var count := floori(inner.size.x / pitch)
	var x0 := inner.position.x + (inner.size.x - count * pitch) * .5 + pitch * .5
	var rows := [[inner.position.y + FAVELA_LOT * .5, Vector2(0, -1)], [inner.end.y - FAVELA_LOT * .5, Vector2(0, 1)]]
	if inner.size.y < FAVELA_LOT * 2: rows = [rows[0]]
	if inner.size.y >= FAVELA_LOT * 3 + .6: rows.append([inner.position.y + FAVELA_LOT * 1.5 + .3, Vector2(0, -1)])
	for row in rows:
		for k in count:
			var pool: Array = brick if (wood.is_empty() or rng.randf() < .78) else wood
			add_house(String(pool[rng.randi() % pool.size()]), Vector2(x0 + k * pitch, float(row[0])), row[1], L.solids, L.houses)

## Prédios: o miolo da quadra fatiado em lotes (larguras sorteadas entre lot.x e lot.y), uma ou duas
## fileiras; gap > 0 deixa recuo entre eles (Zona Sul), gap 0 cola tudo (Centro, sobrados).
static func _lots(L: Dictionary, inner: Rect2, rng: RandomNumberGenerator, heights: Vector2, lot: Vector2, gap: float, facades: Array) -> void:
	var rows := 2 if inner.size.y > lot.y * 2.2 else 1
	var row_d := (inner.size.y - gap * (rows - 1)) / rows
	for row in rows:
		var x := inner.position.x + gap * .5
		while x < inner.end.x - lot.x * .6:
			var w := minf(rng.randf_range(lot.x, lot.y), inner.end.x - gap * .5 - x)
			if inner.end.x - gap * .5 - (x + w) < lot.x * .6: w = inner.end.x - gap * .5 - x   # o resto vai junto
			var r := Rect2(x, inner.position.y + row * (row_d + gap), w, row_d)
			if gap > 0.0 or rng.randf() > .06:   # no Centro, um terreno vazio de vez em quando
				var h := snappedf(rng.randf_range(heights.x, heights.y), 3.0) + .4
				_solid(L.solids, r, h, "building", String(facades[rng.randi() % facades.size()]))
			x += w + gap

## Porto: um galpão grande (ou dois) com pátio de concreto.
static func _galpoes(L: Dictionary, inner: Rect2, rng: RandomNumberGenerator) -> void:
	var n := 2 if inner.size.x > 60 else 1
	var w := (inner.size.x - 6.0 * (n - 1)) / n
	for k in n:
		var r := Rect2(inner.position.x + k * (w + 6.0), inner.position.y + 3.0, w, inner.size.y - 6.0)
		_solid(L.solids, r.grow(-1.0), snappedf(rng.randf_range(7.0, 10.0), .5), "building", String(GALPAO_FACADES[rng.randi() % GALPAO_FACADES.size()]))

## As posições ao longo de cada lado da quadra: [ponto, direção para a rua] a cada every metros, inset da beira.
static func _edge_points(r: Rect2, every: float, inset: float, phase: float) -> Array:
	var out: Array = []
	for side in 4:
		var length := r.size.x if side < 2 else r.size.y
		var n := maxi(1, floori(length / every))
		for k in n:
			var t := (k + phase) * length / n
			if t < 2.5 or t > length - 2.5: continue
			match side:
				0: out.append([Vector2(r.position.x + t, r.position.y + inset), Vector2(0, -1)])
				1: out.append([Vector2(r.position.x + t, r.end.y - inset), Vector2(0, 1)])
				2: out.append([Vector2(r.position.x + inset, r.position.y + t), Vector2(-1, 0)])
				_: out.append([Vector2(r.end.x - inset, r.position.y + t), Vector2(1, 0)])
	return out

## Postes na beira da calçada, de every em every metros, com o braço sobre a rua.
static func _lamps(L: Dictionary, r: Rect2, every: float) -> void:
	for e in _edge_points(r, every, .45, .5):
		var out: Vector2 = e[1]
		_solid(L.solids, Rect2(e[0] - Vector2(.12, .12), Vector2(.24, .24)), 5.0, "lamp", "", {"facing": [out.x, out.y]})

## Árvores na calçada, de every em every metros, desencontradas dos postes.
static func _trees(L: Dictionary, r: Rect2, every: float, rng: RandomNumberGenerator, inset: float) -> void:
	for e in _edge_points(r, every, inset, 0.0):
		var clear := true
		for l in _edge_points(r, 26.0, .45, .5):
			if (l[0] as Vector2).distance_to(e[0]) < 1.6: clear = false
		if clear: _tree_at(L, e[0], rng)

static func _tree_at(L: Dictionary, at: Vector2, rng: RandomNumberGenerator, crown := 0.0) -> void:
	_solid(L.solids, Rect2(at - Vector2(.25, .25), Vector2(.5, .5)), 3.0, "tree", "", {"crown": crown if crown > 0.0 else rng.randf_range(2.6, 3.8)})

## Um pedestre dando a volta na quadra pela calçada.
static func _walker(L: Dictionary, r: Rect2, sw: float, rng: RandomNumberGenerator) -> void:
	var inset := clampf(sw * .5 + .35, .9, 2.2)
	var a := r.position + Vector2.ONE * inset
	var b := r.end - Vector2.ONE * inset
	var loop := [[a.x, a.y], [b.x, a.y], [b.x, b.y], [a.x, b.y]]
	var leg := rng.randi() % 4
	var p0: Array = loop[(leg + 3) % 4]
	var p1: Array = loop[leg]
	var t := rng.randf_range(.1, .9)
	var dir := 1 if rng.randf() < .5 else -1
	var p := Vector2(lerpf(p0[0], p1[0], t), lerpf(p0[1], p1[1], t))
	if dir < 0: leg = (leg + 3) % 4
	L.civilians.append({"p": [p.x, p.y], "angle": 0.0, "pose": "", "route": loop, "leg": leg, "dir": dir,
		"model": PEDESTRIANS[L.civilians.size() % PEDESTRIANS.size()], "speed": rng.randf_range(.95, 1.35)})

## Carros parados no meio-fio das ruas em volta da quadra, na mão de direção (mão direita: na rua
## leste-oeste, a faixa sul vai para o leste; na norte-sul, a faixa leste vai para o norte). Nunca nas
## avenidas expressas nem perto de viaduto, passarela ou túnel.
static func _park_around(L: Dictionary, r: Rect2, kind: String, rng: RandomNumberGenerator) -> void:
	var p: float = {"centro": .15, "transicao": .15, "suburbio": .1, "pobre": .07, "casas_nobres": .12, "predios": .16, "torres": .18, "porto": .06}.get(kind, .1)
	for side in 4:
		var length := r.size.x if side < 2 else r.size.y
		var slot := 3.5
		while slot < length - 3.5:
			if rng.randf() < p:
				var at: Vector2
				var angle: float
				match side:
					0: at = Vector2(r.position.x + slot, r.position.y - 1.35); angle = 0.0        # meio-fio sul da rua ao norte
					1: at = Vector2(r.position.x + slot, r.end.y + 1.35); angle = PI               # meio-fio norte da rua ao sul
					2: at = Vector2(r.position.x - 1.35, r.position.y + slot); angle = -PI / 2     # meio-fio leste da rua a oeste
					_: at = Vector2(r.end.x + 1.35, r.position.y + slot); angle = PI / 2           # meio-fio oeste da rua a leste
				if _can_park(at) and not L.cars.any(func(c): return Vector2(c.p[0], c.p[1]).distance_to(at) < 6.0): L.cars.append(_car(at, angle, rng))
			slot += 7.0

static func _can_park(at: Vector2) -> bool:
	if at.y > AVB.x - 3.0 and at.y < AVB.y + 3.0: return false      # Av. Brasil
	if at.y > ATLANTICA.x - 3.0: return false                        # orla
	if at.y > PV.x - 1.0 and at.y < PV.y + 1.0 and at.x > PV_X0: return false
	if at.x > LAND_X - 1.0: return false                              # avenida beira-mar
	if at.x > OESTE_X1 and at.y > MORRO.x - 2.0: return false        # Botafogo: ruas curvas, sem vaga
	if CENTRAL.grow(4.0).has_point(at) or RODOVIARIA.grow(4.0).has_point(at) or PRACA15.grow(4.0).has_point(at): return false
	if at.y > TREM.x - 1.0 and at.y < TREM.y + 1.0: return false
	for x in VIADUTOS:
		if absf(at.x - x) < 9.0 and at.y > TREM.x - 12.0 - RAMPA - 4.0 and at.y < TREM.y + 12.0 + RAMPA + 4.0: return false
	for x in PASSARELAS_TREM + PASSARELAS_AVB:
		if absf(at.x - x) < 16.0: return false
	if (absf(at.x - PASSAGEM) < 9.0 or absf(at.x - TUNEL) < 9.0) and at.y > MORRO.x - 4.0 and at.y < MORRO.y + 4.0: return false
	return bounds().grow(-3.0).has_point(at)

static func _car(p: Vector2, angle: float, rng: RandomNumberGenerator) -> Dictionary:
	var roll := rng.randf()
	var kind: String = CAR_KINDS[rng.randi() % CAR_KINDS.size()]
	if roll < .2: kind = "taxi"          # the yellow taxis are everywhere
	elif roll < .24: kind = "police"
	return {"p": [p.x, p.y], "angle": angle, "kind": kind, "paint": rng.randi() % 8}

# --------------------------------------------------------------------------------- o meio da cidade
## Entre a Av. Brasil e o maciço: quadras de subúrbio a oeste, transição de sobrados, Centro a leste com a
## Presidente Vargas. Faixas tracejadas no meio das ruas e faixa de pedestre nos cruzamentos do Centro.
static func _middle(L: Dictionary, rng: RandomNumberGenerator, skip: Array) -> void:
	var pv_lines := [[-31.0, 10.0], [6.0, 8.0], [(PV.x + PV.y) * .5, PV.y - PV.x], [70.0, 8.0]]
	for band in [[C_Z, EW_C], [F_Z, EW_F]]:
		var z_range: Vector2 = band[0]
		for xs: Vector2 in spans(X0, LAND_X, NS):
			var lines: Array = pv_lines if (z_range == F_Z and xs.x >= PV_X0 - 1.0) else band[1]
			for zs: Vector2 in spans(z_range.x, z_range.y, lines):
				var r := Rect2(xs.x, zs.x, xs.y - xs.x, zs.y - zs.x)
				if skip.any(func(s: Rect2): return s.intersects(r.grow(-1.0))): continue
				_block(L, r, kind_mid(r.get_center().x, r.get_center().y), rng)
	# Tracejado no meio das ruas norte-sul e leste-oeste.
	for l in NS:
		if float(l[0]) > LAND_X: continue   # a avenida beira-mar tem o seu (city_leste.gd)
		_dashes(L, 1, float(l[0]), C_Z.x, C_Z.y - 10.0, EW_C)
		_dashes(L, 1, float(l[0]), F_Z.x + 10.0, F_Z.y, pv_lines if float(l[0]) > PV_X0 else EW_F)
	for l in EW_C + EW_F:
		var inside_pv := float(l[0]) > PV.x and float(l[0]) < PV.y
		var x_end := PV_X0 - 5.0 if inside_pv else LAND_X
		if float(l[0]) > PRACA15.position.y and float(l[0]) < PRACA15.end.y: x_end = PRACA15.position.x - 1.0   # a rua acaba na Praça XV
		_dashes(L, 0, float(l[0]), X0, x_end, NS)
	# Faixa de pedestre nos cruzamentos da transição e do Centro.
	for xl in NS:
		if float(xl[0]) < 44.0: continue
		for zl in EW_C + [[-31.0, 10.0], [6.0, 8.0]]:
			_zebra(L, Vector2(float(xl[0]), float(zl[0])), float(xl[1]), float(zl[1]))
	_presidente_vargas(L, rng)

static func _zebra(L: Dictionary, at: Vector2, wx: float, wz: float) -> void:
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var c: Vector2 = at + d * ((wx if d.x != 0 else wz) * .5 + 1.4)
		var across := wz if d.x != 0 else wx
		var n := floori((across - 1.0) / 1.2)
		for s in n:
			var off := -across * .5 + .9 + s * 1.2
			if d.x != 0: _mark(L, c + Vector2(0, off), Vector2(1.8, .55))
			else: _mark(L, c + Vector2(off, 0), Vector2(.55, 1.8))

## A Presidente Vargas: calçada, três faixas, canteiro central com árvores, três faixas, calçada (33 m).
## Vai da rua da transição até a avenida beira-mar; o canteiro abre nos cruzamentos.
static func _presidente_vargas(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var x0 := PV_X0 - 5.0
	var x1 := LAND_X
	var z := PV.x
	var parts := [[3.0, "walk"], [10.5, "main"], [6.0, "mid"], [10.5, "main"], [3.0, "walk"]]
	for part in parts:
		var w: float = part[0]
		var r := Rect2(x0, z, x1 - x0, w)
		match String(part[1]):
			"walk": _paint(L, r, .055, "c9c3b4", false)
			"mid":
				_paint(L, r, .08, "a8a294", false)
				_paint(L, r.grow(-.4), .09, "5f8f4a", false)
				var x := x0 + 6.0
				while x < x1 - 3.0:
					var clear := true
					for xl in NS:
						if absf(x - float(xl[0])) < float(xl[1]) * .5 + 3.0: clear = false
					if clear: _tree_at(L, Vector2(x, z + w * .5 + rng.randf_range(-.8, .8)), rng, rng.randf_range(3.0, 4.0))
					x += 9.0
			"main":
				for k in 2: _dashes(L, 0, z + w * (k + 1) / 3.0, x0, x1, [], "e9e4d6", 3.0, 4.0)
		z += w
	L.map.append([x0, PV.x + 3.0, x1 - x0, PV.y - PV.x - 6.0, "4f5357"])
	for xl in NS:
		if float(xl[0]) < PV_X0 or float(xl[0]) > LAND_X: continue
		_paint(L, Rect2(float(xl[0]) - float(xl[1]) * .5, PV.x + 13.5, float(xl[1]), 6.0), .095, "3b3e42", false)

# ---------------------------------------------------------------------------------- Avenida Brasil
## Três faixas para cada lado, a mureta New Jersey no meio (abre só nos cruzamentos e debaixo das
## passarelas), calçadas estreitas e postes altos no canteiro.
static func _avenida_brasil(L: Dictionary) -> void:
	var a := AVB.x
	var x0 := X0 - 160.0
	var x1 := LAND_X   # termina na avenida beira-mar; as faixas do meio sobem para a ponte
	_paint(L, Rect2(x0, a, x1 - x0, 2.0), .055, "a8a294", false)
	_paint(L, Rect2(x0, AVB.y - 2.0, x1 - x0, 2.0), .055, "a8a294", false)
	var mid := (AVB.x + AVB.y) * .5
	_paint(L, Rect2(x0, mid - 1.5, x1 - x0, 3.0), .03, "6b6a66", false)
	for k in 2:
		_dashes(L, 0, a + 2.0 + 12.5 * (k + 1) / 3.0, x0, x1, [], "e9e4d6", 3.0, 6.0)
		_dashes(L, 0, mid + 1.5 + 12.5 * (k + 1) / 3.0, x0, x1, [], "e9e4d6", 3.0, 6.0)
	for z in [a + 2.3, mid - 1.8, mid + 1.8, AVB.y - 2.3]:
		_mark(L, Vector2((x0 + x1) * .5, z), Vector2(x1 - x0, .15), "f0d24a" if absf(z - mid) < 2.0 else "e9e4d6")
	var gaps: Array = []
	for x in AVB_CRUZAMENTOS: gaps.append(Vector2(x - 6.0, x + 6.0))
	for x in PASSARELAS_AVB: gaps.append(Vector2(x - 1.4, x + 1.4))
	gaps.sort_custom(func(p, q): return p.x < q.x)
	var x := X0
	for g: Vector2 in gaps + [Vector2(PONTE_X0, PONTE_X0)]:
		if g.x > x: _solid(L.solids, Rect2(x, mid - .3, g.x - x, .6), .9, "barreira", "c9c4b8")
		x = g.y
	for b in [Vector2(x0, X0)]: _deco(L, Vector3((b.x + b.y) * .5, .45, mid), Vector3(b.y - b.x, .9, .6), "c9c4b8")
	var lx := X0 + 15.0
	while lx < PONTE_X0:
		for side in [-1.0, 1.0]:
			_solid(L.solids, Rect2(Vector2(lx, mid + side * .9) - Vector2(.15, .15), Vector2(.3, .3)), 9.0, "lamp", "", {"facing": [0, side]})
		lx += 40.0
	L.map.append([X0, AVB.x, LAND_X - X0, AVB.y - AVB.x, "56595c"])

# ------------------------------------------------------------------------------------ linha do trem
## A faixa da linha: brita, quatro vias, pórticos da rede aérea, muros de concreto dos dois lados (abertos
## só debaixo das passarelas), a estação com plataformas, cobertura e um trem parado.
static func _trem(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var x0 := X0 - 160.0
	var x1 := TREM_END   # a linha acaba na Central do Brasil (city_leste.gd)
	_paint(L, Rect2(x0, TREM.x, x1 - x0, TREM.y - TREM.x), .03, "6f6a5f", false)
	L.map.append([X0, TREM.x, TREM_END - X0, TREM.y - TREM.x, "5a554c"])
	for z in TRILHOS:
		_paint(L, Rect2(x0, z - 1.4, 372.0 - x0, 2.8), .045, "514c44", false)   # os trilhos param no fim das plataformas
		for side in [-.8, .8]: _deco(L, Vector3((x0 + 372.0) * .5, .12, z + side), Vector3(372.0 - x0, .14, .1), "8a8c8e", false)
	# Mato no meio da brita.
	for k in 140:
		var r := Rect2(rng.randf_range(X0, TREM_END - 90.0), rng.randf_range(TREM.x + 1.0, TREM.y - 2.0), rng.randf_range(1.5, 6.0), rng.randf_range(.6, 1.6))
		_paint(L, r, .05, "6d7a45")
	# Muros, abertos debaixo das passarelas.
	for wall_z in [TREM.x, TREM.y - .3]:
		var x := X0
		var gaps: Array = PASSARELAS_TREM.map(func(p): return Vector2(p - 1.3, p + 1.3))
		if wall_z > TREM.x: gaps.append(Vector2(374.0, 388.0))   # entrada da Central pela rua de baixo
		for g: Vector2 in gaps + [Vector2(TREM_END, TREM_END)]:
			if g.x > x: _solid(L.solids, Rect2(x, wall_z, g.x - x, .3), 2.6, "muro_trem", "b8b2a6")
			x = g.y
		for b in [Vector2(x0, X0)]: _deco(L, Vector3((b.x + b.y) * .5, 1.3, wall_z + .15), Vector3(b.y - b.x, 2.6, .3), "b8b2a6")
	# Rede aérea: um pórtico a cada 45 m.
	var px := x0 + 10.0
	while px < x1 - 20.0:
		for z in [TREM.x + .9, TREM.y - .9]: _deco(L, Vector3(px, 3.6, z), Vector3(.25, 7.2, .25), "6f7478")
		_deco(L, Vector3(px, 7.1, (TREM.x + TREM.y) * .5), Vector3(.2, .2, TREM.y - TREM.x - 1.6), "6f7478")
		px += 45.0
	# Estação: plataformas laterais (abertas onde a passarela desce), cobertura, e o trem parado na via sul.
	var station_px := 10.0
	for i in 2:
		var pz := Vector2(TREM.x + .3, TREM.x + 3.0) if i == 0 else Vector2(TREM.y - 3.3, TREM.y - .3)
		for seg in [Vector2(ESTACAO.x, station_px - 1.5), Vector2(station_px + 1.5, ESTACAO.y)]:
			_solid(L.solids, Rect2(seg.x, pz.x, seg.y - seg.x, pz.y - pz.x), .9, "plataforma", "a8a294")
		var edge := pz.y - .35 if i == 0 else pz.x + .05
		_paint(L, Rect2(ESTACAO.x, edge, ESTACAO.y - ESTACAO.x, .3), .93, "f0d24a")   # faixa amarela
		_deco(L, Vector3((ESTACAO.x + ESTACAO.y) * .5, 4.4, (pz.x + pz.y) * .5), Vector3(ESTACAO.y - ESTACAO.x - 6.0, .25, 4.0), "e8e6e0")
		var c := ESTACAO.x + 5.0
		while c < ESTACAO.y - 4.0:
			if absf(c - station_px) > 2.0: _deco(L, Vector3(c, 2.6, (pz.x + pz.y) * .5), Vector3(.3, 3.6, .3), "2f5f9a")
			c += 10.0
	var tx := station_px + 3.0
	for k in 4:
		var r := Rect2(tx, float(TRILHOS[3]) - 1.45, 19.0, 2.9)
		_solid(L.solids, r, 3.6, "trem", "cfd2d5")
		_deco(L, Vector3(r.get_center().x, 2.2, r.get_center().y), Vector3(19.05, .5, 2.95), "1f5fa8", false)   # faixa azul
		_deco(L, Vector3(r.get_center().x, 2.9, r.get_center().y), Vector3(18.4, .45, 2.96), "2b3036", false)   # janelas
		_deco(L, Vector3(r.get_center().x, 3.65, r.get_center().y), Vector3(18.6, .1, 2.6), "8f9499", false)
		tx += 20.0

## Viaduto por cima das duas ruas paralelas e da linha: rampa de RAMPA m, tabuleiro a VIADUTO_H m, pilares
## na linha dos muros, guarda-corpo. Os carros sobem de verdade (colisão em "physics"); para a simulação
## a rampa é um sólido baixo, onde ninguém anda (o pedestre passa pelo lado, no chão).
static func _viaduto(L: Dictionary, x: float) -> void:
	var deck := Vector2(TREM.x - 12.0, TREM.y + 12.0)
	var h := VIADUTO_H
	var w := VIADUTO_W
	var dz := deck.y - deck.x
	var top := Vector3(x, h - .5, (deck.x + deck.y) * .5)
	_deco(L, top, Vector3(w, 1.0, dz), "9c9890")
	L.physics.append({"c": top, "s": Vector3(w, 1.0, dz), "pitch": 0.0})
	for side in [-1.0, 1.0]:
		var rail := Vector3(x + side * (w * .5 - .15), h + .5, (deck.x + deck.y) * .5)
		_deco(L, rail, Vector3(.3, 1.0, dz), "c9c4b8")
		L.physics.append({"c": rail, "s": Vector3(.3, 1.0, dz), "pitch": 0.0})
	for z in [TREM.x + .15, TREM.y - .15]:
		for side in [-1.0, 1.0]:
			_solid(L.solids, Rect2(Vector2(x + side * 3.0, z) - Vector2(.6, .6), Vector2(1.2, 1.2)), h - 1.0, "pilar", "8f8b82")
	var slope := atan2(h, RAMPA)
	var length := sqrt(RAMPA * RAMPA + h * h)
	for ramp in [[deck.x - RAMPA, deck.x, -1.0], [deck.y, deck.y + RAMPA, 1.0]]:
		var pitch := slope * float(ramp[2])   # negativo: sobe para +z (rampa norte); positivo: desce
		var c := Vector3(x, h * .5 - .35, (float(ramp[0]) + float(ramp[1])) * .5)
		_deco(L, c, Vector3(w, .7, length), "9c9890", true, 0.0, pitch)
		L.physics.append({"c": c, "s": Vector3(w, .7, length), "pitch": pitch})
		# Para a simulação: a parte da rampa já mais alta que 0,6 m é sólida.
		var tall := RAMPA * (1.0 - .6 / h)
		var r := Rect2(x - w * .5, float(ramp[1]) - tall, w, tall) if float(ramp[2]) < 0 else Rect2(x - w * .5, float(ramp[0]), w, tall)
		_solid(L.solids, r, .95, "rampa", "9c9890")
	L.map.append([x - w * .5, deck.x - RAMPA, w, dz + RAMPA * 2, "9c9890"])

## Passarela de pedestre de za a zb: tabuleiro estreito a PASSARELA_H m, com escada nas duas pontas, na
## calçada, ao longo da rua. Por baixo dela os muros e a mureta abrem; quem sobe a escada é desenhado lá em
## cima (decks). Um pedestre atravessa por ela, ida e volta.
static func _passarela(L: Dictionary, x: float, za: float, zb: float) -> void:
	var h := PASSARELA_H
	_deco(L, Vector3(x, h - .2, (za + zb) * .5), Vector3(2.4, .4, zb - za), "b7b09f")
	for side in [-1.0, 1.0]:
		_deco(L, Vector3(x + side * 1.15, h + .55, (za + zb) * .5), Vector3(.08, 1.1, zb - za), "2f5f9a", false)
		for z in [za + 1.0, zb - 1.0]: _deco(L, Vector3(x + side * .9, (h - .4) * .5, z), Vector3(.4, h - .4, .4), "8f8b82")
	L.decks.append({"r": [x - 1.2, za, 2.4, zb - za], "kind": "deck", "h": h})
	var run := 10.0
	var slope := atan2(h, run)
	var stairs := [za + .8, zb - .8]
	for z in stairs:
		_deco(L, Vector3(x + 1.2 + run * .5, h * .5 - .2, z), Vector3(1.8, .35, sqrt(run * run + h * h)), "b7b09f", true, PI / 2, slope)
		L.decks.append({"r": [x + 1.2, z - .9, run, 1.8], "kind": "escada", "top": [x + 1.2, z], "bottom": [x + 1.2 + run, z], "h": h})
	var a: float = stairs[0]
	var b: float = stairs[1]
	var route := [[x + 14.0, a], [x + 1.2 + run, a], [x + .6, a], [x, a + .6], [x, b - .6], [x + .6, b], [x + 1.2 + run, b], [x + 14.0, b]]
	var loop := route.duplicate()
	for i in range(route.size() - 2, 0, -1): loop.append(route[i])
	L.civilians.append({"p": [x + 14.0, a], "angle": 0.0, "pose": "", "route": loop, "leg": 1, "dir": 1,
		"model": PEDESTRIANS[L.civilians.size() % PEDESTRIANS.size()], "speed": 1.05})

# -------------------------------------------------------------------------------------- faixa norte
## Entre a baía e a Av. Brasil: a favela (city_favela.gd), o subúrbio pobre de casebres em fileira e o
## porto de galpões.
static func _north(L: Dictionary, rng: RandomNumberGenerator, skip: Array) -> void:
	var fav_end := FAVELA_RECT.end.x
	for xs: Vector2 in spans(fav_end, LAND_X, NORTE_NS):
		var porto := xs.x >= PORTO_X0 - 1.0
		for zs: Vector2 in spans(Z0, AVB.x, [NORTE_EW[1]] if porto else NORTE_EW):
			var r := Rect2(xs.x, zs.x, xs.y - xs.x, zs.y - zs.x)
			if skip.any(func(s: Rect2): return s.intersects(r.grow(-1.0))): continue
			_block(L, r, "porto" if porto else "pobre", rng)
	for l in NORTE_NS: _dashes(L, 1, float(l[0]), Z0, AVB.x, NORTE_EW if float(l[0]) < PORTO_X0 else [NORTE_EW[1]])
	_dashes(L, 0, -250.0, fav_end, LAND_X, NORTE_NS)
	_dashes(L, 0, -280.0, fav_end, PORTO_X0, NORTE_NS)
	_deco(L, Vector3((PORTO_X0 + COAST_X) * .5, .5, Z0 + .3), Vector3(COAST_X - PORTO_X0, 1.0, .6), "8f8b82")   # o cais

# ------------------------------------------------------------------------------------------ maciço
## O maciço entre o Centro e a Zona Sul: morros sólidos (ninguém passa), abertos numa passagem a céu
## aberto e num túnel, cada um na continuação de uma rua que atravessa a cidade.
static func _morro(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var cuts := [[PASSAGEM, 16.0], [TUNEL, 16.0]]
	for xs: Vector2 in spans(X0, OESTE_X1, cuts):
		var x := xs.x
		while x < xs.y - 1.0:
			var w := minf(rng.randf_range(30.0, 50.0), xs.y - x)
			if xs.y - (x + w) < 12.0: w = xs.y - x
			_solid(L.solids, Rect2(x, MORRO.x, w, MORRO.y - MORRO.x), snappedf(rng.randf_range(16.0, 34.0), 1.0), "morro", "3d6b35")
			x += w
	_paint(L, Rect2(X0, MORRO.x, OESTE_X1 - X0, MORRO.y - MORRO.x), .02, "3f6a35", false)
	for c in cuts:
		_paint(L, Rect2(float(c[0]) - 7.0, MORRO.x - 1.0, 14.0, MORRO.y - MORRO.x + 2.0), .03, "3b3e42")
		_dashes(L, 1, float(c[0]), MORRO.x - 4.0, MORRO.y + 4.0, [])
	# O túnel: a montanha passa por cima da rua (some quando tapa o herói), boca de concreto nas duas pontas.
	L.roofs.append({"r": [TUNEL - 8.0, MORRO.x + 3.0, 16.0, MORRO.y - MORRO.x - 6.0], "y0": 7.0, "y1": 24.0, "color": "3d6b35"})
	for z in [MORRO.x + 2.0, MORRO.y - 2.0]:
		_deco(L, Vector3(TUNEL, 7.6, z), Vector3(17.0, 1.6, 2.0), "a8a294")
		for side in [-1.0, 1.0]: _deco(L, Vector3(TUNEL + side * 7.8, 3.5, z), Vector3(1.4, 7.0, 2.0), "a8a294")
	for k in 24:   # luzes no teto
		_deco(L, Vector3(TUNEL, 6.9, MORRO.x + 5.0 + k * 2.0), Vector3(.6, .1, .3), "fff1c1", false)
	L.map.append([X0, MORRO.x, OESTE_X1 - X0, MORRO.y - MORRO.x, "35562f"])
	for c in cuts: L.map.append([float(c[0]) - 7.0, MORRO.x, 14.0, MORRO.y - MORRO.x, "3b3e42"])

# ------------------------------------------------------------------------------------- Zona Sul
## Bairro nobre: ruas de 9 m arborizadas, casas com jardim perto do morro, prédios com recuo no meio e
## torres de frente para o mar.
static func _nobre(L: Dictionary, rng: RandomNumberGenerator) -> void:
	for xs: Vector2 in spans(X0, OESTE_X1, NOBRE_NS):
		for zs: Vector2 in spans(NOBRE.x, NOBRE.y, NOBRE_EW):
			var r := Rect2(xs.x, zs.x, xs.y - xs.x, zs.y - zs.x)
			_block(L, r, "casas_nobres" if zs.x < 176.0 else ("predios" if zs.x < 210.0 else "torres"), rng)
	for l in NOBRE_NS: _dashes(L, 1, float(l[0]), NOBRE.x, NOBRE.y, NOBRE_EW)
	for l in NOBRE_EW: _dashes(L, 0, float(l[0]), X0, OESTE_X1, NOBRE_NS)

## A orla: Av. Atlântica (duas pistas com canteiro de árvores), calçadão de ondas, areia com quiosques e
## postos de salva-vidas. O mar fica fora do mapa.
static func _orla(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var x0 := X0 - 160.0
	var x1 := X1 + 160.0
	var mid := (ATLANTICA.x + ATLANTICA.y) * .5
	_paint(L, Rect2(x0, mid - 1.0, x1 - x0, 2.0), .08, "5f8f4a", false)
	_dashes(L, 0, ATLANTICA.x + 3.0, x0, x1, [], "e9e4d6", 3.0, 4.0)
	_dashes(L, 0, ATLANTICA.y - 3.0, x0, x1, [], "e9e4d6", 3.0, 4.0)
	var x := X0 + 6.0
	while x < X1:
		var clear := true
		for l in NOBRE_NS:
			if absf(x - float(l[0])) < float(l[1]) * .5 + 3.0: clear = false
		if clear: _tree_at(L, Vector2(x, mid), rng, 2.4)
		x += 14.0
	# Calçadão: pedra portuguesa em ondas pretas e brancas.
	var cz := ATLANTICA.y
	_paint(L, Rect2(x0, cz, x1 - x0, AREIA - cz), .055, "efe9dc", false)
	var s := 0
	var wx := x0
	while wx < x1:
		_mark(L, Vector2(wx, (cz + AREIA) * .5 + sin(s * .9) * 1.4), Vector2(3.2, .7), "2a2a2a")
		wx += 3.4
		s += 1
	_paint(L, Rect2(x0, AREIA, x1 - x0, Z1 + 60.0 - AREIA), .03, "d8c697", false)
	_deco(L, Vector3((x0 + x1) * .5, .3, AREIA), Vector3(x1 - x0, .6, .2), "d8d2c4")
	var k := X0 + 30.0
	while k < X1 - 20.0:
		_solid(L.solids, Rect2(k, AREIA + 4.0, 3.0, 3.0), 2.6, "kiosk", "2e7d4f")
		k += 70.0
	k = X0 + 60.0
	while k < X1:
		_solid(L.solids, Rect2(k, Z1 - 16.0, 1.4, 1.4), 3.5, "salvavidas", "e8e4d8")
		k += 120.0
	L.map.append([X0, ATLANTICA.x, X1 - X0, ATLANTICA.y - ATLANTICA.x, "56595c"])
	L.map.append([X0, AREIA, X1 - X0, Z1 - AREIA, "cdb985"])

# --------------------------------------------------------------------------------- casas e gangue
## Um modelo de lote (casa, barraco ou largo) centrado em centre, de frente para front. O corpo vira sólido
## (colisão, visão e cobertura); as casas ganham muros com o vão do portão e o modelo pode trazer sólidos
## extras (cerca, poste). Só a grade acima do muro deixa ver.
static func add_house(model: String, centre: Vector2, front: Vector2, solids: Array, houses: Array) -> void:
	var spec: Dictionary = house_specs()[model]
	var angle := atan2(front.x, front.y)
	var body: Array = spec.body
	var kind := String(spec.get("type", "house"))
	# Retângulos no espaço do lote (frente em +z).
	var parts := [[Rect2(Vector2(body[0], body[1]), Vector2(body[2] - body[0], body[3] - body[1])), float(spec.top), kind]]
	if spec.has("gate"):
		var gate := float(spec.gate)
		var gate_half := float(spec.get("gate_w", 1.7)) * .5
		var front_h := float(spec.muro_h)
		var side_h := float(spec.side_h)
		var half := LOT * .5
		parts.append_array([
			[Rect2(-half, half - .15, gate - gate_half + half, .15), front_h, "muro"],
			[Rect2(gate + gate_half, half - .15, half - gate - gate_half, .15), front_h, "muro"],
			[Rect2(-half, -half, .1, LOT - .15), side_h, "muro"],
			[Rect2(half - .1, -half, .1, LOT - .15), side_h, "muro"],
			[Rect2(-half + .1, -half, LOT - .2, .1), side_h, "muro"],
		])
	for extra in spec.get("solids", []):
		parts.append([Rect2(Vector2(extra[0], extra[1]), Vector2(float(extra[2]) - float(extra[0]), float(extra[3]) - float(extra[1]))), float(extra[4]), String(extra[5])])
	for part in parts:
		var r := _turn(part[0], angle, centre)
		_solid(solids, r, part[1], part[2], "", {"model": model} if part[2] == kind else {})
	houses.append({"model": model, "p": [centre.x, centre.y], "angle": angle, "top": float(spec.top)})

## Gira um retângulo do lote e o leva para o centro do lote no mapa (a caixa que contém o resultado).
static func _turn(r: Rect2, angle: float, centre: Vector2) -> Rect2:
	var c := cos(angle)
	var s := sin(angle)
	var out := Rect2()
	for k in 4:
		var p := Vector2(r.position.x if k % 2 == 0 else r.end.x, r.position.y if k < 2 else r.end.y)
		# Mesma rotação que Basis(Vector3.UP, angle) aplica a (x, 0, z).
		var q := centre + Vector2(p.x * c + p.y * s, -p.x * s + p.y * c)
		out = Rect2(q, Vector2.ZERO) if k == 0 else out.expand(q)
	return out

static func _shuffle(names: Array, rng: RandomNumberGenerator) -> void:
	for k in range(names.size() - 1, 0, -1):
		var j := rng.randi() % (k + 1)
		var tmp = names[k]
		names[k] = names[j]
		names[j] = tmp

## A praça do Centro: calçadão em ondas, árvores, bancos, chafariz, banca de jornal; três homens na banca.
static func _praca(L: Dictionary, inner: Rect2, rng: RandomNumberGenerator) -> void:
	var solids: Array = L.solids
	var enemies: Array = L.enemies
	var c := inner.get_center()
	for k in 9:
		var z := c.y - 8.8 + k * 2.2
		for s in 14:
			var x := c.x - 13.0 + s * 2.0
			_mark(L, Vector2(x, z + sin(float(s) * 1.1 + float(k)) * .35), Vector2(1.9, .5), "2a2a2a" if (k + s) % 2 == 0 else "efe9dc")
	_solid(solids, Rect2(c - Vector2(1.6, 1.6), Vector2(3.2, 3.2)), .8, "fountain", "d8d2c4")
	_solid(solids, Rect2(c + Vector2(4.5, -6.5), Vector2(3.0, 2.0)), 2.6, "kiosk", "2e7d4f")
	for gx in [-11.0, -7.0, 0.0, 7.0, 11.0]:
		for gz in [-7.0, 0.0, 7.0]:
			if gx == 0.0 and gz == 0.0: continue
			if gx == 7.0 and gz == -7.0: continue   # lugar da banca
			var at: Vector2 = c + Vector2(gx, gz) + Vector2(rng.randf_range(-.6, .6), rng.randf_range(-.6, .6))
			_solid(solids, Rect2(at - Vector2(.25, .25), Vector2(.5, .5)), 3.0, "tree", "", {"crown": rng.randf_range(2.2, 3.2)})
	for at in [c + Vector2(-3.5, 3.5), c + Vector2(3.5, 3.5), c + Vector2(-3.5, -3.5)]:
		_solid(solids, Rect2(at - Vector2(.9, .25), Vector2(1.8, .5)), .5, "bench", "8a5a32")
	# Gente dando a volta no chafariz.
	var ring := [[c.x - 5.0, c.y - 2.5], [c.x + 5.0, c.y - 2.5], [c.x + 5.0, c.y + 5.0], [c.x - 5.0, c.y + 5.0]]
	for k in 2:
		L.civilians.append({"p": [ring[k * 2][0], ring[k * 2][1]], "angle": 0.0, "pose": "", "route": ring, "leg": (k * 2 + 1) % 4, "dir": 1,
			"model": PEDESTRIANS[(L.civilians.size() + 3) % PEDESTRIANS.size()], "speed": rng.randf_range(.9, 1.2)})
	# Ponto de táxi na rua do lado leste da praça.
	for k in 2:
		var at := Vector2(inner.end.x + SIDEWALKS.praca + 1.35, c.y + 2.0 + k * 6.5)
		L.cars.append({"p": [at.x, at.y], "angle": PI / 2, "kind": "taxi", "paint": k})
	var kiosk := c + Vector2(6.0, -3.5)
	enemies.append(_enemy(kiosk + Vector2(-1.0, 0.0), 0.0, [kiosk + Vector2(-1.0, 0.0), kiosk + Vector2(-4.0, 1.0)], .55))
	enemies.append(_enemy(kiosk + Vector2(1.2, .6), PI, [kiosk + Vector2(1.2, .6)], .6))
	enemies.append(_enemy(c + Vector2(-5.0, 5.5), PI / 2, [c + Vector2(-5.0, 5.5), c + Vector2(5.0, 5.5), c + Vector2(5.0, -1.0)], .5))

## A boca, no subúrbio pobre colado na favela: um U de prédios em volta de um pátio aberto para o sul,
## caixotes de cobertura, uma carcaça queimada e quatro homens.
static func _boca(L: Dictionary, inner: Rect2) -> void:
	var solids: Array = L.solids
	var enemies: Array = L.enemies
	var p := inner.position + Vector2((inner.size.x - 20.0) * .5, 0)
	_solid(solids, Rect2(p, Vector2(20, 5)), 9.4, "building", "e8b98a")
	_solid(solids, Rect2(p + Vector2(0, 5), Vector2(6, 12)), 6.4, "building", "f2c6c2")
	_solid(solids, Rect2(p + Vector2(14, 5), Vector2(6, 12)), 6.4, "building", "f3efe6")
	_solid(solids, Rect2(p + Vector2(9.8, 8.0), Vector2(1.7, 4.3)), 1.2, "wreck", "")
	for at in [Vector2(7.0, 7.0), Vector2(4.0, 13.0)]:
		_solid(solids, Rect2(p + at, Vector2(1.2, 1.2)), 1.0, "crate", "9b7a52")
	var yard := p + Vector2(10, 11)
	enemies.append(_enemy(yard + Vector2(-2.5, -4.5), PI / 2, [yard + Vector2(-2.5, -4.5)], .45))
	enemies.append(_enemy(yard + Vector2(2.5, -3.5), PI / 2, [yard + Vector2(2.5, -3.5), yard + Vector2(3.2, 2.0)], .5))
	enemies.append(_enemy(yard + Vector2(-1.5, 5.0), PI / 2, [yard + Vector2(-1.5, 5.0), yard + Vector2(2.5, 5.0)], .4))
	enemies.append(_enemy(yard + Vector2(0.5, 8.0), PI / 2, [yard + Vector2(0.5, 8.0), yard + Vector2(-7.0, 8.0)], .45, "rifle"))

## Dois homens andando pelo meio das ruas do subúrbio.
static func _street_patrols(enemies: Array) -> void:
	var a := Vector2(-80, 6)
	var b := Vector2(-10, 6)
	enemies.append(_enemy(a, 0.0, [a, b], .6))
	var c := Vector2(-96, -170)
	var d := Vector2(-96, -110)
	enemies.append(_enemy(c, PI / 2, [c, d], .6))

static func _enemy(p: Vector2, angle: float, patrol: Array, reaction: float, weapon := "pistol") -> Dictionary:
	return {"p": [p.x, p.y], "angle": angle, "patrol": patrol.map(func(q: Vector2): return [q.x, q.y]), "reaction": reaction, "weapon": weapon}

## Os moradores da favela cujo caminho encosta num sólido ou num carro parado ficam de fora.
static func _drop_blocked(civilians: Array, first: int, cars: Array, first_car: int, solids: Array) -> void:
	var rects: Array = solids.map(func(e): return Rect2(e.r[0], e.r[1], e.r[2], e.r[3]).grow(.32))
	var parked: Array = cars.slice(first_car).map(func(c): return Vector2(c.p[0], c.p[1]))
	for i in range(civilians.size() - 1, first - 1, -1):
		var route: Array = civilians[i].route
		var span := Rect2(route[0][0], route[0][1], 0, 0)
		for q in route: span = span.expand(Vector2(q[0], q[1]))
		var near: Array = rects.filter(func(r: Rect2): return r.intersects(span.grow(1.0)))
		var clear := true
		for k in route.size():
			var a := Vector2(route[k][0], route[k][1])
			var b := Vector2(route[(k + 1) % route.size()][0], route[(k + 1) % route.size()][1])
			for s in 11:
				var p := a.lerp(b, s / 10.0)
				if near.any(func(r: Rect2): return r.has_point(p)) or parked.any(func(c: Vector2): return c.distance_to(p) < 3.0):
					clear = false
					break
			if not clear: break
		if not clear: civilians.remove_at(i)
