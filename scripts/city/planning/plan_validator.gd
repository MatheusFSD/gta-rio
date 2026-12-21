extends RefCounted
## Validação automática da planta v2. validar(dados) devolve {checks: [{nome, ok, aviso, detalhe}],
## problemas: [{p | pts, tipo, msg}]}; os problemas são o que a planta de diagnóstico pinta de vermelho.
## A reprodutibilidade (duas gerações com a mesma semente) fica no teste, que chama assinatura().
const Geo = preload("geo.gd")
const T = preload("terrain.gd")
const PlanV2 = preload("res://scripts/city/city_plan_v2.gd")
## Área da ilha de referência (a costa original, medida uma vez): a planta não pode mexer na geografia.
const AREA_ILHA_REF := 3827062.0

## Uma impressão digital da planta: vértices, arestas e quadras.
static func assinatura(d: Dictionary) -> int:
	var buf := PackedFloat64Array()
	for p in d.grafo.nos:
		buf.append(snappedf(p.x, .001))
		buf.append(snappedf(p.y, .001))
	for e in d.grafo.arestas:
		buf.append(e.a)
		buf.append(e.b)
		buf.append(snappedf(e.comp, .001))
	for q in d.quadras: buf.append(snappedf(q.area, .01))
	return hash(buf)

static func validar(d: Dictionary) -> Dictionary:
	var checks: Array = []
	var probs: Array = []
	var g = d.grafo
	var terr = d.terreno
	var campo = d.campo
	var add := func(nome: String, ok: bool, detalhe: String, aviso := false) -> void:
		checks.append({"nome": nome, "ok": ok, "aviso": aviso and not ok, "detalhe": detalhe})
	# 1. Conectividade global (BFS por componentes).
	var comp: Dictionary = g.componentes()
	var metros: Array = comp.metros
	var total := 0.0
	for m: float in metros: total += m
	var pr: float = metros[comp.principal] / maxf(total, 1.0)
	var cp: PackedInt32Array = comp.comp
	for ei in g.arestas.size():
		var e: Dictionary = g.arestas[ei]
		if cp[e.a] != comp.principal: probs.append({"pts": e.pts, "tipo": "desconectada", "msg": "componente solto"})
	add.call("CONECTIVIDADE GLOBAL", metros.size() == 1, "%d componente(s), %.1f%% da rede no principal (%d m)" % [metros.size(), pr * 100.0, int(total)])
	# 2. Acesso a todos os bairros habitados.
	var sem: Array = []
	for t in d.territorios:
		if t.polys.is_empty(): continue
		var tem := false
		for e in g.arestas:
			if cp[e.a] != comp.principal: continue
			var mid: Vector2 = (e.pts as PackedVector2Array)[(e.pts as PackedVector2Array).size() / 2]
			for p: PackedVector2Array in t.polys:
				if Geometry2D.is_point_in_polygon(mid, p):
					tem = true
					break
			if tem: break
		if not tem:
			sem.append(t.id)
			probs.append({"p": t.label, "tipo": "acesso", "msg": "bairro sem via"})
	add.call("ACESSO AOS BAIRROS", sem.is_empty(), "%d/%d bairros ligados a rede principal%s" % [d.territorios.size() - sem.size(), d.territorios.size(), (" (faltam " + ", ".join(sem) + ")") if not sem.is_empty() else ""])
	# 3. Continuidade das vias principais: cada uma é um caminho só, sem quebra nem quina, e só termina em outra via.
	var quebradas: Array = []
	var quinas := 0
	var pontas_ruins := 0
	for via in PlanV2.VIAS:
		if not via.cat in ["expressa", "arterial", "estrada", "ponte", "tunel"]: continue
		var ids: Array = []
		for ei in g.arestas.size():
			if g.arestas[ei].via == via.id: ids.append(ei)
		if ids.is_empty():
			quebradas.append(via.id)
			continue
		var nos_via := {}
		for ei in ids:
			var e: Dictionary = g.arestas[ei]
			nos_via[e.a] = nos_via.get(e.a, []) + [ei]
			nos_via[e.b] = nos_via.get(e.b, []) + [ei]
		# componentes dentro da via
		var visto := {}
		var partes := 0
		for n0 in nos_via:
			if visto.has(n0): continue
			partes += 1
			var pilha := [n0]
			visto[n0] = true
			while not pilha.is_empty():
				var n: int = pilha.pop_back()
				for ei: int in nos_via[n]:
					var o: int = g.outro(g.arestas[ei], n)
					if not visto.has(o):
						visto[o] = true
						pilha.append(o)
		if partes > 1:
			quebradas.append(via.id)
			for ei in ids: probs.append({"pts": g.arestas[ei].pts, "tipo": "via_quebrada", "msg": via.id})
		var ref: float = Geo.comprimento(d.vias_pts[via.id])
		var soma := 0.0
		for ei in ids: soma += g.arestas[ei].comp
		if soma < ref * .9 and not quebradas.has(via.id): quebradas.append(via.id)
		for n in nos_via:
			var lst: Array = nos_via[n]
			if lst.size() == 2:
				var a: Vector2 = g.saida(lst[0], n)
				var b: Vector2 = g.saida(lst[1], n)
				if Geo.angulo(a, -b) > 35.0:
					quinas += 1
					probs.append({"p": g.nos[n], "tipo": "quina", "msg": via.id})
			elif lst.size() == 1 and g.grau(n) == 1 and not via.get("fim_ok", false) and not via.get("fechada", false):
				pontas_ruins += 1
				probs.append({"p": g.nos[n], "tipo": "via_interrompida", "msg": via.id})
	add.call("CONTINUIDADE DAS AVENIDAS", quebradas.is_empty() and quinas == 0 and pontas_ruins == 0,
		"%d quebrada(s)%s, %d quina(s) > 35 graus, %d terminando no nada" % [quebradas.size(), (" (" + ", ".join(quebradas) + ")") if not quebradas.is_empty() else "", quinas, pontas_ruins])
	# 4. Interseções registradas no grafo (mesmo nível, cruzando sem vértice).
	var nao_reg := _cruzamentos_sem_no(g)
	for p in nao_reg: probs.append({"p": p, "tipo": "intersecao", "msg": "cruzamento sem vertice"})
	add.call("INTERSECOES NO GRAFO", nao_reg.is_empty(), "%d cruzamento(s) de mesmo nivel sem vertice; %d passagens em desnivel (viadutos, tuneis, pontes)" % [nao_reg.size(), g.passagens.size()])
	# 5. Ruas desconectadas involuntariamente (pontas soltas fora de favela, periferia, rural).
	var soltas := 0
	var intenc := 0
	for n in g.nos.size():
		if g.grau(n) != 1: continue
		var e: Dictionary = g.arestas[g.adj[n][0]]
		if e.intencional or e.fim_ok or campo.val("beco", g.nos[n]) > .5 or _junto_a_obstaculo(terr, g.nos[n], -g.saida(g.adj[n][0], n)):
			intenc += 1
			continue
		soltas += 1
		probs.append({"p": g.nos[n], "tipo": "ponta_solta", "msg": e.cat})
	add.call("PONTAS SOLTAS INVOLUNTARIAS", soltas <= 12, "%d involuntaria(s) (tolerancia 12); %d sem saida intencionais (favela, periferia, rural, pe de morro, beira-mar)" % [soltas, intenc], true)
	# 6. Sobreposição de ruas.
	var sob: Array = g.sobreposicoes()
	var sob_cat := {}
	for par in sob:
		var k: String = g.arestas[par[0]].cat + "/" + g.arestas[par[1]].cat + ":" + g.arestas[par[0]].via + "/" + g.arestas[par[1]].via
		sob_cat[k] = sob_cat.get(k, 0) + 1
		probs.append({"pts": g.arestas[par[0]].pts, "tipo": "sobreposicao", "msg": k})
	if not sob_cat.is_empty(): print("sobreposicoes por categoria: ", sob_cat)
	add.call("SOBREPOSICAO DE RUAS", sob.is_empty(), "%d trecho(s) correndo por cima de outro" % sob.size())
	# 7. Quadras inválidas ou sobrepostas.
	var invalidas := 0
	var sobre := 0
	var qg := {}
	for i in d.quadras.size():
		var q: PackedVector2Array = d.quadras[i].pts
		if Geometry2D.triangulate_polygon(q).is_empty():
			invalidas += 1
			probs.append({"p": d.quadras[i].centro, "tipo": "quadra_invalida", "msg": ""})
		var box := Geo.caixa(q)
		for y in range(floori(box.position.y / 80.0), floori(box.end.y / 80.0) + 1):
			for x in range(floori(box.position.x / 80.0), floori(box.end.x / 80.0) + 1):
				var key := x + 4096 * y
				if not qg.has(key): qg[key] = []
				qg[key].append(i)
	var pares := {}
	for key in qg:
		var lst: Array = qg[key]
		for a in lst.size():
			for b in range(a + 1, lst.size()):
				var i: int = lst[a]
				var j: int = lst[b]
				var pk := mini(i, j) * 100000 + maxi(i, j)
				if pares.has(pk): continue
				pares[pk] = true
				if not Geo.caixa(d.quadras[i].pts).intersects(Geo.caixa(d.quadras[j].pts)): continue
				var ar := 0.0
				for x in Geometry2D.intersect_polygons(d.quadras[i].pts, d.quadras[j].pts): ar += Geo.area(x)
				if ar > 2.0:
					sobre += 1
					probs.append({"p": d.quadras[i].centro, "tipo": "quadra_sobreposta", "msg": ""})
	add.call("QUADRAS VALIDAS", invalidas == 0 and sobre == 0, "%d quadras; %d invalida(s), %d sobreposta(s); descartadas: %s" % [d.quadras.size(), invalidas, sobre, str(d.descartes)])
	# 8-9. Invasão de água e de áreas proibidas.
	var agua := 0
	var proib := 0
	var bocas: Array = []   # bocas de túnel: a rampa de acesso e as ruas em volta entram no pé do morro
	for e in g.arestas:
		if e.cat == "tunel":
			bocas.append(g.nos[e.a])
			bocas.append(g.nos[e.b])
	for e in g.arestas:
		if e.nivel != 0 or e.cat == "ponte": continue
		var pode_relevo: bool = e.cat in ["estrada", "terra"]
		var ruim_a := false
		var ruim_p := false
		var onde := Vector2.ZERO
		for p in Geo.reamostrar(e.pts, 4.0):
			var c: int = terr.classe(p)
			if c == T.AGUA or c == T.LAGOA:
				ruim_a = true
				onde = p
			elif (c == T.SERRA or c == T.MORRO) and not pode_relevo and bocas.all(func(b): return p.distance_to(b) > 45.0):
				ruim_p = true
				onde = p
			elif c == T.PRAIA or c == T.PISTA:
				ruim_p = true
				onde = p
		if ruim_a:
			agua += 1
			probs.append({"pts": e.pts, "tipo": "agua", "msg": e.cat})
		elif ruim_p:
			proib += 1
			probs.append({"pts": e.pts, "tipo": "proibida", "msg": e.cat})
	add.call("SEM INVASAO DE AGUA", agua == 0, "%d trecho(s) de chao sobre agua ou lagoa (pontes excluidas)" % agua)
	add.call("SEM INVASAO DE AREA PROIBIDA", proib == 0, "%d trecho(s) sobre relevo, praia ou pista sem estrada/tunel" % proib)
	# 10. Afastamentos mínimos: cruzamentos colados e ângulos agudos.
	var colados := 0
	var agudos := 0
	for e in g.arestas:
		if e.comp < 7.0 and g.grau(e.a) >= 3 and g.grau(e.b) >= 3 and e.nivel == 0:
			colados += 1
			probs.append({"p": g.nos[e.a], "tipo": "cruzamento_colado", "msg": ""})
	for n in g.nos.size():
		var lst: Array = g.adj[n]
		if lst.size() < 3: continue
		var dirs: Array = lst.map(func(ei): return g.saida(ei, n))
		for a in dirs.size():
			for b in range(a + 1, dirs.size()):
				if Geo.angulo(dirs[a], dirs[b]) < 22.0 and g.arestas[lst[a]].nivel == g.arestas[lst[b]].nivel:
					agudos += 1
					probs.append({"p": g.nos[n], "tipo": "angulo_agudo", "msg": ""})
	add.call("AFASTAMENTO MINIMO", colados == 0 and agudos <= 10, "%d cruzamento(s) a menos de 7 m; %d encontro(s) com angulo < 22 graus (tolerancia 10)" % [colados, agudos], true)
	# 11. Geografia preservada (a costa da referência; serra, lagoa e trem presentes; marcos em terra e servidos).
	var ilha1 := AREA_ILHA_REF
	var ilha2 := Geo.area(d.ilha)
	var geo_ok := absf(ilha1 - ilha2) / ilha1 < .01 and not PlanV2.SERRA.is_empty() and not PlanV2.LAGOA.is_empty() and not PlanV2.TREM.is_empty()
	var marcos_ruins: Array = []
	for m in PlanV2.MARCOS:
		var p := Geo.v(m.p)
		var perto := INF
		for e in g.arestas:
			if e.nivel != 0: continue
			perto = minf(perto, Geo.perto(p, e.pts)[0])
		if terr.classe(p) == T.AGUA or perto > 150.0:
			marcos_ruins.append(m.nome)
			probs.append({"p": p, "tipo": "marco", "msg": m.nome})
	var pontes := 0
	for e in g.arestas:
		if e.cat == "ponte": pontes += 1
	add.call("GEOGRAFIA PRESERVADA", geo_ok and marcos_ruins.is_empty() and pontes >= 2,
		"ilha %.0f m2 (referencia %.0f), serra/lagoa/trem presentes, %d ponte(s), marcos sem acesso: %d" % [ilha2, ilha1, pontes, marcos_ruins.size()])
	return {"checks": checks, "problemas": probs}

## A rua acaba porque à frente (até 20 m) há morro, mar, lagoa, praia ou trem: sem saída natural.
static func _junto_a_obstaculo(terr, p: Vector2, d: Vector2) -> bool:
	for k in range(1, 6):
		var q := p + d * 4.0 * k
		if terr.classe(q) != T.TERRA or terr.barreira(q) != 0: return true
	return false

static func _cruzamentos_sem_no(g) -> Array:
	var segs: Array = []
	var grid := {}
	for ei in g.arestas.size():
		var e: Dictionary = g.arestas[ei]
		var pts: PackedVector2Array = e.pts
		for k in pts.size() - 1:
			var si := segs.size()
			segs.append([ei, k])
			var a := pts[k]
			var b := pts[k + 1]
			for y in range(floori(minf(a.y, b.y) / 30.0), floori(maxf(a.y, b.y) / 30.0) + 1):
				for x in range(floori(minf(a.x, b.x) / 30.0), floori(maxf(a.x, b.x) / 30.0) + 1):
					var key := x + 4096 * y
					if not grid.has(key): grid[key] = []
					grid[key].append(si)
	var out: Array = []
	var vistos := {}
	for key in grid:
		var lst: Array = grid[key]
		for a in lst.size():
			for b in range(a + 1, lst.size()):
				var s1: Array = segs[lst[a]]
				var s2: Array = segs[lst[b]]
				if s1[0] == s2[0]: continue
				var pk: int = mini(lst[a], lst[b]) * 4194304 + maxi(lst[a], lst[b])
				if vistos.has(pk): continue
				vistos[pk] = true
				var e1: Dictionary = g.arestas[s1[0]]
				var e2: Dictionary = g.arestas[s2[0]]
				if not g.divide(e1, e2): continue
				var p1: PackedVector2Array = e1.pts
				var p2: PackedVector2Array = e2.pts
				var x = Geometry2D.segment_intersects_segment(p1[s1[1]], p1[s1[1] + 1], p2[s2[1]], p2[s2[1] + 1])
				if x == null: continue
				var perto_no := false
				for n in [e1.a, e1.b, e2.a, e2.b]:
					if (x as Vector2).distance_to(g.nos[n]) < 1.5: perto_no = true
				if not perto_no: out.append(x)
	return out

static func imprimir(rel: Dictionary) -> void:
	print("---- validacao da planta v2 ----")
	for c in rel.checks:
		print(("[OK]    " if c.ok else ("[AVISO] " if c.aviso else "[FALHA] ")) + String(c.nome) + ": " + String(c.detalhe))
	var por_tipo := {}
	for p in rel.problemas: por_tipo[p.tipo] = por_tipo.get(p.tipo, 0) + 1
	print("problemas marcados: ", por_tipo)
	if OS.get_environment("GTA_DEBUG") != "":
		for p in rel.problemas:
			var onde: Vector2 = p.p if p.has("p") else (p.pts as PackedVector2Array)[0]
			print("  ", p.tipo, " ", onde.round(), " ", p.msg)
