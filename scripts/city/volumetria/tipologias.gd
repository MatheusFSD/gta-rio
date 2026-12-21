extends RefCounted
## Do lote aos volumes. Cada função recebe o lote (loteamento.gd), os parâmetros do lugar (campos.gd) e a altura-alvo e
## devolve uma lista de edificações {tip, pegada, vols, pav, pd, to, ca, recuos}: volumes simples, sem fachada.
## Um volume: {p: polígono (planta), z0, z1 (m acima da soleira), c: cobertura}, com c:
##   "laje" (plana), "uma" (uma água, alta no lado p[0]-p[1]), "duas" (duas águas), "quatro" (quatro águas), "serra"
##   (dente de serra): as quatro últimas só em retângulos, com z1 = beiral e z2 = cumeeira.
## Áreas: P_construível = lote - faixas de recuo (uma por lado, conforme a rua, a divisa ou os fundos);
##   TO_real = área da pegada / área do lote (se a desejada não cabe, fica a que cabe);
##   pavimentos = piso(CA / TO_real), com CA = TO · H_alvo / pé-direito ≤ CA máximo do perfil, presos na altura do perfil;
##   H = térreo + (pavimentos - 1)·pé-direito + cobertura. Embasamento e torre: soma das áreas pavimento a pavimento.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const PLATIBANDA := .9

static func vol(p: PackedVector2Array, z0: float, z1: float, c := "laje", z2 := 0.0) -> Dictionary:
	return {"p": p, "z0": z0, "z1": z1, "c": c, "z2": maxf(z2, z1)}

static func edif(tip: String, pegada: PackedVector2Array, vols: Array, pav: int, pr: Dictionary, l: Dictionary, rec: Array) -> Dictionary:
	var h := 0.0
	var ac := 0.0
	for v in vols: h = maxf(h, float(v.z2))
	for v in vols: ac += Geo.area(v.p) * maxf(1.0, roundf((float(v.z1) - float(v.z0)) / float(pr.pd)))
	return {"tip": tip, "pegada": pegada, "vols": vols, "pav": pav, "pd": float(pr.pd), "ht": float(pr.terreo), "h": h, "to": Geo.area(pegada) / float(l.area), "ca": ac / float(l.area), "recuos": rec, "t": l.t}

## P_construível do lote: tira de cada lado a faixa do recuo dele.
static func construivel(l: Dictionary, rf: float, rl: float, rt: float, so_um_lado := 0) -> PackedVector2Array:
	var p: PackedVector2Array = l.poly
	var poly: PackedVector2Array = l.poly
	var cx := G.extensao(poly, l.t, l.n).get_center().x
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var r := 0.0
		match int(l.lados[i]):
			0: r = rf
			1:
				r = rl
				if so_um_lado != 0 and signf(((a + b) * .5).dot(l.t) - cx) != float(so_um_lado): r = 0.0   # geminada: encosta de um lado
			2: r = rt
			3: r = rf * .7
			4: r = maxf(rl, .3)
		if r < .02 or a.distance_to(b) < .05: continue
		for f: PackedVector2Array in Geometry2D.offset_polyline(PackedVector2Array([a, b]), r, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT):
			p = G.maior(Geometry2D.clip_polygons(p, f))
			if p.size() < 3: return p
	return G.limpar(p)

## Corta a pegada em profundidade até a área pedida (a frente fica no alinhamento).
static func ate_area(p: PackedVector2Array, l: Dictionary, alvo: float) -> PackedVector2Array:
	if Geo.area(p) <= alvo * 1.04: return p
	var ex := G.extensao(p, l.t, l.n)
	var lo := 0.0
	var hi := ex.size.y
	var q := p
	for k in 7:
		var m := (lo + hi) * .5
		q = G.meio_plano(p, (l.n as Vector2) * (ex.position.y + m), -(l.n as Vector2))
		if q.size() >= 3 and Geo.area(q) > alvo: hi = m
		else: lo = m
	return G.limpar(q) if q.size() >= 3 else p

static func pavimentos(pr: Dictionary, alvo_h: float, to_real: float) -> int:
	var pd: float = pr.pd
	var ca := minf(float(pr.to) * maxf(alvo_h - PLATIBANDA, pd) / pd, float(pr.ca))
	var nmin := maxi(1, ceili((float(pr.h_min) - float(pr.terreo) - PLATIBANDA) / pd) + 1)
	var nmax := maxi(nmin, floori((float(pr.h_max) - float(pr.terreo) - PLATIBANDA) / pd) + 1)
	return clampi(floori(ca / maxf(to_real, .05) + .05), nmin, nmax)

static func altura(pr: Dictionary, n: int, cob := PLATIBANDA) -> float:
	return float(pr.terreo) + (n - 1) * float(pr.pd) + cob

## Retângulo dentro de p, na direção da rua, limitado a larg × prof e à área; encostado na frente (v0) e em `lado`.
static func retangulo(p: PackedVector2Array, l: Dictionary, larg: float, prof: float, area: float, lado := 0.0, atras := 0.0, giros := [0.0]) -> Dictionary:
	var r := G.melhor_inscrito(p, l.t, .8, giros)
	if r.is_empty(): return {}
	var w := minf(larg, float(r.u1) - float(r.u0))
	var d := minf(prof, float(r.v1) - float(r.v0))
	if w * d > area:
		var k := sqrt(area / (w * d))
		var w2 := maxf(w * k, minf(w, 5.0))
		d = minf(d, area / w2)
		w = minf(w, area / d)
	var fu := float(r.u1) - float(r.u0) - w
	var fv := float(r.v1) - float(r.v0) - d
	var u0 := float(r.u0) + fu * (.5 + .5 * lado)
	var v0 := float(r.v0) + fv * atras
	return {"u0": u0, "u1": u0 + w, "v0": v0, "v1": v0 + d, "ax": r.ax, "az": r.az, "w": w, "d": d, "area": w * d,
		"c": (r.ax as Vector2) * (u0 + w * .5) + (r.az as Vector2) * (v0 + d * .5)}

static func casa_maquinas(vols: Array, p: PackedVector2Array, l: Dictionary, z: float, rng: RandomNumberGenerator) -> void:
	var r := G.inscrito(p, l.t, 1.5)
	if r.is_empty() or float(r.u1) - float(r.u0) < 6.0 or float(r.v1) - float(r.v0) < 6.0: return
	var w := clampf((float(r.u1) - float(r.u0)) * .35, 3.0, 7.0)
	var d := clampf((float(r.v1) - float(r.v0)) * .35, 3.0, 7.0)
	var c: Vector2 = (l.t as Vector2) * lerpf(float(r.u0) + w, float(r.u1) - w, rng.randf()) + (l.n as Vector2) * lerpf(float(r.v0) + d, float(r.v1) - d, .4 + .5 * rng.randf())
	vols.append(vol(G.ret(c, l.t, w * .5, d * .5), z, z + rng.randf_range(2.6, 4.2)))

# ============================================================================================ escolha
## Sorteia a tipologia pelos pesos interpolados do lugar e a constrói; se ela não cabe no lote, tenta as outras em ordem
## de peso; se nenhuma cabe, o lote fica vago.
static func edificar(l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator, dica: Dictionary) -> Array:
	var tip: Dictionary = (pr.tip as Dictionary).duplicate()
	var cat: String = dica.get("cat", "local")
	var perfil: String = pr.perfil
	if perfil in ["suburbio", "zona_norte", "periferia", "vila"]:   # o comércio de bairro fica nas vias principais e nas estações
		var c: float = {"arterial": 1.6, "coletora": .5, "estrada": .25}.get(cat, .03)
		if l.esquina: c = c * 1.6 + .1
		tip["comercio"] = c * (1.0 if perfil != "periferia" else .6) + float(dica.get("estacao", 0.0))
	if perfil == "centro":
		if alvo_h > 34.0: tip["embasamento_torre"] = float(tip.get("embasamento_torre", 0.0)) * 2.4
		if alvo_h < 22.0: tip["embasamento_torre"] = 0.0
	if perfil == "barra":
		var alto := smoothstep(14.0, 30.0, alvo_h)
		tip["torre"] = float(tip.get("torre", 0.0)) * (.05 + 3.0 * alto)
		tip["lamina"] = float(tip.get("lamina", 0.0)) * (.25 + 2.0 * alto)
		tip["condominio"] = float(tip.get("condominio", 0.0)) * (1.0 - .92 * alto)
		tip["comercio_isolado"] = float(tip.get("comercio_isolado", 0.0)) * (2.0 if cat == "arterial" else .4)
	var tentativas := 0
	while not tip.is_empty() and tentativas < 5:
		tentativas += 1
		var soma := 0.0
		for t in tip: soma += maxf(0.0, float(tip[t]))
		if soma <= 0.0: break
		var x := rng.randf() * soma
		var escolha := ""
		for t in tip:
			x -= maxf(0.0, float(tip[t]))
			if x <= 0.0 and float(tip[t]) > 0.0:
				escolha = t
				break
		if escolha == "": break
		var out := _tip(escolha, l, pr, alvo_h, rng, dica)
		if not out.is_empty(): return out
		tip.erase(escolha)
	return []

static func _tip(t: String, l: Dictionary, pr: Dictionary, h: float, rng: RandomNumberGenerator, dica: Dictionary) -> Array:
	match t:
		"alinhado", "predio", "escalonado", "patio", "embasamento_torre", "predinho", "lamina": return _predio(t, l, pr, h, rng, dica)
		"casa", "casa_l", "sobrado", "casarao": return _casa(t, l, pr, h, rng)
		"geminada": return _geminada(l, pr, h, rng)
		"vila": return _vila(l, pr, rng)
		"comercio": return _comercio(l, pr, h, rng)
		"galpao", "armazem": return _galpao(t, l, pr, h, rng)
		"patio_carga": return _patio_carga(l, pr, rng)
		"torre": return _torre(l, pr, h, rng)
		"condominio": return _condominio(l, pr, rng)
		"comercio_isolado": return _comercio_isolado(l, pr, rng)
		"sitio", "galpao_rural": return _sitio(t, l, pr, rng)
	return []

# ============================================================================================ prédios
static func _predio(t: String, l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator, dica: Dictionary) -> Array:
	var contiguo: bool = t in ["alinhado", "patio"] or rng.randf() < float(pr.contiguo)
	if t in ["predio", "lamina", "predinho"]: contiguo = rng.randf() < float(pr.contiguo) * .5
	var rf: float = float(pr.rec_frente) * (1.0 if not (t == "alinhado" and pr.perfil != "centro") else .5)
	var rl: float = 0.0 if contiguo else maxf(float(pr.rec_lado), 1.2)
	var rt: float = pr.rec_fundo
	var A: float = l.area
	var B := construivel(l, rf, rl, rt)
	if B.size() < 3: return []
	var F := B
	var to: float = pr.to
	if t in ["predio", "lamina", "predinho"] and not contiguo and not G.convexo(B) or t == "lamina":
		var r := retangulo(B, l, 60.0 if t == "lamina" else 30.0, 15.0 if t == "lamina" else 24.0, A * to, 0.0, rng.randf() * .4, [0.0, -8.0, 8.0])
		if r.is_empty() or float(r.w) < 9.0 or float(r.d) < 8.0: return []
		F = G.ret_de(r)
	else: F = ate_area(B, l, A * to)
	F = G.limpar(F, .15)
	var af := Geo.area(F)
	var ex := G.extensao(F, l.t, l.n)
	if af < 48.0 or ex.size.x < 5.0 or ex.size.y < 6.0: return []
	if af / (ex.size.x * ex.size.y) < .42: return []   # bico
	var to_r := af / A
	var n := pavimentos(pr, alvo_h, to_r)
	# Prédio estreito não sobe como agulha: H ≤ 4,5 × a menor dimensão.
	n = mini(n, maxi(1, floori((minf(ex.size.x, ex.size.y) * 4.5 - float(pr.terreo)) / float(pr.pd)) + 1))
	if t == "predinho": n = mini(n, 4)
	var H := altura(pr, n)
	var rec := [rf, rl, rt]
	var vols: Array = []
	var topo := F
	match t:
		"embasamento_torre":
			var np := clampi(2 + int(rng.randf() * 2.4), 2, 4)
			if n < np + 4: return []
			var T := G.recuar(F, rng.randf_range(2.0, 3.4))
			if T.size() < 3: return []
			var r := retangulo(T, l, rng.randf_range(15.0, 26.0), rng.randf_range(14.0, 24.0), 520.0, 0.0, .35, [0.0, -6.0, 6.0])
			if r.is_empty() or float(r.w) < 9.0 or float(r.d) < 9.0: return []
			var tp := G.ret_de(r)
			if minf(r.w, r.d) > 14.0 and rng.randf() < .3: tp = G.regular(r.c, minf(r.w, r.d) * .5, 12, (l.t as Vector2).angle() + PI / 12.0)
			var hp := altura(pr, np)
			# A soma das áreas: CA·A = A_emb·np + A_torre·n_t.
			var ca := float(n) * to_r
			var nt := clampi(floori((ca * A - af * np) / Geo.area(tp)), 4, floori((float(pr.h_max) - hp - 3.0) / float(pr.pd)))
			nt = mini(nt, floori(minf(r.w, r.d) * 5.0 / float(pr.pd)))
			if nt < 4: return []
			n = np + nt
			H = hp + nt * float(pr.pd)
			vols = [vol(F, 0.0, hp), vol(tp, hp, H)]
			topo = tp
		"escalonado":
			if n < 6: return _predio("alinhado", l, pr, alvo_h, rng, dica) if t != "alinhado" else []
			var passos := 2 if n >= 10 and rng.randf() < .6 else 1
			var cada := maxi(2, int(n * .14))
			var z := altura(pr, n - passos * cada, 0.0)
			vols = [vol(F, 0.0, z)]
			var rk := 0.0
			for k in passos:
				rk += rng.randf_range(2.0, 3.0)
				# P_k = Offset(P_base, -recuo_k): recua da rua e dos fundos; nas divisas, continua encostado.
				var Q := G.meio_plano(G.meio_plano(F, (l.n as Vector2) * (ex.position.y + rk), l.n), (l.n as Vector2) * (ex.end.y - rk * .7), -(l.n as Vector2))
				if l.esquina and Q.size() >= 3: Q = G.meio_plano(Q, (l.t as Vector2) * ((ex.position.x + rk) if l.lado_esq < 0.0 else (ex.end.x - rk)), (l.t as Vector2) * -float(l.lado_esq))
				Q = G.limpar(Q)
				if Q.size() < 3 or Geo.area(Q) < 45.0: break
				vols.append(vol(Q, z, z + cada * float(pr.pd)))
				topo = Q
				z += cada * float(pr.pd)
			H = z + PLATIBANDA
			vols[-1].z1 = H
			vols[-1].z2 = H
		"patio":
			# Térreo inteiro e, em cima, o pátio aberto para os fundos: planta em U (ou L, na esquina).
			if ex.size.x < 13.0 or ex.size.y < 13.0 or n < 3: return _predio("alinhado", l, pr, alvo_h, rng, dica)
			var pw := ex.size.x * rng.randf_range(.34, .44)
			var pd := ex.size.y * rng.randf_range(.38, .52)
			var cu := ex.position.x + ex.size.x * .5
			if l.esquina: cu = ex.position.x + (ex.size.x - pw * .5 + .5 if l.lado_esq < 0.0 else pw * .5 - .5)
			var cut := G.ret((l.t as Vector2) * cu + (l.n as Vector2) * (ex.end.y - pd * .5 + 1.0), l.t, pw * .5, pd * .5 + 1.0)
			var U: PackedVector2Array = G.limpar(G.maior(Geometry2D.clip_polygons(F, cut)))
			if U.size() < 4 or Geo.area(U) < af * .45: return _predio("alinhado", l, pr, alvo_h, rng, dica)
			n = pavimentos(pr, alvo_h, Geo.area(U) / A)
			n = mini(n, 14)
			H = altura(pr, n)
			vols = [vol(F, 0.0, float(pr.terreo)), vol(U, float(pr.terreo), H)]
			topo = U
		_:
			vols = [vol(F, 0.0, H)]
	if n >= 5: casa_maquinas(vols, topo, l, H - PLATIBANDA * .3, rng)
	return [edif(t if t != "alinhado" or contiguo else "predio", F, vols, n, pr, l, rec)]

static func _torre(l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator) -> Array:
	var B := construivel(l, float(pr.rec_frente), float(pr.rec_lado), float(pr.rec_fundo))
	if B.size() < 3: return []
	var R := retangulo(B, l, 46.0, 40.0, float(l.area) * .5, 0.0, rng.randf_range(.1, .6), [0.0, -12.0, 12.0])
	if R.is_empty() or float(R.w) < 17.0 or float(R.d) < 17.0: return []
	var lado := clampf(minf(R.w, R.d) * .62, 15.0, 22.0)
	var n := clampi(roundi(alvo_h * rng.randf_range(.82, 1.14) / float(pr.pd)), 7, maxi(8, floori((float(pr.h_max) - 7.0) / float(pr.pd))))
	var c: Vector2 = R.c
	var redonda := rng.randf() < .4   # as torres cilíndricas de Athaydeville
	var tp := G.regular(c, lado * .5, 14, (l.t as Vector2).angle()) if redonda else G.ret(c, l.t, lado * .5, lado * rng.randf_range(.42, .5))
	var emb := G.ret(c, l.t, minf(float(R.w) * .5, lado * .5 + 5.0), minf(float(R.d) * .5, lado * .5 + 4.0))
	var hp: float = pr.terreo
	var H := hp + n * float(pr.pd)
	var vols := [vol(emb, 0.0, hp), vol(tp, hp, H)]
	casa_maquinas(vols, tp, l, H, rng)
	return [edif("torre", emb, vols, n + 1, pr, l, [pr.rec_frente, pr.rec_lado, pr.rec_fundo])]

# ============================================================================================ casas
static func _telhado(r: Dictionary, z: float, rng: RandomNumberGenerator, laje: float) -> Dictionary:
	var p := G.ret_de(r)
	var x := rng.randf()
	if x < laje: return vol(p, 0.0, z + .5)
	return vol(p, 0.0, z, "quatro" if x < laje + (1.0 - laje) * .55 else "duas", z + clampf(minf(r.w, r.d) * .24, 1.1, 2.4))

static func _casa(t: String, l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator) -> Array:
	var jeito := rng.randf()
	var rf: float = float(pr.rec_frente) * lerpf(.6, 1.35, rng.randf())
	var rl: float = float(pr.rec_lado)
	var B := construivel(l, rf, rl if t != "casarao" else rl * 1.4, float(pr.rec_fundo), (1 if jeito < .5 else -1) if t != "casarao" and rng.randf() < .55 else 0)
	if B.size() < 3: return []
	var A: float = l.area
	var grande := 1.0 if t != "casarao" else 1.5
	var r := retangulo(B, l, rng.randf_range(6.5, 10.5) * grande, rng.randf_range(8.0, 13.0) * grande, A * float(pr.to) * (.8 if t == "casa_l" else 1.0), -1.0 if jeito < .5 else 1.0, 0.0, [0.0, -7.0, 7.0])
	if r.is_empty() or float(r.w) < 4.6 or float(r.d) < 5.0: return []
	var pav := 1
	if t in ["sobrado", "casarao"] or (alvo_h > 6.5 and rng.randf() < .5): pav = 2
	if t == "casarao" and alvo_h > 9.0 and rng.randf() < .4: pav = 3
	if altura(pr, pav, 0.0) > float(pr.h_max): pav = maxi(1, pav - 1)
	var z := altura(pr, pav, 0.0)
	var laje := .34 if pr.perfil in ["suburbio", "zona_norte"] else .25
	var vols := [_telhado(r, z, rng, laje)]
	var pegadas: Array = [vols[0].p]
	var u: Vector2 = r.ax
	var v: Vector2 = r.az
	# Varanda ou anexo na frente; ala nos fundos (casa em L); edícula no fundo do quintal.
	if rng.randf() < .45 and pav == 1 or t == "casarao" and rng.randf() < .5:
		var larg := float(r.w) * rng.randf_range(.45, 1.0)
		var va := G.ret(u * (float(r.u0) + larg * .5) + v * (float(r.v0) - .9), u, larg * .5, .9)
		if G.fora(va, l.poly) < .02: vols.append(vol(va, 0.0, 2.7))
	if t == "casa_l" or rng.randf() < .2:
		var w := float(r.w) * rng.randf_range(.42, .6)
		var d := minf(6.5, float(r.d) * .7)
		var lado := rng.randf() < .5
		var c := u * ((float(r.u0) + w * .5) if lado else (float(r.u1) - w * .5)) + v * (float(r.v1) + d * .5)
		var ala := G.ret(c, u, w * .5, d * .5)
		if G.fora(ala, B) < .05: vols.append(vol(ala, 0.0, altura(pr, 1, .4)))
	var casas := [edif(t, G.maior(_uniao(vols)), vols, pav, pr, l, [rf, rl, pr.rec_fundo])]
	if float(l.prof) > 19.0 and rng.randf() < .38:
		var ed := _edicula(l, r, rng)
		if not ed.is_empty(): casas.append(edif("edicula", ed.p, [ed], 1, pr, l, [0, 0, 0]))
	return casas

static func _uniao(vols: Array) -> Array:
	var out: Array = [vols[0].p]
	for i in range(1, vols.size()):
		if float(vols[i].z0) > .01: continue
		var m: Array = Geometry2D.merge_polygons(out[0], G.maior(Geometry2D.offset_polygon(vols[i].p, .02)))
		out = [G.limpar(G.maior(m))]
	return out

static func _edicula(l: Dictionary, r: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var ex := G.extensao(l.poly, l.t, l.n)
	var w := rng.randf_range(3.0, minf(6.0, ex.size.x * .6))
	var d := rng.randf_range(2.6, 3.6)
	var lado := rng.randf() < .5
	for k in 5:
		var c: Vector2 = (l.t as Vector2) * ((ex.position.x + w * .5 + .3 + k * .5) if lado else (ex.end.x - w * .5 - .3 - k * .5)) + (l.n as Vector2) * (ex.end.y - d * .5 - .3 - k * .7)
		var p := G.ret(c, l.t, w * .5, d * .5)
		if (c - (r.c as Vector2)).dot(l.n) < float(r.d) * .5 + d * .5 + 1.6 + 6.5: return {}
		if G.fora(p, l.poly) < .01: return vol(p, 0.0, 2.5)
	return {}

static func _geminada(l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator) -> Array:
	var rf: float = float(pr.rec_frente) * rng.randf_range(.5, 1.0)
	var B := construivel(l, rf, float(pr.rec_lado) * .4, float(pr.rec_fundo))
	if B.size() < 3: return []
	var r := retangulo(B, l, 15.0, rng.randf_range(8.0, 11.5), float(l.area) * minf(float(pr.to) * 1.15, .7))
	if r.is_empty() or float(r.w) < 8.0 or float(r.d) < 6.0: return []
	var pav := 2 if alvo_h > 5.2 and rng.randf() < .6 else 1
	var z := altura(pr, pav, 0.0)
	var u: Vector2 = r.ax
	var v: Vector2 = r.az
	var out: Array = []
	var telha := rng.randf() < .65
	for k in 2:   # duas casas iguais, espelhadas, com a parede do meio comum; uma recua um pouco da outra
		var w := float(r.w) * .5
		var rec := .0 if k == 0 else rng.randf_range(0.0, .9)
		var c := u * (float(r.u0) + w * (k + .5)) + v * (float(r.v0) + rec + (float(r.d) - rec) * .5)
		var p := G.ret(c, u, w * .5, (float(r.d) - rec) * .5)
		out.append(edif("geminada", p, [vol(p, 0.0, z, "duas", z + 1.4) if telha else vol(p, 0.0, z + .5)], pav, pr, l, [rf + rec, 0.0, pr.rec_fundo]))
	return out

## A vila: uma passagem de 3 m da rua até o fundo do lote e casinhas iguais ao longo dela.
static func _vila(l: Dictionary, pr: Dictionary, rng: RandomNumberGenerator) -> Array:
	if float(l.larg) < 9.0 or float(l.prof) < 21.0: return []
	var B := construivel(l, 1.0, .1, 1.0)
	if B.size() < 3: return []
	var r := retangulo(B, l, 16.0, 40.0, 9999.0)
	if r.is_empty() or float(r.w) < 8.4 or float(r.d) < 18.0: return []
	var u: Vector2 = r.ax
	var v: Vector2 = r.az
	var w := minf(float(r.w) - 3.0, 7.5)
	var n := floori(float(r.d) / 5.4)
	var passo := float(r.d) / n
	var pav := 2 if rng.randf() < .4 else 1
	var z := altura(pr, pav, .4)
	var out: Array = []
	for k in n:
		var c := u * (float(r.u1) - w * .5) + v * (float(r.v0) + passo * (k + .5))
		var p := G.ret(c, u, w * .5, passo * .5)
		out.append(edif("vila", p, [vol(p, 0.0, z + (.45 if k % 2 == 0 else 0.0))], pav, pr, l, [1.0, 0.0, 1.0]))
	return out

static func _comercio(l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator) -> Array:
	var B := construivel(l, 0.0, 0.0, float(pr.rec_fundo) * .6)
	if B.size() < 3: return []
	var F := G.limpar(ate_area(B, l, float(l.area) * minf(float(pr.to) * 1.3, .82)), .15)
	var ex := G.extensao(F, l.t, l.n)
	var af := Geo.area(F)
	if af < 32.0 or ex.size.x < 4.5 or ex.size.y < 5.0 or af / (ex.size.x * ex.size.y) < .45: return []
	var pav := 1 + int(rng.randf() < .62) + int(alvo_h > 7.0 and rng.randf() < .5)
	while pav > 1 and 3.8 + (pav - 1) * float(pr.pd) + .8 > float(pr.h_max): pav -= 1
	var z := 3.8 + (pav - 1) * float(pr.pd) + rng.randf_range(.5, 1.1)
	return [edif("comercio", F, [vol(F, 0.0, z)], pav, pr, l, [0.0, 0.0, float(pr.rec_fundo) * .6])]

# ============================================================================================ indústria e porto
static func _naves(r: Dictionary, z: float, c: String, larg_nave: float) -> Array:
	var u: Vector2 = r.ax
	var v: Vector2 = r.az
	var n := maxi(1, roundi(float(r.w) / larg_nave))
	var w := float(r.w) / n
	var out: Array = []
	for k in n:
		var cc := u * (float(r.u0) + w * (k + .5)) + v * (float(r.v0) + float(r.d) * .5)
		# A cumeeira corre na profundidade: o retângulo entra girado (o eixo longo é o da cumeeira).
		out.append(vol(G.ret(cc, u, w * .5, float(r.d) * .5), 0.0, z, c, z + w * (.17 if c == "duas" else .2)))
	return out

static func _galpao(t: String, l: Dictionary, pr: Dictionary, alvo_h: float, rng: RandomNumberGenerator) -> Array:
	var rf: float = pr.rec_frente
	var B := construivel(l, rf, float(pr.rec_lado), float(pr.rec_fundo))
	if B.size() < 3: return []
	var area := float(l.area) * float(pr.to)
	var r := retangulo(B, l, 70.0, 58.0 if t == "galpao" else 24.0, area, rng.randf_range(-1.0, 1.0), 0.0 if t == "armazem" else rng.randf() * .5, [0.0, -10.0, 10.0])
	if r.is_empty() or float(r.w) < 11.0 or float(r.d) < 10.0: return []
	var z := clampf(alvo_h * rng.randf_range(.7, 1.0), float(pr.h_min), float(pr.h_max) - 3.0)
	var vols: Array = []
	var cob := "duas"
	if t == "galpao" and rng.randf() < .35: cob = "serra"
	if t == "armazem" and rng.randf() < .3: cob = "laje"
	vols = _naves(r, z, cob, rng.randf_range(15.0, 23.0) if cob != "serra" else 11.0)
	var out := [edif(t, G.ret_de(r), vols, 1, pr, l, [rf, pr.rec_lado, pr.rec_fundo])]
	# O escritório na frente, colado ao galpão ou solto no pátio.
	if t == "galpao" and rng.randf() < .55:
		var u: Vector2 = r.ax
		var v: Vector2 = r.az
		var w := minf(float(r.w) * .5, rng.randf_range(9.0, 16.0))
		var p := G.ret(u * (float(r.u0) + w * .5 + (0.0 if rng.randf() < .5 else float(r.w) - w)) + v * (float(r.v0) - 2.6), u, w * .5, 2.5)
		if G.fora(p, l.poly) < .02: out.append(edif("escritorio", p, [vol(p, 0.0, 6.6 if rng.randf() < .5 else 3.8)], 2, pr, l, [0, 0, 0]))
	return out

## Pátio de armazenamento: o chão livre, a guarita e pilhas baixas em fileiras (caixotes, tambores, fardos).
static func _patio_carga(l: Dictionary, pr: Dictionary, rng: RandomNumberGenerator) -> Array:
	var B := construivel(l, float(pr.rec_frente), float(pr.rec_lado), float(pr.rec_fundo))
	if B.size() < 3: return []
	var r := retangulo(B, l, 80.0, 60.0, 9999.0)
	if r.is_empty() or float(r.w) < 16.0 or float(r.d) < 16.0: return []
	var u: Vector2 = r.ax
	var v: Vector2 = r.az
	var out: Array = []
	var gx := float(r.u0) + 3.0
	var g := G.ret(u * gx + v * (float(r.v0) + 2.0), u, 3.0, 2.0)
	out.append(edif("escritorio", g, [vol(g, 0.0, 3.4)], 1, pr, l, [pr.rec_frente, 0, 0]))
	var y := float(r.v0) + 9.0
	while y < float(r.v1) - 3.0:
		var x := float(r.u0) + 2.0
		while x < float(r.u1) - 7.0:
			var w := rng.randf_range(5.0, 12.0)
			if x + w > float(r.u1): break
			if rng.randf() < .55:
				var p := G.ret(u * (x + w * .5) + v * y, u, w * .5, 1.5)
				out.append(edif("pilha", p, [vol(p, 0.0, rng.randf_range(1.6, 4.4))], 1, pr, l, [0, 0, 0]))
			x += w + 3.0
		y += 10.0
	return out

# ============================================================================================ Barra
static func _condominio(l: Dictionary, pr: Dictionary, rng: RandomNumberGenerator) -> Array:
	var B := construivel(l, float(pr.rec_frente) * .7, 3.0, 3.0)
	if B.size() < 3: return []
	var ex := G.extensao(B, l.t, l.n)
	var out: Array = []
	var pu := rng.randf_range(15.0, 18.0)
	var pv := rng.randf_range(15.5, 19.0)
	var nu := floori(ex.size.x / pu)
	var nv := floori(ex.size.y / pv)
	var area := 0.0
	for j in nv:
		for i in nu:
			if rng.randf() < .16: continue
			var c: Vector2 = (l.t as Vector2) * (ex.position.x + (ex.size.x - nu * pu) * .5 + pu * (i + .5) + rng.randf_range(-1.2, 1.2)) + (l.n as Vector2) * (ex.position.y + (ex.size.y - nv * pv) * .5 + pv * (j + .5) + rng.randf_range(-1.2, 1.2))
			var w := rng.randf_range(7.5, 10.5)
			var d := rng.randf_range(7.5, 10.0)
			var p := G.ret(c, l.t, w * .5, d * .5)
			if G.fora(p, B) > .02 or area + w * d > float(l.area) * float(pr.to) * 1.1: continue
			area += w * d
			var pav := 2 if rng.randf() < .45 else 1
			var z := altura(pr, pav, .4) - 1.0
			var vols := [vol(p, 0.0, z)]
			if pav == 2 and rng.randf() < .6:   # o segundo andar ocupa parte da casa
				vols = [vol(p, 0.0, 3.2), vol(G.ret(c + (l.n as Vector2) * d * .15, l.t, w * .5, d * .35), 3.2, z)]
			out.append(edif("casa_condominio", p, vols, pav, pr, l, [pr.rec_frente, 3.0, 3.0]))
	return out if out.size() >= 2 else []

static func _comercio_isolado(l: Dictionary, pr: Dictionary, rng: RandomNumberGenerator) -> Array:
	var B := construivel(l, float(pr.rec_frente) + 6.0, float(pr.rec_lado), float(pr.rec_fundo))
	if B.size() < 3: return []
	var r := retangulo(B, l, 46.0, 26.0, float(l.area) * float(pr.to), 0.0, .2)
	if r.is_empty() or float(r.w) < 14.0 or float(r.d) < 10.0: return []
	var p := G.ret_de(r)
	return [edif("comercio_isolado", p, [vol(p, 0.0, rng.randf_range(4.6, 6.4))], 1, pr, l, [pr.rec_frente, pr.rec_lado, pr.rec_fundo])]

# ============================================================================================ rural
static func _sitio(t: String, l: Dictionary, pr: Dictionary, rng: RandomNumberGenerator) -> Array:
	var B := construivel(l, float(pr.rec_frente), float(pr.rec_lado), float(pr.rec_fundo))
	if B.size() < 3: return []
	var ex := G.extensao(B, l.t, l.n)
	var out: Array = []
	var feitos: Array = []
	var quer: Array = [["casa_rural", 9.0, 11.0], ["galpao_rural", 11.0, 20.0], ["paiol", 5.0, 6.5]]
	if t == "galpao_rural": quer = [["galpao_rural", 12.0, 24.0], ["casa_rural", 8.0, 9.0]]
	for q in quer:
		if q[0] != quer[0][0] and rng.randf() > .55: continue
		for tentativa in 8:
			var u := (l.t as Vector2).rotated(deg_to_rad(rng.randf_range(-9.0, 9.0) + (90.0 if rng.randf() < .4 else 0.0)))
			var hx := float(q[2]) * rng.randf_range(.42, .55)
			var hz := float(q[1]) * rng.randf_range(.42, .55)
			var prof := rng.randf_range(.05, .45) if q[0] == "casa_rural" else rng.randf_range(.3, .95)
			var c: Vector2 = (l.t as Vector2) * lerpf(ex.position.x, ex.end.x, rng.randf_range(.12, .88)) + (l.n as Vector2) * lerpf(ex.position.y, ex.end.y, prof)
			var p := G.ret(c, u, hx, hz)
			if G.fora(p, B) > .02: continue
			var livre := true
			for f: PackedVector2Array in feitos: livre = livre and G.area_comum(G.maior(Geometry2D.offset_polygon(p, 4.0)), f) < .01
			if not livre: continue
			feitos.append(p)
			var z := 3.0 if q[0] == "casa_rural" else (3.6 if q[0] == "galpao_rural" else 2.5)
			out.append(edif(q[0], p, [vol(p, 0.0, z, "quatro" if q[0] == "casa_rural" and rng.randf() < .6 else "duas", z + minf(hx, hz) * .42)], 1, pr, l, [pr.rec_frente, pr.rec_lado, pr.rec_fundo]))
			break
	return out
