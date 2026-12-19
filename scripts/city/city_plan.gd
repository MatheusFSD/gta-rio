extends RefCounted
## A planta-mestra da ilha (3 x 2 km), só dados: costa, relevo, água, bairros, vias, trem, pontes.
## Metros; x cresce para leste, z para o sul (o mar aberto); o norte é a baía. Origem no canto noroeste.
## Nada aqui é desenhado em 3D ainda: tests/plan_mestre.gd gera o PNG para conferir antes de construir.
const SIZE := Vector2(3000, 2000)

## A costa da ilha (fechada, suavizada).
const ILHA := [[220, 420], [330, 250], [650, 190], [1000, 230], [1350, 170], [1560, 235], [1760, 250], [1900, 150], [2100, 130], [2230, 215], [2420, 190],
	[2640, 300], [2740, 520], [2840, 700], [2800, 860], [2640, 900], [2540, 1000], [2560, 1130], [2680, 1220],
	[2760, 1330], [2700, 1480], [2510, 1550], [2310, 1610], [2135, 1735], [1900, 1700], [1650, 1690], [1450, 1750],
	[1250, 1810], [950, 1830], [600, 1810], [330, 1720], [180, 1500], [140, 1150], [160, 800]]
## O continente nas duas pontas das pontes: mata fechada e a boca de um túnel em obras.
const CONTINENTE := [
	[[2925, 140], [3000, 140], [3000, 580], [2955, 540], [2915, 340]],
	[[0, 190], [75, 235], [95, 350], [55, 470], [0, 505]]]

## Relevo: a serra com a mata (ninguém constrói, só a estrada passa) e os morros isolados.
const SERRA := [[620, 1050], [760, 930], [900, 960], [1010, 880], [1150, 850], [1300, 930], [1480, 880], [1560, 820], [1680, 940], [1860, 880],
	[2000, 980], [2110, 1000], [2200, 1150], [2100, 1280], [1990, 1310], [1900, 1330], [1700, 1380], [1620, 1470], [1560, 1560], [1480, 1680],
	[1330, 1730], [1250, 1600], [1160, 1500], [1050, 1520], [950, 1420], [800, 1420], [720, 1300], [650, 1250]]
const MORROS := [
	{"nome": "", "pts": [[2330, 1180], [2480, 1170], [2600, 1230], [2560, 1300], [2420, 1310], [2320, 1270]]},
	{"nome": "PAO DE ACUCAR", "pts": [[2670, 1270], [2730, 1260], [2755, 1320], [2710, 1360], [2665, 1330]]}]
const LAGOA := [[1740, 1450], [1800, 1390], [1900, 1400], [1970, 1460], [1940, 1540], [1840, 1560], [1760, 1520]]

## Bairros: polígono grosso (recortado pela costa e pelo relevo na hora de usar), cor da planta e a malha
## de ruas locais de cada um: [ângulo (graus), comprimento da quadra, fundo da quadra, torção (m), desencontro
## (0 a 1: quanto das transversais não continua na quadra seguinte)]. Comprimento 0: sem malha (traçado à
## mão ou campo). Os limites entre bairros passam em arteriais sempre que dá: a rua local morre nelas em T.
const BAIRROS := [
	{"id": "rural", "nome": "ZONA RURAL", "cor": "8fae62", "label": [330, 1180], "grade": [0, 0, 0, 0, 0],
		"pts": [[100, 150], [960, 150], [950, 365], [720, 410], [680, 960], [620, 1050], [650, 1250], [850, 1420], [560, 1560], [300, 1760], [100, 1560]]},
	{"id": "industrial", "nome": "ZONA INDUSTRIAL", "cor": "8d8f93", "label": [1150, 305], "grade": [3, 170, 95, 8, .4],
		"pts": [[950, 150], [1500, 150], [1500, 365], [1100, 345], [950, 365]]},
	{"id": "mare", "nome": "FAVELA DA MARE", "cor": "b5825a", "label": [1720, 305], "grade": [0, 0, 0, 0, 0],
		"pts": [[1500, 150], [1950, 150], [1950, 335], [1500, 365]]},
	{"id": "porto", "nome": "PORTO", "cor": "77807f", "label": [2330, 280], "grade": [-6, 150, 75, 6, .3],
		"pts": [[1950, 100], [2720, 150], [2720, 400], [2560, 425], [2300, 355], [1950, 335]]},
	{"id": "periferia", "nome": "PERIFERIA", "cor": "c2a078", "label": [900, 540], "grade": [-12, 110, 42, 22, .7],
		"pts": [[720, 410], [1100, 350], [1100, 860], [850, 900], [680, 960]]},
	{"id": "zona_norte", "nome": "ZONA NORTE", "cor": "cfa98a", "label": [1400, 480], "grade": [-3, 105, 48, 16, .55],
		"pts": [[1100, 350], [1500, 370], [1710, 345], [1700, 650], [1700, 900], [1550, 870], [1200, 850], [1100, 860]]},
	{"id": "suburbio", "nome": "SUBURBIO", "cor": "d6b98c", "label": [1880, 480], "grade": [4, 150, 46, 20, .6],
		"pts": [[1710, 345], [1900, 340], [2295, 362], [2270, 650], [2285, 880], [2300, 900], [2150, 1000], [1850, 920], [1700, 900], [1700, 650]]},
	{"id": "centro", "nome": "CENTRO", "cor": "aab4bc", "label": [2500, 500], "grade": [14, 72, 46, 0, 0],
		"pts": [[2295, 362], [2560, 435], [2790, 420], [2790, 620], [2680, 640], [2660, 900], [2560, 930], [2300, 900], [2285, 880], [2270, 650]]},
	{"id": "aeroporto", "nome": "AEROPORTO", "cor": "9a9c94", "label": [2770, 760], "grade": [0, 0, 0, 0, 0],
		"pts": [[2680, 640], [2900, 600], [2900, 880], [2660, 900]]},
	{"id": "botafogo", "nome": "BOTAFOGO", "cor": "c8c0a8", "label": [2400, 1075], "grade": [-20, 95, 50, 16, .6],
		"pts": [[2300, 900], [2560, 930], [2660, 900], [2560, 1000], [2560, 1130], [2620, 1200], [2450, 1200], [2200, 1150], [2150, 1000]]},
	{"id": "urca", "nome": "URCA", "cor": "c9d3c0", "label": [2690, 1215], "grade": [30, 70, 40, 8, .5],
		"pts": [[2560, 1130], [2700, 1180], [2800, 1340], [2700, 1400], [2620, 1300], [2600, 1210]]},
	{"id": "copacabana", "nome": "COPACABANA", "cor": "e3dcc6", "label": [2400, 1450], "grade": [-17, 115, 52, 10, .45],
		"pts": [[2200, 1300], [2640, 1300], [2740, 1500], [2300, 1650], [2130, 1760], [2100, 1560], [2180, 1400]]},
	{"id": "ipanema", "nome": "IPANEMA E LAGOA", "cor": "d3dcc0", "label": [1590, 1612], "grade": [-3, 105, 50, 10, .5],
		"pts": [[1560, 1520], [1700, 1380], [1900, 1330], [2100, 1280], [2200, 1300], [2180, 1400], [2100, 1560], [2130, 1760], [1450, 1770], [1480, 1680]]},
	{"id": "barra", "nome": "BARRA (RESTINGA)", "cor": "d9cf9c", "label": [800, 1620], "grade": [5, 230, 120, 25, .5],
		"pts": [[560, 1560], [850, 1420], [1100, 1450], [1250, 1600], [1330, 1730], [1250, 1850], [560, 1850], [300, 1760]]},
	{"id": "favela_morro", "nome": "FAVELA DO MORRO", "cor": "b5825a", "label": [2215, 1222], "grade": [0, 0, 0, 0, 0],
		"pts": [[2330, 1240], [2450, 1275], [2445, 1335], [2320, 1325]]},
	{"id": "vila", "nome": "VILA", "cor": "c2a078", "label": [430, 850], "grade": [0, 0, 0, 0, 0],
		"pts": [[370, 850], [450, 830], [510, 880], [490, 950], [400, 960]]},
]

## Vias. Tipos: expressa (pista dupla com mureta, sem lote de frente), arterial, estrada (sinuosa, de serra
## ou de costão), terra, tunel, ponte. As locais não estão aqui: saem da grade de cada bairro.
const VIAS := [
	{"nome": "AV. BRASIL", "tipo": "expressa", "pts": [[2560, 430], [2300, 360], [1900, 340], [1500, 370], [1100, 350], [750, 400], [480, 520], [330, 435]]},
	{"nome": "PONTE RIO-NITEROI", "tipo": "ponte", "pts": [[2560, 430], [2740, 395], [2960, 345]]},
	{"nome": "PONTE OESTE", "tipo": "ponte", "pts": [[330, 435], [200, 390], [60, 350]]},
	{"nome": "PRES. VARGAS", "tipo": "arterial", "pts": [[2725, 585], [2450, 605], [2270, 650]]},
	{"nome": "AV. SUBURBANA", "tipo": "arterial", "pts": [[2270, 650], [2000, 700], [1700, 740], [1400, 770], [1100, 740], [880, 720], [700, 640], [480, 520]]},
	{"nome": "BEIRA-MAR E ATERRO", "tipo": "arterial", "pts": [[2560, 430], [2690, 470], [2670, 640], [2640, 880], [2530, 990], [2520, 1130], [2610, 1215], [2650, 1300]]},
	{"nome": "", "tipo": "arterial", "pts": [[2520, 1130], [2480, 1170]]},
	{"nome": "TUNEL NOVO", "tipo": "tunel", "pts": [[2480, 1170], [2465, 1310]]},
	{"nome": "", "tipo": "arterial", "pts": [[2465, 1310], [2470, 1400], [2500, 1512]]},
	{"nome": "AV. ATLANTICA", "tipo": "arterial", "pts": [[2660, 1455], [2500, 1512], [2310, 1575], [2160, 1690], [2125, 1705]]},
	{"nome": "VIEIRA SOUTO", "tipo": "arterial", "pts": [[2125, 1705], [1900, 1668], [1650, 1658], [1490, 1705]]},
	{"nome": "AV. NIEMEYER", "tipo": "estrada", "pts": [[1490, 1705], [1380, 1752], [1260, 1785]]},
	{"nome": "AV. DAS AMERICAS", "tipo": "arterial", "pts": [[1260, 1785], [1000, 1740], [700, 1720], [450, 1620], [300, 1400]]},
	{"nome": "ESTRADA DO OESTE", "tipo": "estrada", "pts": [[300, 1400], [260, 1100], [300, 800], [380, 600], [480, 520]]},
	{"nome": "", "tipo": "arterial", "pts": [[2060, 200], [2050, 345], [2050, 690], [2055, 850], [2040, 985]]},
	{"nome": "TUNEL REBOUCAS", "tipo": "tunel", "pts": [[2040, 985], [2020, 1150], [1990, 1300]]},
	{"nome": "", "tipo": "arterial", "pts": [[1990, 1300], [1975, 1385]]},
	{"nome": "", "tipo": "arterial", "pts": [[1975, 1385], [2000, 1470], [1960, 1565], [1840, 1590], [1735, 1540], [1710, 1445], [1790, 1365], [1900, 1370], [1975, 1385]]},
	{"nome": "", "tipo": "arterial", "pts": [[1860, 1588], [1870, 1670]]},
	{"nome": "ESTRADA DA SERRA", "tipo": "estrada", "pts": [[1400, 770], [1385, 880], [1300, 960], [1380, 1060], [1260, 1150], [1320, 1260], [1200, 1350], [1180, 1480], [1100, 1600], [1000, 1740]]},
	{"nome": "", "tipo": "arterial", "pts": [[1710, 345], [1700, 650], [1700, 740]]},
	{"nome": "", "tipo": "arterial", "pts": [[1110, 235], [1100, 350], [1100, 650], [1100, 740]]},
	{"nome": "", "tipo": "arterial", "pts": [[2295, 362], [2270, 650], [2285, 880], [2390, 975], [2525, 1000]]},
	{"nome": "", "tipo": "terra", "pts": [[280, 1000], [430, 900], [600, 820], [700, 640]]},
	{"nome": "", "tipo": "terra", "pts": [[430, 900], [520, 1150], [450, 1400], [450, 1620]]},
	{"nome": "", "tipo": "terra", "pts": [[380, 600], [560, 330], [900, 290], [1100, 350]]},
]
const LARGURA := {"expressa": 32.0, "arterial": 18.0, "estrada": 10.0, "terra": 7.0, "tunel": 14.0, "ponte": 18.0}
## Rua local: largura padrão (um bairro pode trazer outra na chave "rua") e o menor pedaço que ainda é quadra.
const RUA_LOCAL := 9.0
const QUADRA_MIN := 60.0   # m2: o que sobra menor que isso (esquina, viela) não vira quadra

## O trem: sai da Central, corta zona norte e subúrbio e acaba na vila. Travessias de carro só em
## viaduto (nas arteriais) e numa passagem de nível com cancela.
const TREM := [[2440, 560], [2250, 600], [2000, 640], [1700, 600], [1400, 620], [1100, 600], [850, 640], [600, 740], [450, 880]]
const ESTACOES := [{"nome": "CENTRAL", "p": [2440, 560]}, {"nome": "", "p": [2050, 632]}, {"nome": "", "p": [1400, 620]}, {"nome": "", "p": [860, 638]}, {"nome": "", "p": [450, 880]}]
const VIADUTOS := [[2278, 594], [2050, 632], [1702, 600]]
const CANCELAS := [[1100, 600]]
## A pista do aeroporto.
const PISTA := [[2735, 655], [2790, 865]]
const PRAIAS := [
	[[2700, 1482], [2510, 1552], [2310, 1612], [2140, 1732]],
	[[2125, 1735], [1900, 1702], [1650, 1692], [1510, 1732]],
	[[1250, 1812], [950, 1832], [600, 1812], [335, 1722]]]
## Marcos: o que orienta o jogador e serve de destino de missão.
const MARCOS := [
	{"nome": "PRACA XV / BARCAS", "p": [2725, 585]}, {"nome": "MIRANTE", "p": [1320, 1260]}, {"nome": "REFINARIA", "p": [1330, 235]},
	{"nome": "ESTADIO", "p": [1580, 688]}, {"nome": "CAMPO / FEIRA", "p": [2130, 800]}, {"nome": "FAZENDA", "p": [240, 1300]}]

## Catmull-Rom; closed: a curva dá a volta.
static func smooth(raw: Array, closed := false, step := 8.0) -> PackedVector2Array:
	var p: Array = raw.map(func(q): return Vector2(q[0], q[1]))
	var n := p.size()
	var out := PackedVector2Array()
	for i in (n if closed else n - 1):
		var p0: Vector2 = p[(i - 1 + n) % n] if closed else p[maxi(i - 1, 0)]
		var p1: Vector2 = p[i]
		var p2: Vector2 = p[(i + 1) % n]
		var p3: Vector2 = p[(i + 2) % n] if closed else p[mini(i + 2, n - 1)]
		var k_max := maxi(1, ceili(p1.distance_to(p2) / step))
		for k in k_max: out.append(p1.cubic_interpolate(p2, p0, p3, float(k) / k_max))
	if not closed: out.append(p[n - 1])
	return out

static func poly(raw: Array) -> PackedVector2Array:
	return PackedVector2Array(raw.map(func(q): return Vector2(q[0], q[1])))

## O bairro recortado pela costa: uma lista de polígonos.
static func bairro_na_ilha(b: Dictionary, ilha: PackedVector2Array) -> Array:
	return Geometry2D.intersect_polygons(poly(b.pts), ilha)

# ------------------------------------------------------------------------------------ ruas locais
## A área de malha de cada bairro: o polígono dentro da costa (com folga para a rua da orla), menos o
## relevo, a lagoa, as favelas, a faixa do trem e a da via expressa. Devolve [{"id", "grade", "rua", "pts", "furos"}]:
## furos são os polígonos inteiros dentro do pedaço (lagoa, morro) que a malha tem de contornar.
static func quadras_base(ilha: PackedVector2Array) -> Array:
	var dentro := _maior(Geometry2D.offset_polygon(ilha, -22.0))
	var cortes: Array = [smooth(SERRA, true), smooth(LAGOA, true)]
	for m in MORROS: cortes.append(smooth(m.pts, true))
	for b in BAIRROS:
		if b.id == "favela_morro": cortes.append(poly(b.pts))
	cortes.append_array(_solidos(Geometry2D.offset_polyline(smooth(TREM), 15.0)))
	for v in VIAS:
		if v.tipo == "expressa": cortes.append_array(_solidos(Geometry2D.offset_polyline(smooth(v.pts), 24.0)))
	var out: Array = []
	var vizinhos: Array = []   # bairros com malha já tratados: onde dois polígonos grossos se sobrepõem, o território é do primeiro
	for b in BAIRROS:
		if float(b.grade[1]) <= 0.0: continue
		var parts: Array = _solidos(Geometry2D.intersect_polygons(poly(b.pts), dentro))
		var furos: Array = []   # o que cai no meio de um pedaço (a lagoa, o Pão de Açúcar) é furo, não recorte: fica de fora da malha
		for corte in cortes + vizinhos:
			var next: Array = []
			for part in parts:
				var sobra: Array = Geometry2D.clip_polygons(part, corte)
				next.append_array(_solidos(sobra))
				for f: PackedVector2Array in sobra:
					if f.size() >= 3 and Geometry2D.is_polygon_clockwise(f):
						var solido := f.duplicate()
						solido.reverse()
						furos.append(solido)
			parts = next
		vizinhos.append(poly(b.pts))
		for part: PackedVector2Array in parts:
			if _area(part) > 2500.0: out.append({"id": b.id, "grade": b.grade, "rua": float(b.get("rua", RUA_LOCAL)), "pts": part,
				"furos": furos.filter(func(f: PackedVector2Array): return _box(f).intersects(_box(part)))})
	return out

## A malha local de todos os bairros: as ruas (linhas) E as quadras (polígonos). Em cada pedaço de bairro:
##  - a rua de contorno (ao longo da arterial, do muro do trem, da pista lateral da expressa, da orla, do pé
##    do morro): toda rua que chega na beira do bairro cai numa rua, nunca no nada;
##  - as ruas compridas, na direção da malha, com espaçamento que varia de quadra para quadra;
##  - as transversais, de uma rua comprida à seguinte: parte continua, parte desencontra (cruzamento em T);
##  - tudo torcido por um ruído suave de bairro inteiro, para a malha acompanhar o terreno em vez da régua.
## Cada quadra é a célula entre duas ruas compridas vizinhas e duas transversais vizinhas, contornada pelos
## MESMOS pontos torcidos das ruas, encolhida de meia rua, recortada pelo pedaço de bairro (também encolhido,
## por causa da rua de contorno) e descontada do asfalto das vias (arteriais, estradas, ponte...).
## Duas faixas a mais, uma em cada ponta das ruas compridas, fecham a sobra entre a rua de contorno e a
## primeira rua comprida (e as transversais dela); as de fora, nas pontas das transversais, só entram na conta
## das quadras. O sorteio dessas faixas vem depois do das demais: o traçado que já existia não muda.
## Devolve {"ruas": [{"id", "larg", "pts"}], "quadras": [{"id", "dir", "pts"}]}: dir é a direção local da
## malha (unitária, ao longo da quadra) e vai orientar os prédios.
static func malha(ilha: PackedVector2Array) -> Dictionary:
	var nx := FastNoiseLite.new()
	var nz := FastNoiseLite.new()
	for n in [nx, nz]:
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 1.0 / 420.0
	nx.seed = 11
	nz.seed = 23
	var ruas: Array = []
	var quadras: Array = []
	var asfalto := corredores()
	var rng := RandomNumberGenerator.new()
	var k := 0
	for q in quadras_base(ilha):
		var part: PackedVector2Array = q.pts
		var larg: float = q.rua
		rng.seed = 7919 + k * 131
		k += 1
		ruas.append({"id": q.id, "larg": larg, "pts": part + PackedVector2Array([part[0]])})
		var furos: Array = q.furos
		var por_dentro: Array = asfalto.duplicate()   # o que as quadras evitam: o asfalto das vias e uma rua em volta de cada furo
		for f: PackedVector2Array in furos:
			ruas.append({"id": q.id, "larg": larg, "pts": f + PackedVector2Array([f[0]])})
			for grande in _solidos(Geometry2D.offset_polygon(f, larg * .5)): por_dentro.append({"box": _box(grande), "poly": grande})
		var g: Array = q.grade
		var box := Rect2(part[0], Vector2.ZERO)
		for p in part: box = box.expand(p)
		var c := box.get_center()
		var r := box.size.length() * .5
		var dir := Vector2.from_angle(deg_to_rad(float(g[0])))
		var nor := Vector2(-dir.y, dir.x)
		var amp := float(g[3])
		var warp := func(p: Vector2) -> Vector2: return p + Vector2(nx.get_noise_2d(p.x, p.y), nz.get_noise_2d(p.x, p.y)) * amp
		var jitter := .16 if amp > 0.0 else 0.0
		var vs: Array = []
		var v := -r + rng.randf() * float(g[2])
		while v < r:
			vs.append(v)
			v += float(g[2]) * (1.0 + rng.randf_range(-jitter, jitter))
		var us: Array = []
		var u := -r + rng.randf() * float(g[1])
		while u < r:
			us.append(u)
			u += float(g[1]) * (1.0 + rng.randf_range(-jitter, jitter))
		for row in vs:
			var line := PackedVector2Array()
			var t := -r
			while t <= r:
				line.append(warp.call(c + dir * t + nor * float(row)))
				t += 12.0
			for seg in _fora(Geometry2D.intersect_polyline_with_polygon(line, part), furos): ruas.append({"id": q.id, "larg": larg, "pts": seg})
		# Os limites das faixas e das colunas de quadras (com uma de folga em cada ponta).
		var vs2: Array = [vs[0] - float(g[2])] + vs + [vs[-1] + float(g[2])] if not vs.is_empty() else [-r - 1.0, r + 1.0]
		var us2: Array = [us[0] - float(g[1])] + us + [us[-1] + float(g[1])] if not us.is_empty() else [-r - 1.0, r + 1.0]
		var faixas: Array = range(1, vs2.size() - 2) + ([0, vs2.size() - 2] if vs2.size() > 2 else [0])
		var part_in := _solidos(Geometry2D.offset_polygon(part, -larg * .5))
		for i: int in faixas:
			var shift := float(g[1]) * rng.randf_range(.3, .7) if rng.randf() < float(g[4]) else 0.0
			for base in us:
				var line := PackedVector2Array()
				for s in 5: line.append(warp.call(c + dir * (float(base) + shift) + nor * lerpf(vs2[i], vs2[i + 1], s / 4.0)))
				for seg in _fora(Geometry2D.intersect_polyline_with_polygon(line, part), furos): ruas.append({"id": q.id, "larg": larg, "pts": seg})
			for j in us2.size() - 1:
				var u0: float = us2[j] + shift
				var u1: float = us2[j + 1] + shift
				var cell := PackedVector2Array()
				var steps := maxi(1, ceili((u1 - u0) / 12.0))
				for s in steps + 1: cell.append(warp.call(c + dir * lerpf(u0, u1, float(s) / steps) + nor * float(vs2[i])))
				for s in range(1, 5): cell.append(warp.call(c + dir * u1 + nor * lerpf(vs2[i], vs2[i + 1], s / 4.0)))
				for s in range(steps - 1, -1, -1): cell.append(warp.call(c + dir * lerpf(u0, u1, float(s) / steps) + nor * float(vs2[i + 1])))
				for s in range(3, 0, -1): cell.append(warp.call(c + dir * u0 + nor * lerpf(vs2[i], vs2[i + 1], s / 4.0)))
				var cell_box := _box(cell)
				if not cell_box.intersects(box.grow(larg)): continue
				var along := ((cell[steps] - cell[0]) + (cell[steps + 4] - cell[2 * steps + 4])).normalized()   # pelas duas ruas compridas da quadra
				if Geometry2D.is_polygon_clockwise(cell): cell.reverse()
				for inner in _solidos(Geometry2D.offset_polygon(cell, -larg * .5)):
					for pp: PackedVector2Array in part_in:
						for piece in _solidos(Geometry2D.intersect_polygons(inner, pp)):
							for resto in sem_vias(piece, por_dentro):
								if _area(resto) >= QUADRA_MIN: quadras.append({"id": q.id, "dir": along, "pts": resto})
	return {"ruas": ruas, "quadras": quadras}

## Atalho: só as linhas das ruas locais.
static func ruas_locais(ilha: PackedVector2Array) -> Array:
	return malha(ilha).ruas.map(func(r: Dictionary) -> PackedVector2Array: return r.pts)

## Os trechos de linha (já recortados pelo pedaço) que sobram fora dos furos.
static func _fora(segs: Array, furos: Array) -> Array:
	for f: PackedVector2Array in furos:
		var next: Array = []
		for seg: PackedVector2Array in segs: next.append_array(Geometry2D.clip_polyline_with_polygon(seg, f))
		segs = next
	return segs

## O asfalto de cada via (VIAS), em pedaços de uns 120 m: cada um um polígono simples e uma caixa para o
## descarte rápido. Pedaços pequenos nunca fecham anel (a via que dá a volta na lagoa deixaria um furo).
## extra: folga em metros além da meia largura da via.
static func corredores(extra := 0.0, tipos: Array = []) -> Array:
	var out: Array = []
	for v in VIAS:
		if not tipos.is_empty() and not tipos.has(v.tipo): continue
		var pts := smooth(v.pts)
		var meia: float = float(LARGURA[v.tipo]) * .5 + extra
		var i := 0
		while i < pts.size() - 1:
			for p in _solidos(Geometry2D.offset_polyline(pts.slice(i, mini(i + 16, pts.size())), meia, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)):
				out.append({"box": _box(p), "poly": p, "via": v})
			i += 15
	return out

## O polígono menos o asfalto das vias que passam por ele (devolve só pedaços cheios: um furo de via que
## termina no meio da quadra some, e a quadra fica inteira por baixo da rua).
static func sem_vias(piece: PackedVector2Array, asfalto: Array) -> Array:
	var box := _box(piece)
	var parts: Array = [piece]
	for a in asfalto:
		if not (a.box as Rect2).intersects(box): continue
		var next: Array = []
		for part in parts: next.append_array(_solidos(Geometry2D.clip_polygons(part, a.poly)))
		parts = next
	return parts

static func _box(p: PackedVector2Array) -> Rect2:
	var box := Rect2(p[0], Vector2.ZERO)
	for q in p: box = box.expand(q)
	return box.grow(.01)


static func _solidos(polys: Array) -> Array:
	return polys.filter(func(p: PackedVector2Array): return p.size() >= 3 and not Geometry2D.is_polygon_clockwise(p))

static func _maior(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	for p: PackedVector2Array in polys:
		if _area(p) > _area(best): best = p
	return best

static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size(): a += p[i].cross(p[(i + 1) % p.size()])
	return absf(a) * .5
