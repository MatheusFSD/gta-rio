extends RefCounted
## O que não sai da gramática comum. Os marcos (Central do Brasil, Paço, palácio da assembleia, estação das barcas, igrejas,
## chafariz e obelisco) são modelos próprios feitos no Blender, nas medidas dos volumes que eles vestem; estádio, terminal
## de ônibus, refinaria, feira, aeroporto e as pilhas dos pátios são montados aqui com as mesmas peças da casca.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const Gram = preload("res://scripts/city/arquitetura/gramatica.gd")
const Modulos = preload("res://scripts/city/arquitetura/modulos.gd")
const GLB := "res://assets/arquitetura/especiais/marcos.glb"
## Tipologia -> largura do modelo (m), para o caso de o volume ter saído com outra medida.
const MARCOS := {"central_do_brasil": 34.5, "paco": 38.0, "palacio_da_assembleia": 44.0, "estacao_das_barcas": 30.0, "igreja": 22.0, "chafariz_da_piramide": 5.2, "obelisco": 4.0}

var casca
var mods
var fach
var malhas := {}             # nome -> ArrayMesh
var marcos: Array = []       # {nome, id, onde: Transform3D}

func _init(c, m, f) -> void:
	casca = c
	mods = m
	fach = f
	malhas = Modulos.glb(GLB)

## Devolve true se a edificação ficou pronta aqui; false se segue para a gramática comum (com o projeto ajustado).
func vestir(e: Dictionary, R: Dictionary) -> bool:
	if MARCOS.has(e.tip):
		_marco(e, R)
		return true
	match String(e.tip):
		"estadio": _estadio(e, R)
		"tanque": _tanque(e, R)
		"torre_de_destilacao": _destilacao(e, R)
		"pilha": _pilha(e, R)
		"plataforma_onibus": _plataforma(e, R)
		"pavilhao": _pavilhao(e, R)
		"barraca": _barraca(e, R)
		"terminal_do_aeroporto":
			_cores(R, "d8d4c8", "8d8980", "45585c", "9ea3a2")
			R.merge({"receita": "terminal", "estilo": "modernista", "frente": ["pele_vidro"], "lat": ["jan_fita"], "fundo": ["pele_vidro"], "terreo": "vitrines", "parede": Mat.cod(Mat.CONCRETO), "base": Mat.cod(Mat.GRANILITE), "coroa": Mat.cod(Mat.CONCRETO), "marquise": true, "m": 3.2, "r": .3}, true)
			return false
		"casa_de_maquinas":
			_cores(R, "8f4a34", "85807a", "b7b0a0", "4a4c48")
			R.merge({"receita": "ind_tijolo", "terreo": "galpao", "parede": Mat.cod(Mat.MACICO), "base": Mat.cod(Mat.MACICO), "coroa": Mat.cod(Mat.MACICO), "arco": true, "classe": "galpao"}, true)
			return false
		_: return false
	return true

func _cores(R: Dictionary, parede: String, teto: String, acab: String, esq: String) -> void:
	R.cores[Mat.PAREDE] = Color(Color(parede), R.conserva)
	R.cores[Mat.COBERTURA] = Color(teto)
	R.cores[Mat.ACAB] = Color(acab)
	R.cores[Mat.ESQ] = Color(esq)

func _marco(e: Dictionary, R: Dictionary) -> void:
	var t: Vector2 = e.t if e.has("t") else Vector2(cos(-float(e.yaw)), sin(-float(e.yaw)))
	var nt := G.normal(t)
	var ex := G.extensao(e.pegada, t, nt)
	var c := t * ex.get_center().x + nt * ex.get_center().y
	var k := ex.size.x / float(MARCOS[e.tip])
	var nome := String(e.tip)
	if nome == "igreja": nome = "igreja_neogotica" if R.perfil in ["copacabana", "ipanema"] or R.perfil == "zona_norte" and int(e.semente) % 2 == 0 else "igreja_colonial"
	R.receita = nome
	# x local = -t, z local = para a rua
	marcos.append({"nome": nome, "id": int(e.id), "onde": Transform3D(Basis(Vector3(-t.x, 0, -t.y) * k, Vector3.UP * k, Vector3(-nt.x, 0, -nt.y) * k), Vector3(c.x, e.pos.y, c.y))})

## As faces de um volume, no formato de fachadas.gd.
func _lados(p: PackedVector2Array, e: Dictionary) -> Array:
	var out: Array = []
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		var L := a.distance_to(b)
		var u := (a - b) / maxf(L, .01)
		var n := Vector2(-u.y, u.x)
		out.append({"o": b, "u": u, "n": n, "L": L, "papel": 0, "principal": false, "obs": fach.obstaculos(b, u, n, L, e.pos.y), "viz": [{}, {}]})
	return out

func _parede(F: Dictionary, a: float, b: float, cod: int, R: Dictionary, longe := true) -> void:
	casca.parede(F.o, F.u, 0.0, F.L, a, b, cod)
	if longe: _longe(F, a, b, R.cores[(cod >> 4) & 7])

func _longe(F: Dictionary, a: float, b: float, cor: Color) -> void:
	var o: Vector2 = F.o
	var q: Vector2 = o + F.u * float(F.L)
	casca.longe(PackedVector3Array([casca.v3(o, casca.y + a), casca.v3(q, casca.y + a), casca.v3(q, casca.y + b), casca.v3(o, casca.y + b)]), Vector3(F.n.x, 0, F.n.y), Color(cor, 1.0))

## Telhado em cone baixo (tanques, pavilhão, barraca): da borda, com beiral, ao centro.
func _cone(p: PackedVector2Array, y0: float, y1: float, beiral: float, cod: int, cor: Color, cor2 := -1) -> void:
	var c := Vector2.ZERO
	for q in p: c += q
	c /= p.size()
	for i in p.size():
		var a := c + (p[i] - c) * (1.0 + beiral / p[i].distance_to(c))
		var b := c + (p[(i + 1) % p.size()] - c) * (1.0 + beiral / p[(i + 1) % p.size()].distance_to(c))
		var v := PackedVector3Array([casca.v3(a, casca.y + y0), casca.v3(b, casca.y + y0), casca.v3(c, casca.y + y1)])
		var nr := (v[1] - v[0]).cross(v[2] - v[0]).normalized()
		if nr.y < 0.0: nr = -nr
		var w := a.distance_to(b)
		var t := PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w * .5, a.distance_to(c))])
		casca.face(v, nr, t, cod if cor2 < 0 or i % 2 == 0 else cor2)
		casca.longe(v, nr, Color(cor, 1.0))
		if beiral > .1: casca.face(v, -nr, t, Mat.cod(Mat.MADEIRA, Mat.ACAB))

# ============================================================================================ os lugares
func _estadio(e: Dictionary, R: Dictionary) -> void:
	_cores(R, "b9b3a5", "a8a294", "d4cfc0", "5b6664")
	R.cores[Mat.PLACA] = Color("3d6a86") if int(e.semente) % 3 else Color("b9572f")
	var con := Mat.cod(Mat.CONCRETO)
	var assento := Mat.cod(Mat.CONCRETO, Mat.COBERTURA)
	var a: PackedVector2Array = e.vols[0].p      # dentro[k], meio[k], meio[j], dentro[j]
	var b: PackedVector2Array = e.vols[1].p      # meio[k], fora[k], fora[j], meio[j]
	var pe := float(e.base) - float(e.pos.y)
	# Os degraus: sobem de 1,4 m no parapeito do campo até 13 m na borda de fora, dentro dos dois volumes.
	var la := _lados(a, e)
	var lb := _lados(b, e)
	var solto := [true, true]      # as pontas dos túneis: a lateral aparece
	for i in 2:
		var F: Dictionary = la[0] if i == 0 else la[2]
		for q in F.obs:
			if int(q[4]) == 0 and float(q[1]) - float(q[0]) > float(F.L) * .5: solto[i] = false
	_parede(la[3], pe, 1.4, con, R)
	var h0 := 1.4
	for parte in [[a[0], a[1], a[2], a[3], 1.9, 6.0, 7], [b[0], b[1], b[2], b[3], 6.6, 12.4, 10]]:
		var n: int = parte[6]
		for i in n:
			var t0 := float(i) / n
			var t1 := float(i + 1) / n
			var h := lerpf(parte[4], parte[5], float(i) / (n - 1))
			var p0: Vector2 = (parte[0] as Vector2).lerp(parte[1], t0)
			var p1: Vector2 = (parte[3] as Vector2).lerp(parte[2], t0)
			var q0: Vector2 = (parte[0] as Vector2).lerp(parte[1], t1)
			var q1: Vector2 = (parte[3] as Vector2).lerp(parte[2], t1)
			var L := p0.distance_to(p1)
			casca.parede(p1, (p0 - p1) / L, 0.0, L, h0, h, assento if i % 4 else Mat.cod(Mat.LISO, Mat.PLACA))
			var v := PackedVector2Array([p0, q0, q1, p1])
			casca.tampa(v, h, assento, (p1 - p0) / L)
			for i2 in 2:
				if not solto[i2]: continue
				var s0 := p0 if i2 == 0 else q1
				var s1 := q0 if i2 == 0 else p1
				# visto do túnel: da direita para a esquerda no lado k, ao contrário no lado j
				var l2 := s0.distance_to(s1)
				casca.parede(s1, (s0 - s1) / l2, 0.0, l2, pe, h, con)
			h0 = h
	casca.longe(PackedVector3Array([casca.v3(a[0], casca.y + 1.4), casca.v3(b[1], casca.y + 13.0), casca.v3(b[2], casca.y + 13.0), casca.v3(a[3], casca.y + 1.4)]), Vector3.UP, R.cores[Mat.COBERTURA])
	# A fachada de fora: arcada no chão, a grelha de concreto em cima e o parapeito.
	var F: Dictionary = lb[1]
	var rng := Gram.sorteio(e, 7)
	F.principal = true
	fach._soma = Color(0, 0, 0)
	fach._area = 0.0
	fach._faixa(e, R, F, pe, 4.6, 0.0, 4.6, 1, _n("arcada", F.L, 3.6), .4, con, rng)
	fach._faixa(e, R, F, 4.6, 11.6, 4.6, 3.5, 2, _n("grelha", F.L, 3.4), .3, con, rng)
	casca.parede(F.o, F.u, 0.0, F.L, 11.6, 13.0, con)
	casca.parede(F.o + F.u * float(F.L) - F.n * .3, -F.u, 0.0, F.L, 12.4, 13.0, con)
	casca.tampa(PackedVector2Array([b[1] - F.n * .3, b[1], b[2], b[2] - F.n * .3]), 13.0, con, F.u)
	for y in [4.5, 11.5]: casca.barra(F.o, F.u, 0.0, F.L, y, y + .3, .45, Mat.cod(Mat.CONCRETO, Mat.ACAB), true, false)
	fach._de_longe(F, pe, 13.0, R)

static func _n(nome: String, L: float, m: float) -> Array:
	var out: Array = []
	for i in maxi(1, roundi((L - .6) / m)): out.append(nome)
	return out

func _tanque(e: Dictionary, R: Dictionary) -> void:
	var tons := [["d6d4cb", "b9b7ae"], ["b4b9b6", "9aa09d"], ["cdbf9f", "b0a488"], ["a9a59a", "8f8b80"]]
	var tom: Array = tons[int(e.semente) % 4]
	_cores(R, tom[0], tom[1], "8a5a40" if int(e.semente) % 5 == 0 else "8f9490", "5f6664")
	var p: PackedVector2Array = e.vols[0].p
	var h := float(e.vols[0].z1)
	var pe := float(e.base) - float(e.pos.y)
	for F in _lados(p, e):
		_parede(F, pe, h - .55, Mat.cod(Mat.LISO), R)
		for k in 4: casca.barra(F.o, F.u, 0.0, F.L, (h - .6) * (k + 1) / 4.0 - .08, (h - .6) * (k + 1) / 4.0 + .04, .05, Mat.cod(Mat.LISO, Mat.ACAB), true, false)
	_cone(p, h - .55, h, .06, Mat.cod(Mat.LISO, Mat.COBERTURA), R.cores[Mat.COBERTURA])
	var F: Dictionary = _lados(p, e)[int(e.semente) % p.size()]
	casca.instancia(mods.idx["escada_marinheiro"], F.o + F.u * float(F.L) * .5, 0.0, F.n, Vector3(1.1, h - .4, 1), 0)
	casca.instancia(mods.idx["exaustor"], Geo.caixa(p).get_center(), h - .1, F.n, Vector3.ONE, 0)

func _destilacao(e: Dictionary, R: Dictionary) -> void:
	_cores(R, "a9ada8", "8f9490", "6f7674", "5f6664")
	var p: PackedVector2Array = e.vols[0].p
	var h := float(e.vols[0].z1)
	var pe := float(e.base) - float(e.pos.y)
	var fs := _lados(p, e)
	for F in fs:
		_parede(F, pe, 1.6, Mat.cod(Mat.CONCRETO, Mat.EXTRA), R, false)
		_parede(F, 1.6, h - .4, Mat.cod(Mat.METAL), R)
		var y := 5.0
		while y < h - 2.0:      # as plataformas, com a grade
			casca.barra(F.o, F.u, -.22, float(F.L) + .22, y, y + .12, .85, Mat.cod(Mat.METAL, Mat.ACAB), true, false)
			casca.parede(F.o + F.n * .83, F.u, -.25, float(F.L) + .25, y + .95, y + 1.02, Mat.cod(Mat.LISO, Mat.ESQ))
			y += 4.8
	_cone(p, h - .4, h, .1, Mat.cod(Mat.METAL, Mat.COBERTURA), R.cores[Mat.COBERTURA])
	casca.instancia(mods.idx["escada_marinheiro"], fs[2].o + fs[2].u * float(fs[2].L) * .5, 0.0, fs[2].n, Vector3(1, h - .5, 1), 0)
	casca.instancia(mods.idx["cano"], fs[6].o + fs[6].u * float(fs[6].L) * .5, 0.0, fs[6].n, Vector3(3.0, h - 1.0, 3.0), 0)

func _pilha(e: Dictionary, R: Dictionary) -> void:
	var tipo := int(e.semente) % 4
	var tab := [["8a6f50", Mat.MADEIRA], ["7f5f42", Mat.MADEIRA], ["a89c84", Mat.REBOCO], ["7b4a38", Mat.METAL]]
	_cores(R, tab[tipo][0], tab[tipo][0], "5a4634", "5a4634")
	var p: PackedVector2Array = e.vols[0].p
	var h := float(e.vols[0].z1)
	var pe := float(e.base) - float(e.pos.y)
	var cod := Mat.cod(tab[tipo][1])
	for F in _lados(p, e):
		_parede(F, pe, h, cod, R)
		var k := maxi(1, roundi(h / 1.1))      # as fiadas de caixas ou fardos
		for i in range(1, k): casca.barra(F.o, F.u, 0.0, F.L, h * i / k - .04, h * i / k + .02, .04, Mat.cod(Mat.LISO, Mat.ACAB), false, false)
	casca.tampa(p, h, cod, e.t if e.has("t") else Vector2.RIGHT, true, R.cores[Mat.PAREDE])

func _plataforma(e: Dictionary, R: Dictionary) -> void:
	_cores(R, "c9c4b6", "8c8c86", "dcd7c9", "4f6a72")
	R.receita = "terminal_de_onibus"
	var p: PackedVector2Array = e.vols[0].p
	var h := float(e.vols[0].z1)
	var pe := float(e.base) - float(e.pos.y)
	var rng := Gram.sorteio(e, 7)
	for F in _lados(p, e):
		fach._soma = Color(0, 0, 0)
		fach._area = 0.0
		casca.barra(F.o, F.u, -.5, float(F.L) + .5, pe, .24, .5, Mat.cod(Mat.CONCRETO, Mat.EXTRA), false)     # o meio-fio da plataforma
		fach._faixa(e, R, F, pe, h - .35, 0.0, h - .35, 1, _n("pilotis", F.L, 4.0) if F.L > 5.0 else [], .2, Mat.cod(Mat.AZULEJO), rng)
		casca.barra(F.o, F.u, -1.5, float(F.L) + 1.5, h - .35, h - .02, 1.5, Mat.cod(Mat.CONCRETO, Mat.ACAB), true)
		fach._de_longe(F, pe, h, R)
	casca.tampa(p, h - .01, Mat.cod(Mat.LAJE, Mat.COBERTURA), e.t if e.has("t") else Vector2.RIGHT, true, R.cores[Mat.COBERTURA])

func _pavilhao(e: Dictionary, R: Dictionary) -> void:
	_cores(R, "d9b98a", "8a8f8a", "e6dfcc", "3f5a5a")
	var p: PackedVector2Array = e.vols[0].p
	var h := float(e.vols[0].z1)
	var pe := float(e.base) - float(e.pos.y)
	var rng := Gram.sorteio(e, 7)
	for F in _lados(p, e):
		fach._soma = Color(0, 0, 0)
		fach._area = 0.0
		fach._faixa(e, R, F, pe, 4.3, 0.0, 4.3, 1, _n("arcada", F.L, 3.5), .3, Mat.cod(Mat.REBOCO), rng)
		fach._faixa(e, R, F, 4.3, h - 1.7, h - 3.0, 1.3, 1, [], .3, Mat.cod(Mat.REBOCO), rng)
		casca.barra(F.o, F.u, -.05, float(F.L) + .05, 4.2, 4.5, .16, Mat.cod(Mat.REBOCO, Mat.ACAB), true, false)
		fach._de_longe(F, pe, h - 1.7, R)
	_cone(p, h - 1.9, h, .9, Mat.cod(Mat.FIBRO, Mat.COBERTURA), R.cores[Mat.COBERTURA])
	casca.instancia(mods.idx["exaustor"], Geo.caixa(p).get_center(), h - .15, e.frente, Vector3.ONE * 1.8, 0)

func _barraca(e: Dictionary, R: Dictionary) -> void:
	var lonas := ["b8402e", "2f6a86", "d8a83a", "3f7a52", "c86a34"]
	_cores(R, ["8a6f50", "9c8262", "74604a"][int(e.semente) % 3], lonas[int(e.semente) % 5], "e6dfcc", "5a4634")
	var p: PackedVector2Array = e.vols[0].p
	var h := float(e.vols[0].z1)
	var pe := float(e.base) - float(e.pos.y)
	for F in _lados(p, e):
		_parede(F, pe, h - .5, Mat.cod(Mat.MADEIRA), R)
		casca.barra(F.o, F.u, .0, F.L, .92, 1.0, .22, Mat.cod(Mat.MADEIRA, Mat.ACAB))      # o balcão
		casca.parede(F.o, F.u, .15, float(F.L) - .15, 1.05, 1.85, Mat.cod(Mat.LISO, Mat.ESQ), null, .012)
	_cone(p, h - .62, h, .55, Mat.cod(Mat.LISO, Mat.COBERTURA), R.cores[Mat.COBERTURA], Mat.cod(Mat.LISO, Mat.ACAB))
