extends RefCounted
## Quadras da planta v2, extraídas DEPOIS da rede validada:
##  1. grafo de faces = arestas de chão do grafo viário + limites físicos (costa, pé do relevo, lagoa, trem,
##     praias, pista), com as pontas soltas que morrem num limite estendidas até ele;
##  2. poda das pontas (2-núcleo) e percurso das faces pela ordem angular das arestas em cada vértice;
##  3. cada face (interior) menos o asfalto (faixa de meia largura de cada via em volta), menos o que é
##     proibido (relevo, lagoa, praia, pista, trem, largos), dentro da ilha; furos viram fendas;
##  4. sobra só o que tem área e largura de quadra. Quadra pode ser trapézio, triângulo, curva: o que o
##     traçado der.
const Geo = preload("geo.gd")
const Grafo = preload("road_graph.gd")

const AREA_MIN := 150.0
const LARGURA_MIN := 5.0

## Devolve {"quadras": [{pts, area, bairro}], "faces": n, "descartadas": {...}}.
static func gerar(grafo, limites: Array, proibidos: Array, ilha: PackedVector2Array, terr, campo) -> Dictionary:
	var linhas: Array = []
	var corredores: Array = []
	for e in grafo.arestas:
		if e.nivel != 0 or e.cat == "ponte" or e.cat == "tunel": continue
		linhas.append({"pts": e.pts, "cat": "rua", "nivel": 0, "snap": 1.0})
		for p in Geo.faixa(e.pts, float(e.larg) * .5, true): corredores.append(p)
	# Pontas soltas: até 24 m adiante, se der num limite, a quadra fecha nele.
	var lim_segs: Array = []
	for lim: PackedVector2Array in limites:
		for k in lim.size() - 1: lim_segs.append([lim[k], lim[k + 1]])
	var lg := _grade(lim_segs)
	for n in grafo.nos.size():
		if grafo.grau(n) != 1: continue
		var ei: int = grafo.adj[n][0]
		if grafo.arestas[ei].nivel != 0: continue
		var p: Vector2 = grafo.nos[n]
		var d: Vector2 = -grafo.saida(ei, n)
		var b := p + d * 24.0
		var best := INF
		var bx := Vector2.ZERO
		for si in _perto(lg, (p + b) * .5, 14.0):
			var x = Geometry2D.segment_intersects_segment(p, b, lim_segs[si][0], lim_segs[si][1])
			if x != null and p.distance_to(x) < best:
				best = p.distance_to(x)
				bx = x
		if best < INF: linhas.append({"pts": PackedVector2Array([p, bx]), "cat": "rua", "nivel": 0, "snap": 1.0})
	for lim in limites: linhas.append({"pts": lim, "cat": "limite", "nivel": 0, "snap": 1.0})
	var fg := Grafo.new()
	fg.construir(linhas)
	var faces := _faces(fg)
	# Recortes.
	var cg := _grade_polys(corredores)
	var pg := _grade_polys(proibidos)
	var quadras: Array = []
	var desc := {"pequenas": 0, "estreitas": 0}
	for face: PackedVector2Array in faces:
		var box := Geo.caixa(face)
		var pecas: Array = [face]
		var toca_costa := false
		for q in face:
			var c: int = terr.classe(q)
			if c == 0 or c == 8:
				toca_costa = true
				break
		if toca_costa or box.get_area() > 60000.0: pecas = _corta(pecas, ilha, true)
		for i in _perto_polys(pg, box): pecas = _corta(pecas, proibidos[i], false)
		for i in _perto_polys(cg, box): pecas = _corta(pecas, corredores[i], false)
		for pc: PackedVector2Array in pecas:
			var ar := Geo.area(pc)
			var minimo := AREA_MIN
			if ar < AREA_MIN and ar >= 35.0:   # na favela a quadra entre becos é pequena mesmo
				var c0 := Geo.ponto_interno(pc)
				if campo.val("larg", c0) < 5.0 or terr.classe(c0) == 7: minimo = 35.0
			if ar < minimo:
				desc.pequenas += 1
				continue
			if Geo.solidos(Geometry2D.offset_polygon(pc, -LARGURA_MIN * .5)).is_empty():
				desc.estreitas += 1
				continue
			var c := Geo.ponto_interno(pc)
			var bc: String = campo.bairro(c)
			if (bc in ["rural", "_fundo", "aeroporto"] and ar > 6000.0) or (bc.begins_with("nucleo") and ar > 9000.0):   # gleba rural, mata, aeroporto: não é quadra
				desc["glebas"] = desc.get("glebas", 0) + 1
				continue
			quadras.append({"pts": pc, "area": ar, "bairro": campo.bairro(c), "centro": c})
	return {"quadras": quadras, "faces": faces.size(), "descartadas": desc}

## Interseção (dentro=true) ou diferença; furos que aparecerem viram uma fenda fina até a borda.
static func _corta(pecas: Array, poly: PackedVector2Array, dentro: bool) -> Array:
	var out: Array = []
	for p: PackedVector2Array in pecas:
		var r: Array = Geometry2D.intersect_polygons(p, poly) if dentro else Geometry2D.clip_polygons(p, poly)
		var buracos := Geo.furos(r)
		var cheios := Geo.solidos(r)
		for f: PackedVector2Array in buracos:
			var c := Geo.ponto_interno(f)
			var box := Geo.caixa(p)
			var fenda := PackedVector2Array([Vector2(c.x - .4, box.position.y - 1.0), Vector2(c.x + .4, box.position.y - 1.0),
				Vector2(c.x + .4, c.y), Vector2(c.x - .4, c.y)])
			var novos: Array = []
			for ch: PackedVector2Array in cheios: novos.append_array(Geo.solidos(Geometry2D.clip_polygons(ch, fenda)))
			cheios = novos
		out.append_array(cheios)
	return out

## Faces do grafo planar: poda as pontas, ordena as arestas em volta de cada vértice e percorre as meias
## arestas (a seguinte é a anterior à volta, na ordem angular). As faces com o sinal de área da maioria são
## as internas; cada componente tem uma externa, de sinal oposto.
static func _faces(g) -> Array:
	var nn: int = g.nos.size()
	var ne: int = g.arestas.size()
	var grau := PackedInt32Array()
	grau.resize(nn)
	var viva := PackedByteArray()
	viva.resize(ne)
	for ei in ne:
		var e: Dictionary = g.arestas[ei]
		if e.morta: continue
		viva[ei] = 1
		grau[e.a] += 1
		grau[e.b] += 1
	var pilha: Array = []
	for n in nn:
		if grau[n] == 1: pilha.append(n)
	while not pilha.is_empty():
		var n: int = pilha.pop_back()
		if grau[n] != 1: continue
		for ei: int in g.adj[n]:
			if not viva[ei]: continue
			viva[ei] = 0
			var e: Dictionary = g.arestas[ei]
			grau[e.a] -= 1
			grau[e.b] -= 1
			var o: int = e.b if e.a == n else e.a
			if grau[o] == 1: pilha.append(o)
			break
	var ordem: Array = []
	ordem.resize(nn)
	for n in nn: ordem[n] = []
	for ei in ne:
		if not viva[ei]: continue
		var e: Dictionary = g.arestas[ei]
		ordem[e.a].append([_ang(e.pts, true), 2 * ei])
		ordem[e.b].append([_ang(e.pts, false), 2 * ei + 1])
	var pos := PackedInt32Array()
	pos.resize(2 * ne)
	for n in nn:
		var lst: Array = ordem[n]
		lst.sort_custom(func(x, y): return x[0] < y[0])
		for i in lst.size(): pos[lst[i][1]] = i
	var visto := PackedByteArray()
	visto.resize(2 * ne)
	var faces: Array = []
	var sinais: Array = []
	for h0 in 2 * ne:
		if not viva[h0 >> 1] or visto[h0]: continue
		var pts := PackedVector2Array()
		var cur := h0
		var guarda := 0
		while guarda < 20000:
			guarda += 1
			visto[cur] = 1
			var e: Dictionary = g.arestas[cur >> 1]
			var ep: PackedVector2Array = e.pts
			var fwd := (cur & 1) == 0
			if fwd:
				for k in ep.size() - 1: pts.append(ep[k])
			else:
				for k in range(ep.size() - 1, 0, -1): pts.append(ep[k])
			var v: int = e.b if fwd else e.a
			var lst: Array = ordem[v]
			var i: int = pos[cur ^ 1]
			cur = lst[(i - 1 + lst.size()) % lst.size()][1]
			if cur == h0: break
		if pts.size() < 3: continue
		var a := Geo.area_assinada(pts)
		faces.append(pts)
		sinais.append(a)
	var pos_n := 0
	for a: float in sinais:
		if a > 0.0: pos_n += 1
	var interno := 1.0 if pos_n * 2 >= sinais.size() else -1.0
	var out: Array = []
	for i in faces.size():
		if sinais[i] * interno <= 30.0: continue
		var f: PackedVector2Array = faces[i]
		if Geometry2D.is_polygon_clockwise(f): f.reverse()
		out.append(f)
	return out

static func _ang(pts: PackedVector2Array, do_inicio: bool) -> float:
	var m := pts.size()
	var d: Vector2
	if do_inicio:
		d = pts[1] - pts[0]
		for k in range(1, m):
			d = pts[k] - pts[0]
			if d.length() > 1.5: break
	else:
		d = pts[m - 2] - pts[m - 1]
		for k in range(m - 2, -1, -1):
			d = pts[k] - pts[m - 1]
			if d.length() > 1.5: break
	return atan2(d.y, d.x)

const GC := 60.0

static func _grade(segs: Array) -> Dictionary:
	var g := {}
	for i in segs.size():
		var a: Vector2 = segs[i][0]
		var b: Vector2 = segs[i][1]
		for y in range(floori(minf(a.y, b.y) / GC), floori(maxf(a.y, b.y) / GC) + 1):
			for x in range(floori(minf(a.x, b.x) / GC), floori(maxf(a.x, b.x) / GC) + 1):
				var key := x + 4096 * y
				if not g.has(key): g[key] = []
				g[key].append(i)
	return g

static func _perto(g: Dictionary, p: Vector2, r: float) -> Array:
	var vis := {}
	for y in range(floori((p.y - r) / GC), floori((p.y + r) / GC) + 1):
		for x in range(floori((p.x - r) / GC), floori((p.x + r) / GC) + 1):
			for i in g.get(x + 4096 * y, []): vis[i] = true
	return vis.keys()

static func _grade_polys(polys: Array) -> Dictionary:
	var g := {}
	for i in polys.size():
		var box := Geo.caixa(polys[i])
		for y in range(floori(box.position.y / GC), floori(box.end.y / GC) + 1):
			for x in range(floori(box.position.x / GC), floori(box.end.x / GC) + 1):
				var key := x + 4096 * y
				if not g.has(key): g[key] = []
				g[key].append(i)
	return {"g": g, "box": polys.map(func(p): return Geo.caixa(p))}

static func _perto_polys(pg: Dictionary, box: Rect2) -> Array:
	var vis := {}
	var g: Dictionary = pg.g
	for y in range(floori(box.position.y / GC), floori(box.end.y / GC) + 1):
		for x in range(floori(box.position.x / GC), floori(box.end.x / GC) + 1):
			for i in g.get(x + 4096 * y, []):
				if not vis.has(i) and (pg.box[i] as Rect2).intersects(box): vis[i] = true
	var out := vis.keys()
	out.sort()
	return out
