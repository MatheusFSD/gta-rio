extends RefCounted
## O lado leste da cidade, na beira da baía:
##  - a Central do Brasil, onde a linha do trem termina: plataformas, trens parados, a gare, o prédio com a
##    torre do relógio, e o terminal de ônibus ao lado;
##  - a avenida beira-mar e o cais, com armazéns, guindastes e um navio no porto;
##  - a Praça XV com o Paço e a estação das barcas para Niterói;
##  - a ponte Rio–Niterói saindo da Av. Brasil por cima da baía, até o muro do fim do mapa;
##  - Botafogo: a ligação do Centro com a Zona Sul, de ruas curvas, com o Aterro acompanhando a enseada.
## Tudo em caixa simples, como o resto. Coordenadas do mapa (metros).
const CityLayout = preload("res://scripts/city/city_layout.gd")
const CityFavela = preload("res://scripts/city/city_favela.gd")

## Botafogo: a linha da costa (a enseada), o Aterro por dentro dela e as ruas que ligam o Centro (ruas
## norte-sul que chegam em z 96) e a Zona Sul (ruas leste-oeste que chegam em x 316) ao Aterro.
const COSTA := [[524, 88], [521, 120], [503, 148], [484, 172], [480, 196], [492, 220], [522, 238], [562, 244]]
const ATERRO := [[508, 88], [505, 120], [488, 146], [468, 170], [463, 196], [474, 220], [500, 238], [530, 252]]
const RUAS := [
	{"w": 10.0, "pts": [[314, 214], [345, 212], [372, 204], [398, 198], [425, 200], [452, 205], [465, 205]]},   # como a São Clemente
	{"w": 10.0, "pts": [[314, 180], [340, 176], [366, 166], [392, 160], [420, 162], [448, 168], [468, 170]]},   # como a Voluntários
	{"w": 9.0, "pts": [[384, 92], [380, 120], [388, 145], [378, 170], [381, 200], [372, 226], [374, 252]]},     # desce até a Atlântica
	{"w": 9.0, "pts": [[446, 92], [440, 118], [428, 142], [418, 163]]},
	{"w": 9.0, "pts": [[322, 92], [330, 122], [346, 148], [366, 167]]},
]
const ATERRO_W := 14.0
const SIDEWALK := 3.2

static func build(L: Dictionary, rng: RandomNumberGenerator) -> void:
	_central(L)
	_rodoviaria(L, rng)
	CityLayout._block(L, Rect2(452, CityLayout.TREM.x, CityLayout.LAND_X - 452, CityLayout.TREM.y - CityLayout.TREM.x), "centro", rng)
	_cais(L)
	_praca15(L, rng)
	_ponte(L)
	_botafogo(L, rng)

# ---------------------------------------------------------------------------- Central do Brasil
## A linha termina aqui: plataformas (duas laterais e três ilhas entre as vias) com cobertura, para-choques
## no fim dos trilhos, a gare, dois trens parados e o prédio da estação com a torre do relógio.
static func _central(L: Dictionary) -> void:
	var t := CityLayout.TREM
	var x0 := 300.0
	var xe := 372.0
	for pz in [Vector2(t.x + .3, t.x + 3.0), Vector2(t.y - 3.3, t.y - .3), Vector2(-53.45, -52.05), Vector2(-48.95, -47.55), Vector2(-44.45, -43.05)]:
		CityLayout._solid(L.solids, Rect2(x0, pz.x, xe - x0, pz.y - pz.x), .9, "plataforma", "a8a294")
		var mid: float = (pz.x + pz.y) * .5
		CityLayout._deco(L, Vector3((x0 + xe) * .5, 4.6, mid), Vector3(xe - x0, .25, maxf(pz.y - pz.x + 1.4, 3.0)), "dcd8cc")
		var c := x0 + 4.0
		while c < xe:
			CityLayout._deco(L, Vector3(c, 2.75, mid), Vector3(.3, 3.7, .3), "6f7478")
			c += 12.0
	for z in CityLayout.TRILHOS:
		CityLayout._deco(L, Vector3(xe + .4, .6, z), Vector3(.6, 1.2, 2.6), "c0392b")
	# A gare: o saguão entre o fim das plataformas e o prédio, coberto.
	CityLayout._paint(L, Rect2(xe, t.x + .3, CityLayout.TREM_END - xe, t.y - t.x - .6), .06, "c9c3b4")
	CityLayout._deco(L, Vector3((xe + CityLayout.TREM_END) * .5, 9.0, (t.x + t.y) * .5), Vector3(CityLayout.TREM_END - xe, .4, t.y - t.x), "dcd8cc")
	for z in [t.x + 1.0, t.y - 1.0]: CityLayout._deco(L, Vector3(xe + 1.0, 4.5, z), Vector3(.5, 9.0, .5), "6f7478")
	for track in [-50.5, -46.0]: _train(L, x0 + 4.0, track, 3)
	# O prédio e a torre do relógio, de frente para a Presidente Vargas.
	var b := CityLayout.CENTRAL
	CityLayout._solid(L.solids, b, 15.4, "building", "e8e2d0")
	var tower := Rect2(b.position.x + 2.0, b.end.y - 12.0, 10.0, 10.0)
	CityLayout._solid(L.solids, tower, 48.4, "building", "e8e2d0")
	var tc := tower.get_center()
	for side in [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]:
		var face: Vector2 = tc + side * 5.08
		var size := Vector3(6.0, 6.0, .1) if side.x == 0 else Vector3(.1, 6.0, 6.0)
		CityLayout._deco(L, Vector3(face.x, 42.0, face.y), size, "f6f1e2", false)
		var hand := Vector3(.4, 2.6, .12) if side.x == 0 else Vector3(.12, 2.6, .4)
		CityLayout._deco(L, Vector3(face.x + side.x * .06, 42.9, face.y + side.y * .06), hand, "2a2a2a", false)
		var hand2 := Vector3(2.0, .4, .12) if side.x == 0 else Vector3(.12, .4, 2.0)
		CityLayout._deco(L, Vector3(face.x + side.x * .06 + (.9 if side.x == 0 else 0.0), 42.0, face.y + side.y * .06 + (0.0 if side.x == 0 else .9)), hand2, "2a2a2a", false)
	L.map.append([b.position.x, b.position.y, b.size.x, b.size.y, "c9c3b4"])

## Uma composição de n carros na via z, a partir de x.
static func _train(L: Dictionary, x: float, z: float, n: int) -> void:
	for k in n:
		var r := Rect2(x + k * 20.0, z - 1.45, 19.0, 2.9)
		CityLayout._solid(L.solids, r, 3.6, "trem", "cfd2d5")
		CityLayout._deco(L, Vector3(r.get_center().x, 2.2, z), Vector3(19.05, .5, 2.95), "1f5fa8", false)
		CityLayout._deco(L, Vector3(r.get_center().x, 2.9, z), Vector3(18.4, .45, 2.96), "2b3036", false)

## O terminal de ônibus ao lado da Central: pátio de concreto, três baias cobertas e os ônibus parados.
static func _rodoviaria(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var r := CityLayout.RODOVIARIA
	CityLayout._paint(L, r, .05, "9d978b")
	CityLayout._paint(L, r.grow(-.15), .055, "b9b3a5")
	var colors := ["f2c94c", "2f80ed", "e8e4d8", "27ae60", "eb5757"]
	for k in 3:
		var z := r.position.y + 4.5 + k * 9.0
		CityLayout._paint(L, Rect2(r.position.x + 3.0, z - 1.0, r.size.x - 6.0, 2.0), .2, "a8a294")   # a ilha de embarque
		CityLayout._deco(L, Vector3(r.get_center().x, 4.2, z), Vector3(r.size.x - 6.0, .25, 4.0), "e8e6e0")
		var x := r.position.x + 5.0
		while x < r.end.x - 5.0:
			CityLayout._deco(L, Vector3(x, 2.1, z), Vector3(.3, 4.0, .3), "2f5f9a")
			x += 10.0
		var bx := r.position.x + 4.0 + rng.randf_range(0, 4)
		while bx < r.end.x - 15.0:
			if rng.randf() < .75:
				var bus := Rect2(bx, z + 1.6, 12.0, 2.6)
				var col: String = colors[rng.randi() % colors.size()]
				CityLayout._solid(L.solids, bus, 3.2, "onibus", col)
				CityLayout._deco(L, Vector3(bus.get_center().x, 2.2, bus.get_center().y), Vector3(11.6, .9, 2.62), "2b3036", false)   # janelas
			bx += 14.0
	CityLayout._lamps(L, r, 26.0)
	L.map.append([r.position.x, r.position.y, r.size.x, r.size.y, "b9b3a5"])

# ----------------------------------------------------------------------------- cais e porto
## A avenida beira-mar (de cima a baixo do Centro), o cais com mureta, a água, guindastes e um navio.
static func _cais(L: Dictionary) -> void:
	var land := CityLayout.LAND_X
	var coast := CityLayout.COAST_X
	var z0 := CityLayout.Z0
	CityLayout._dashes(L, 1, land + 8.0, z0, 92.0, [[-212.0, 32.0], [-250.0, 8.0]], "f0d24a", 3.0, 4.0)
	CityLayout._paint(L, Rect2(land + 16.0, z0, coast - land - 16.0, 92.0 - z0), .055, "b8b2a6")
	var gap := Vector2(54.0, 80.0)   # o píer das barcas
	for seg in [Vector2(z0, gap.x), Vector2(gap.y, 92.0)]:
		CityLayout._deco(L, Vector3(coast - .3, .4, (seg.x + seg.y) * .5), Vector3(.6, .8, seg.y - seg.x), "8f8b82")
	# A água: sólido baixo (ninguém anda, carro para na mureta), desenhada no chão.
	CityLayout._solid(L.solids, Rect2(coast, z0, CityLayout.X1 - coast, 90.0 - z0), .4, "agua", "3e6f86")
	CityLayout._paint(L, Rect2(coast, z0 - 600.0, 900.0, 690.0), .035, "3e6f86", false)
	L.map.append([coast, z0, CityLayout.X1 - coast, 90.0 - z0, "3e6f86"])
	L.map.append([land, z0, 16.0, 92.0 - z0, "3b3e42"])
	# Guindastes amarelos no cais do porto (longe da ponte) e um navio atracado.
	var z := z0 + 20.0
	while z < -100.0:
		if absf(z + 212.0) > 26.0:
			for dx in [-3.0, 3.0]:
				for dz in [-3.0, 3.0]: CityLayout._deco(L, Vector3(coast - 4.0 + dx * .6, 6.0, z + dz), Vector3(.5, 12.0, .5), "f0b429")
			CityLayout._deco(L, Vector3(coast - 4.0, 12.5, z), Vector3(5.0, 1.6, 7.0), "f0b429")
			CityLayout._deco(L, Vector3(coast + 10.0, 14.0, z), Vector3(32.0, .8, 1.2), "f0b429")
			CityLayout._deco(L, Vector3(coast - 4.0, 14.2, z), Vector3(3.0, 2.0, 3.0), "c0392b")
		z += 34.0
	var ship := Vector3(coast + 13.0, 0, -150.0)
	CityLayout._deco(L, ship + Vector3(0, 2.5, 0), Vector3(16.0, 5.0, 74.0), "7a2e2a")
	CityLayout._deco(L, ship + Vector3(0, 5.2, 0), Vector3(15.6, .4, 73.6), "5a5f63")
	CityLayout._deco(L, ship + Vector3(0, 9.0, 30.0), Vector3(12.0, 8.0, 10.0), "e8e6e0")
	var cols := ["2f80ed", "c0392b", "27ae60", "f2994a", "8e44ad"]
	for k in 9:
		CityLayout._deco(L, ship + Vector3(-4.0 + (k % 3) * 4.0, 6.7, -26.0 + (k / 3) * 13.0), Vector3(3.6, 2.6, 12.0), cols[k % cols.size()])

# --------------------------------------------------------------------------------- Praça XV
## A praça na beira da avenida, com o Paço, chafariz, árvores e bancos; do outro lado, a estação das
## barcas sobre o píer e duas barcas esperando para Niterói.
static func _praca15(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var r := CityLayout.PRACA15
	CityLayout._paint(L, r, .05, "9d978b")
	CityLayout._paint(L, r.grow(-.15), .058, "c4bdae")
	L.map.append([r.position.x, r.position.y, r.size.x, r.size.y, "d8d2c4"])
	var paco := Rect2(r.position.x + 4.0, r.position.y + 4.0, 26.0, 12.0)
	CityLayout._solid(L.solids, paco, 9.4, "building", "f3efe6")
	CityLayout._deco(L, Vector3(paco.get_center().x, 10.0, paco.get_center().y), Vector3(paco.size.x + .6, 1.2, paco.size.y + .6), "b5643f")
	var c := Vector2(r.get_center().x + 4.0, r.end.y - 16.0)
	CityLayout._solid(L.solids, Rect2(c - Vector2(1.6, 1.6), Vector2(3.2, 3.2)), .8, "fountain", "d8d2c4")
	for gx in [-14.0, -7.0, 7.0, 14.0]:
		for gz in [-8.0, 6.0]:
			CityLayout._tree_at(L, c + Vector2(gx, gz) + Vector2(rng.randf_range(-.5, .5), rng.randf_range(-.5, .5)), rng, rng.randf_range(2.6, 3.4))
	for at in [c + Vector2(-2.5, 2.6), c + Vector2(2.5, 2.6)]:
		CityLayout._solid(L.solids, Rect2(at - Vector2(.9, .25), Vector2(1.8, .5)), .5, "bench", "8a5a32")
	CityLayout._lamps(L, r, 20.0)
	var ring := [[c.x - 5.0, c.y - 4.0], [c.x + 5.0, c.y - 4.0], [c.x + 5.0, c.y + 4.0], [c.x - 5.0, c.y + 4.0]]
	L.civilians.append({"p": ring[0], "angle": 0.0, "pose": "", "route": ring, "leg": 1, "dir": 1, "model": "maid", "speed": 1.0})
	# A estação das barcas no píer, e as barcas.
	var station := Rect2(CityLayout.LAND_X + 16.0, 55.0, 16.0, 24.0)
	CityLayout._solid(L.solids, station, 7.4, "building", "d9c7a7")
	CityLayout._deco(L, Vector3(station.get_center().x, 7.9, station.get_center().y), Vector3(17.0, 1.0, 25.0), "5a7a8c")
	for k in 2:
		var bz := 60.0 + k * 13.0
		var hull := Vector3(CityLayout.COAST_X + 26.0, 0, bz)
		CityLayout._deco(L, hull + Vector3(-12.0, .7, 0), Vector3(8.0, .3, 2.4), "9c9890", false)   # passarela do píer
		CityLayout._deco(L, hull + Vector3(0, 1.3, 0), Vector3(18.0, 2.6, 7.0), "f3efe6")
		CityLayout._deco(L, hull + Vector3(0, 1.6, 0), Vector3(18.1, .6, 7.1), "1f5fa8", false)
		CityLayout._deco(L, hull + Vector3(1.0, 3.5, 0), Vector3(12.0, 2.0, 5.6), "e8e6e0")
		CityLayout._deco(L, hull + Vector3(1.0, 4.6, 0), Vector3(12.4, .3, 6.0), "2f5f9a")

# ------------------------------------------------------------------------ ponte Rio–Niterói
## Sai do meio da Av. Brasil (as faixas de fora seguem no chão até a avenida beira-mar): rampa de 80 m até
## PONTE_H, tabuleiro por cima da baía, pilares na água. No limite do mapa, um muro listrado atravessa o
## tabuleiro (e é colisão); a ponte continua no cenário, sumindo na direção de Niterói.
static func _ponte(L: Dictionary) -> void:
	var z := (CityLayout.AVB.x + CityLayout.AVB.y) * .5
	var w := 14.0
	var h := CityLayout.PONTE_H
	var x0 := CityLayout.PONTE_X0
	var land := CityLayout.LAND_X
	var run := land - x0
	var slope := atan2(h, run)
	var ramp_c := Vector3((x0 + land) * .5, h * .5 - .35, z)
	var ramp_s := Vector3(w, .7, sqrt(run * run + h * h))
	CityLayout._deco(L, ramp_c, ramp_s, "a39e94", true, PI / 2, -slope)
	L.physics.append({"c": ramp_c, "s": ramp_s, "pitch": -slope, "yaw": PI / 2})
	var tall := run * (1.0 - .6 / h)
	CityLayout._solid(L.solids, Rect2(land - tall, z - w * .5, tall, w), .95, "rampa", "a39e94")
	var far := 520.0   # o tabuleiro desenhado vai até aqui, bem depois do fim do mapa
	CityLayout._deco(L, Vector3(land + far * .5, h - .6, z), Vector3(far, 1.2, w), "a39e94")
	CityLayout._deco(L, Vector3(land + far * .5, h - 2.4, z), Vector3(far, 2.4, w - 5.0), "8a857c")   # a viga-caixão
	var inside := CityLayout.X1 + 2.0 - land
	L.physics.append({"c": Vector3(land + inside * .5, h - .6, z), "s": Vector3(inside, 1.2, w), "pitch": 0.0})
	for side in [-1.0, 1.0]:
		var rz: float = z + side * (w * .5 - .2)
		CityLayout._deco(L, Vector3(land + far * .5, h + .45, rz), Vector3(far, .9, .4), "c9c4b8")
		L.physics.append({"c": Vector3(land + inside * .5, h + .45, rz), "s": Vector3(inside, .9, .4), "pitch": 0.0})
	var x := land + 40.0
	while x < land + far:
		CityLayout._deco(L, Vector3(x, (h - 3.6) * .5, z), Vector3(3.0, h - 3.6, 7.0), "8a857c")
		x += 48.0
	var d := land + 3.0
	while d < land + far - 3.0:
		for lane in [-3.4, 0.0, 3.4]:
			if lane != 0.0: CityLayout._deco(L, Vector3(d, h + .01, z + lane), Vector3(3.0, .02, .15), "e9e4d6", false)
		CityLayout._deco(L, Vector3(d, h + .01, z), Vector3(3.0, .02, .15), "f0d24a", false)
		d += 7.0
	# O muro do fim do mapa, em cima da ponte: listrado de vermelho e branco.
	var wall_x := CityLayout.X1 - 4.0
	CityLayout._deco(L, Vector3(wall_x, h + 2.0, z), Vector3(1.0, 4.0, w), "e8e4d8")
	for k in 5:
		CityLayout._deco(L, Vector3(wall_x - .02, h + .4 + k * .8, z), Vector3(1.04, .4, w + .02), "c0392b")
	L.physics.append({"c": Vector3(wall_x, h + 2.0, z), "s": Vector3(1.0, 4.0, w), "pitch": 0.0})
	L.map.append([x0, z - w * .5, CityLayout.X1 - x0, w, "a39e94"])

# ------------------------------------------------------------------------------------ Botafogo
## A ligação do Centro com a Zona Sul. Nada de quadra: as ruas são curvas (Catmull-Rom, como as da favela),
## os prédios ocupam o que sobra entre elas, com recuo e jardim, e o Aterro corre junto da enseada com
## um parque de grama e árvores do lado da água.
static func _botafogo(L: Dictionary, rng: RandomNumberGenerator) -> void:
	var o := Vector2.ZERO
	var coast := CityFavela._smooth(COSTA, o, 2.0)
	var aterro := CityFavela._smooth(ATERRO, o, 2.0)
	var z_top := CityLayout.MORRO.x
	var z_end := CityLayout.ATLANTICA.x
	# Chão, faixa a faixa de 2 m: calçada até o Aterro, parque até a água, água até o fim do mapa.
	var z := z_top - 6.0
	while z < z_end - .01:
		var zc := z + 1.0
		var cx := _x_at(coast, zc)
		var ax := _x_at(aterro, zc)
		var x_from := CityLayout.OESTE_X1 if z >= z_top else CityLayout.LAND_X + 16.0
		if z >= z_top and ax - ATERRO_W * .5 > x_from: CityLayout._paint(L, Rect2(x_from, z, ax - ATERRO_W * .5 - x_from, 2.0), .05, "b9b2a2")
		if cx > ax + ATERRO_W * .5: CityLayout._paint(L, Rect2(ax + ATERRO_W * .5, z, cx - ax - ATERRO_W * .5, 2.0), .052, "5f8f4a")
		if z >= 90.0:
			CityLayout._paint(L, Rect2(cx, z, 900.0, 2.0), .035, "3e6f86")
			if cx < CityLayout.X1 - .5: CityLayout._solid(L.solids, Rect2(cx, z, CityLayout.X1 - cx, 2.0), .4, "agua", "3e6f86")
		z += 2.0
	L.map.append([CityLayout.OESTE_X1, z_top, 160.0, z_end - z_top, "8a7a66"])
	# As ruas: asfalto, meio-fio e o tracejado do meio. O Aterro tem canteiro e duas faixas para cada lado.
	var roads: Array = [{"pts": aterro, "w": ATERRO_W}]
	for spec in RUAS: roads.append({"pts": CityFavela._smooth(spec.pts, o, 2.0), "w": float(spec.w)})
	for road in roads:
		var half: float = float(road.w) * .5
		L.ribbons.append({"pts": road.pts, "half": half + .25, "y": .056, "color": "9d978b", "dash": false})
		L.ribbons.append({"pts": road.pts, "half": half, "y": .06, "color": "3b3e42", "dash": false})
		if road.w > 12.0:
			L.ribbons.append({"pts": road.pts, "half": .8, "y": .064, "color": "a8a294", "dash": false})
			for off in [-3.6, 3.6]: L.ribbons.append({"pts": CityFavela._offset(road.pts, off), "half": .08, "y": .064, "color": "e9e4d6", "dash": true})
		else:
			L.ribbons.append({"pts": road.pts, "half": .08, "y": .064, "color": "e9e4d6", "dash": true})
		L.lines.append({"pts": road.pts, "w": road.w, "kind": "asfalto"})
	# Os prédios: um lote de cada vez, onde couber, longe das ruas e da água.
	var segs := {}
	for road in roads:
		var pts: PackedVector2Array = road.pts
		for i in pts.size() - 1:
			var e := {"a": pts[i], "b": pts[i + 1], "r": float(road.w) * .5 + SIDEWALK}
			for cx in range(floori(minf(pts[i].x, pts[i + 1].x) / 16.0) - 1, floori(maxf(pts[i].x, pts[i + 1].x) / 16.0) + 2):
				for cz in range(floori(minf(pts[i].y, pts[i + 1].y) / 16.0) - 1, floori(maxf(pts[i].y, pts[i + 1].y) / 16.0) + 2):
					var key := Vector2i(cx, cz)
					if not segs.has(key): segs[key] = []
					segs[key].append(e)
	var placed: Array = []
	var spots: Array = []
	var gz := z_top + 3.0
	while gz < z_end - 6.0:
		var gx := CityLayout.OESTE_X1 + 4.0
		while gx < 520.0:
			spots.append(Vector2(gx, gz) + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5)))
			gx += 5.0
		gz += 5.0
	CityLayout._shuffle(spots, rng)
	for p: Vector2 in spots:
		var size := Vector2(rng.randf_range(10.0, 18.0), rng.randf_range(10.0, 18.0))
		var r := Rect2(p - size * .5, size)
		if r.position.x < CityLayout.OESTE_X1 + 1.5 or r.position.y < z_top + 1.5 or r.end.y > z_end - 2.0: continue
		if r.end.x > minf(_x_at(aterro, r.position.y), _x_at(aterro, r.end.y)) - ATERRO_W * .5 - SIDEWALK: continue
		if placed.any(func(q: Rect2): return q.grow(2.0).intersects(r)): continue
		if not _clear(segs, r): continue
		placed.append(r)
		var tall := rng.randf()
		var h := snappedf(rng.randf_range(7.0, 13.0) if tall < .35 else rng.randf_range(15.0, 36.0), 3.0) + .4
		var facades: Array = CityLayout.NOBRE_FACADES if rng.randf() < .6 else CityLayout.FACADES
		CityLayout._solid(L.solids, r, h, "building", String(facades[rng.randi() % facades.size()]))
	# Árvores e postes nas calçadas, e no parque do Aterro.
	var first_walker: int = L.civilians.size()
	for road in roads:
		var pts: PackedVector2Array = road.pts
		var half: float = float(road.w) * .5
		for i in range(2, pts.size() - 2):
			var n := CityFavela.normal_at(pts, i)
			for side in [-1.0, 1.0]:
				if i % 5 == 0:
					var at: Vector2 = pts[i] + n * side * (half + 1.7)
					if _free_spot(at, placed, segs, half + 1.2): CityLayout._tree_at(L, at, rng)
				if i % 13 == 7:
					var lamp: Vector2 = pts[i] + n * side * (half + .6)
					if _free_spot(lamp, placed, segs, half + .3):
						var face := CityFavela._axis(-n * side)
						CityLayout._solid(L.solids, Rect2(lamp - Vector2(.12, .12), Vector2(.24, .24)), 5.0, "lamp", "", {"facing": [face.x, face.y]})
	for i in range(0, aterro.size(), 4):
		var park := Vector2((_x_at(aterro, aterro[i].y) + ATERRO_W * .5 + _x_at(coast, aterro[i].y)) * .5, aterro[i].y)
		if aterro[i].y > z_top - 4.0 and aterro[i].y < z_end - 6.0 and _x_at(coast, aterro[i].y) - park.x > 3.0: CityLayout._tree_at(L, park, rng)
	# Gente andando pelas calçadas das ruas curvas, ida e volta.
	for k in 4:
		var road: Dictionary = roads[1 + k % (roads.size() - 1)]
		var pts: PackedVector2Array = road.pts
		var off := float(road.w) * .5 + 1.6
		var side := 1.0 if k < 2 else -1.0
		var go: Array = []
		var i0 := 4 + k * 3
		for i in range(i0, mini(i0 + 18, pts.size() - 4), 2):
			var q: Vector2 = pts[i] + CityFavela.normal_at(pts, i) * side * off
			go.append([q.x, q.y])
		if go.size() < 4: continue
		var route := go.duplicate()
		for i in range(go.size() - 2, 0, -1): route.append(go[i])
		L.civilians.append({"p": route[0], "angle": 0.0, "pose": "", "route": route, "leg": 1, "dir": 1,
			"model": CityLayout.PEDESTRIANS[(k + 2) % CityLayout.PEDESTRIANS.size()], "speed": rng.randf_range(.9, 1.2)})
	CityLayout._drop_blocked(L.civilians, first_walker, L.cars, L.cars.size(), L.solids)

## x da linha (costa ou Aterro) na altura z, por interpolação entre os pontos (a linha desce em z).
static func _x_at(pts: PackedVector2Array, z: float) -> float:
	if z <= pts[0].y: return pts[0].x
	for i in pts.size() - 1:
		if z <= pts[i + 1].y: return lerpf(pts[i].x, pts[i + 1].x, (z - pts[i].y) / maxf(pts[i + 1].y - pts[i].y, .001))
	return pts[pts.size() - 1].x

static func _near(segs: Dictionary, r: Rect2) -> Array:
	var out: Array = []
	for cx in range(floori(r.position.x / 16.0), floori(r.end.x / 16.0) + 1):
		for cz in range(floori(r.position.y / 16.0), floori(r.end.y / 16.0) + 1):
			out.append_array(segs.get(Vector2i(cx, cz), []))
	return out

static func _clear(segs: Dictionary, r: Rect2) -> bool:
	for e in _near(segs, r):
		if CityFavela._rect_seg(r, e.a, e.b) < float(e.r): return false
	return true

## Um ponto de calçada livre: fora dos prédios e a pelo menos reach do eixo de qualquer rua.
static func _free_spot(p: Vector2, placed: Array, segs: Dictionary, _reach: float) -> bool:
	if placed.any(func(q: Rect2): return q.grow(.8).has_point(p)): return false
	for e in _near(segs, Rect2(p, Vector2.ZERO).grow(1.0)):
		if CityFavela._point_seg(p, e.a, e.b) < float(e.r) - SIDEWALK + .45: return false   # em cima do asfalto de alguma rua
	return true
