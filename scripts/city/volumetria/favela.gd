extends RefCounted
## Favela: regras próprias, sem malha de lotes.
##  1. Poisson Disk Sampling (Bridson): sementes com distância mínima r(p), menor junto aos becos e onde a densidade é
##     maior: distancia(p_i, p_j) >= min(r_i, r_j).
##  2. Voronoi por meios-planos: a célula de cada semente é o casco cortado pelas mediatrizes com as vizinhas
##     (V_i = {p | d(p, s_i) <= d(p, s_j)}) e pelos limites da área livre (os becos já saíram dela).
##  3. Vielas: as casas se juntam em grupos de até 3, geminadas; toda divisa entre grupos recua dos dois lados (~1,3 m).
##     As vielas em volta dos grupos formam uma rede só, ligada aos becos (validacao_vol.gd confere casa por casa).
##  4. A casa: o maior retângulo da célula na direção do beco (ou da curva de nível, na encosta) e, no que sobra dela,
##     ampliações retangulares encostadas: planta retangular, em L ou composta. A célula nunca é o contorno da casa.
##  5. Encosta: só onde a inclinação atan(|∇h|) deixa; cada casa pisa no próprio patamar (altura_terraco), nunca
##     flutua nem afunda, porque o volume desce até abaixo do ponto mais baixo do terreno sob ela.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Tip = preload("res://scripts/city/volumetria/tipologias.gd")
const VIELA := .66
const INCLINA_MAX := 44.0

static func poisson(P: PackedVector2Array, raio: Callable, rng: RandomNumberGenerator, rmin: float) -> PackedVector2Array:
	var box := Geo.caixa(P)
	var cel := rmin
	var g := {}
	var out := PackedVector2Array()
	var rs := PackedFloat32Array()
	var ativos: Array = []
	var cabe := func(p: Vector2, r: float) -> bool:
		if not Geometry2D.is_point_in_polygon(p, P): return false
		var k := ceili(r / cel)
		var c := Vector2i(floori(p.x / cel), floori(p.y / cel))
		for y in range(c.y - k, c.y + k + 1):
			for x in range(c.x - k, c.x + k + 1):
				for i in g.get(Vector2i(x, y), []):
					if out[i].distance_to(p) < minf(r, rs[i]): return false
		return true
	var por := func(p: Vector2, r: float) -> void:
		var c := Vector2i(floori(p.x / cel), floori(p.y / cel))
		if not g.has(c): g[c] = []
		g[c].append(out.size())
		ativos.append(out.size())
		out.append(p)
		rs.append(r)
	# Várias sementes: a área pode ser estreita e a frente de Bridson não passar.
	for t in maxi(12, int(box.get_area() / 60.0)):
		var p := box.position + Vector2(rng.randf(), rng.randf()) * box.size
		var r: float = raio.call(p)
		if cabe.call(p, r): por.call(p, r)
		while not ativos.is_empty():
			var ai := rng.randi() % ativos.size()
			var i: int = ativos[ai]
			var achou := false
			for k in 14:
				var ri := rs[i]
				var q := out[i] + Vector2.from_angle(rng.randf() * TAU) * ri * rng.randf_range(1.0, 1.7)
				var rq: float = raio.call(q)
				if cabe.call(q, rq):
					por.call(q, rq)
					achou = true
					break
			if not achou: ativos.remove_at(ai)
	return out

## Dá para subir da rua mais próxima até a casa? (nenhum trecho do caminho é paredão: no alto do morro, depois da rocha, não)
static func _alcanca(urb, s: Vector2) -> bool:
	var v: int = urb.res.via_mais_perto(s)
	if v < 0: return false
	var q := s
	var bd := INF
	var pts: PackedVector2Array = urb.ctx.vias[v].pts
	for i in pts.size() - 1:
		var c := Geometry2D.get_closest_point_to_segment(s, pts[i], pts[i + 1])
		if c.distance_squared_to(s) < bd:
			bd = c.distance_squared_to(s)
			q = c
	var n := ceili(sqrt(bd) / 4.0)
	for k in n:
		if (urb.gradiente(s.lerp(q, float(k) / n)) as Vector2).length() > 1.3: return false
	return true

## Grupos de até 3 casas vizinhas, parede com parede. O resto das divisas do Voronoi vira viela: como cada grupo é
## pequeno, as vielas em volta deles formam uma rede só, que chega aos becos (a borda da área livre).
static func _grupos(S: PackedVector2Array, g: Dictionary, id: int) -> PackedInt32Array:
	var gr := PackedInt32Array()
	gr.resize(S.size())
	gr.fill(-1)
	for i in S.size():
		if gr[i] >= 0: continue
		gr[i] = i
		var h := G.semente(i, id, 31) % 1000
		var quer := 0 if h < 300 else (1 if h < 760 else 2)
		var c := Vector2i(floori(S[i].x / 8.0), floori(S[i].y / 8.0))
		for k in quer:
			var best := -1
			var bd := 6.9 * 6.9
			for y in range(c.y - 1, c.y + 2):
				for x in range(c.x - 1, c.x + 2):
					for j in g.get(Vector2i(x, y), []):
						if gr[j] < 0 and S[i].distance_squared_to(S[j]) < bd:
							bd = S[i].distance_squared_to(S[j])
							best = j
			if best < 0: break
			gr[best] = i
	return gr

## A planta da casa dentro da célula: o maior retângulo na direção u e, no que sobra, um ou dois retângulos menores
## encostados nele (planta em L ou composta). A célula organiza o território; não é o contorno da casa.
static func _planta(cel: PackedVector2Array, u: Vector2, rng: RandomNumberGenerator) -> Array:
	var r := G.melhor_inscrito(cel, u, .4, [0.0, -5.0, 5.0])
	if r.is_empty(): return []
	var ax: Vector2 = r.ax
	var az: Vector2 = r.az
	var w := float(r.u1) - float(r.u0)
	var d := float(r.v1) - float(r.v0)
	if minf(w, d) < 2.7: return []
	# Casa comprida demais para a largura vira duas partes; aqui basta limitar a 8,5 m.
	if w > 8.5: r.u1 = float(r.u0) + 8.5
	if d > 8.5: r.v1 = float(r.v0) + 8.5
	var A := G.ret_de(r)
	var out: Array = [A]
	var sobra := cel
	for k in 2:
		if rng.randf() > (.8 if k == 0 else .3): break
		var best := {}
		for p: PackedVector2Array in Geometry2D.clip_polygons(cel, A):
			if p.size() < 3 or Geo.area_assinada(p) < 4.5: continue
			var q := G.inscrito(p, ax, .4)
			if q.is_empty(): continue
			var qw := minf(float(q.u1) - float(q.u0), float(q.v1) - float(q.v0))
			if qw < 1.7: continue
			if out.size() > 1 and G.area_comum(G.ret_de(q), out[1]) > .02: continue
			# Encosta no corpo principal: a face comum tem de ter ao menos 1,3 m.
			var lu := minf(float(q.u1), float(r.u1)) - maxf(float(q.u0), float(r.u0))
			var lv := minf(float(q.v1), float(r.v1)) - maxf(float(q.v0), float(r.v0))
			if lv > 1.3 and absf(float(q.u0) - float(r.u1)) < .7: q.u0 = float(r.u1) + .005
			elif lv > 1.3 and absf(float(q.u1) - float(r.u0)) < .7: q.u1 = float(r.u0) - .005
			elif lu > 1.3 and absf(float(q.v0) - float(r.v1)) < .7: q.v0 = float(r.v1) + .005
			elif lu > 1.3 and absf(float(q.v1) - float(r.v0)) < .7: q.v1 = float(r.v0) - .005
			else: continue
			if best.is_empty() or float(q.area) > float(best.area): best = q
		if best.is_empty(): break
		out.append(G.ret_de(best))
	return out

## Gera as casas de uma área livre P. urb: o gerador (relevo, vias). Devolve [{lote, edifs}].
static func ocupar(P: PackedVector2Array, pr: Dictionary, urb, rng: RandomNumberGenerator, id: int) -> Array:
	var res = urb.res
	var raio := func(p: Vector2) -> float:
		var n: float = urb.campos.tecido_antigo(p)
		return lerpf(5.0, 7.2, n)
	var S := poisson(P, raio, rng, 5.0)
	var g := {}
	for i in S.size():
		var c := Vector2i(floori(S[i].x / 8.0), floori(S[i].y / 8.0))
		if not g.has(c): g[c] = []
		g[c].append(i)
	var gr := _grupos(S, g, id)
	var rumo := {}   # grupo -> direção das casas dele
	var out: Array = []
	for i in S.size():
		var s := S[i]
		if rng.randf() < float(pr.vazio): continue
		var cel := G.ret(s, Vector2.RIGHT, 8.5, 8.5)
		var c := Vector2i(floori(s.x / 8.0), floori(s.y / 8.0))
		for y in range(c.y - 3, c.y + 4):
			for x in range(c.x - 3, c.x + 4):
				for j in g.get(Vector2i(x, y), []):
					if j == i or cel.size() < 3: continue
					var d := S[j] - s
					var L := d.length()
					if L > 17.5: continue
					var rec := .02 if gr[i] == gr[j] else VIELA
					cel = G.meio_plano(cel, s + d * .5 - d / L * rec, -d / L)
		if cel.size() < 3: continue
		if not Geometry2D.is_point_in_polygon(s, P): continue
		var rec2: PackedVector2Array = G.maior(Geometry2D.intersect_polygons(cel, P))
		if rec2.size() < 3 or Geo.area(rec2) < 11.0: continue
		var grad: Vector2 = urb.gradiente(s)
		if rad_to_deg(atan(grad.length())) > INCLINA_MAX or not _alcanca(urb, s): continue
		# Direção: a do beco em frente; na encosta, a curva de nível. Uma só por grupo.
		var v: int = res.via_em_frente(s, Vector2.ZERO, 9.0)
		if not rumo.has(gr[i]):
			var u0 := Vector2.RIGHT
			var pt: int = v if v >= 0 else res.via_mais_perto(s)
			if grad.length() > .16: u0 = Vector2(-grad.y, grad.x).normalized()
			elif pt >= 0:
				var pp := Geo.perto(s, res.ctx.vias[pt].pts)
				var k: int = pp[2]
				u0 = ((res.ctx.vias[pt].pts[k + 1] - res.ctx.vias[pt].pts[k]) as Vector2).normalized()
			rumo[gr[i]] = u0.rotated(deg_to_rad(rng.randf_range(-6.0, 6.0)))
		var u: Vector2 = rumo[gr[i]]
		var plantas := _planta(rec2, u, rng)
		if plantas.is_empty(): continue
		var A: PackedVector2Array = plantas[0]
		u = (A[1] - A[0]).normalized()
		var az := G.normal(u)
		var w := A[0].distance_to(A[1])
		var d := A[1].distance_to(A[2])
		var F := A
		for k in range(1, plantas.size()):
			F = G.limpar(G.maior(Geometry2D.merge_polygons(F, G.maior(Geometry2D.offset_polygon(plantas[k], .012, Geometry2D.JOIN_MITER)))), .05)
		if F.size() < 3 or Geo.area(F) < 9.0: continue
		var af := Geo.area(rec2)
		var l := {"poly": Geometry2D.offset_polygon(rec2, .1, Geometry2D.JOIN_MITER)[0], "area": af, "t": u, "n": az, "meio": s, "via": v, "larg": w, "prof": d, "esquina": false}
		var N: float = urb.campos.norm01((urb.campos.ruidos["favela"] as FastNoiseLite).get_noise_2dv(s) * 1.6)
		# Poucos pavimentos, e nunca mais do que a planta sustenta (nada de torre de 3 m de largura).
		var menor := minf(w, d)
		var teto := 1 if menor < 3.0 else (2 if menor < 4.2 else (3 if menor < 6.0 else 4))
		var pav := clampi(1 + int(N * 1.35 + rng.randf() * 1.05), 1, teto)
		var z := float(pav) * float(pr.pd) + (.12 if rng.randf() < .7 else .75)
		var vols: Array = []
		var telha := pav == 1 and rng.randf() < .55 or pav == 2 and rng.randf() < .2
		if pav >= 2 and rng.randf() < .5:   # a laje batida: o último andar cobre só parte da casa
			var m := float(pav - 1) * float(pr.pd) + .12
			vols.append(Tip.vol(A, 0.0, m))
			var corte := rng.randf_range(.5, .78)
			var up: PackedVector2Array
			if rng.randf() < .5: up = G.ret(A[0] + u * w * corte * .5 + az * d * .5, u, w * corte * .5, d * .5)
			else: up = G.ret(A[0] + u * w * .5 + az * d * (1.0 - corte * .5), u, w * .5, d * corte * .5)
			var tampa := rng.randf() < .45   # telha de fibrocimento no puxado de cima
			vols.append(Tip.vol(up, m, m + float(pr.pd), "uma" if tampa else "laje", m + float(pr.pd) + (.5 if tampa else 0.0)))
		elif telha: vols.append(Tip.vol(A, 0.0, z - .1, "uma" if menor < 4.6 or rng.randf() < .5 else "duas", z - .1 + clampf(menor * .16, .4, .95)))
		else: vols.append(Tip.vol(A, 0.0, z))
		for k in range(1, plantas.size()):   # as ampliações: mais baixas, ou da mesma altura
			var pk := clampi(pav - rng.randi() % 2, 1, pav)
			var zk := float(pk) * float(pr.pd) - .15 - .1 * k
			var q: PackedVector2Array = plantas[k]
			if pk == 1 and rng.randf() < .6: vols.append(Tip.vol(q, 0.0, zk - .3, "uma", zk + .15))
			else: vols.append(Tip.vol(q, 0.0, zk))
		out.append({"lote": l, "edifs": [Tip.edif("barraco" if pav == 1 else "casebre", F, vols, pav, pr, l, [0.0, 0.0, 0.0])]})
	return out
