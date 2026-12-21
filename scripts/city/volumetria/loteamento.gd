extends RefCounted
## Subdivisão de uma área construível em lotes com frente para a rua.
##  1. O contorno é percorrido por comprimento de arco. Onde a direção vira mais de 35° em 10 m há uma esquina; entre
##     esquinas, uma testada (que pode ser curva). Cada ponto dela sabe que via tem na frente.
##  2. As testadas entram por prioridade (comprimento × hierarquia da via) e recebem cortes perpendiculares à rua, na
##     direção da normal LOCAL (a frente acompanha a curva), com larguras sorteadas no intervalo do perfil e ajustadas
##     para fechar a testada. Nas pontas o corte segue a outra rua: é o lote de esquina.
##  3. A profundidade de cada corte sai de um raio para dentro: meia quadra quando do outro lado também há rua (duas
##     fileiras fundos com fundos), a quadra toda se ela é rasa, e no máximo a do perfil.
##  4. Lote = célula ∩ área construível - lotes já feitos. O que sobra no meio é miolo (pátio, quintal, campo).
## Todo lote nasce de uma testada com via: não há lote sem acesso.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const PASSO := 1.5
const JAN := 5.0
const ANG_ESQ := 35.0
const PESO_VIA := {"arterial": 1.7, "coletora": 1.25, "estrada": 1.2, "local": 1.0, "terra": .9, "acesso": .8, "beco": .6, "viela": .4}

var P: PackedVector2Array
var res            # restricoes.gd
var rng: RandomNumberGenerator
var acum := PackedFloat32Array()
var per := 0.0
var am_via := PackedInt32Array()   # por amostra: a via em frente (ou -1)
var n_am := 0

func _init(poly: PackedVector2Array, restr, r: RandomNumberGenerator) -> void:
	P = poly
	res = restr
	rng = r
	acum.append(0.0)
	for i in P.size(): acum.append(acum[i] + P[i].distance_to(P[(i + 1) % P.size()]))
	per = acum[P.size()]
	n_am = maxi(8, roundi(per / PASSO))
	am_via.resize(n_am)
	for k in n_am:
		var s := per * k / n_am
		var p := pos(s)
		am_via[k] = res.via_em_frente(p, -nrm(s, 1.5))

func pos(s: float) -> Vector2:
	s = fposmod(s, per)
	var lo := 0
	var hi := P.size()
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if acum[m] <= s: lo = m
		else: hi = m
	var L := acum[lo + 1] - acum[lo]
	return P[lo].lerp(P[(lo + 1) % P.size()], (s - acum[lo]) / L if L > 1e-5 else 0.0)

## Normal para dentro, pela corda de ±j m (a tangente local da testada).
func nrm(s: float, j := 3.0) -> Vector2:
	var t := pos(s + j) - pos(s - j)
	return G.normal(t.normalized()) if t.length() > 1e-3 else Vector2.RIGHT

func via_em(s: float) -> int:
	return am_via[posmod(roundi(s / per * n_am), n_am)]

func _esquinas() -> PackedFloat32Array:
	var ang := PackedFloat32Array()
	ang.resize(n_am)
	for k in n_am:
		var s := per * k / n_am
		var p := pos(s)
		ang[k] = absf(rad_to_deg((p - pos(s - JAN)).angle_to(pos(s + JAN) - p)))
	var out := PackedFloat32Array()
	var viz := maxi(1, roundi(JAN * 1.2 / (per / n_am)))
	for k in n_am:
		if ang[k] < ANG_ESQ: continue
		var maximo := true
		for o in range(-viz, viz + 1):
			var a := ang[posmod(k + o, n_am)]
			if a > ang[k] + 1e-4 or (absf(a - ang[k]) <= 1e-4 and o < 0): maximo = false
		if maximo: out.append(per * k / n_am)
	return out

## prm: Callable(ponto) -> parâmetros (campos.gd). Devolve {lotes: [...], miolo: [polígonos], testada: m com rua}.
func lotear(prm: Callable) -> Dictionary:
	var esq := _esquinas()
	var testadas: Array = []
	if esq.is_empty(): testadas.append({"a": 0.0, "b": per, "ea": false, "eb": false})
	else:
		for i in esq.size():
			var a := esq[i]
			var b := esq[(i + 1) % esq.size()]
			if b <= a: b += per
			testadas.append({"a": a, "b": b, "ea": true, "eb": true})
	var com_rua := 0.0
	for t in testadas:
		var pesov := 0.0
		var n := maxi(2, ceili((t.b - t.a) / PASSO))
		for k in n:
			var v := via_em(lerpf(t.a, t.b, (k + .5) / n))
			if v >= 0:
				pesov += float(PESO_VIA.get(res.ctx.vias[v].cat, 1.0))
				com_rua += (t.b - t.a) / n
		t["peso"] = pesov / n * (t.b - t.a)
	testadas.sort_custom(func(x, y): return x.peso > y.peso)
	var lotes: Array = []
	for t in testadas:
		if t.peso < 3.0: continue
		_testada(t, prm, lotes)
	var miolo: Array = [P]
	for l in lotes:
		var novas: Array = []
		for m: PackedVector2Array in miolo: novas.append_array(Geo.solidos(Geometry2D.clip_polygons(m, l.poly)))
		miolo = novas
	return {"lotes": lotes, "miolo": miolo, "testada": com_rua}

func _ocupado(q: Vector2, lotes: Array) -> bool:
	for l in lotes:
		if (l.box as Rect2).has_point(q) and Geometry2D.is_point_in_polygon(q, l.poly): return true
	return false

func _testada(t: Dictionary, prm: Callable, lotes: Array) -> void:
	var n := maxi(2, ceili((t.b - t.a) / PASSO))
	var ini := -1.0
	for k in n + 1:
		var s: float = lerpf(t.a, t.b, float(k) / n)
		var si := clampf(s, float(t.a) + .4, float(t.b) - .4)
		var bom := k <= n and via_em(si) >= 0 and not _ocupado(pos(si) + nrm(si, 1.0) * .8, lotes)
		if bom and ini < 0.0: ini = s
		if ini >= 0.0 and (not bom or k == n):
			var fim: float = s if bom else lerpf(t.a, t.b, float(k - 1) / n)
			_fatiar(ini, fim, t, prm, lotes)
			ini = -1.0

## Até onde vai o lote a partir de c na direção d: [profundidade, tem lote atrás, tem rua atrás].
func _fundo(c: Vector2, d: Vector2, pr: Dictionary, lotes: Array) -> float:
	var o := c + d * .6
	var r := G.raio(P, o, d) + .6
	var rl := INF
	for l in lotes:
		var c2: Vector2 = (l.box as Rect2).get_center() - o
		if absf(c2.cross(d)) > (l.box as Rect2).size.length() * .5 or c2.dot(d) < -40.0: continue   # o raio passa longe deste lote
		rl = minf(rl, G.raio(l.poly, o, d, 200.0) + .6)
	var pmin: float = pr.prof_min
	var pmax: float = pr.prof_max
	if rl < r: return rl if rl <= pmax * 1.3 else pmax
	if r == INF: return pmax
	var q := c + d * r
	var atras: bool = res.via_em_frente(q, d, 4.0) >= 0
	if not atras: return r if r <= pmax * 1.25 else pmax
	if r < 2.0 * pmin: return r
	return r * .5 if r * .5 <= pmax * 1.18 else pmax

func _fatiar(a: float, b: float, t: Dictionary, prm: Callable, lotes: Array) -> void:
	var L := b - a
	var meio: Dictionary = prm.call(pos((a + b) * .5))
	if L < float(meio.frente_min) * .7: return
	# Larguras: w = mín + r·(máx - mín), com os parâmetros de cada lugar da testada, escaladas para fechar o vão.
	var larg := PackedFloat32Array()
	var soma := 0.0
	while soma < L:
		var p: Dictionary = prm.call(pos(a + soma)) if L > 60.0 else meio
		var w := float(p.frente_min) + rng.randf() * (float(p.frente_max) - float(p.frente_min))
		larg.append(w)
		soma += w
	if larg.size() > 1 and soma - L > larg[larg.size() - 1] * .5:
		soma -= larg[larg.size() - 1]
		larg.remove_at(larg.size() - 1)
	var cortes := PackedFloat32Array([a])
	for w in larg: cortes.append(cortes[cortes.size() - 1] + w * L / soma)
	var pt := PackedVector2Array()
	var dirs := PackedVector2Array()
	var fundos := PackedFloat32Array()
	for i in cortes.size():
		var s := cortes[i]
		var c := pos(s)
		var d := nrm(clampf(s, float(t.a) + 2.0, float(t.b) - 2.0), 3.0)
		# Na esquina o corte acompanha a outra rua (se o ângulo for razoável), aberto 1,5° para a célula cobrir a borda.
		if i == 0 and t.ea and absf(s - float(t.a)) < .1:
			var o := (pos(s - 13.0) - pos(s - 4.0)).normalized()
			if absf(rad_to_deg(d.angle_to(o))) < 42.0: d = o
			d = d.rotated(deg_to_rad(1.5))
		elif i == cortes.size() - 1 and t.eb and absf(s - float(t.b)) < .1:
			var o := (pos(s + 13.0) - pos(s + 4.0)).normalized()
			if absf(rad_to_deg(d.angle_to(o))) < 42.0: d = o
			d = d.rotated(deg_to_rad(-1.5))
		pt.append(c)
		dirs.append(d)
		var dentro := clampf(s, a + minf(3.0, L * .3), b - minf(3.0, L * .3))
		fundos.append(_fundo(pos(dentro), nrm(dentro, 3.0), prm.call(c) if L > 60.0 else meio, lotes))
	# O alinhamento dos fundos: um corte não destoa dos vizinhos (média móvel).
	var suave := fundos.duplicate()
	for i in range(1, fundos.size() - 1): suave[i] = minf(fundos[i], (fundos[i - 1] + fundos[i] * 2.0 + fundos[i + 1]) * .25)
	for i in cortes.size() - 1:
		var ca := pt[i]
		var cb := pt[i + 1]
		var ext_a := 3.0 if i == 0 and t.ea else 0.0
		var ext_b := 3.0 if i == cortes.size() - 2 and t.eb else 0.0
		var tg := (cb - ca).normalized()
		var N := G.normal(tg)
		var cel := PackedVector2Array([ca - dirs[i] * 2.5 - tg * ext_a, cb - dirs[i + 1] * 2.5 + tg * ext_b])
		cel.append(cb + tg * ext_b + dirs[i + 1] * suave[i + 1])
		cel.append(ca - tg * ext_a + dirs[i] * suave[i])
		if (cel[2] - cel[3]).dot(tg) < 1.0: continue   # curva fechada: os cortes se cruzam antes do fundo
		var poly: PackedVector2Array = G.maior(Geometry2D.intersect_polygons(cel, P))
		var box := Geo.caixa(cel)
		for l in lotes:
			if poly.size() < 3: break
			if (l.box as Rect2).intersects(box): poly = G.maior(Geometry2D.clip_polygons(poly, l.poly))
		poly = G.limpar(poly)
		if poly.size() < 3: continue
		var ar := Geo.area(poly)
		var sm := (cortes[i] + cortes[i + 1]) * .5
		var pr: Dictionary = prm.call(pos(sm))
		if ar < float(pr.frente_min) * float(pr.prof_min) * .42: continue
		var v := via_em(sm)
		if v < 0: v = via_em(cortes[i] + 1.0)
		if v < 0: v = via_em(cortes[i + 1] - 1.0)
		if v < 0: continue
		var ex := G.extensao(poly, tg, N)
		var l := {"poly": poly, "box": Geo.caixa(poly), "area": ar, "a": ca, "b": cb, "t": tg, "n": N, "meio": pos(sm), "via": v, "larg": ex.size.x, "prof": ex.size.y,
			"v0": ex.position.y, "esquina": (ext_a > 0.0 and via_em(t.a - 6.0) >= 0) or (ext_b > 0.0 and via_em(t.b + 6.0) >= 0), "lado_esq": -1.0 if ext_a > 0.0 else 1.0}
		_lados(l, cortes[i], cortes[i + 1])
		lotes.append(l)

## O que cada lado do lote é: 0 frente, 1 divisa lateral, 2 fundos, 3 outra rua (esquina ou fundos), 4 muro sem rua.
func _lados(l: Dictionary, sa: float, sb: float) -> void:
	var poly: PackedVector2Array = l.poly
	var tipos := PackedByteArray()
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var m := (a + b) * .5
		var na_borda := G.dist_borda(P, m) < .12
		var d := (b - a).normalized()
		if na_borda:
			var v: int = res.via_em_frente(m, -G.normal(d))
			if v < 0: tipos.append(4)
			elif absf(d.dot(l.t)) > .8 and (m - (l.meio as Vector2)).dot(l.n) < float(l.prof) * .35: tipos.append(0)
			else: tipos.append(3)
		else: tipos.append(1 if absf(d.dot(l.n)) > .6 else 2)
	l["lados"] = tipos
