extends RefCounted
## Planta V3: a V2 (city_plan_v2.gd, a fonte de verdade geográfica) saneada matematicamente (Etapa 0) sobre a
## topografia preliminar (Etapa 1). A composição dos bairros, os eixos e os marcos são os da V2; o que muda está
## no registro do saneamento (planning/saneamento.gd). Só 2D + altura natural: o 3D sai de scripts/city/mapa3d.
## tests/plan_mestre_v3.gd desenha a planta e o diagnóstico; tests/mapa_v3_bake.gd valida e gera o mapa.
const PlanV2 = preload("res://scripts/city/city_plan_v2.gd")
const Geo = preload("res://scripts/city/planning/geo.gd")
const Topografia = preload("res://scripts/city/planning/topografia.gd")
const Saneamento = preload("res://scripts/city/planning/saneamento.gd")
const Quadras = preload("res://scripts/city/planning/block_generator.gd")
const Validador = preload("res://scripts/city/planning/plan_validator.gd")

const SEMENTE := PlanV2.SEMENTE
const SIZE := PlanV2.SIZE
## Áreas aplanadas da topografia (pista do aeroporto e pátio do porto): altura fixa com borda suave.
const PLANOS := [
	{"pts": [[2700, 610], [2860, 590], [2880, 900], [2690, 905]], "h": 2.4, "borda": 40.0},
	{"pts": [[1960, 130], [2700, 160], [2700, 330], [1960, 320]], "h": 2.2, "borda": 60.0}]

static func geografia(d: Dictionary) -> Dictionary:
	var rural: Dictionary = PlanV2.BAIRROS.filter(func(b): return b.id == "rural")[0]
	var planos: Array = []
	for pl in PLANOS:
		var poly := Geo.poly(pl.pts)
		planos.append({"poly": poly, "anel": poly + PackedVector2Array([poly[0]]), "h": pl.h, "borda": pl.borda})
	return {"ilha": d.ilha, "continentes": PlanV2.CONTINENTE.map(func(c): return Geo.suave(c, true, 12.0)), "serra": d.serra,
		"morro": d.morros[0], "pao": d.morros[1], "lagoa": d.lagoa, "praias": PlanV2.PRAIAS.map(func(p): return Geo.suave(p)),
		"rural": Geo.poly(rural.pts), "favela": d.favela, "planos": planos}

static func gerar(semente := SEMENTE) -> Dictionary:
	var t := Time.get_ticks_msec()
	var d: Dictionary = PlanV2.gerar(semente)
	d["tempos"]["v2_total"] = Time.get_ticks_msec() - t
	d["marcos"] = PlanV2.MARCOS
	# Etapa 1: topografia preliminar.
	t = Time.get_ticks_msec()
	var topo := Topografia.new(SIZE, semente)
	topo.construir(geografia(d))
	d["topo"] = topo
	d.tempos["topografia"] = Time.get_ticks_msec() - t
	# Etapa 0: saneamento (a estrada da serra já sobre o relevo).
	t = Time.get_ticks_msec()
	var antes := Validador.validar(d)
	var san := Saneamento.new(d, topo)
	var rel := san.executar()
	d["saneamento"] = rel
	d.tempos["saneamento"] = Time.get_ticks_msec() - t
	# Quadras da planta (2D) sobre a rede saneada.
	t = Time.get_ticks_msec()
	var bl := Quadras.gerar(d.grafo, d.limites, d.proibidos, d.ilha_in, d.terreno, d.campo)
	d.quadras = bl.quadras
	d.faces = bl.faces
	d.descartes = bl.descartadas
	d.tempos["quadras_v3"] = Time.get_ticks_msec() - t
	d["validacao_v2"] = antes
	d["versao"] = "V3"
	return d
