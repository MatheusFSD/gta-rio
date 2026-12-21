extends RefCounted
## As coberturas: laje com platibanda ou de beiral, uma, duas e quatro águas (h = (L/2)·tan θ, já no volume) com beiral,
## forro e testeira, dente de serra com a face de vidro, e o que se põe em cima: caixas-d'água, antenas, chaminés,
## torres de resfriamento, vergalhões de laje por fazer, exaustores e lanternins.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const Gram = preload("res://scripts/city/arquitetura/gramatica.gd")
const Fachadas = preload("res://scripts/city/arquitetura/fachadas.gd")
const PLATIBANDA_H := .7
const PLATIBANDA_L := .24
const BEIRAL := .42
const ESPESSURA := .1

var casca
var mods
var pecas := {}        # nome -> quantas

func _init(c, m) -> void:
	casca = c
	mods = m

func _por(nome: String, p: Vector2, h: float, n: Vector2, esc: Vector3, trio := Mat.T_NORMAL) -> void:
	casca.instancia(mods.idx[nome], p, h, n, esc, trio * 64)
	pecas[nome] = int(pecas.get(nome, 0)) + 1

static func _longe(R: Dictionary, k := Mat.COBERTURA) -> Color:
	return Color(R.cores[k], 1.0).darkened(.12)

## faces: o que fachadas.vestir devolveu (papel e obstáculos de cada lado do polígono).
func cobrir(e: Dictionary, R: Dictionary, k: int, faces: Array) -> void:
	var v: Dictionary = e.vols[k]
	var p: PackedVector2Array = v.p
	if p.size() < 3: return
	var z0 := float(v.z0)
	var z1 := float(v.z1)
	var rng := Gram.sorteio(e, 200 + k)
	var area := Geo.area(p)
	if z0 > .05 and z0 < 6.0: casca.tampa(p, z0, R.parede % 16 + Mat.ACAB * 16, e.t, false)
	if v.c == "laje" or p.size() != 4:
		var h := _laje(e, R, p, z1, z1 - z0, faces)
		_sobre_a_laje(e, R, p, h, z0, z1, area, k, rng)
	else:
		_telhado(R, p, z1, float(v.z2), v.c, faces)
		if R.classe == "casa" and k == 0:
			if rng.randf() < .16: _por("chamine", _dentro(p, rng, .5), z1 + (float(v.z2) - z1) * .55, e.frente, Vector3.ONE)
			if rng.randf() < .5: _por("antena", _dentro(p, rng, .3), z1 + (float(v.z2) - z1) * .7, e.frente, Vector3(1, .7 + rng.randf() * .4, 1))
		elif R.terreo == "galpao":
			for i in clampi(int(area / 160.0), 1, 6): _por("exaustor", _dentro(p, rng, .75), z1 + (float(v.z2) - z1) * .35, e.frente, Vector3.ONE * rng.randf_range(1.0, 1.6))
			if v.c == "duas" and rng.randf() < .4: _lanternim(p, float(v.z2))

static func _dentro(p: PackedVector2Array, rng: RandomNumberGenerator, solto := .7) -> Vector2:
	var c := Vector2.ZERO
	for q in p: c += q
	c /= p.size()
	for t in 6:
		var q := c + (p[rng.randi() % p.size()] - c) * rng.randf() * solto + (p[rng.randi() % p.size()] - c) * rng.randf() * solto * .5
		if Geometry2D.is_point_in_polygon(q, p) and G.dist_borda(p, q) > .8: return q
	return c

# ============================================================================================ lajes
## Com platibanda nos prédios (a borda sobe em volta e a laje fica abaixo dela); lisa nas pequenas. Devolve a altura do piso.
func _laje(e: Dictionary, R: Dictionary, p: PackedVector2Array, z: float, alt: float, faces: Array) -> float:
	var cod := Mat.cod(int(R.mat_teto) if int(R.mat_teto) != Mat.TELHA else Mat.LAJE, Mat.COBERTURA)
	var q := PackedVector2Array()
	if alt > 4.0 and Geo.area(p) > 30.0 and R.classe != "favela": q = G.maior(Geometry2D.offset_polygon(p, -PLATIBANDA_L, Geometry2D.JOIN_MITER))
	var casa := q.size() == p.size() and q.size() >= 3
	var m := p.size()
	var ini := 0
	if casa:
		for i in m:
			if q[i].distance_squared_to(p[0]) < q[ini].distance_squared_to(p[0]): ini = i
		for i in m: casa = casa and q[(ini + i) % m].distance_squared_to(p[i]) < 1.4
	if not casa:
		casca.tampa(p, z, cod, e.t, true, _longe(R))
		if R.classe == "casa" and alt < 2.75:   # o alpendre: a laje avança um palmo
			for F in faces:
				if not F.is_empty() and Fachadas.situacao(F.obs, float(F.L) * .3, float(F.L) * .7, z - .4, z) == 0: casca.barra(F.o, F.u, -.12, float(F.L) + .12, z - .12, z + .01, .14, Mat.cod(Mat.CONCRETO, Mat.ACAB))
		return z
	var topo := Mat.cod(Mat.CONCRETO, Mat.ACAB)
	for i in m:
		var a := p[i]
		var b := p[(i + 1) % m]
		var c := q[(ini + i + 1) % m]
		var d := q[(ini + i) % m]
		var L := a.distance_to(b)
		casca.face(PackedVector3Array([casca.v3(a, casca.y + z), casca.v3(b, casca.y + z), casca.v3(c, casca.y + z), casca.v3(d, casca.y + z)]), Vector3.UP, PackedVector2Array([Vector2(0, 0), Vector2(L, 0), Vector2(L, .24), Vector2(0, .24)]), topo)
		var l2 := c.distance_to(d)
		if l2 > .05: casca.parede(d, (c - d) / l2, 0.0, l2, z - PLATIBANDA_H, z, R.coroa)
	casca.tampa(q, z - PLATIBANDA_H, cod, e.t)
	# De longe a platibanda não se vê: uma tampa só, na altura dela.
	var t := Geometry2D.triangulate_polygon(p)
	for i in range(0, t.size(), 3): casca.longe(PackedVector3Array([casca.v3(p[t[i]], casca.y + z), casca.v3(p[t[i + 1]], casca.y + z), casca.v3(p[t[i + 2]], casca.y + z)]), Vector3.UP, _longe(R))
	return z - PLATIBANDA_H

func _sobre_a_laje(e: Dictionary, R: Dictionary, p: PackedVector2Array, h: float, z0: float, z1: float, area: float, k: int, rng: RandomNumberGenerator) -> void:
	# Só a laje mais alta de cada prédio, e o que está livre dos volumes de cima.
	var tampada := func(q: Vector2) -> bool:
		for j in e.vols.size():
			if j != k and float(e.vols[j].z1) > z1 and Geometry2D.is_point_in_polygon(q, e.vols[j].p): return true
		return false
	var alta := true
	for j in e.vols.size(): alta = alta and (j == k or float(e.vols[j].z1) <= z1 or Geo.area(e.vols[j].p) < area * .5)
	if not alta: return
	var n: Vector2 = e.frente
	match String(R.classe):
		"predio", "comercio":
			if area < 24.0: return
			var x := rng.randf()
			if R.estilo == "modernista" and R.receita.begins_with("com") and area > 120.0:
				for i in 1 + int(area > 300.0):
					var q := _dentro(p, rng, .6)
					if not tampada.call(q): _por("torre_resfriamento", q, h, n, Vector3.ONE)
			elif int(e.pav) < 5 or x < .5:
				var q := _dentro(p, rng, .55)
				if not tampada.call(q): _por("caixa_dagua_torre", q, h, n, Vector3.ONE * (1.0 if area < 200.0 else 1.35))
			for i in 1 + rng.randi() % 3:
				var q := _dentro(p, rng, .8)
				if not tampada.call(q): _por("antena", q, h, n.rotated(rng.randf_range(-.6, .6)), Vector3(1, rng.randf_range(.8, 1.3), 1))
		"casa":
			if z1 < 2.75 or area < 16.0: return
			if rng.randf() < .7: _por("caixa_dagua", _dentro(p, rng, .5), h, n, Vector3.ONE)
			if rng.randf() < .55: _por("antena", _dentro(p, rng, .7), h, n, Vector3(1, .9, 1))
		"favela":
			if area < 7.0: return
			if rng.randf() < .62: _por("caixa_dagua", _dentro(p, rng, .55), h, n.rotated(rng.randf() * TAU), Vector3.ONE * rng.randf_range(.8, 1.05))
			if rng.randf() < .4: _por("antena", _dentro(p, rng, .6), h, n.rotated(rng.randf() * TAU), Vector3(.9, rng.randf_range(.7, 1.1), .9))
			if rng.randf() < .45:   # a espera do próximo andar: pilaretes com vergalhão nas quinas
				for q in p:
					var c := Geo.caixa(p).get_center()
					_por("vergalhoes", q + (c - q).normalized() * .3, h, n, Vector3.ONE)
		"galpao":
			if area > 60.0 and rng.randf() < .7: _por("exaustor", _dentro(p, rng), h, n, Vector3.ONE * 1.4)

# ============================================================================================ telhados
func _telhado(R: Dictionary, p: PackedVector2Array, y1: float, y2: float, tipo: String, faces: Array) -> void:
	var mat: int = R.get("mat_agua", R.mat_teto)
	if mat == Mat.LAJE: mat = Mat.TELHA
	var cod := Mat.cod(mat, Mat.COBERTURA)
	var forro := Mat.cod(Mat.MADEIRA, Mat.ACAB)
	# Em cada lado, o beiral só avança onde não há parede colada.
	var b := PackedFloat32Array()
	for i in 4:
		var F: Dictionary = faces[i] if i < faces.size() else {}
		var livre: bool = not F.is_empty() and Fachadas.situacao(F.obs, float(F.L) * .15, float(F.L) * .85, y1 - .7, y1) == 0
		b.append((BEIRAL if R.classe != "favela" else .26) if livre else 0.0)
	var i0 := 0
	if tipo != "uma" and p[0].distance_to(p[1]) < p[1].distance_to(p[2]): i0 = 1     # ab: o lado comprido, ao longo da cumeeira
	var q := PackedVector2Array([p[i0], p[(i0 + 1) % 4], p[(i0 + 2) % 4], p[(i0 + 3) % 4]])
	var bx := PackedFloat32Array([b[i0], b[(i0 + 1) % 4], b[(i0 + 2) % 4], b[(i0 + 3) % 4]])
	var L := q[0].distance_to(q[1])
	var W := q[1].distance_to(q[2])
	var u := (q[1] - q[0]) / L
	var w := (q[3] - q[0]).normalized()
	var o := q[0]
	var tri := func(pts: Array, nr2: Vector2) -> void:   # triângulo de empena
		var c := PackedVector3Array()
		var t := PackedVector2Array()
		var dir := Vector2(nr2.y, -nr2.x)
		for z in pts:
			c.append(casca.v3(z[0], casca.y + float(z[1])))
			t.append(Vector2((z[0] as Vector2).dot(dir), z[1]))
		casca.face(c, Vector3(nr2.x, 0, nr2.y), t, R.coroa)
		casca.longe(c, Vector3(nr2.x, 0, nr2.y), Color(R.cores[(int(R.coroa) >> 4) & 7], 1.0))
	match tipo:
		"serra":
			var n := maxi(2, roundi(L / 9.0))
			for i in n:
				var x0 := L * i / n
				var x1 := L * (i + 1) / n
				_agua([o + u * x0, o + w * W + u * x0, o + w * W + u * x1, o + u * x1], [y2, y2, y1, y1], cod, -u, R)
				# A face vertical do dente é a vidraça da nave (olha para o lado baixo do dente anterior).
				var alt := y2 - y1
				casca.parede(o + u * x0, w, 0.0, W, y1, y2, R.coroa)
				casca.longe(PackedVector3Array([casca.v3(o + u * x0, casca.y + y1), casca.v3(o + u * x0 + w * W, casca.y + y1), casca.v3(o + u * x0 + w * W, casca.y + y2), casca.v3(o + u * x0, casca.y + y2)]), Vector3(-u.x, 0, -u.y), Color("6d7676"))
				var k := maxi(1, roundi(W / 3.8))
				for j in k: casca.instancia(mods.idx["vitro_industrial"], o + u * x0 + w * W * (j + .5) / k, y1, -u, Vector3(W / k / 3.6, alt / 3.0, 1.0), 20)
				tri.call([[o + u * x0, y1], [o + u * x1, y1], [o + u * x0, y2]], -w)
				tri.call([[o + w * W + u * x0, y1], [o + w * W + u * x1, y1], [o + w * W + u * x0, y2]], w)
		"uma":
			var tg := (y2 - y1) / W
			var a := bx[3] if bx.size() > 3 else 0.0      # laterais
			var c := bx[1]
			var alto := bx[0]
			var baixo := bx[2]
			_agua([o - u * a - w * alto, o + u * (L + c) - w * alto, o + u * (L + c) + w * (W + baixo), o - u * a + w * (W + baixo)], [y2 + alto * tg, y2 + alto * tg, y1 - baixo * tg, y1 - baixo * tg], cod, -w, R, true, forro)
			casca.parede(o + u * L, -u, 0.0, L, y1, y2, R.coroa)
			casca.longe(PackedVector3Array([casca.v3(o, casca.y + y1), casca.v3(o + u * L, casca.y + y1), casca.v3(o + u * L, casca.y + y2), casca.v3(o, casca.y + y2)]), Vector3(-w.x, 0, -w.y), Color(R.cores[(int(R.coroa) >> 4) & 7], 1.0))
			tri.call([[o, y1], [o + w * W, y1], [o, y2]], -u)
			tri.call([[o + u * L, y1], [o + u * L + w * W, y1], [o + u * L, y2]], u)
		"duas":
			var tg := (y2 - y1) / (W * .5)
			var e0 := bx[3] * .7
			var e1 := bx[1] * .7
			for l in 2:     # as duas águas: do lado ab (l = 0) e do lado cd
				var bb := bx[0] if l == 0 else bx[2]
				var s := -w if l == 0 else w
				var m := o + w * W * .5
				var f := W * .5 + bb
				_agua([m - u * e0, m + u * (L + e1), m + u * (L + e1) + s * f, m - u * e0 + s * f], [y2, y2, y1 - bb * tg, y1 - bb * tg], cod, -s, R, true, forro)
			tri.call([[o, y1], [o + w * W, y1], [o + w * W * .5, y2]], -u)
			tri.call([[o + u * L, y1], [o + u * L + w * W, y1], [o + u * L + w * W * .5, y2]], u)
			casca.barra(o + w * W * .5 - u * e0 - w * .13, u, 0.0, L + e0 + e1, y2 - .05, y2 + .07, .26, cod, false)    # a cumeeira
		"quatro":
			var tg := (y2 - y1) / (minf(W, L) * .5)
			var bb := minf(minf(bx[0], bx[1]), minf(bx[2], bx[3]))    # nas quatro águas o beiral é um só: as quinas fecham
			var hy := y1 - bb * tg
			var A := o - u * bb - w * bb
			var B := o + u * (L + bb) - w * bb
			var C := o + u * (L + bb) + w * (W + bb)
			var D := o - u * bb + w * (W + bb)
			var r := minf(W, L) * .5
			var M0 := o + w * W * .5 + u * r
			var M1 := o + w * W * .5 + u * (L - r)
			if M0.distance_to(M1) < .05: M1 = M0
			_agua([M0, M1, B, A] if M0 != M1 else [M0, B, A], [y2, y2, hy, hy] if M0 != M1 else [y2, hy, hy], cod, w, R, bb > 0.0, forro)
			_agua([M1, M0, D, C] if M0 != M1 else [M0, D, C], [y2, y2, hy, hy] if M0 != M1 else [y2, hy, hy], cod, -w, R, bb > 0.0, forro)
			_agua([M1, C, B], [y2, hy, hy], cod, -u, R, bb > 0.0, forro)
			_agua([M0, A, D], [y2, hy, hy], cod, u, R, bb > 0.0, forro)

## Uma água: pontos em planta e alturas; sobe na direção `sobe`. Com beiral: a testeira e o forro por baixo.
func _agua(q: Array, h: Array, cod: int, sobe: Vector2, R: Dictionary, beiral := false, forro := 0) -> void:
	var v := PackedVector3Array()
	var t := PackedVector2Array()
	var ao := Vector2(sobe.y, -sobe.x)
	for i in q.size(): v.append(casca.v3(q[i], casca.y + float(h[i])))
	var nr := (v[1] - v[0]).cross(v[2] - v[0]).normalized()
	if nr.y < 0.0: nr = -nr
	var k := 1.0 / maxf(nr.y, .2)      # o comprimento ao longo da água
	for i in q.size(): t.append(Vector2((q[i] as Vector2).dot(ao), (q[i] as Vector2).dot(sobe) * k))
	casca.face(v, nr, t, cod)
	casca.longe(v, nr, _longe(R))
	if not beiral: return
	var baixo := PackedVector3Array()
	for z in v: baixo.append(z - Vector3(0, ESPESSURA, 0))
	casca.face(baixo, -nr, t, forro)
	for i in q.size():      # as beiras (as cumeeiras e os espigões, que são subidas ou topos internos, ficam de fora)
		var j := (i + 1) % q.size()
		var d: Vector2 = q[j] - q[i]
		if d.length() < .05: continue
		var plano := absf(float(h[i]) - float(h[j])) < .01
		if plano and float(h[i]) >= float(h.max()) - .01 and h.max() > h.min(): continue
		if not plano and q.size() == 3 or not plano and absf(d.normalized().dot(ao)) > .3: continue
		var c := (v[i] + v[j]) * .5
		var fora := Vector2(d.y, -d.x).normalized()
		var centro := Vector2.ZERO
		for z in q: centro += z
		if fora.dot(Vector2(c.x, c.z) - centro / q.size()) < 0.0: fora = -fora
		casca.face(PackedVector3Array([baixo[i], baixo[j], v[j], v[i]]), Vector3(fora.x, 0, fora.y), PackedVector2Array([Vector2(0, 0), Vector2(d.length(), 0), Vector2(d.length(), .1), Vector2(0, .1)]), Mat.cod(Mat.LISO, Mat.ACAB))

func _lanternim(p: PackedVector2Array, y: float) -> void:
	var a := p[0]
	var b := p[1]
	var c := p[2]
	if a.distance_to(b) < b.distance_to(c):
		a = p[1]
		b = p[2]
		c = p[3]
	var u := (b - a).normalized()
	var L := a.distance_to(b)
	var w := (c - b)
	var k := maxi(1, roundi(L * .6 / 4.0))
	for i in k: _por("lanternim", a + w * .5 + u * (L * .2 + L * .6 * (i + .5) / k), y - .3, Vector2(-u.y, u.x), Vector3(L * .6 / k / 3.0, 1, 1))
