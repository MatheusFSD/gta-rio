extends SceneTree
## godot --headless --path . --script res://tests/plan_validation_v2.gd   (~30 s)
## Valida a planta v2 (scripts/city/planning/plan_validator.gd), confere a reprodutibilidade (mesma semente,
## mesma planta; outra semente, outra planta) e mede a rede da v1 com as mesmas régua para comparar.
## Escreve .qa/validacao_v2.txt. Sai com código 1 se alguma verificação (não aviso) falhar.
const Plan = preload("res://scripts/city/city_plan_v2.gd")
const PlanV1 = preload("res://scripts/city/city_plan.gd")
const Validador = preload("res://scripts/city/planning/plan_validator.gd")
const Grafo = preload("res://scripts/city/planning/road_graph.gd")
const Geo = preload("res://scripts/city/planning/geo.gd")

var saida: Array = []

func _p(s: String) -> void:
	print(s)
	saida.append(s)

func _initialize() -> void:
	var t := Time.get_ticks_msec()
	var a := Plan.gerar(Plan.SEMENTE)
	_p("planta v2 gerada em %d ms %s" % [Time.get_ticks_msec() - t, str(a.tempos)])
	var rel := Validador.validar(a)
	for c in rel.checks:
		_p(("[OK]    " if c.ok else ("[AVISO] " if c.aviso else "[FALHA] ")) + String(c.nome) + ": " + String(c.detalhe))
	# Reprodutibilidade.
	var b := Plan.gerar(Plan.SEMENTE)
	var c2 := Plan.gerar(Plan.SEMENTE + 1)
	var sa := Validador.assinatura(a)
	var sb := Validador.assinatura(b)
	var sc := Validador.assinatura(c2)
	var repro := sa == sb and sa != sc
	_p(("[OK]    " if repro else "[FALHA] ") + "REPRODUTIBILIDADE: semente %d duas vezes -> %s; semente %d -> %s" % [Plan.SEMENTE,
		"identica" if sa == sb else "DIFERENTE", Plan.SEMENTE + 1, "outra planta" if sa != sc else "MESMA (o acaso nao entra)"])
	# Números da rede.
	var g = a.grafo
	var por_cat := {}
	for e in g.arestas: por_cat[e.cat] = por_cat.get(e.cat, 0.0) + e.comp
	var cruz := 0
	var t3 := 0
	var pontas := 0
	for n in g.nos.size():
		var k: int = g.grau(n)
		if k >= 4: cruz += 1
		elif k == 3: t3 += 1
		elif k == 1: pontas += 1
	_p("rede v2: %d vertices, %d arestas, %d m; cruzamentos em X: %d, em T: %d, pontas: %d; quadras: %d" % [g.nos.size(), g.arestas.size(),
		int(_soma(por_cat)), cruz, t3, pontas, a.quadras.size()])
	var cats := []
	for k in por_cat: cats.append("%s %d m" % [k, int(por_cat[k])])
	_p("  por categoria: " + ", ".join(cats))
	var pf := _pontas(g, Plan.BAIRROS)
	_p("  pontas soltas junto a fronteira de bairro (25 m): %d de %d (a maioria intencional: favela, periferia, pe de morro)" % [pf[1], pf[0]])
	_p("  reparos do grafo: " + str(a.reparo))
	_p("  travessias do trem/Av. Brasil: %d (viadutos e passagens de nivel)" % a.travessias.size())
	_v1()
	var falhou := not repro
	for c in rel.checks:
		if not c.ok and not c.aviso: falhou = true
	var f := FileAccess.open("res://.qa/validacao_v2.txt", FileAccess.WRITE)
	f.store_string("\n".join(saida) + "\n")
	f.close()
	_p("relatorio em .qa/validacao_v2.txt")
	quit(1 if falhou else 0)

func _soma(d: Dictionary) -> float:
	var s := 0.0
	for k in d: s += d[k]
	return s

## A v1 medida com a mesma régua: as ruas locais de cada bairro + as vias, num grafo só.
func _v1() -> void:
	var ilha := PlanV1.smooth(PlanV1.ILHA, true)
	var linhas: Array = []
	for r in PlanV1.malha(ilha).ruas: linhas.append({"pts": r.pts, "cat": "local", "larg": r.larg, "via": r.id})
	for v in PlanV1.VIAS:
		var cat: String = v.tipo
		if cat == "terra": cat = "terra"
		linhas.append({"pts": PlanV1.smooth(v.pts), "cat": cat, "larg": PlanV1.LARGURA[v.tipo], "nivel": 1 if v.tipo == "ponte" else (-1 if v.tipo == "tunel" else 0), "snap": 3.0})
	var g := Grafo.new()
	g.construir(linhas)
	var comp: Dictionary = g.componentes()
	var pf := _pontas(g, PlanV1.BAIRROS)
	var pontas: int = pf[0]
	var na_fronteira: int = pf[1]
	var sobre: Array = g.sobreposicoes()
	_p("rede v1 (mesma regua): %d componente(s), %.1f%% no principal; %d pontas soltas (%d junto a fronteira de bairro); %d sobreposicoes; %d m" % [
		comp.metros.size(), 100.0 * comp.metros[comp.principal] / maxf(1.0, _soma_arr(comp.metros)), pontas, na_fronteira, sobre.size(), int(_soma_arr(comp.metros))])

## [pontas soltas, pontas a menos de 25 m de uma fronteira de bairro]
func _pontas(g, bairros: Array) -> Array:
	var polys: Array = bairros.map(func(b): return PlanV1.poly(b.pts))
	var pontas := 0
	var na_fronteira := 0
	for n in g.nos.size():
		if g.grau(n) != 1: continue
		pontas += 1
		var p: Vector2 = g.nos[n]
		for pl: PackedVector2Array in polys:
			var dentro := Geometry2D.is_point_in_polygon(p, pl)
			var cruza := false
			for d in [Vector2(25, 0), Vector2(-25, 0), Vector2(0, 25), Vector2(0, -25)]:
				if Geometry2D.is_point_in_polygon(p + d, pl) != dentro: cruza = true
			if cruza:
				na_fronteira += 1
				break
	return [pontas, na_fronteira]

func _soma_arr(a: Array) -> float:
	var s := 0.0
	for x: float in a: s += x
	return s
