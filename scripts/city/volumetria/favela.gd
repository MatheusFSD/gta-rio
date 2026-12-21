extends RefCounted
## Favela: regras próprias, sem malha de lotes.
##  1. Poisson Disk Sampling (Bridson): sementes com distância mínima r(p), menor junto aos becos e onde a densidade é
##     maior: distancia(p_i, p_j) >= min(r_i, r_j).
##  2. Voronoi por meios-planos: a célula de cada semente é o casco cortado pelas mediatrizes com as vizinhas
##     (V_i = {p | d(p, s_i) <= d(p, s_j)}) e pelos limites da área livre (os becos já saíram dela).
##  3. Passagens: a mediatriz de alguns pares recua dos dois lados (viela de ~1,2 m); as outras casas são geminadas.
##  4. A casa: um retângulo na direção do beco mais próximo (ou da curva de nível, na encosta), um pouco maior que o
##     inscrito, cortado pela célula: ocupa 80 a 95% dela e sai irregular sem invadir a vizinha.
##  5. Encosta: só onde a inclinação atan(|∇h|) deixa; cada casa pisa no próprio patamar (altura_terraco), nunca
##     flutua nem afunda, porque o volume desce até abaixo do ponto mais baixo do terreno sob ela.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Tip = preload("res://scripts/city/volumetria/tipologias.gd")
const VIELA := .62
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

## Gera as casas de uma área livre P. urb: o gerador (relevo, vias). Devolve [{lote, edifs}].
static func ocupar(P: PackedVector2Array, pr: Dictionary, urb, rng: RandomNumberGenerator, id: int) -> Array:
	var res = urb.res
	var raio := func(p: Vector2) -> float:
		var n: float = urb.campos.tecido_antigo(p)
		return lerpf(4.3, 6.6, n)
	var S := poisson(P, raio, rng, 4.3)
	var g := {}
	for i in S.size():
		var c := Vector2i(floori(S[i].x / 8.0), floori(S[i].y / 8.0))
		if not g.has(c): g[c] = []
		g[c].append(i)
	var out: Array = []
	for i in S.size():
		var s := S[i]
		if rng.randf() < float(pr.vazio): continue
		var cel := G.ret(s, Vector2.RIGHT, 7.5, 7.5)
		var c := Vector2i(floori(s.x / 8.0), floori(s.y / 8.0))
		for y in range(c.y - 2, c.y + 3):
			for x in range(c.x - 2, c.x + 3):
				for j in g.get(Vector2i(x, y), []):
					if j == i or cel.size() < 3: continue
					var d := S[j] - s
					var L := d.length()
					if L > 15.5: continue
					# A mesma decisão dos dois lados (semente simétrica do par): viela ou parede com parede.
					var h := G.semente(mini(i, j), maxi(i, j), id) % 1000
					var rec := VIELA if h < 330 else .02
					cel = G.meio_plano(cel, s + d * .5 - d / L * rec, -d / L)
		if cel.size() < 3: continue
		if not Geometry2D.is_point_in_polygon(s, P): continue
		var rec2: PackedVector2Array = G.maior(Geometry2D.intersect_polygons(cel, P))
		if rec2.size() < 3 or Geo.area(rec2) < 11.0: continue
		var grad: Vector2 = urb.gradiente(s)
		if rad_to_deg(atan(grad.length())) > INCLINA_MAX or not _alcanca(urb, s): continue
		# Direção: a do beco em frente; na encosta, a curva de nível.
		var u := Vector2.RIGHT
		var v: int = res.via_em_frente(s, Vector2.ZERO, 9.0)
		if grad.length() > .16: u = Vector2(-grad.y, grad.x).normalized()
		elif v >= 0:
			var pp := Geo.perto(s, res.ctx.vias[v].pts)
			var k: int = pp[2]
			u = ((res.ctx.vias[v].pts[k + 1] - res.ctx.vias[v].pts[k]) as Vector2).normalized()
		u = u.rotated(deg_to_rad(rng.randf_range(-13.0, 13.0)))
		var r := G.melhor_inscrito(rec2, u, .5)
		if r.is_empty() or float(r.u1) - float(r.u0) < 2.6 or float(r.v1) - float(r.v0) < 2.6: continue
		var az := G.normal(u)
		var folga := rng.randf_range(.5, 1.5)
		var caixa := G.ret(u * ((float(r.u0) + float(r.u1)) * .5) + az * ((float(r.v0) + float(r.v1)) * .5), u, (float(r.u1) - float(r.u0)) * .5 + folga, (float(r.v1) - float(r.v0)) * .5 + folga)
		var F: PackedVector2Array = G.limpar(G.maior(Geometry2D.intersect_polygons(caixa, rec2)), .12)
		if F.size() < 3 or Geo.area(F) < 10.0: continue
		var af := Geo.area(rec2)
		var l := {"poly": rec2, "area": af, "t": u, "n": az, "meio": s, "via": v, "larg": float(r.u1) - float(r.u0), "prof": float(r.v1) - float(r.v0), "esquina": false}
		var N: float = urb.campos.norm01((urb.campos.ruidos["favela"] as FastNoiseLite).get_noise_2dv(s) * 1.6)
		var pav := clampi(1 + int(N * 2.2 + rng.randf() * 1.25), 1, 4)
		var z := float(pav) * float(pr.pd) + (.35 if rng.randf() < .7 else .9)
		var vols: Array = []
		if pav >= 2 and rng.randf() < .62:   # a laje batida: o último andar cobre só parte
			var m := float(pav - 1) * float(pr.pd) + .3
			vols.append(Tip.vol(F, 0.0, m))
			var ex := G.extensao(F, u, az)
			var corte := rng.randf_range(.5, .8)
			var up: PackedVector2Array
			if rng.randf() < .5: up = G.meio_plano(F, u * (ex.position.x + ex.size.x * corte), -u)
			else: up = G.meio_plano(F, az * (ex.position.y + ex.size.y * (1.0 - corte)), az)
			if up.size() >= 3 and Geo.area(up) > 6.0: vols.append(Tip.vol(up, m, z))
		else: vols.append(Tip.vol(F, 0.0, z))
		if rng.randf() < .3:   # caixa-d'água na laje
			var topo: Dictionary = vols[-1]
			var cc := Geo.ponto_interno(topo.p)
			var cx := G.ret(cc, u, .6, .6)
			if G.fora(cx, topo.p) < .01: vols.append(Tip.vol(cx, float(topo.z1), float(topo.z1) + 1.2))
		out.append({"lote": l, "edifs": [Tip.edif("barraco" if pav == 1 else "casebre", F, vols, pav, pr, l, [0.0, 0.0, 0.0])]})
	return out
