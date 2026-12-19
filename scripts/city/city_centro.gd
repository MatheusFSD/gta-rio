extends RefCounted
## O Centro da ilha (bairro "centro" da planta, CityPlan): só ele, e tudo em caixas simples, sem modelo e sem textura. A malha é um
## xadrez girado 14 graus, então os prédios saem girados (sólidos com "yaw", ver city_sim.gd) e acompanham a direção de cada quadra.
##   - Prédios: cada quadra, encolhida da calçada (CALCADA), é fatiada em lotes colados ao longo da direção dela; cada lote é o
##     maior retângulo que cabe na fatia (as quadras das bordas e as cortadas pela Presidente Vargas saem tortas); alturas
##     e fachadas como no Centro antigo (city_layout.gd), um terreno vazio de vez em quando. A fachada fica de frente para a rua
##     do lado comprido. Quadra pequena demais para prédio vira terreno vazio, estacionamento ou uma pracinha.
##   - Presidente Vargas: bulevar ao longo da linha da via (duas pistas, canteiro central com árvores aberto nos cruzamentos).
##   - Central do Brasil no fim do trem (primeiro ponto de TREM): plataformas, trem parado, cobertura, o prédio com a torre do
##     relógio na quadra que fica logo depois do fim da linha, e o terminal de ônibus na quadra ao lado. Praça XV, com o Paço e a
##     estação das barcas, no marco "PRACA XV / BARCAS"; uma praça arborizada numa quadra do miolo. As quadras dessas coisas
##     ficam reservadas (nada de prédio por cima).
##   - Postes, faixas de pedestre nos cruzamentos, poucos carros parados (cada um é um VehicleBody3D) e pedestres nas calçadas.
## Sem gangue, sem viaduto, sem passarela, sem muro do trem.
const Plan = preload("res://scripts/city/city_plan.gd")
const Layout = preload("res://scripts/city/city_layout.gd")
const SEMENTE := 1970
const CALCADA := 4.0             # m de calçada em volta de cada quadra: o miolo é do prédio
const ALTURAS := Vector2(12.0, 48.0)   # m: como no Centro antigo (_lots em city_layout.gd)
const LOTE := Vector2(9.0, 18.0)       # m: largura do lote ao longo da quadra
const FUNDO_MIN := 8.0           # m: prédio mais raso que isso não é prédio
const VAZIO := .06               # a chance de um lote ser terreno vazio
const AREA_MIN := 300.0          # m2: quadra sem prédio menor que isso fica vazia
const ESPACO_POSTE := 28.0       # m entre postes ao longo da calçada
const N_CARROS := 26             # carros parados no bairro (o teto é ~40: cada um é um VehicleBody3D)
const N_PEDESTRES := 15
const CRUZAMENTO := 9.0          # m: largura de uma rua local (CityPlan.RUA_LOCAL), para as faixas de pedestre
const PISTA := 7.0               # m: cada pista da Presidente Vargas (18 m = 2 x 7 + canteiro de 4)
const CANTEIRO := 4.0
const ZONA_XV := 70.0            # m em volta do marco: as quadras que viram Praça XV
const PRACA_MIOLO := Vector2(2520, 710)   # a praça arborizada fica na quadra cheia mais perto daqui
const Y_BULEVAR := .058          # camadas por cima das de city_ilha.gd (rua .04, via .05, quadra .09)
const Y_FAIXA := .066
const Y_PRACA := .095
const Y_TRILHA := .1
const CONCRETO := "b9b3a5"
const ONIBUS := ["f2c94c", "2f80ed", "e8e4d8", "27ae60", "eb5757"]

# --------------------------------------------------------------------------------------------- geometria
static func _dist_poli(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for i in pts.size(): best = minf(best, Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % pts.size()]).distance_to(p))
	return best

static func _centro(pts: PackedVector2Array) -> Vector2:
	return Plan._box(pts).get_center()

static func _normal(u: Vector2) -> Vector2:
	return Vector2(-u.y, u.x)

## O yaw do desenho (Basis(Vector3.UP, yaw)) que leva o eixo x local ao vetor ax no plano (x, z).
static func _yaw(ax: Vector2) -> float:
	return -ax.angle()

static func _paralela(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		out.append(pts[i] + Vector2(-t.y, t.x) * d)
	return out

## O maior dos pedaços (não furos) de um resultado de offset ou de recorte.
static func _maior(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	for p: PackedVector2Array in polys:
		if not Geometry2D.is_polygon_clockwise(p) and Plan._area(p) > Plan._area(best): best = p
	return best

static func _cheios(polys: Array) -> Array:
	return polys.filter(func(p: PackedVector2Array): return p.size() >= 3 and not Geometry2D.is_polygon_clockwise(p))

## Os vértices do polígono sem os que ficam a menos de `minimo` do anterior (o recorte deixa pontos quase iguais).
static func _simplificar(pts: PackedVector2Array, minimo := 1.5) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		if out.is_empty() or out[-1].distance_to(p) >= minimo: out.append(p)
	while out.size() > 1 and out[-1].distance_to(out[0]) < minimo: out.remove_at(out.size() - 1)
	return out

## O retângulo de meios-lados (hx, hz) e eixos ax, az em volta de c, como polígono.
static func _ret(c: Vector2, ax: Vector2, az: Vector2, hx: float, hz: float) -> PackedVector2Array:
	return PackedVector2Array([c - ax * hx - az * hz, c + ax * hx - az * hz, c + ax * hx + az * hz, c - ax * hx + az * hz])

## Quanto do polígono `ret` fica fora de P (m2).
static func _fora(ret: PackedVector2Array, P: PackedVector2Array) -> float:
	var fora := 0.0
	for p in Geometry2D.clip_polygons(ret, P): fora += Plan._area(p)
	return fora

## Os intervalos em v em que a reta u = uk (ao longo de v) está dentro do polígono.
static func _intervalos(P: PackedVector2Array, u: Vector2, v: Vector2, uk: float, vmin: float, vmax: float) -> Array:
	var out: Array = []
	var a := u * uk + v * (vmin - 1.0)
	var b := u * uk + v * (vmax + 1.0)
	for seg: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a, b]), P):
		var p := seg[0].dot(v)
		var q := seg[seg.size() - 1].dot(v)
		out.append(Vector2(minf(p, q), maxf(p, q)))
	return out

## O intervalo mais comprido de _intervalos.
static func _melhor(P: PackedVector2Array, u: Vector2, v: Vector2, uk: float, vmin: float, vmax: float) -> Vector2:
	var best := Vector2.ZERO
	for iv: Vector2 in _intervalos(P, u, v, uk, vmin, vmax):
		if iv.y - iv.x > best.y - best.x: best = iv
	return best

## A caixa do polígono nos eixos (u, v): x = u, y = v.
static func _extensao(P: PackedVector2Array, u: Vector2, v: Vector2) -> Rect2:
	var r := Rect2(Vector2(P[0].dot(u), P[0].dot(v)), Vector2.ZERO)
	for p in P: r = r.expand(Vector2(p.dot(u), p.dot(v)))
	return r

## O maior retângulo alinhado a (u, v) que cabe em P: colunas a cada `passo` m, cada uma com o intervalo livre mais comprido, e
## a melhor sequência de colunas (área = largura x o que sobra em comum). Devolve {"u0", "u1", "v0", "v1"} ou {}.
static func _inscrito(P: PackedVector2Array, u: Vector2, v: Vector2, passo := 2.0) -> Dictionary:
	if P.size() < 3: return {}
	var ext := _extensao(P, u, v)
	var cols: Array = []
	var k := ext.position.x + .01
	while k <= ext.end.x:
		var iv := _melhor(P, u, v, k, ext.position.y, ext.end.y)
		cols.append(Vector3(k, iv.x, iv.y))
		k += passo
	var best := {}
	var area := 0.0
	for i in cols.size():
		var lo := -INF
		var hi := INF
		for j in range(i, cols.size()):
			lo = maxf(lo, (cols[j] as Vector3).y)
			hi = minf(hi, (cols[j] as Vector3).z)
			if hi <= lo: break
			var a := ((cols[j] as Vector3).x - (cols[i] as Vector3).x) * (hi - lo)
			if a > area:
				area = a
				best = {"u0": (cols[i] as Vector3).x, "u1": (cols[j] as Vector3).x, "v0": lo, "v1": hi}
	return best

## O _inscrito no referencial da quadra (u) ou girado de alguns graus (as quadras cortadas pela Presidente Vargas têm um lado
## quase paralelo a ela, 18 graus fora da malha): o de maior área, com um pouco de preferência pela malha. Devolve o mesmo
## dicionário e mais "ax" e "az", os eixos do referencial escolhido.
static func _melhor_inscrito(P: PackedVector2Array, u: Vector2, passo := 1.0) -> Dictionary:
	var best := {}
	var area := 0.0
	for graus in [0.0, -9.0, -18.0]:
		var ax := u.rotated(deg_to_rad(graus))
		var R := _inscrito(P, ax, _normal(ax), passo)
		if R.is_empty(): continue
		var a := (float(R.u1) - float(R.u0)) * (float(R.v1) - float(R.v0)) * (1.1 if graus == 0.0 else 1.0)
		if a > area:
			area = a
			best = R
			best["ax"] = ax
			best["az"] = _normal(ax)
	return best

# ------------------------------------------------------------------------------------------ o que entra no layout
static func _chao(ctx: Dictionary, pts: PackedVector2Array, y: float, hex: String) -> void:
	if pts.size() >= 3: ctx.L.polys.append({"pts": pts, "y": y, "color": Color(hex).darkened(float(ctx.esc)).to_html(false)})

static func _fita(ctx: Dictionary, pts: PackedVector2Array, meia: float, y: float, hex := "e9e4d6", tracejado := false) -> void:
	if pts.size() >= 2: ctx.L.ribbons.append({"pts": pts, "half": meia, "y": y, "color": hex, "dash": tracejado})

static func _solido(ctx: Dictionary, r: Rect2, h: float, tipo: String, hex := "", extra := {}) -> void:
	Layout._solid(ctx.L.solids, r, h, tipo, hex, extra)

## Um sólido girado: centro c, eixo x local ax (o z é o perpendicular), tamanho (x, z).
static func _girado(ctx: Dictionary, c: Vector2, ax: Vector2, size: Vector2, h: float, tipo: String, hex := "", extra := {}) -> void:
	var e := extra.duplicate()
	e["yaw"] = _yaw(ax)
	_solido(ctx, Rect2(c - size * .5, size), h, tipo, hex, e)

## Uma caixa só de enfeite (sem colisão), com o centro em c (plano), y (altura do centro), o eixo x local virado para ax.
static func _deco(ctx: Dictionary, c: Vector2, y: float, size: Vector3, ax: Vector2, hex: String, sombra := true) -> void:
	Layout._deco(ctx.L, Vector3(c.x, y, c.y), size, hex, sombra, _yaw(ax), 0.0)

static func _arvore(ctx: Dictionary, at: Vector2, crown := 0.0) -> void:
	Layout._tree_at(ctx.L, at, ctx.rng, crown)

# --------------------------------------------------------------------------------------------------- build
## Monta o Centro dentro de L. plano: CityIlha.plano(); escurece: o mesmo tom de chão de city_ilha.gd; evitar: pontos que
## ficam livres de poste e de carro (o início do herói e os lugares de teste).
static func build(L: Dictionary, plano: Dictionary, escurece: float, evitar: Array) -> void:
	var t0 := Time.get_ticks_usec()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEMENTE
	var ctx := {"L": L, "rng": rng, "esc": escurece, "evitar": evitar, "plano": plano, "ilha": plano.ilha, "pv": plano.vias["PRES. VARGAS"], "uso": {}}
	var cs: Array = []
	var i := 0
	for q in plano.malha.quadras:
		if q.id == "centro": cs.append({"i": i, "pts": q.pts, "u": q.dir, "area": Plan._area(q.pts), "uso": "", "lotes": 0})
		i += 1
	ctx["quadras"] = cs
	_central(ctx, cs)
	_terminal(ctx, cs)
	_praca_xv(ctx, cs)
	_praca_miolo(ctx, cs)
	for q: Dictionary in cs:
		if q.uso == "": _comum(ctx, q)
		_postes(ctx, q)
	_bulevar(ctx)
	_faixas(ctx, cs)
	_carros(ctx)
	_pedestres(ctx, cs)
	var usos := {}
	var lotes := 0
	for q: Dictionary in cs:
		usos[q.uso] = int(usos.get(q.uso, 0)) + 1
		lotes += int(q.lotes)
	L["centro"] = {"quadras": cs.size(), "usos": usos, "lotes": lotes, "reservas": ctx.uso, "cruzamentos_pv": ctx.cruz_pv, "ms": (Time.get_ticks_usec() - t0) / 1000.0}

# ----------------------------------------------------------------------------------------------- prédios
## Os lotes de uma quadra, sem desenhar nada: [{"c", "ax", "size", "h", "hex"}]. A quadra encolhida da calçada é fatiada
## ao longo de u em fatias de LOTE.x a LOTE.y (a última leva o resto); de cada fatia sai o maior retângulo que cabe (os v livres
## nas duas bordas e no meio), com o fundo todo da quadra.
static func _lotes(ctx: Dictionary, q: Dictionary) -> Array:
	var rng: RandomNumberGenerator = ctx.rng
	var u: Vector2 = q.u
	var v := _normal(u)
	var out: Array = []
	for P: PackedVector2Array in _cheios(Geometry2D.offset_polygon(q.pts, -CALCADA)):
		var ext := _extensao(P, u, v)
		var a := ext.position.x
		while a < ext.end.x - LOTE.x * .6:
			var w := minf(rng.randf_range(LOTE.x, LOTE.y), ext.end.x - a)
			if ext.end.x - (a + w) < LOTE.x * .6: w = ext.end.x - a   # o resto vai junto
			var lo := -INF
			var hi := INF
			for uk in [a + .15, a + w * .5, a + w - .15]:
				var iv := _melhor(P, u, v, uk, ext.position.y, ext.end.y)
				lo = maxf(lo, iv.x)
				hi = minf(hi, iv.y)
				if iv.y - iv.x <= 0.0: hi = -INF
			var vazio := rng.randf() < VAZIO
			var h := snappedf(rng.randf_range(ALTURAS.x, ALTURAS.y), 3.0) + .4
			var hex: String = Layout.CENTRO_FACADES[rng.randi() % Layout.CENTRO_FACADES.size()]
			var inicio := a
			a += w
			if vazio or hi - lo < FUNDO_MIN or w < 5.0: continue
			var c := u * (inicio + w * .5) + v * ((lo + hi) * .5)
			var fundo := hi - lo
			while fundo >= FUNDO_MIN and _fora(_ret(c, u, v, w * .5, fundo * .5), P) > .5: fundo -= 1.0   # o polígono é torto: encolhe até caber
			if fundo < FUNDO_MIN: continue
			out.append({"c": c, "ax": u, "size": Vector2(w, fundo), "h": h, "hex": hex})
	return out

## A quadra sem uso reservado: prédios, ou (sem lote que preste) terreno vazio, estacionamento ou pracinha.
static func _comum(ctx: Dictionary, q: Dictionary) -> void:
	var lotes := _lotes(ctx, q)
	q.lotes = lotes.size()
	if not lotes.is_empty():
		q.uso = "lotes"
		for l in lotes: _girado(ctx, l.c, l.ax, l.size, l.h, "building", l.hex, {"grupo": "q%d" % q.i})
	elif q.area < AREA_MIN: q.uso = "vazio"
	elif q.i % 2 == 0:
		q.uso = "estacionamento"
		_estacionamento(ctx, q)
	else:
		q.uso = "pracinha"
		_praca(ctx, q, true, false, [])

## Estacionamento: laje escura no miolo da quadra e as faixas das vagas (traços ao longo de v, de 2,6 em 2,6 m).
static func _estacionamento(ctx: Dictionary, q: Dictionary) -> void:
	var u: Vector2 = q.u
	var v := _normal(u)
	for P: PackedVector2Array in _cheios(Geometry2D.offset_polygon(q.pts, -1.5)):
		_chao(ctx, P, Y_PRACA, "56585c")
		var ext := _extensao(P, u, v)
		var k := ext.position.x + 3.0
		while k < ext.end.x - 2.0:
			for seg: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([u * k + v * (ext.position.y - 1.0), u * k + v * (ext.end.y + 1.0)]), P):
				if seg[0].distance_to(seg[-1]) > 6.0: _fita(ctx, PackedVector2Array([seg[0].move_toward(seg[-1], 1.0), seg[-1].move_toward(seg[0], 1.0)]), .06, Y_TRILHA, "e9e4d6")
			k += 2.6

# --------------------------------------------------------------------------------------------------- praças
## Uma praça na quadra: o chão (grama no miolo, se verde, com a trilha de pedra em cruz), árvores na calçada em volta e numa grade
## por dentro (menos na trilha, no chafariz e dentro de `evitar`, polígonos de prédio), e, se fonte, chafariz com bancos e uma banca.
static func _praca(ctx: Dictionary, q: Dictionary, verde: bool, fonte: bool, evitar: Array) -> void:
	var rng: RandomNumberGenerator = ctx.rng
	var u: Vector2 = q.u
	var v := _normal(u)
	_chao(ctx, q.pts, Y_PRACA, "c4bdae")
	var miolo := _maior(Geometry2D.offset_polygon(q.pts, -CALCADA))
	if miolo.size() < 3: return
	var c := _centro(miolo)
	if not Geometry2D.is_point_in_polygon(c, miolo): c = miolo[0].lerp(miolo[miolo.size() / 2], .5)
	if verde:
		_chao(ctx, miolo, Y_PRACA + .003, "5f8f4a")
		for eixo: Vector2 in [u, v]:
			for seg: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([c - eixo * 90.0, c + eixo * 90.0]), miolo): _fita(ctx, seg, 1.1, Y_TRILHA, "c4bdae")
	var livre := func(p: Vector2) -> bool:
		if fonte and p.distance_to(c) < 5.5: return false
		for ev: PackedVector2Array in evitar:
			if Geometry2D.is_point_in_polygon(p, ev): return false
		return true
	# Árvores na calçada em volta, de 7 em 7 m, e na grade de dentro.
	var anel := _maior(Geometry2D.offset_polygon(q.pts, -1.4))
	var n := anel.size()
	var resta := rng.randf_range(2.0, 5.0)
	for k in n:
		var a := anel[k]
		var b := anel[(k + 1) % n]
		var seg := a.distance_to(b)
		var s := resta
		while s < seg:
			var p := a.lerp(b, s / seg)
			if livre.call(p): _arvore(ctx, p, rng.randf_range(2.4, 3.4))
			s += 7.0
		resta = s - seg
	var dentro := _maior(Geometry2D.offset_polygon(q.pts, -CALCADA - 1.5))
	if dentro.size() >= 3:
		var ext := _extensao(dentro, u, v)
		var gu := ext.position.x + 1.0
		while gu < ext.end.x:
			var gv := ext.position.y + 1.0
			while gv < ext.end.y:
				var p := u * gu + v * gv + Vector2(rng.randf_range(-.5, .5), rng.randf_range(-.5, .5))
				var na_trilha: bool = verde and (absf((p - c).dot(u)) < 2.4 or absf((p - c).dot(v)) < 2.4)
				if Geometry2D.is_point_in_polygon(p, dentro) and not na_trilha and livre.call(p): _arvore(ctx, p, rng.randf_range(2.6, 3.6))
				gv += 8.0
			gu += 8.0
	if fonte:
		_girado(ctx, c, u, Vector2(3.2, 3.2), .8, "fountain", "d8d2c4")
		for lado in [[u, v], [-u, v], [v, u], [-v, u]]:
			var at: Vector2 = c + (lado[0] as Vector2) * 4.2
			if Geometry2D.is_point_in_polygon(at, miolo): _girado(ctx, at, lado[1], Vector2(1.8, .5), .5, "bench", "8a5a32")   # o banco corre ao longo do outro eixo
		var banca := c + u * 9.0 + v * 6.0
		if Geometry2D.is_point_in_polygon(banca, miolo) and livre.call(banca): _girado(ctx, banca, u, Vector2(3.0, 2.0), 2.6, "kiosk", "2e7d4f")

## A praça arborizada do miolo: a quadra cheia mais perto de PRACA_MIOLO que não ficou reservada.
static func _praca_miolo(ctx: Dictionary, cs: Array) -> void:
	var best: Dictionary = {}
	var best_d := INF
	for q: Dictionary in cs:
		if q.uso != "" or q.area < 2000.0: continue
		var d := _centro(q.pts).distance_to(PRACA_MIOLO)
		if d < best_d:
			best_d = d
			best = q
	if best.is_empty(): return
	best.uso = "praca"
	ctx.uso["praca"] = best.i
	_praca(ctx, best, true, true, [])

## Praça XV: as quadras a menos de ZONA_XV do marco viram pátio de pedra com árvores; na que fica na beira d'água, a estação das
## barcas (com o píer e duas barcas, só desenho, por cima do mar); na maior das outras, o Paço.
static func _praca_xv(ctx: Dictionary, cs: Array) -> void:
	var marco := Vector2.ZERO
	for m in Plan.MARCOS:
		if m.nome == "PRACA XV / BARCAS": marco = Vector2(m.p[0], m.p[1])
	var zona: Array = cs.filter(func(q: Dictionary): return q.uso == "" and _centro(q.pts).distance_to(marco) < ZONA_XV)
	if zona.is_empty(): return
	var barcas: Dictionary = {}
	for q: Dictionary in zona:
		if q.area >= 400.0 and (barcas.is_empty() or _centro(q.pts).x > _centro(barcas.pts).x): barcas = q
	var paco: Dictionary = {}
	for q: Dictionary in zona:
		if q != barcas and q.area >= 400.0 and (paco.is_empty() or q.area > float(paco.area)): paco = q
	var evitar: Array = []
	if not barcas.is_empty(): evitar.append(_estacao_barcas(ctx, barcas))
	if not paco.is_empty(): evitar.append(_paco(ctx, paco))
	var fonte: Dictionary = {}
	for q: Dictionary in zona:
		if q != barcas and q != paco and (fonte.is_empty() or _centro(q.pts).distance_to(marco) < _centro(fonte.pts).distance_to(marco)): fonte = q
	for q: Dictionary in zona:
		q.uso = "praca_xv"
		_praca(ctx, q, false, q == fonte, evitar)
	ctx.uso["praca_xv"] = zona.map(func(q: Dictionary): return q.i)

## O Paço: caixa baixa e larga no maior retângulo da quadra, com o telhado de telha. Devolve o polígono dele, engordado.
static func _paco(ctx: Dictionary, q: Dictionary) -> PackedVector2Array:
	var R := _melhor_inscrito(_maior(Geometry2D.offset_polygon(q.pts, -CALCADA * .6)), q.u)
	if R.is_empty(): return PackedVector2Array()
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var w := minf(26.0, float(R.u1) - float(R.u0))
	var d := minf(12.0, float(R.v1) - float(R.v0))
	var c: Vector2 = u * ((float(R.u0) + float(R.u1)) * .5) + v * ((float(R.v0) + float(R.v1)) * .5)
	_girado(ctx, c, u, Vector2(w, d), 9.4, "building", "f3efe6")
	_deco(ctx, c, 10.0, Vector3(w + .6, 1.2, d + .6), u, "b5643f")
	return _ret(c, u, v, w * .5 + 2.5, d * .5 + 2.5)

## A estação das barcas na ponta da quadra que dá para a água (a leste, ao longo de u), o píer que avança sobre o mar e as barcas.
static func _estacao_barcas(ctx: Dictionary, q: Dictionary) -> PackedVector2Array:
	var R := _melhor_inscrito(_maior(Geometry2D.offset_polygon(q.pts, -CALCADA * .6)), q.u)
	if R.is_empty(): return PackedVector2Array()
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var w := minf(14.0, (float(R.u1) - float(R.u0)) * .7)
	var d := minf(20.0, float(R.v1) - float(R.v0))
	var vm := (float(R.v0) + float(R.v1)) * .5
	var c: Vector2 = u * (float(R.u1) - w * .5) + v * vm
	_girado(ctx, c, u, Vector2(w, d), 7.4, "building", "d9c7a7")
	_deco(ctx, c, 7.9, Vector3(w + 1.0, 1.0, d + 1.0), u, "5a7a8c")
	# O píer: do fim da estação até o mar (acha a costa andando ao longo de u) e mais 34 m.
	var face := c + u * (w * .5)
	var costa := face
	while Geometry2D.is_point_in_polygon(costa, ctx.ilha) and costa.distance_to(face) < 120.0: costa += u * 2.0
	var fim := costa + u * 34.0
	_deco(ctx, (face + fim) * .5, .2, Vector3(face.distance_to(fim), .4, 5.0), u, "9c9890", false)
	for lado: float in [-1.0, 1.0]:
		var bc: Vector2 = costa + u * 20.0 + v * lado * 6.5
		_deco(ctx, bc, 1.3, Vector3(18.0, 2.6, 7.0), u, "f3efe6")
		_deco(ctx, bc, 1.6, Vector3(18.1, .6, 7.1), u, "1f5fa8", false)
		_deco(ctx, bc + u, 3.5, Vector3(12.0, 2.0, 5.6), u, "e8e6e0")
		_deco(ctx, bc + u, 4.6, Vector3(12.4, .3, 6.0), u, "2f5f9a")
		_deco(ctx, costa + u * 20.0 + v * lado * 3.8, .55, Vector3(2.4, .3, 8.0), u, "9c9890", false)   # a passarela do píer ao casco
	return _ret(c, u, v, w * .5 + 2.5, d * .5 + 2.5)

# --------------------------------------------------------------------------------------------- Central do Brasil
## Reserva a quadra logo depois do fim da linha. A linha acaba em TREM[0]; antes dele, na faixa livre de quadra em volta dos
## trilhos, ficam as plataformas (sólidos baixos), as coberturas e o trem parado (três carros); depois, a cobertura da gare
## até o prédio e o prédio com a torre do relógio, de frente para a Presidente Vargas (ao sul), no maior retângulo da quadra.
static func _central(ctx: Dictionary, cs: Array) -> void:
	var fim := Vector2(Plan.TREM[0][0], Plan.TREM[0][1])
	var eixo := Plan.smooth(Plan.TREM)
	var t := (eixo[0] - eixo[mini(4, eixo.size() - 1)]).normalized()   # para fora, depois do fim da linha
	var n := _normal(t)
	# Plataformas, cobertura e trem, na faixa antes do fim.
	for lado: float in [-1.0, 1.0]:
		var pc := fim - t * 38.0 + n * lado * 4.6
		_girado(ctx, pc, t, Vector2(64.0, 3.2), .9, "plataforma", "a8a294")
		_deco(ctx, pc, 4.6, Vector3(64.0, .25, 4.6), t, "dcd8cc")
		var s := -66.0
		while s < -8.0:
			_deco(ctx, fim + t * s + n * lado * 6.2, 2.75, Vector3(.3, 3.7, .3), t, "6f7478")
			s += 12.0
	for k in 3:
		var tc := fim - t * (17.5 + k * 20.0)
		_girado(ctx, tc, t, Vector2(19.0, 2.9), 3.6, "trem", "cfd2d5")
		_deco(ctx, tc, 2.2, Vector3(19.05, .5, 2.95), t, "1f5fa8", false)
		_deco(ctx, tc, 2.9, Vector3(18.4, .45, 2.96), t, "2b3036", false)
		_deco(ctx, tc, 3.65, Vector3(18.6, .1, 2.6), t, "8f9499", false)
	_deco(ctx, fim + t * .6, .6, Vector3(.6, 1.2, 2.6), t, "c0392b")   # o para-choque no fim dos trilhos
	# O prédio, na quadra que vem logo depois do fim.
	var q: Dictionary = {}
	var q_d := INF
	for cand: Dictionary in cs:
		var dd := _dist_poli(fim, cand.pts)
		if dd < q_d:
			q_d = dd
			q = cand
	if q.is_empty(): return
	q.uso = "central"
	ctx.uso["central"] = q.i
	_chao(ctx, q.pts, Y_PRACA, CONCRETO)
	var R := _melhor_inscrito(_maior(Geometry2D.offset_polygon(q.pts, -CALCADA * .375)), q.u)   # a quadra é pequena: o prédio chega a 1,5 m da calçada
	if R.is_empty(): return
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var w := minf(56.0, float(R.u1) - float(R.u0))
	var d := minf(24.0, float(R.v1) - float(R.v0))
	var u0 := float(R.u0)
	var v1 := float(R.v1)
	var c: Vector2 = u * (u0 + w * .5) + v * (v1 - d * .5)
	_girado(ctx, c, u, Vector2(w, d), 15.4, "building", "e8e2d0")
	var td := minf(12.0, d - 4.0)
	var tc: Vector2 = u * (u0 + 2.0 + td * .5) + v * (v1 - d * .5)
	_girado(ctx, tc, u, Vector2(td, td), 48.4, "building", "e8e2d0")
	for lado in [[u, v], [-u, v], [v, u], [-v, u]]:   # o relógio nas quatro faces da torre
		var dir: Vector2 = lado[0]
		var ax: Vector2 = lado[1]   # a face corre ao longo de ax
		var face := tc + dir * (td * .5 + .08)
		_deco(ctx, face, 42.0, Vector3(6.0, 6.0, .1), ax, "f6f1e2", false)
		_deco(ctx, face + dir * .06, 42.9, Vector3(.4, 2.6, .12), ax, "2a2a2a", false)
		_deco(ctx, face + dir * .06 + ax * .9, 42.0, Vector3(2.0, .4, .12), ax, "2a2a2a", false)
	# A cobertura da gare: do fim da linha à face oeste do prédio (por cima da rua que contorna o fim).
	var oeste: Vector2 = u * u0 + v * (v1 - d * .5)
	var ponta := fim - t * 3.0
	var ao := oeste - ponta
	if ao.length() > 6.0 and ao.length() < 50.0:
		var dir := ao.normalized()
		_deco(ctx, (oeste + ponta) * .5, 7.5, Vector3(ao.length(), .4, 12.0), dir, "dcd8cc")
		for lado: float in [-1.0, 1.0]: _deco(ctx, ponta + _normal(dir) * lado * 5.6, 3.75, Vector3(.4, 7.5, .4), dir, "6f7478")

## O terminal de ônibus: a quadra de área razoável mais perto de 75 m a leste (ao longo de u) da quadra da Central. Pátio de
## concreto, até três fileiras de baias cobertas e os ônibus parados.
static func _terminal(ctx: Dictionary, cs: Array) -> void:
	var central: Dictionary = {}
	for cand: Dictionary in cs:
		if cand.uso == "central": central = cand
	if central.is_empty(): return
	var alvo := _centro(central.pts) + (central.u as Vector2) * 75.0
	var q: Dictionary = {}
	var q_d := INF
	for cand: Dictionary in cs:
		if cand.uso != "" or cand.area < 900.0: continue
		var dd := _centro(cand.pts).distance_to(alvo)
		if dd < q_d:
			q_d = dd
			q = cand
	if q.is_empty(): return
	q.uso = "terminal"
	ctx.uso["terminal"] = q.i
	var rng: RandomNumberGenerator = ctx.rng
	_chao(ctx, q.pts, Y_PRACA, CONCRETO)
	var R := _melhor_inscrito(_maior(Geometry2D.offset_polygon(q.pts, -CALCADA * .6)), q.u)
	if R.is_empty(): return
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var largura := float(R.u1) - float(R.u0)
	var fundo := float(R.v1) - float(R.v0)
	var fileiras := clampi(floori(fundo / 9.0), 1, 3)
	for k in fileiras:
		var vc := float(R.v0) + (k + .5) * fundo / fileiras
		var c: Vector2 = u * ((float(R.u0) + float(R.u1)) * .5) + v * vc
		_fita(ctx, PackedVector2Array([c - u * (largura * .5 - 3.0), c + u * (largura * .5 - 3.0)]), 1.0, Y_TRILHA, "a8a294")   # a ilha de embarque
		_deco(ctx, c, 4.2, Vector3(largura - 6.0, .25, 4.0), u, "e8e6e0")
		var s := 5.0
		while s < largura - 4.0:
			_deco(ctx, c - u * (largura * .5) + u * s, 2.1, Vector3(.3, 4.0, .3), u, "2f5f9a")
			s += 10.0
		var bx := rng.randf_range(0.0, 4.0) + 6.0
		while bx < largura - 8.0:
			if rng.randf() < .75:
				var bc := c - u * (largura * .5) + u * bx + v * 2.2
				_girado(ctx, bc, u, Vector2(12.0, 2.6), 3.2, "onibus", ONIBUS[rng.randi() % ONIBUS.size()])
				_deco(ctx, bc, 2.2, Vector3(11.6, .9, 2.62), u, "2b3036", false)
			bx += 14.0

# -------------------------------------------------------------------------------------------------- postes
## Postes na calçada, a cada ESPACO_POSTE m ao longo da quadra (0,55 m para dentro da beira), o braço para a rua. Não perto
## dos pontos de `evitar`.
static func _postes(ctx: Dictionary, q: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx.rng
	for ring: PackedVector2Array in _cheios(Geometry2D.offset_polygon(q.pts, -.55)):
		var n := ring.size()
		var falta := rng.randf_range(3.0, ESPACO_POSTE * .6)
		for k in n:
			var a := ring[k]
			var b := ring[(k + 1) % n]
			var seg := a.distance_to(b)
			if seg < .01: continue
			var e := (b - a) / seg
			var s := falta
			while s < seg:
				var p := a + e * s
				var fora := _normal(e)
				if Geometry2D.is_point_in_polygon(p + fora * 1.2, q.pts): fora = -fora
				var perto := false
				for ev: Vector2 in ctx.evitar:
					if ev.distance_to(p) < 4.0: perto = true
				if not perto: _solido(ctx, Rect2(p - Vector2(.12, .12), Vector2(.24, .24)), 5.0, "lamp", "", {"facing": [fora.x, fora.y]})
				s += ESPACO_POSTE
			falta = s - seg

# --------------------------------------------------------------------------------- Presidente Vargas
## O pedaço de uma linha entre as distâncias a e b ao longo dela.
static func _trecho(pts: PackedVector2Array, a: float, b: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var acc := 0.0
	for i in pts.size() - 1:
		var seg := pts[i].distance_to(pts[i + 1])
		if seg < .0001: continue
		var s0 := acc
		var s1 := acc + seg
		if s1 > a and s0 < b:
			var lo := maxf(a, s0)
			var hi := minf(b, s1)
			if out.is_empty(): out.append(pts[i].lerp(pts[i + 1], (lo - s0) / seg))
			out.append(pts[i].lerp(pts[i + 1], (hi - s0) / seg))
		acc = s1
	return out

static func _comprimento(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size() - 1: s += pts[i].distance_to(pts[i + 1])
	return s

## Onde as ruas locais do Centro cruzam a Presidente Vargas, em ordem ao longo da via:
## [{"s": distância ao longo da via, "p", "dir": direção da rua, "pv": direção da via, "larg"}].
static func _cruzamentos_pv(ctx: Dictionary) -> Array:
	var pv: PackedVector2Array = ctx.pv
	var cum: Array = [0.0]
	for i in pv.size() - 1: cum.append(float(cum[i]) + pv[i].distance_to(pv[i + 1]))
	var box := Plan._box(pv).grow(14.0)
	var out: Array = []
	for r in ctx.plano.malha.ruas:
		var pts: PackedVector2Array = r.pts
		if r.id != "centro" or pts[0] == pts[-1] or not Plan._box(pts).intersects(box): continue
		for i in pts.size() - 1:
			for j in pv.size() - 1:
				var x: Variant = Geometry2D.segment_intersects_segment(pts[i], pts[i + 1], pv[j], pv[j + 1])
				if x == null: continue
				var p: Vector2 = x
				out.append({"s": float(cum[j]) + pv[j].distance_to(p), "p": p, "dir": (pts[i + 1] - pts[i]).normalized(), "pv": (pv[j + 1] - pv[j]).normalized(), "larg": float(r.larg)})
	out.sort_custom(func(a: Dictionary, b: Dictionary): return a.s < b.s)
	return out

## O bulevar: a via já é asfalto de 18 m (city_ilha.gd, sem o tracejado do meio); aqui entram o canteiro central de 4 m, com
## meio-fio e árvores e aberto nos cruzamentos, os tracejados das faixas, as linhas de borda e as faixas de pedestre que
## atravessam as pistas.
static func _bulevar(ctx: Dictionary) -> void:
	var pv: PackedVector2Array = ctx.pv
	var total := _comprimento(pv)
	var cruz := _cruzamentos_pv(ctx)
	ctx["cruz_pv"] = cruz.map(func(c: Dictionary): return c.p)
	var gaps: Array = []   # [de, até], ao longo da via: onde o canteiro abre
	for c in cruz:
		var seno := absf((c.dir as Vector2).cross(c.pv))
		var g := clampf(float(c.larg) * .5 / maxf(seno, .35) + 2.0, 6.0, 14.0)
		if not gaps.is_empty() and float(c.s) - g <= (gaps[-1] as Vector2).y: gaps[-1] = Vector2((gaps[-1] as Vector2).x, float(c.s) + g)
		else: gaps.append(Vector2(float(c.s) - g, float(c.s) + g))
	var pedacos: Array = []
	var de := 0.0
	for g: Vector2 in gaps:
		if g.x > de + 3.0: pedacos.append(_trecho(pv, de, g.x))
		de = maxf(de, g.y)
	if total > de + 3.0: pedacos.append(_trecho(pv, de, total))
	var rng: RandomNumberGenerator = ctx.rng
	var verde := Color("5f8f4a").darkened(float(ctx.esc)).to_html(false)
	for p: PackedVector2Array in pedacos:
		_fita(ctx, p, CANTEIRO * .5 + .15, Y_BULEVAR, "a8a294")
		_fita(ctx, p, CANTEIRO * .5 - .35, Y_BULEVAR + .004, verde)
		for lado: float in [-1.0, 1.0]: _fita(ctx, _paralela(p, lado * (CANTEIRO * .5 + PISTA * .5)), .09, Y_BULEVAR + .002, "e9e4d6", true)   # a divisória das duas faixas de cada pista
		var comp := _comprimento(p)
		var s := 4.5
		while s < comp - 3.0:
			var at := _trecho(p, s, s + .1)
			if at.size() >= 2: _arvore(ctx, at[0] + Vector2(rng.randf_range(-.3, .3), rng.randf_range(-.3, .3)), rng.randf_range(3.0, 4.0))
			s += 9.0
	for lado: float in [-1.0, 1.0]: _fita(ctx, _paralela(pv, lado * (CANTEIRO * .5 + PISTA - .5)), .08, Y_BULEVAR + .002, "e9e4d6")   # o fio da beira de cada pista
	for c in cruz:   # faixa de pedestre atravessando as duas pistas, dos dois lados da rua
		var t: Vector2 = c.pv
		var n := _normal(t)
		for lado: float in [-1.0, 1.0]:
			var centro: Vector2 = (c.p as Vector2) + t * lado * (float(c.larg) * .5 / maxf(absf((c.dir as Vector2).cross(t)), .35) + 1.4)
			for k in range(-7, 8):
				var o := float(k) * 1.2
				if absf(o) < CANTEIRO * .5 + .3 or absf(o) > CANTEIRO * .5 + PISTA - .4: continue
				_fita(ctx, PackedVector2Array([centro + n * o - t * .9, centro + n * o + t * .9]), .275, Y_FAIXA)

## Faixas de pedestre nos cruzamentos das ruas locais: a partir dos cantos retos de cada quadra (o cruzamento fica na diagonal
## do canto, a meia rua dele), uma faixa em cada braço junto da quadra, a 1,4 m do cruzamento. Não perto da Presidente Vargas
## (as faixas dela são as de _bulevar).
static func _faixas(ctx: Dictionary, cs: Array) -> void:
	var feitos := {}
	var pv: PackedVector2Array = ctx.pv
	for q: Dictionary in cs:
		var pts := _simplificar(q.pts)
		var n := pts.size()
		for i in n:
			var c := pts[i]
			var d1 := pts[(i - 1 + n) % n] - c
			var d2 := pts[(i + 1) % n] - c
			if d1.length() < 6.0 or d2.length() < 6.0: continue
			d1 = d1.normalized()
			d2 = d2.normalized()
			if absf(d1.dot(d2)) > .35 or not Geometry2D.is_point_in_polygon(c + (d1 + d2).normalized(), q.pts): continue
			for braco in [[d1, d2], [d2, d1]]:
				var ao: Vector2 = braco[0]      # a rua corre ao longo desta aresta...
				var atrav: Vector2 = braco[1]   # ...e se atravessa ao longo da outra
				var zc := c - atrav * CRUZAMENTO * .5 + ao * 1.4
				var chave := Vector2i((zc / 1.5).round())
				if feitos.has(chave) or _dist_poli(zc, pv) < 11.0: continue
				feitos[chave] = true
				for s in floori((CRUZAMENTO - 1.0) / 1.2):
					var m := zc + atrav * (-CRUZAMENTO * .5 + .9 + s * 1.2)
					_fita(ctx, PackedVector2Array([m - ao * .9, m + ao * .9]), .275, Y_FAIXA)

# --------------------------------------------------------------------------------------- carros e gente
## Carros parados no meio-fio das ruas compridas (as que correm ao longo de u): longe de cruzamento, da Presidente Vargas, uns
## dos outros, dos carros que já existem e dos pontos de `evitar`. Cada um é um VehicleBody3D, por isso N_CARROS, não mais.
static func _carros(ctx: Dictionary) -> void:
	var L: Dictionary = ctx.L
	var rng: RandomNumberGenerator = ctx.rng
	var u: Vector2 = ctx.quadras[0].u
	var ruas: Array = []
	var pontas: Array[Vector2] = []   # as pontas das ruas: onde uma rua acaba em cima de outra, é cruzamento
	for r in ctx.plano.malha.ruas:
		var pts: PackedVector2Array = r.pts
		if r.id != "centro" or pts[0] == pts[-1]: continue
		pontas.append(pts[0])
		pontas.append(pts[-1])
		if _comprimento(pts) > 50.0: ruas.append(r)
	var pv: PackedVector2Array = ctx.pv
	var postos: Array[Vector2] = []
	for c in L.cars: postos.append(Vector2(c.p[0], c.p[1]))
	var feitos := 0
	var tentativas := 0
	while feitos < N_CARROS and tentativas < 800 and not ruas.is_empty():
		tentativas += 1
		var r: Dictionary = ruas[rng.randi() % ruas.size()]
		var pts: PackedVector2Array = r.pts
		var s := rng.randf_range(10.0, _comprimento(pts) - 10.0)
		var ponto := _trecho(pts, s, s + 1.0)
		if ponto.size() < 2: continue
		var t := (ponto[1] - ponto[0]).normalized()
		if absf(t.dot(u)) < .9: continue   # só as ruas ao longo da malha: nas transversais há gente atravessando
		var lado := 1.0 if rng.randf() < .5 else -1.0
		var p := ponto[0] + _normal(t) * lado * (float(r.larg) * .5 - 1.35)
		if _dist_poli(p, pv) < 14.0 or postos.any(func(o: Vector2): return o.distance_to(p) < 9.0): continue
		if pontas.any(func(o: Vector2): return o.distance_to(p) < 13.0) or ctx.evitar.any(func(o: Vector2): return o.distance_to(p) < 8.0): continue
		postos.append(p)
		L.cars.append(Layout._car(p, (t if lado > 0.0 else -t).angle(), rng))
		feitos += 1

## Pedestres dando a volta em quadras de prédio pela calçada (a 2 m da beira, no meio dos 4 m de calçada).
static func _pedestres(ctx: Dictionary, cs: Array) -> void:
	var rng: RandomNumberGenerator = ctx.rng
	var candidatas: Array = cs.filter(func(q: Dictionary): return q.uso == "lotes" and float(q.area) > 1100.0)
	var passo := maxf(1.0, float(candidatas.size()) / N_PEDESTRES)
	for k in N_PEDESTRES:
		if int(k * passo) >= candidatas.size(): break
		var q: Dictionary = candidatas[int(k * passo)]
		var anel := _simplificar(_maior(Geometry2D.offset_polygon(q.pts, -CALCADA * .5)), 3.0)
		if anel.size() < 3: continue
		var rota: Array = []
		for p in anel: rota.append([p.x, p.y])
		ctx.L.civilians.append({"p": rota[0], "angle": 0.0, "pose": "", "route": rota, "leg": 1, "dir": 1 if rng.randf() < .5 else -1,
			"model": Layout.PEDESTRIANS[ctx.L.civilians.size() % Layout.PEDESTRIANS.size()], "speed": rng.randf_range(.95, 1.35)})
