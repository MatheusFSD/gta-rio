extends RefCounted
## O que a volumetria precisa saber da infraestrutura, só em dados (dicionários e arrays): nada de objeto da rede
## nem do terreno. É gravado pelo bake do mapa (assets/mapa_v3/contexto.dat), e a volumetria é gerada a partir dele
## sem refazer a planta, a rede e o terreno (~45 s).
##   vias: o eixo REAL do 3D (com as concordâncias), a meia largura do asfalto, a largura até o fim da calçada
##   juncoes: o contorno do cruzamento já com a calçada; tuneis: a boca de cada portal
##   hf: a altura final do terreno (grade de 4 m); quadras, bairros, relevo, água, trilho e marcos da planta
const Geo = preload("res://scripts/city/planning/geo.gd")
const PlanV2 = preload("res://scripts/city/city_plan_v2.gd")

static func extrair(d: Dictionary, rede, ter, inicio: Vector2, plataformas: Array) -> Dictionary:
	var vias: Array = []
	var bocas: Array = []
	for T in rede.trechos:
		var pts := PackedVector2Array()
		var s := 0.0
		while s < T.L:
			pts.append(T.eixo.pos(s))
			s += 2.0
		pts.append(T.eixo.pos(T.L))
		var elev: Array = []
		var tunel: Array = []
		for f in T.estruturas:
			if f.tipo == "tunel":
				tunel.append(Vector2(f.a, f.b))
				for b in [[f.a, 1.0], [f.b, -1.0]]:
					bocas.append({"p": T.eixo.pos(b[0]), "t": T.eixo.tang(b[0]) * float(b[1]), "ext": float(T.sec.meia) + float(T.sec.calcada)})
			else: elev.append(Vector2(f.a, f.b))
		vias.append({"id": T.id, "cat": T.cat, "nome": T.nome, "via": T.via, "pts": Geo.rdp(pts, .04), "L": float(T.L), "meia": float(T.sec.meia),
			"ext": float(T.sec.meia) + float(T.sec.calcada), "elevado": elev, "tunel": tunel, "sup": T.cat != "ponte"})
	var juncoes: Array = []
	for J in rede.juncoes:
		var poly: PackedVector2Array = J.poly
		if poly.size() < 3: continue
		if Geometry2D.is_polygon_clockwise(poly):
			poly = poly.duplicate()
			poly.reverse()
		var sw := 0.0
		for b in J.bracos: sw = maxf(sw, float(b.sw))
		juncoes.append({"p": J.p, "sw": sw, "poly": Geo.maior(Geometry2D.offset_polygon(poly, sw + .05, Geometry2D.JOIN_ROUND)), "cat": J.cat_max, "n": J.bracos.size()})
	var trem := PackedVector2Array()
	if not rede.ferrovia.is_empty():
		var s := 0.0
		while s < rede.ferrovia.L:
			trem.append(rede.ferrovia.eixo.pos(s))
			s += 4.0
		trem.append(rede.ferrovia.eixo.pos(rede.ferrovia.L))
	return {"size": ter.topo.size, "cel": 4.0, "nx": ter.nx, "nz": ter.nz, "hf": ter.hf, "sdf_costa": ter.topo.sdf_costa, "sdf_lagoa": ter.topo.sdf_lagoa,
		"relevo": ter.topo.relevo, "praia": ter.topo.praia, "vias": vias, "bocas": bocas, "juncoes": juncoes, "trem": Geo.rdp(trem, .05),
		"quadras": d.quadras.map(func(q): return {"pts": q.pts, "bairro": q.bairro, "area": q.area}), "territorios": d.territorios.map(func(t): return {"id": t.id, "nome": t.nome, "polys": t.polys}),
		"ilha": d.ilha, "serra": d.serra, "morros": d.morros, "favela": d.favela, "lagoa": d.lagoa, "praias": d.praias, "pista": d.pista,
		"largos": d.largos, "estacoes": PlanV2.ESTACOES.map(func(e): return Vector2(e.p[0], e.p[1])),
		"marcos": PlanV2.MARCOS.map(func(m): return {"nome": m.nome, "p": Vector2(m.p[0], m.p[1])}), "nucleos": PlanV2.NUCLEOS.map(func(n): return {"p": Vector2(n.p[0], n.p[1]), "r": n.r}),
		"inicio": inicio, "plataformas": plataformas}
