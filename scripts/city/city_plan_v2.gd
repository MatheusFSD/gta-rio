extends RefCounted
## Planta-mestra v2 da ilha (3 x 2 km): a geografia (costa, serra, lagoa, trem, marcos) com
## uma rede viária única, gerada em hierarquia sobre um campo tensorial contínuo (ver scripts/city/planning).
## Só a planta 2D: city_plan_v3.gd a saneia e scripts/city/mapa3d a constrói em 3D. tests/plan_mestre_v3.gd
## desenha os PNGs e tests/plan_validation_v2.gd confere a rede e a reprodutibilidade.
## Metros; x cresce para leste, y (o z do jogo) para o sul; o norte é a baía. Origem no canto noroeste.
const Geo = preload("res://scripts/city/planning/geo.gd")
const Terreno = preload("res://scripts/city/planning/terrain.gd")
const Campo = preload("res://scripts/city/planning/tensor_field.gd")
const Gerador = preload("res://scripts/city/planning/road_generator.gd")
const Grafo = preload("res://scripts/city/planning/road_graph.gd")
const Quadras = preload("res://scripts/city/planning/block_generator.gd")

const SEMENTE := 1970
const SIZE := Vector2(3000, 2000)

# ------------------------------------------------------------------------------------ geografia
const ILHA := [[220, 420], [330, 250], [650, 190], [1000, 230], [1350, 170], [1560, 235], [1760, 250], [1900, 150], [2100, 130], [2230, 215], [2420, 190],
	[2640, 300], [2740, 520], [2840, 700], [2800, 860], [2640, 900], [2540, 1000], [2560, 1130], [2680, 1220],
	[2760, 1330], [2700, 1480], [2510, 1550], [2310, 1610], [2135, 1735], [1900, 1700], [1650, 1690], [1450, 1750],
	[1250, 1810], [950, 1830], [600, 1810], [330, 1720], [180, 1500], [140, 1150], [160, 800]]
const CONTINENTE := [
	[[2925, 140], [3000, 140], [3000, 580], [2955, 540], [2915, 340]],
	[[0, 190], [75, 235], [95, 350], [55, 470], [0, 505]]]
const SERRA := [[620, 1050], [760, 930], [900, 960], [1010, 880], [1150, 850], [1300, 930], [1480, 880], [1560, 820], [1680, 940], [1860, 880],
	[2000, 980], [2110, 1000], [2200, 1150], [2100, 1280], [1990, 1310], [1900, 1330], [1700, 1380], [1620, 1470], [1560, 1560], [1480, 1680],
	[1330, 1730], [1250, 1600], [1160, 1500], [1050, 1520], [950, 1420], [800, 1420], [720, 1300], [650, 1250]]
const MORROS := [
	{"nome": "", "pts": [[2330, 1180], [2480, 1170], [2600, 1230], [2560, 1300], [2420, 1310], [2320, 1270]]},
	{"nome": "PAO DE ACUCAR", "pts": [[2670, 1270], [2730, 1260], [2755, 1320], [2710, 1360], [2665, 1330]]}]
const LAGOA := [[1740, 1450], [1800, 1390], [1900, 1400], [1970, 1460], [1940, 1540], [1840, 1560], [1760, 1520]]
const PRAIAS := [
	[[2700, 1482], [2510, 1552], [2310, 1612], [2140, 1732]],
	[[2125, 1735], [1900, 1702], [1650, 1692], [1510, 1732]],
	[[1250, 1812], [950, 1832], [600, 1812], [335, 1722]]]
const PISTA := [[2735, 655], [2790, 865]]
const TREM := [[2440, 560], [2250, 600], [2000, 640], [1700, 600], [1400, 620], [1100, 600], [850, 640], [600, 740], [450, 880]]
const ESTACOES := [{"nome": "CENTRAL", "p": [2440, 560]}, {"nome": "", "p": [2050, 632]}, {"nome": "", "p": [1400, 620]}, {"nome": "", "p": [860, 638]}, {"nome": "", "p": [450, 880]}]
const MARCOS := [
	{"nome": "PRACA XV / BARCAS", "p": [2725, 585]}, {"nome": "MIRANTE", "p": [1320, 1260]}, {"nome": "REFINARIA", "p": [1330, 235]},
	{"nome": "ESTADIO", "p": [1580, 688]}, {"nome": "CAMPO / FEIRA", "p": [2130, 800]}, {"nome": "FAZENDA", "p": [240, 1300]}]

# ------------------------------------------------------------------------------------ bairros
## Perfil urbanístico (o campo tensorial interpola tudo isto entre bairros vizinhos, com smoothstep):
## ang: orientação da malha (graus; a rua "comprida" corre nesse ângulo); comp / fundo: comprimento e fundo
## da quadra (espaçamento das transversais / das compridas); larg: rua local; ruido: amplitude (graus) do
## Simplex na orientação; desenc: chance da transversal parar em T; col: espaçamento das coletoras (0: não
## há); dens: 0..1 (abaixo de .5 não se traça rua local); maxlen: comprimento típico de uma rua local;
## jitter: variação do espaçamento; beco: ponta sem saída é aceitável; wander: vagueio da rua (rad);
## alinha_*: quanto o bairro se dobra às vias, à costa e ao relevo; largos: favela com campinhos; vazios:
## fração de áreas livres (restinga); ramo: chance de ramo curto sem saída; banda: faixa de transição (m).
const PADRAO := {"ang": 0.0, "comp": 120.0, "fundo": 50.0, "larg": 8.0, "ruido": 6.0, "desenc": .3, "col": 380.0, "dens": 1.0,
	"maxlen": 600.0, "jitter": .15, "beco": 0.0, "wander": 0.0, "alinha_via": .5, "alinha_costa": .3, "alinha_relevo": .5,
	"largos": 0.0, "vazios": 0.0, "ramo": 0.0, "banda": 90.0}
## Limites dos bairros; ajustes: a Favela do Morro fica na encosta sul do morro (entre Botafogo e
## Copacabana) e a Vila ganhou núcleos rurais vizinhos (NUCLEOS).
const BAIRROS := [
	{"id": "favela_morro", "nome": "FAVELA DO MORRO", "cor": "b5825a", "label": [2300, 1350],
		"pts": [[2322, 1228], [2462, 1258], [2458, 1342], [2312, 1332]],
		"perfil": {"dens": 0.0, "col": 0.0, "beco": 1.0, "larg": 3.0, "banda": 60.0, "ruido": 10.0}},
	{"id": "vila", "nome": "VILA", "cor": "c2a078", "label": [440, 820],
		"pts": [[370, 850], [450, 830], [510, 880], [490, 950], [400, 960]],
		"perfil": {"ang": 10.0, "comp": 70.0, "fundo": 45.0, "larg": 7.0, "ruido": 10.0, "desenc": .4, "col": 0.0, "maxlen": 160.0, "jitter": .25, "beco": 1.0, "banda": 60.0}},
	{"id": "industrial", "nome": "ZONA INDUSTRIAL", "cor": "8d8f93", "label": [1150, 290],
		"pts": [[950, 150], [1500, 150], [1500, 365], [1100, 345], [950, 365]],
		"perfil": {"ang": 3.0, "comp": 180.0, "fundo": 90.0, "larg": 12.0, "ruido": 3.0, "desenc": .2, "col": 420.0, "jitter": .2, "alinha_via": .6, "alinha_costa": .3, "maxlen": 700.0}},
	{"id": "mare", "nome": "FAVELA DA MARE", "cor": "b5825a", "label": [1720, 290],
		"pts": [[1500, 150], [1950, 150], [1950, 335], [1500, 365]],
		"perfil": {"ang": 2.0, "comp": 34.0, "fundo": 19.0, "larg": 4.0, "ruido": 22.0, "desenc": .55, "col": 230.0, "maxlen": 130.0, "jitter": .3,
			"beco": 1.0, "wander": .3, "alinha_via": .4, "largos": 1.0, "banda": 60.0, "ramo": .25}},
	{"id": "porto", "nome": "PORTO", "cor": "77807f", "label": [2330, 265],
		"pts": [[1950, 100], [2720, 150], [2720, 400], [2560, 425], [2300, 355], [1950, 335]],
		"perfil": {"ang": -6.0, "comp": 160.0, "fundo": 80.0, "larg": 12.0, "ruido": 2.0, "desenc": .15, "col": 380.0, "alinha_costa": .5, "maxlen": 800.0}},
	{"id": "periferia", "nome": "PERIFERIA", "cor": "c2a078", "label": [880, 520],
		"pts": [[720, 410], [1100, 350], [1100, 950], [850, 960], [700, 1000], [680, 960]],
		"perfil": {"ang": -12.0, "comp": 85.0, "fundo": 40.0, "larg": 7.0, "ruido": 26.0, "desenc": .45, "col": 420.0, "maxlen": 300.0, "jitter": .35,
			"beco": 1.0, "wander": .2, "alinha_relevo": .7, "banda": 120.0, "ramo": .2}},
	{"id": "zona_norte", "nome": "ZONA NORTE", "cor": "cfa98a", "label": [1400, 470],
		"pts": [[1100, 350], [1500, 370], [1710, 345], [1700, 650], [1700, 960], [1550, 920], [1200, 940], [1100, 950]],
		"perfil": {"ang": -3.0, "comp": 100.0, "fundo": 46.0, "larg": 8.0, "ruido": 13.0, "desenc": .28, "col": 360.0, "maxlen": 650.0, "jitter": .3,
			"alinha_via": .7, "alinha_relevo": .6, "banda": 120.0}},
	{"id": "suburbio", "nome": "SUBURBIO", "cor": "d6b98c", "label": [1880, 470],
		"pts": [[1710, 345], [1900, 340], [2295, 362], [2270, 650], [2285, 880], [2300, 900], [2150, 1000], [1850, 990], [1700, 960], [1700, 650]],
		"perfil": {"ang": 4.0, "comp": 125.0, "fundo": 42.0, "larg": 8.0, "ruido": 6.0, "desenc": .3, "col": 380.0, "maxlen": 800.0, "jitter": .18,
			"alinha_via": .6, "banda": 110.0}},
	{"id": "centro", "nome": "CENTRO", "cor": "aab4bc", "label": [2500, 480],
		"pts": [[2295, 362], [2560, 435], [2790, 420], [2790, 620], [2680, 640], [2660, 900], [2560, 930], [2300, 900], [2285, 880], [2270, 650]],
		"perfil": {"ang": 14.0, "comp": 70.0, "fundo": 50.0, "larg": 10.0, "ruido": 1.5, "desenc": .05, "col": 260.0, "maxlen": 1200.0, "jitter": .05,
			"alinha_via": .3, "alinha_costa": .1, "alinha_relevo": .2, "banda": 70.0}},
	{"id": "aeroporto", "nome": "AEROPORTO", "cor": "9a9c94", "label": [2790, 760],
		"pts": [[2680, 640], [2900, 600], [2900, 880], [2660, 900]],
		"perfil": {"ang": 15.0, "dens": 0.0, "col": 0.0, "banda": 60.0}},
	{"id": "botafogo", "nome": "BOTAFOGO", "cor": "c8c0a8", "label": [2400, 1060],
		"pts": [[2300, 900], [2560, 930], [2660, 900], [2560, 1000], [2560, 1130], [2620, 1200], [2450, 1195], [2325, 1192], [2305, 1285], [2205, 1298], [2185, 1150], [2150, 1000]],
		"perfil": {"ang": -20.0, "comp": 92.0, "fundo": 50.0, "larg": 9.0, "ruido": 5.0, "desenc": .3, "col": 330.0, "alinha_costa": .9, "alinha_relevo": .8, "banda": 100.0}},
	{"id": "urca", "nome": "URCA", "cor": "c9d3c0", "label": [2715, 1215],
		"pts": [[2560, 1130], [2700, 1180], [2800, 1340], [2700, 1400], [2620, 1300], [2600, 1210]],
		"perfil": {"ang": 30.0, "comp": 70.0, "fundo": 42.0, "larg": 8.0, "ruido": 4.0, "desenc": .25, "col": 300.0, "alinha_costa": .9, "alinha_relevo": .8, "banda": 80.0}},
	{"id": "copacabana", "nome": "COPACABANA", "cor": "e3dcc6", "label": [2400, 1450],
		"pts": [[2200, 1300], [2640, 1300], [2740, 1500], [2300, 1650], [2130, 1760], [2100, 1560], [2180, 1400]],
		"perfil": {"ang": -17.0, "comp": 115.0, "fundo": 58.0, "larg": 9.0, "ruido": 3.0, "desenc": .15, "col": 320.0, "maxlen": 900.0,
			"alinha_costa": 1.0, "alinha_relevo": .5, "banda": 100.0}},
	{"id": "ipanema", "nome": "IPANEMA E LAGOA", "cor": "d3dcc0", "label": [1640, 1610],
		"pts": [[1560, 1520], [1700, 1380], [1900, 1330], [2100, 1280], [2200, 1300], [2180, 1400], [2100, 1560], [2130, 1760], [1450, 1770], [1480, 1680]],
		"perfil": {"ang": -3.0, "comp": 105.0, "fundo": 55.0, "larg": 9.0, "ruido": 3.0, "desenc": .15, "col": 330.0, "maxlen": 800.0,
			"alinha_costa": .8, "alinha_relevo": .6, "banda": 100.0}},
	{"id": "barra", "nome": "BARRA (RESTINGA)", "cor": "d9cf9c", "label": [800, 1610],
		"pts": [[560, 1560], [850, 1420], [1100, 1450], [1250, 1600], [1330, 1730], [1250, 1850], [560, 1850], [300, 1760]],
		"perfil": {"ang": 5.0, "comp": 230.0, "fundo": 120.0, "larg": 12.0, "ruido": 5.0, "desenc": .3, "col": 520.0, "maxlen": 900.0, "jitter": .3,
			"vazios": .45, "alinha_costa": .6, "banda": 140.0}},
	{"id": "rural", "nome": "ZONA RURAL", "cor": "8fae62", "label": [330, 1180],
		"pts": [[100, 150], [960, 150], [950, 365], [720, 410], [680, 960], [620, 1050], [650, 1250], [850, 1420], [560, 1560], [300, 1760], [100, 1560]],
		"perfil": {"dens": 0.0, "col": 0.0, "ruido": 15.0, "banda": 120.0, "beco": 1.0}},
]
## Núcleos rurais: pequenos arruamentos onde as estradas se encontram (perfil da vila, um pouco menor).
const NUCLEOS := [{"p": [335, 655], "r": 85.0}, {"p": [262, 1255], "r": 80.0}, {"p": [500, 1205], "r": 70.0}, {"p": [705, 290], "r": 80.0}]
const PERFIL_NUCLEO := {"ang": -8.0, "comp": 60.0, "fundo": 40.0, "larg": 7.0, "ruido": 14.0, "desenc": .45, "col": 0.0, "maxlen": 110.0,
	"jitter": .3, "beco": 1.0, "banda": 60.0}
const FUNDO := {"dens": 0.0, "col": 0.0, "beco": 1.0, "banda": 80.0}

# ------------------------------------------------------------------------------------ vias
## Vias dadas: pontos de controle (Catmull-Rom centrípeta) ou rota de menor custo (A*) pelos pontos.
## cat: expressa, ponte, arterial, estrada, tunel, terra; nivel: 1 ponte, -1 túnel; fechada: anel;
## fim_ok: a ponta solta é um destino (continente, refinaria), não uma avenida interrompida.
## Os pontos de encontro entre vias são os mesmos pontos de controle: a junção fica exata.
const VIAS := [
	{"id": "brasil", "nome": "AV. BRASIL", "cat": "expressa", "pts": [[2560, 430], [2300, 362], [1900, 342], [1500, 368], [1100, 352], [760, 392], [520, 430], [330, 432]]},
	{"id": "ponte_rn", "nome": "PONTE RIO-NITEROI", "cat": "ponte", "nivel": 1, "fim_ok": true, "pts": [[2560, 430], [2740, 395], [2960, 345]]},
	{"id": "ponte_oeste", "nome": "PONTE OESTE", "cat": "ponte", "nivel": 1, "fim_ok": true, "pts": [[330, 432], [200, 390], [60, 350]]},
	{"id": "pres_vargas", "nome": "PRES. VARGAS", "cat": "arterial", "fim_ok": true, "pts": [[2722, 585], [2450, 605], [2270, 650]]},
	{"id": "suburbana", "nome": "AV. SUBURBANA", "cat": "arterial", "pts": [[2270, 650], [2000, 700], [1700, 740], [1400, 770], [1100, 740], [880, 720], [700, 640], [600, 520], [520, 430]]},
	{"id": "beira_mar", "nome": "BEIRA-MAR E ATERRO", "cat": "arterial", "pts": [[2560, 430], [2685, 472], [2662, 640], [2622, 862], [2512, 982], [2515, 1130], [2605, 1212], [2650, 1300]]},
	{"id": "portugal", "nome": "", "cat": "arterial", "pts": [[2650, 1300], [2638, 1385], [2660, 1455]]},
	{"id": "tunel_novo_n", "nome": "", "cat": "arterial", "pts": [[2515, 1130], [2480, 1170]], "snap": 4.0},
	{"id": "tunel_novo", "nome": "TUNEL NOVO", "cat": "tunel", "nivel": -1, "pts": [[2480, 1170], [2465, 1310]]},
	{"id": "tunel_novo_s", "nome": "", "cat": "arterial", "pts": [[2465, 1310], [2470, 1400], [2500, 1512]]},
	{"id": "atlantica", "nome": "AV. ATLANTICA", "cat": "arterial", "pts": [[2660, 1455], [2500, 1510], [2305, 1568], [2152, 1678], [2125, 1705]]},
	{"id": "vieira_souto", "nome": "VIEIRA SOUTO", "cat": "arterial", "pts": [[2125, 1705], [1900, 1668], [1650, 1658], [1490, 1705]]},
	{"id": "niemeyer", "nome": "AV. NIEMEYER", "cat": "estrada", "larg": 12.0, "pts": [[1490, 1705], [1380, 1752], [1260, 1785]]},
	{"id": "americas", "nome": "AV. DAS AMERICAS", "cat": "arterial", "larg": 22.0, "pts": [[1260, 1785], [1000, 1740], [700, 1720], [450, 1620], [300, 1400]]},
	{"id": "porto_reboucas", "nome": "", "cat": "arterial", "fim_ok": true, "pts": [[2060, 200], [2050, 345], [2050, 690], [2055, 850], [2040, 985]], "snap": 12.0},
	{"id": "reboucas", "nome": "TUNEL REBOUCAS", "cat": "tunel", "nivel": -1, "pts": [[2040, 985], [2020, 1150], [1990, 1300]]},
	{"id": "reboucas_s", "nome": "", "cat": "arterial", "pts": [[1990, 1300], [1975, 1385]]},
	{"id": "lagoa", "nome": "", "cat": "arterial", "fechada": true, "pts": [[1975, 1385], [2000, 1470], [1960, 1565], [1840, 1590], [1735, 1540], [1710, 1445], [1790, 1365], [1900, 1370]]},
	{"id": "lagoa_vieira", "nome": "", "cat": "arterial", "snap": 12.0, "pts": [[1860, 1588], [1870, 1670]]},
	{"id": "zn_norte_sul", "nome": "", "cat": "arterial", "snap": 12.0, "pts": [[1710, 350], [1700, 650], [1700, 740]]},
	{"id": "industrial_sul", "nome": "", "cat": "arterial", "fim_ok": true, "snap": 12.0, "pts": [[1110, 235], [1100, 352], [1100, 650], [1100, 740]]},
	{"id": "aeroporto", "nome": "", "cat": "arterial", "fim_ok": true, "snap": 12.0, "pts": [[2652, 760], [2712, 762]]},
	{"id": "centro_botafogo", "nome": "", "cat": "arterial", "snap": 12.0, "pts": [[2300, 362], [2270, 650], [2285, 880], [2390, 970], [2512, 982]]},
	{"id": "serra", "nome": "ESTRADA DA SERRA", "cat": "estrada", "rota": [[1400, 770], [1385, 900], [1320, 1260], [1180, 1480], [1000, 1740]], "relevo": 1.6, "rampa": 60.0},
	{"id": "oeste", "nome": "ESTRADA DO OESTE", "cat": "estrada", "rota": [[520, 430], [335, 655], [280, 950], [262, 1255], [300, 1400]], "relevo": 4.0, "rampa": 40.0},
	{"id": "terra_vila", "nome": "", "cat": "terra", "rota": [[700, 640], [560, 760], [440, 890], [280, 950]], "relevo": 6.0, "rampa": 40.0},
	{"id": "terra_sul", "nome": "", "cat": "terra", "rota": [[440, 890], [500, 1205], [450, 1400], [450, 1620]], "relevo": 6.0, "rampa": 40.0},
	{"id": "terra_norte", "nome": "", "cat": "terra", "rota": [[335, 655], [520, 330], [705, 290], [950, 300], [1110, 300]], "relevo": 6.0, "rampa": 40.0},
]
const LARGURA := {"expressa": 32.0, "ponte": 20.0, "arterial": 18.0, "estrada": 10.0, "tunel": 14.0, "terra": 7.0, "coletora": 12.0, "acesso": 7.0}

## Os polígonos dos bairros na ilha, sem sobreposição (onde dois se sobrepõem, o território é do primeiro).
static func territorios(ilha: PackedVector2Array) -> Array:
	var out: Array = []
	var ocupado: Array = []
	for b in BAIRROS:
		var parts: Array = Geo.solidos(Geometry2D.intersect_polygons(Geo.poly(b.pts), ilha))
		for o: PackedVector2Array in ocupado:
			var next: Array = []
			for p: PackedVector2Array in parts: next.append_array(Geo.solidos(Geometry2D.clip_polygons(p, o)))
			parts = next
		ocupado.append(Geo.poly(b.pts))
		out.append({"id": b.id, "nome": b.nome, "cor": b.cor, "label": Geo.v(b.label), "polys": parts})
	return out

static func perfil(b: Dictionary) -> Dictionary:
	var p := PADRAO.duplicate()
	p.merge(b.perfil, true)
	return p

## Gera a planta inteira. Devolve tudo o que o desenho e a validação precisam.
static func gerar(semente := SEMENTE) -> Dictionary:
	var tempos := {}
	var t := Time.get_ticks_msec()
	# 1. Geografia e restrições naturais.
	var ilha := Geo.suave(ILHA, true)
	var serra := Geo.suave(SERRA, true)
	var morros: Array = MORROS.map(func(m): return Geo.suave(m.pts, true))
	var favela := Geo.suave(BAIRROS[0].pts, true, 10.0)
	var lagoa := Geo.suave(LAGOA, true)
	var praias: Array = []
	for pr in PRAIAS:
		for f in Geo.faixa(Geo.suave(pr), 19.0):
			praias.append_array(Geo.solidos(Geometry2D.intersect_polygons(f, ilha)))
	var pista: Array = Geo.faixa(Geo.poly(PISTA), 24.0, false)
	var trem := Geo.suave(TREM)
	var brasil := Geo.suave(VIAS[0].pts)
	var terr := Terreno.new(SIZE)
	terr.construir(ilha, serra, morros, favela, lagoa, praias, pista, trem, [brasil])
	tempos["terreno"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	# 2. O campo tensorial (bairros + guias).
	var terr_b := territorios(ilha)
	var bairros_campo: Array = []
	for i in BAIRROS.size():
		bairros_campo.append({"id": BAIRROS[i].id, "polys": [Geo.poly(BAIRROS[i].pts)], "perfil": perfil(BAIRROS[i])})
	var pn := PADRAO.duplicate()
	pn.merge(PERFIL_NUCLEO, true)
	for k in NUCLEOS.size():
		bairros_campo.insert(1, {"id": "nucleo_%d" % k, "polys": [Geo.circulo(Geo.v(NUCLEOS[k].p), NUCLEOS[k].r)], "perfil": pn})
	var fundo := PADRAO.duplicate()
	fundo.merge(FUNDO, true)
	var guias: Array = []
	for via in VIAS:
		if via.has("pts") and via.cat in ["expressa", "arterial"]:
			guias.append({"pts": Geo.suave(via.pts, via.get("fechada", false)), "raio": 110.0 if via.cat == "expressa" else 85.0, "tipo": "via", "forca_eixo": .25})
	guias.append({"pts": trem, "raio": 80.0, "tipo": "via", "forca": .8, "forca_eixo": .25})
	guias.append({"pts": ilha, "raio": 200.0, "tipo": "costa"})
	guias.append({"pts": serra, "raio": 75.0, "tipo": "relevo"})
	for m: PackedVector2Array in morros: guias.append({"pts": m, "raio": 70.0, "tipo": "relevo"})
	guias.append({"pts": lagoa, "raio": 90.0, "tipo": "relevo"})
	var campo := Campo.new()
	campo.construir(SIZE, bairros_campo, fundo, guias, semente)
	tempos["campo"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	# 3-4. Vias expressas, arteriais, túneis, pontes e estradas de menor custo.
	var ger := Gerador.new(terr, campo, semente)
	ger.barreiras = {"trem": trem, "expressa": brasil}
	var vias_pts := {}
	for via in VIAS:
		var pts: PackedVector2Array
		if via.has("rota"): pts = terr.caminho(via.rota.map(func(q): return Geo.v(q)), via.get("relevo", 3.0), via.get("rampa", 40.0))
		else: pts = Geo.suave(via.pts, via.get("fechada", false))
		vias_pts[via.id] = pts
		var cat: String = via.cat
		ger.adicionar(pts, cat, via.get("larg", LARGURA[cat]), {"nivel": via.get("nivel", 0), "via": via.id, "nome": via.nome,
			"snap": via.get("snap", 3.0), "fim_ok": via.get("fim_ok", false)})
	var marginais := ger.paralelas(brasil, 28.0, "coletora", 10.0, "marginal", 150.0)
	ger.acessos(marginais, brasil, 560.0)
	ger.paralelas(trem, 21.0, "local", 8.0, "linha_trem", 120.0)
	tempos["vias"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	# 5. Coletoras. 6. Locais. 7. Becos.
	ger.coletoras()
	tempos["coletoras"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	ger.gerar_largos()
	ger.locais()
	tempos["locais"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	ger.dendritica(favela)
	ger.ramos()
	ger.travessias_trem(trem)
	tempos["becos"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	# 8. Grafo único, limpeza e conectividade.
	var g := Grafo.new()
	g.construir(ger.linhas)
	var reparo := {}
	reparo.merge(g.limpar())
	reparo["sobrepostas"] = g.remover_sobrepostas()
	reparo.merge(g.ligar_componentes(terr))
	reparo["unidas"] = g.unir_pontas(terr, campo)
	reparo.merge(g.tratar_pontas(terr, campo))
	reparo.merge(g.ligar_componentes(terr), true)
	var fim := g.limpar()
	reparo["fundidos"] += fim.fundidos
	reparo["pontas_curtas"] += fim.pontas_curtas
	g.compactar()
	tempos["grafo"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	# 9. Quadras.
	var limites: Array = [ilha, serra, lagoa, trem]
	var proibidos: Array = [serra, lagoa]
	for m: PackedVector2Array in morros:
		for parte in Geo.solidos(Geometry2D.clip_polygons(m, favela)):
			limites.append(parte + PackedVector2Array([parte[0]]))
			proibidos.append(parte)
	proibidos.append_array(praias)   # o contorno da praia coincide com a costa: só recorta, não fecha face
	for pp: PackedVector2Array in pista:
		limites.append(pp + PackedVector2Array([pp[0]]))
		proibidos.append(pp)
	proibidos.append_array(Geo.faixa(trem, 8.0, true))
	for lg in ger.largos: proibidos.append(Geo.circulo(lg[0], lg[1]))
	var ilha_in: PackedVector2Array = Geo.solidos(Geometry2D.offset_polygon(ilha, -3.0))[0]
	var bl := Quadras.gerar(g, limites, proibidos, ilha_in, terr, campo)
	tempos["quadras"] = Time.get_ticks_msec() - t
	return {"semente": semente, "ilha": ilha, "serra": serra, "morros": morros, "favela": favela, "lagoa": lagoa, "praias": praias,
		"pista": pista, "trem": trem, "terreno": terr, "campo": campo, "territorios": terr_b, "linhas": ger.linhas, "grafo": g,
		"quadras": bl.quadras, "faces": bl.faces, "descartes": bl.descartadas, "travessias": ger.travessias + g.passagens.filter(
			func(x): return x.cat_a == "expressa" or x.cat_b == "expressa").map(func(x): return {"p": x.p, "tipo": "viaduto", "barreira": "expressa"}),
		"largos": ger.largos, "vias_pts": vias_pts, "limites": limites, "proibidos": proibidos, "ilha_in": ilha_in, "reparo": reparo, "contagem": ger.contagem, "motivos": ger.motivos, "debug": ger.debug, "tempos": tempos}
