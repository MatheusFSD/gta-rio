extends RefCounted
## A ilha da planta-mestra (CityPlan) montada no mesmo dicionário que CityLayout.build() devolve, mais as
## chaves novas desta etapa: `polys` (chão em polígonos: pontos, altura, cor), `prisms` (serra e morros: o
## prisma do polígono), `agua` (o plano do mar), `quadras` (as quadras da malha, com bairro e direção, para
## os prédios de depois), `minimap` e `grade` (false: sem grade de A*, ver CitySim.load_level).
## Etapa 2: só se dirige. Água, terra, serra, ruas e quadras com calçada; nada de prédio, gente, gangue,
## viaduto, passarela ou estação. Metros; x para leste, z para o sul (um Vector2 da planta é (x, z) no 3D).
##
## Camadas do chão (a física dos carros é um plano em y 0: tudo aqui é desenho, e a diferença de altura só
## separa as camadas): terra 0, bairro .01, areia .02, lagoa e brita .03, rua local .04, via .05 (e as
## marcas .01 acima), trilho .07, quadra (a calçada, meio-fio de 5 cm sobre a rua) .09. O mar fica abaixo.
const Plan = preload("res://scripts/city/city_plan.gd")
const Centro = preload("res://scripts/city/city_centro.gd")
const ASFALTO := "3b3e42"
const CONCRETO := "a39e94"
const BRITA := "7d7a72"
const CALCADA := "9d978b"
const MATA_TOPO := "3d6b35"
const MATA_LADO := "2f5a2b"
const COR_AGUA := "3e6f86"
const ESCURECE := .22       # o sol e o ambiente do jogo clareiam o chão uns 40%: o terreno entra mais escuro para ficar como na planta
const Y_BAIRRO := .01
const Y_PRAIA := .02
const Y_LAGOA := .03
const Y_BRITA := .03
const Y_RUA := .04
const Y_VIA := .05
const Y_TRILHO := .07
const Y_QUADRA := .09
const Y_MAR := -.25
const ALTURA_SERRA := 15.0
const ALTURA_MORRO := 12.0
const ALTURA_PAO := 16.0
const FOLGA_RELEVO := 4.0   # m de cada lado do asfalto: o corredor cortado do relevo (os túneis são cortes a céu aberto)
const ANEL := 40.0          # a faixa de mar em volta da costa que vira sólido para quem anda a pé
const VARREDURA := 16.0     # altura (m) de cada linha da varredura dos sólidos de água
const VARREDURA_FINA := 8.0 # a da serra, dos morros e da lagoa: lá a faixa livre da estrada não pode ser tapada
const TRECHO := 25.0        # comprimento (m) de cada caixa de colisão ao longo de uma costa, serra ou ponte
const MURO_COSTA := 2.5
const MURO_RELEVO := 5.0
const GUARDA := {"lado": 9.3, "alt": 1.0, "esp": .4}   # guarda-corpo da ponte: distância ao eixo, altura, espessura
const LARGURA_PRAIA := 46.0
## Carros parados: onde (CityIlha.lugar), quanto à frente e para o lado do eixo, modelo e pintura.
const CARROS := [
	{"lugar": "start", "avanco": 9.0, "lado": 6.8, "kind": "sedan", "paint": 0},
	{"lugar": "reta", "avanco": 0.0, "lado": 8.0, "kind": "taxi", "paint": 0},
	{"lugar": "ponte", "avanco": 0.0, "lado": 4.5, "kind": "cruiser", "paint": 1},
	{"lugar": "serra", "avanco": 0.0, "lado": 2.5, "kind": "wagon", "paint": 2},
	{"lugar": "copacabana", "avanco": 0.0, "lado": 2.2, "kind": "hatch", "paint": 1},
	{"lugar": "barra", "avanco": 0.0, "lado": 2.2, "kind": "police", "paint": 0}]
static var _plano := {}

## A costa suavizada, a malha (ruas e quadras) e as vias suavizadas, calculadas uma vez só.
static func plano() -> Dictionary:
	if _plano.is_empty():
		var ilha := Plan.smooth(Plan.ILHA, true)
		var vias := {}
		for v in Plan.VIAS:
			if String(v.nome) != "" and not vias.has(v.nome): vias[v.nome] = Plan.smooth(v.pts)
		_plano = {"ilha": ilha, "malha": Plan.malha(ilha), "vias": vias}
	return _plano

# ------------------------------------------------------------------------------------------- lugares
## Um ponto no eixo de uma via, a s metros do começo, e a direção dela ali: {"p", "dir"}.
static func _na_via(nome: String, s: float) -> Dictionary:
	var pts: PackedVector2Array = plano().vias[nome]
	var acc := 0.0
	for i in pts.size() - 1:
		var seg := pts[i].distance_to(pts[i + 1])
		if acc + seg >= s: return {"p": pts[i].lerp(pts[i + 1], (s - acc) / maxf(seg, .001)), "dir": (pts[i + 1] - pts[i]).normalized()}
		acc += seg
	return {"p": pts[-1], "dir": (pts[-1] - pts[-2]).normalized()}

static func _comprimento(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in pts.size() - 1: total += pts[i].distance_to(pts[i + 1])
	return total

## O ponto de uma via mais perto de `perto`.
static func _perto_na_via(nome: String, perto: Vector2) -> Dictionary:
	var pts: PackedVector2Array = plano().vias[nome]
	var best := 1
	for i in range(1, pts.size() - 1):
		if pts[i].distance_squared_to(perto) < pts[best].distance_squared_to(perto): best = i
	return {"p": pts[best], "dir": (pts[best + 1] - pts[best - 1]).normalized()}

## O meio da rua local de um bairro (fora a de contorno) mais perto do nome do bairro na planta.
static func _na_rua(bairro: String) -> Dictionary:
	var label := Vector2.ZERO
	for b in Plan.BAIRROS:
		if b.id == bairro: label = Vector2(b.label[0], b.label[1])
	var best := {}
	var best_d := INF
	for r in plano().malha.ruas:
		var pts: PackedVector2Array = r.pts
		if r.id != bairro or pts.size() < 4 or pts[0] == pts[-1] or _comprimento(pts) < 40.0: continue
		var mid := _ponto_em(pts, _comprimento(pts) * .5)
		if mid.p.distance_to(label) < best_d:
			best_d = mid.p.distance_to(label)
			best = mid
	return best

static func _ponto_em(pts: PackedVector2Array, s: float) -> Dictionary:
	var acc := 0.0
	for i in pts.size() - 1:
		var seg := pts[i].distance_to(pts[i + 1])
		if acc + seg >= s: return {"p": pts[i].lerp(pts[i + 1], (s - acc) / maxf(seg, .001)), "dir": (pts[i + 1] - pts[i]).normalized()}
		acc += seg
	return {"p": pts[-1], "dir": (pts[-1] - pts[-2]).normalized()}

## O lugar no eixo da via ou da rua: {"p", "dir"}. Os nomes de bairro dão uma rua local dele.
static func lugar(nome: String) -> Dictionary:
	match nome:
		"start": return _perto_na_via("PRES. VARGAS", Vector2(2450, 605))          # perto da Central do Brasil
		"reta": return _perto_na_via("AV. BRASIL", Vector2(1700, 355))             # um trecho reto da expressa
		"ponte": return _na_via("PONTE RIO-NITEROI", 48.0)                         # o pé da ponte, ainda em terra
		"serra": return _na_via("ESTRADA DA SERRA", _comprimento(plano().vias["ESTRADA DA SERRA"]) * .5)
		"rural": return _na_via("ESTRADA DO OESTE", _comprimento(plano().vias["ESTRADA DO OESTE"]) * .5)
	return _na_rua(nome)

## Onde o protagonista pisa: o eixo do lugar, e no início a beira do asfalto da Presidente Vargas (lado sul).
static func spot(nome: String) -> Vector2:
	var l := lugar(nome)
	if l.is_empty(): return Vector2.ZERO
	if nome == "start": return l.p + _lado(l.dir, 1.0) * (Plan.LARGURA.arterial * .5 + .2)
	return l.p

## A normal da direção que aponta para o sul (z maior) se sul, senão a oposta.
static func _lado(dir: Vector2, sul: float) -> Vector2:
	var n := Vector2(-dir.y, dir.x)
	return n if n.y * sul >= 0.0 else -n

## Distância do ponto à borda do asfalto mais perto (negativa: em cima dele): vias e ruas locais.
static func dist_asfalto(p: Vector2) -> float:
	var best := INF
	for v in Plan.VIAS:
		var pts := Plan.smooth(v.pts)
		for i in pts.size() - 1:
			best = minf(best, Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) - float(Plan.LARGURA[v.tipo]) * .5)
	for r in plano().malha.ruas:
		var pts: PackedVector2Array = r.pts
		for i in pts.size() - 1:
			if absf(pts[i].x - p.x) > 60.0 or absf(pts[i].y - p.y) > 60.0: continue
			best = minf(best, Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) - float(r.larg) * .5)
	return best

# ---------------------------------------------------------------------------------------------- build
static func build() -> Dictionary:
	var ilha: PackedVector2Array = plano().ilha
	var malha: Dictionary = plano().malha
	var L := {"solids": [], "enemies": [], "civilians": [], "houses": [], "cars": [], "ground": [], "marks": [], "boxes": [], "decks": [],
		"physics": [], "roofs": [], "map": [], "ribbons": [], "lines": [], "polys": [], "prisms": []}
	_chao(L, ilha, malha)
	_vias(L, malha)
	_trem(L)
	_relevo(L)
	_mar(L, ilha)
	_pontes(L, ilha)
	_carros(L)
	Centro.build(L, plano(), ESCURECE, [spot("start"), spot("centro")])
	var start := spot("start")
	L.merge({"name": "Ilha (etapa 3: o Centro)", "bounds": [0, 0, Plan.SIZE.x, Plan.SIZE.y], "exit": [9999, 9999, 1, 1], "start": [start.x, start.y], "flee": [[start.x, start.y]],
		"lamps": [], "quadras": malha.quadras, "grade": "janela", "sem_cenario": true,
		"agua": {"r": [-1500.0, -1500.0, Plan.SIZE.x + 3000.0, Plan.SIZE.y + 3000.0], "y": Y_MAR, "color": COR_AGUA}})
	_minimapa(L, ilha)
	return L

# ------------------------------------------------------------------------------------------------ chão
static func _poly(L: Dictionary, pts: PackedVector2Array, y: float, color: String) -> void:
	L.polys.append({"pts": pts, "y": y, "color": Color(color).darkened(ESCURECE).to_html(false)})

## Terra, bairros (sem o relevo e a lagoa por cima), areia, lagoa, continente e as quadras.
static func _chao(L: Dictionary, ilha: PackedVector2Array, malha: Dictionary) -> void:
	for c in Plan.CONTINENTE: _poly(L, Plan.smooth(c, true, 12.0), 0.0, "2f5a2c")
	_poly(L, ilha, 0.0, "8fae62")
	var relevo: Array = [Plan.smooth(Plan.SERRA, true), Plan.smooth(Plan.LAGOA, true)]
	for m in Plan.MORROS: relevo.append(Plan.smooth(m.pts, true))
	for b in Plan.BAIRROS:
		var parts: Array = Plan._solidos(Plan.bairro_na_ilha(b, ilha))
		for corte in relevo:
			var next: Array = []
			for part in parts: next.append_array(Plan._solidos(Geometry2D.clip_polygons(part, corte)))
			parts = next
		for part in parts: _poly(L, part, Y_BAIRRO, String(b.cor))
	for praia in Plan.PRAIAS:   # a areia só em terra: o que passaria da costa ficaria boiando no mar
		for faixa in Geometry2D.offset_polyline(Plan.smooth(praia), LARGURA_PRAIA * .5):
			for part in Plan._solidos(Geometry2D.intersect_polygons(faixa, ilha)): _poly(L, part, Y_PRAIA, "ead9a0")
	_poly(L, Plan.smooth(Plan.LAGOA, true), Y_LAGOA, "4d86a0")
	var cor_bairro := {}
	for b in Plan.BAIRROS: cor_bairro[b.id] = Color(String(b.cor)).lerp(Color(CALCADA), .4).to_html(false)
	for q in malha.quadras: _poly(L, q.pts, Y_QUADRA, cor_bairro[q.id])

# ------------------------------------------------------------------------------------------------ vias
static func _fita(L: Dictionary, pts: PackedVector2Array, meia: float, y: float, cor: String, tracejado := false) -> void:
	L.ribbons.append({"pts": pts, "half": meia, "y": y, "color": cor, "dash": tracejado})

static func _paralela(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		out.append(pts[i] + Vector2(-t.y, t.x) * d)
	return out

## As ruas locais e as vias (por tipo), com o tracejado do meio onde cabe. Ruas locais ficam por baixo das vias.
static func _vias(L: Dictionary, malha: Dictionary) -> void:
	for r in malha.ruas: _fita(L, r.pts, float(r.larg) * .5, Y_RUA, ASFALTO)
	for v in Plan.VIAS:
		var pts := Plan.smooth(v.pts)
		var meia: float = float(Plan.LARGURA[v.tipo]) * .5
		match String(v.tipo):
			"terra": _fita(L, pts, meia, Y_VIA - .005, "8a6e50")
			"estrada":
				_fita(L, pts, meia, Y_VIA, "4a4642")
				_fita(L, pts, .12, Y_VIA + .01, "f0d24a", true)
			"expressa":
				_fita(L, pts, meia, Y_VIA + .005, ASFALTO)
				for lado in [-.35, .35]: _fita(L, _paralela(pts, lado), .1, Y_VIA + .015, "f0d24a")
				for lado in [-8.0, 8.0]: _fita(L, _paralela(pts, lado), .12, Y_VIA + .015, "e9e4d6", true)
				for lado in [-meia + 1.0, meia - 1.0]: _fita(L, _paralela(pts, lado), .12, Y_VIA + .015, "e9e4d6")
			"ponte":
				_fita(L, pts, meia + .3, Y_VIA - .005, CONCRETO)
				_fita(L, pts, meia - .5, Y_VIA, ASFALTO)
				_fita(L, pts, .12, Y_VIA + .01, "e9e4d6", true)
			_:   # arterial e túnel (corte a céu aberto)
				_fita(L, pts, meia, Y_VIA, ASFALTO)
				_fita(L, pts, .12, Y_VIA + .01, "e9e4d6" if v.tipo == "tunel" else "f0d24a", true)
	var pista := Plan.smooth(Plan.PISTA)
	_fita(L, pista, 15.0, Y_VIA, ASFALTO)
	_fita(L, pista, .4, Y_VIA + .01, "e9e4d6", true)

## O trem: a faixa de brita com os dois trilhos. Onde uma via cruza a linha o asfalto passa por cima, no nível
## do chão (a brita é mais baixa que a via), e os trilhos são cortados ali.
static func _trem(L: Dictionary) -> void:
	var eixo := Plan.smooth(Plan.TREM)
	_fita(L, eixo, 4.5, Y_BRITA, BRITA)
	var cruzamentos := Plan.corredores(.5)
	for lado in [-.72, .72]:
		var partes: Array = [_paralela(eixo, lado)]
		for c in cruzamentos:
			var next: Array = []
			for parte in partes:
				if (c.box as Rect2).intersects(Plan._box(parte)): next.append_array(Geometry2D.clip_polyline_with_polygon(parte, c.poly))
				else: next.append(parte)
			partes = next
		for parte in partes: _fita(L, parte, .07, Y_TRILHO, "2a2a2a")

# ---------------------------------------------------------------------------------------------- relevo
## A serra e os morros: prismas dos polígonos menos um corredor em volta de toda via que os atravessa, com
## colisão ao longo do contorno (para o carro) e sólidos de varredura (para quem anda a pé).
static func _relevo(L: Dictionary) -> void:
	var cortes := Plan.corredores(FOLGA_RELEVO)
	var massas: Array = [{"pts": Plan.smooth(Plan.SERRA, true), "h": ALTURA_SERRA}]
	for m in Plan.MORROS: massas.append({"pts": Plan.smooth(m.pts, true), "h": ALTURA_PAO if String(m.nome) == "PAO DE ACUCAR" else ALTURA_MORRO})
	for massa in massas:
		for part in Plan.sem_vias(massa.pts, cortes):
			if Plan._area(part) < 300.0: continue
			L.prisms.append({"pts": part, "h": massa.h, "top": MATA_TOPO, "side": MATA_LADO})
			for contorno in Geometry2D.offset_polygon(part, -1.0): _muro(L, contorno, true, MURO_RELEVO, 2.0)
			_varrer(L, part, PackedVector2Array(), "mata", float(massa.h), MATA_LADO, VARREDURA_FINA, false)

## O mar: muro de colisão na costa (menos onde passa uma ponte), na lagoa, e os sólidos de água para quem anda a pé.
static func _mar(L: Dictionary, ilha: PackedVector2Array) -> void:
	var costa: PackedVector2Array = Plan._maior(Geometry2D.offset_polygon(ilha, 1.0))   # o centro do muro, 1 m para o mar
	var partes: Array = [costa + PackedVector2Array([costa[0]])]
	for c in Plan.corredores(.5, ["ponte"]):   # a ponte tem os guarda-corpos dela: aqui o muro abre
		var next: Array = []
		for parte in partes:
			if (c.box as Rect2).intersects(Plan._box(parte)): next.append_array(Geometry2D.clip_polyline_with_polygon(parte, c.poly))
			else: next.append(parte)
		partes = next
	for parte in partes: _muro(L, parte, false, MURO_COSTA, 2.0)
	var lagoa := Plan.smooth(Plan.LAGOA, true)
	for contorno in Geometry2D.offset_polygon(lagoa, -1.0): _muro(L, contorno, true, 1.2, 2.0)
	_varrer(L, lagoa, PackedVector2Array(), "mar", .4, COR_AGUA, VARREDURA_FINA, false)
	_varrer(L, Plan._maior(Geometry2D.offset_polygon(ilha, ANEL)), ilha, "mar", .4, COR_AGUA, VARREDURA, true)

## Sólidos retangulares por varredura: linhas horizontais de `passo` metros; cada uma vira as corridas do
## polígono (menos o furo), juntadas. folga: a linha é a união de cinco amostras (cobre o polígono inteiro,
## sobra até um passo para dentro da terra); senão, só a do meio. Tipo que o mundo não desenha.
static func _varrer(L: Dictionary, poly: PackedVector2Array, furo: PackedVector2Array, tipo: String, h: float, cor: String, passo: float, folga: bool) -> void:
	var box := Plan._box(poly)
	var z := floorf(box.position.y / passo) * passo
	while z < box.end.y:
		var corridas: Array = []
		for k in (5 if folga else 1):
			var zl := z + .013 + (passo * k / 4.0 if folga else passo * .5)
			var linha := PackedVector2Array([Vector2(box.position.x - 1.0, zl), Vector2(box.end.x + 1.0, zl)])
			for seg in Geometry2D.intersect_polyline_with_polygon(linha, poly):
				var livres: Array = Geometry2D.clip_polyline_with_polygon(seg, furo) if not furo.is_empty() else [seg]
				for livre: PackedVector2Array in livres: corridas.append(Vector2(minf(livre[0].x, livre[-1].x), maxf(livre[0].x, livre[-1].x)))
		corridas.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
		var atual := Vector2.INF
		for c: Vector2 in corridas + [Vector2(INF, INF)]:
			if atual != Vector2.INF and c.x > atual.y + .01:
				L.solids.append({"r": [atual.x, z, atual.y - atual.x, passo], "h": h, "type": tipo, "color": cor})
				atual = c
			elif atual == Vector2.INF: atual = c
			else: atual.y = maxf(atual.y, c.y)
		z += passo

## Colisão ao longo de uma linha: caixas de TRECHO metros (alt de altura, esp de espessura) em `physics`.
static func _muro(L: Dictionary, pts: PackedVector2Array, fechado: bool, alt: float, esp: float) -> void:
	var linha := pts + PackedVector2Array([pts[0]]) if fechado and pts[0] != pts[-1] else pts
	var corte := _reamostrar(linha, TRECHO)
	for i in corte.size() - 1:
		var d := corte[i + 1] - corte[i]
		if d.length() < .5: continue
		var mid := (corte[i] + corte[i + 1]) * .5
		L.physics.append({"c": Vector3(mid.x, alt * .5, mid.y), "s": Vector3(d.length() + .6, alt, esp), "pitch": 0.0, "yaw": -d.angle()})

## A linha refeita com um ponto a cada `passo` metros ao longo dela (e o último ponto original).
static func _reamostrar(pts: PackedVector2Array, passo: float) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	var a := pts[0]
	var resto := passo
	for i in range(1, pts.size()):
		var b := pts[i]
		var seg := a.distance_to(b)
		while seg >= resto and seg > 0.0:
			a = a.move_toward(b, resto)
			out.append(a)
			seg = a.distance_to(b)
			resto = passo
		resto -= seg
		a = b
	if out[-1].distance_to(pts[-1]) > .5: out.append(pts[-1])
	return out

# ---------------------------------------------------------------------------------------------- pontes
## As duas pontes ficam no nível do chão, sobre a água, com guarda-corpo dos dois lados desde um pouco antes
## da costa; terminam no continente numa barreira listrada diante da boca de um túnel em obras (caixas).
static func _pontes(L: Dictionary, ilha: PackedVector2Array) -> void:
	for v in Plan.VIAS:
		if v.tipo != "ponte": continue
		var pts := Plan.smooth(v.pts)
		var fora := 0
		while fora < pts.size() - 1 and Geometry2D.is_point_in_polygon(pts[fora], ilha): fora += 1
		var inicio := maxi(fora - 3, 0)
		for lado in [-1.0, 1.0]:
			var borda := _paralela(pts, lado * float(GUARDA.lado)).slice(inicio)
			var corte := _reamostrar(borda, TRECHO)
			for i in corte.size() - 1:
				var d := corte[i + 1] - corte[i]
				var mid := (corte[i] + corte[i + 1]) * .5
				L.boxes.append({"c": Vector3(mid.x, float(GUARDA.alt) * .5, mid.y), "s": Vector3(d.length() + .1, float(GUARDA.alt), float(GUARDA.esp)), "color": "c9c4b8", "shadow": false, "yaw": -d.angle(), "pitch": 0.0})
				L.physics.append({"c": Vector3(mid.x, float(GUARDA.alt) * .5, mid.y), "s": Vector3(d.length() + .6, float(GUARDA.alt) + .3, float(GUARDA.esp)), "pitch": 0.0, "yaw": -d.angle()})
		var fim := pts[-1]
		var dir := (pts[-1] - pts[-3]).normalized()
		_bloqueio(L, fim, dir, float(Plan.LARGURA.ponte))

## A barreira listrada atravessada na pista (a 2 m do fim) e, 8 m depois, a boca do túnel: um maciço de pedra,
## o vão escuro, as duas pilastras e a viga de cima.
static func _bloqueio(L: Dictionary, fim: Vector2, dir: Vector2, larg: float) -> void:
	var yaw := -(Vector2(-dir.y, dir.x)).angle()   # o x local da caixa vai para o lado da pista
	var barra := fim - dir * 2.0
	L.boxes.append({"c": Vector3(barra.x, .6, barra.y), "s": Vector3(larg - .4, 1.2, .8), "color": "e8e4d8", "shadow": true, "yaw": yaw, "pitch": 0.0})
	for y in [.35, .95]:
		L.boxes.append({"c": Vector3(barra.x, y, barra.y), "s": Vector3(larg - .35, .3, .84), "color": "c0392b", "shadow": false, "yaw": yaw, "pitch": 0.0})
	L.physics.append({"c": Vector3(barra.x, .9, barra.y), "s": Vector3(larg - .4, 1.8, .8), "pitch": 0.0, "yaw": yaw})
	var cara := fim + dir * 6.0
	var massa := fim + dir * 13.0
	L.boxes.append({"c": Vector3(massa.x, 6.0, massa.y), "s": Vector3(30.0, 12.0, 14.0), "color": "6f6a60", "shadow": true, "yaw": yaw, "pitch": 0.0})
	L.physics.append({"c": Vector3(massa.x, 6.0, massa.y), "s": Vector3(30.0, 12.0, 14.0), "pitch": 0.0, "yaw": yaw})
	var vao := cara - dir * .1
	L.boxes.append({"c": Vector3(vao.x, 3.5, vao.y), "s": Vector3(11.0, 7.0, .3), "color": "15161a", "shadow": false, "yaw": yaw, "pitch": 0.0})
	L.boxes.append({"c": Vector3(vao.x, 7.7, vao.y), "s": Vector3(14.0, 1.4, 1.2), "color": CONCRETO, "shadow": true, "yaw": yaw, "pitch": 0.0})
	var lateral := Vector2(-dir.y, dir.x)
	for lado in [-6.25, 6.25]:
		var q: Vector2 = vao + lateral * float(lado)
		L.boxes.append({"c": Vector3(q.x, 3.85, q.y), "s": Vector3(1.5, 7.7, 1.2), "color": CONCRETO, "shadow": true, "yaw": yaw, "pitch": 0.0})

# ----------------------------------------------------------------------------------------------- carros
static func _carros(L: Dictionary) -> void:
	for c in CARROS:
		var l := lugar(c.lugar)
		var n: Vector2 = _lado(l.dir, 1.0) if c.lugar == "start" else Vector2(-l.dir.y, l.dir.x)
		var p: Vector2 = l.p + l.dir * float(c.avanco) + n * float(c.lado)
		L.cars.append({"p": [p.x, p.y], "angle": l.dir.angle(), "kind": c.kind, "paint": c.paint})

# --------------------------------------------------------------------------------------------- minimapa
## O mínimo para se orientar: terra, água, serra, lagoa e as vias principais (polígonos e linhas em metros).
static func _minimapa(L: Dictionary, ilha: PackedVector2Array) -> void:
	var polys: Array = []
	for c in Plan.CONTINENTE: polys.append([Plan.smooth(c, true, 12.0), "2f5a2c"])
	polys.append([ilha, "8fae62"])
	for p in L.prisms: polys.append([p.pts, "35622f"])
	polys.append([Plan.smooth(Plan.LAGOA, true), "4d86a0"])
	var linhas: Array = []
	var cores := {"expressa": "f2c94c", "ponte": "f2c94c", "arterial": "f4f1e8", "tunel": "f4f1e8", "estrada": "e0a070", "terra": "9a7a55"}
	for v in Plan.VIAS: linhas.append([Plan.smooth(v.pts, false, 16.0), maxf(float(Plan.LARGURA[v.tipo]), 12.0), cores[v.tipo]])
	linhas.append([Plan.smooth(Plan.TREM, false, 16.0), 8.0, "1c1c1c"])
	L.minimap = {"range": 300.0, "agua": COR_AGUA, "polys": polys, "linhas": linhas}
