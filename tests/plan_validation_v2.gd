extends SceneTree
## godot --headless --path . --script res://tests/plan_validation_v2.gd   (~30 s)
## Valida a planta v2 (scripts/city/planning/plan_validator.gd), confere a reprodutibilidade (mesma semente,
## mesma planta; outra semente, outra planta).
## Escreve .qa/validacao_v2.txt. Sai com código 1 se alguma verificação (não aviso) falhar.
const Plan = preload("res://scripts/city/city_plan_v2.gd")
const Validador = preload("res://scripts/city/planning/plan_validator.gd")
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

## [pontas soltas, pontas a menos de 25 m de uma fronteira de bairro]
func _pontas(g, bairros: Array) -> Array:
	var polys: Array = bairros.map(func(b): return Geo.poly(b.pts))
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
