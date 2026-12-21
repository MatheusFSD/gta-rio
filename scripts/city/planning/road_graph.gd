extends RefCounted
## O grafo espacial único da rede viária da planta v2.
## Vértice: ponta ou cruzamento. Aresta: um trecho entre dois vértices, com a polilinha, comprimento,
## largura, categoria, direção (das pontas), curvatura (giro total / comprimento), nível (0 chão, 1 ponte
## ou viaduto, -1 túnel) e a via a que pertence.
## construir(): pontas encostadas são encaixadas (snapping), as linhas são divididas nos cruzamentos reais
## (grade espacial para os testes), e só se ligam vias do mesmo nível: ponte, túnel e a via expressa (fora
## dos trevos e acessos) passam por cima/baixo sem vértice: viram "passagens".
const Geo = preload("geo.gd")

const C := 30.0

var nos := PackedVector2Array()
var arestas: Array = []
var adj: Array = []
var passagens: Array = []   # {p, cat_a, cat_b}: cruzamentos em níveis diferentes (viadutos)
var _ngrid := {}

static func divide(l1: Dictionary, l2: Dictionary) -> bool:
	if int(l1.get("nivel", 0)) != int(l2.get("nivel", 0)): return false
	var x1: bool = l1.cat == "expressa"
	var x2: bool = l2.cat == "expressa"
	if x1 != x2:
		var o: Dictionary = l2 if x1 else l1
		return o.cat in ["arterial", "acesso", "ponte", "expressa"]
	return true

static func _t(a: Vector2, b: Vector2, x: Vector2) -> float:
	var L2 := a.distance_squared_to(b)
	if L2 < 1e-9: return 0.0
	return clampf((x - a).dot(b - a) / L2, 0.0, 1.0)

func _grade_segs(P: Array) -> Array:
	var sl := PackedInt32Array()
	var sk := PackedInt32Array()
	var g := {}
	for li in P.size():
		var pts: PackedVector2Array = P[li]
		for k in pts.size() - 1:
			var si := sl.size()
			sl.append(li)
			sk.append(k)
			var a := pts[k]
			var b := pts[k + 1]
			for y in range(floori((minf(a.y, b.y) - 2.0) / C), floori((maxf(a.y, b.y) + 2.0) / C) + 1):
				for x in range(floori((minf(a.x, b.x) - 2.0) / C), floori((maxf(a.x, b.x) + 2.0) / C) + 1):
					var key := x + 4096 * y
					if not g.has(key): g[key] = []
					g[key].append(si)
	return [sl, sk, g]

func construir(linhas: Array) -> void:
	var P: Array = []
	for l in linhas: P.append((l.pts as PackedVector2Array).duplicate())
	# 1. Snapping: a ponta que chega perto do meio de outra linha (do mesmo nível) é levada até ela.
	var gs := _grade_segs(P)
	var sl: PackedInt32Array = gs[0]
	var sk: PackedInt32Array = gs[1]
	var g: Dictionary = gs[2]
	var pontas := {}   # pontas que já são um encontro exato de duas linhas não se movem
	for pts: PackedVector2Array in P:
		if pts.size() < 2: continue
		for q in [pts[0], pts[pts.size() - 1]]:
			var k := Vector2i(roundi(q.x * 2.0), roundi(q.y * 2.0))
			pontas[k] = pontas.get(k, 0) + 1
	for li in P.size():
		var tol: float = linhas[li].get("snap", 1.5)
		for fim in 2:
			var pts: PackedVector2Array = P[li]
			if pts.size() < 2: continue
			var e: Vector2 = pts[0] if fim == 0 else pts[pts.size() - 1]
			if pontas.get(Vector2i(roundi(e.x * 2.0), roundi(e.y * 2.0)), 0) > 1: continue
			var best := INF
			var bp := e
			for y in range(floori((e.y - tol) / C), floori((e.y + tol) / C) + 1):
				for x in range(floori((e.x - tol) / C), floori((e.x + tol) / C) + 1):
					for si: int in g.get(x + 4096 * y, []):
						var lo := sl[si]
						if lo == li or not divide(linhas[li], linhas[lo]): continue
						var q: PackedVector2Array = P[lo]
						var c := Geometry2D.get_closest_point_to_segment(e, q[sk[si]], q[sk[si] + 1])
						var d := e.distance_to(c)
						if d < best:
							best = d
							bp = c
			if best <= tol and best > 1e-4:
				if fim == 0: pts[0] = bp
				else: pts[pts.size() - 1] = bp
				P[li] = pts
	gs = _grade_segs(P)
	sl = gs[0]
	sk = gs[1]
	g = gs[2]
	# 2. Cortes: cruzamentos próprios e pontas em T.
	var cortes: Array = []
	for li in P.size(): cortes.append([0.0, float((P[li] as PackedVector2Array).size() - 1)])
	var vistos := {}
	for key in g:
		var lst: Array = g[key]
		for xa in lst.size():
			for xb in range(xa + 1, lst.size()):
				var s1: int = lst[xa]
				var s2: int = lst[xb]
				var l1 := sl[s1]
				var l2 := sl[s2]
				if l1 == l2: continue
				var pk := mini(s1, s2) * 4194304 + maxi(s1, s2)
				if vistos.has(pk): continue
				vistos[pk] = true
				var A: PackedVector2Array = P[l1]
				var B: PackedVector2Array = P[l2]
				var k1 := sk[s1]
				var k2 := sk[s2]
				var a1 := A[k1]
				var b1 := A[k1 + 1]
				var a2 := B[k2]
				var b2 := B[k2 + 1]
				var ok := divide(linhas[l1], linhas[l2])
				var x = Geometry2D.segment_intersects_segment(a1, b1, a2, b2)
				if x != null:
					if ok:
						cortes[l1].append(k1 + _t(a1, b1, x))
						cortes[l2].append(k2 + _t(a2, b2, x))
					elif int(linhas[l1].get("nivel", 0)) == 0 and int(linhas[l2].get("nivel", 0)) == 0:
						passagens.append({"p": x, "cat_a": linhas[l1].cat, "cat_b": linhas[l2].cat})
					continue
				if not ok: continue
				if k1 == 0: _toque(a1, cortes[l1], 0.0, a2, b2, cortes[l2], k2)
				if k1 == A.size() - 2: _toque(b1, cortes[l1], k1 + 1.0, a2, b2, cortes[l2], k2)
				if k2 == 0: _toque(a2, cortes[l2], 0.0, a1, b1, cortes[l1], k1)
				if k2 == B.size() - 2: _toque(b2, cortes[l2], k2 + 1.0, a1, b1, cortes[l1], k1)
	# 3. Vértices (fundindo pontos a menos de 1 m) e arestas.
	for li in P.size():
		var pts: PackedVector2Array = P[li]
		if pts.size() < 2: continue
		var cs: Array = cortes[li]
		cs.sort()
		var L: Dictionary = linhas[li]
		var prev_u := -1.0
		var prev_n := -1
		for u: float in cs:
			if prev_n >= 0 and u - prev_u < 1e-5: continue
			var n := _no(_em(pts, u))
			if prev_n >= 0:
				var poly := PackedVector2Array([nos[prev_n]])
				for vi in range(floori(prev_u) + 1, ceili(u)):
					if vi > prev_u + 1e-4 and vi < u - 1e-4: poly.append(pts[vi])
				poly.append(nos[n])
				if n != prev_n or Geo.comprimento(poly) > 30.0: _nova(prev_n, n, poly, L)
			prev_u = u
			prev_n = n
	_refazer_adj()

func _toque(p: Vector2, cortes_p: Array, up: float, a: Vector2, b: Vector2, cortes_o: Array, ko: int) -> void:
	var c := Geometry2D.get_closest_point_to_segment(p, a, b)
	if p.distance_to(c) < .6:
		cortes_p.append(up)
		cortes_o.append(ko + _t(a, b, c))

func _em(pts: PackedVector2Array, u: float) -> Vector2:
	var k := mini(floori(u), pts.size() - 2)
	return pts[k].lerp(pts[k + 1], u - k)

func _no(p: Vector2) -> int:
	var cx := floori(p.x / 4.0)
	var cy := floori(p.y / 4.0)
	for y in range(cy - 1, cy + 2):
		for x in range(cx - 1, cx + 2):
			for n: int in _ngrid.get(x + 4096 * y, []):
				if nos[n].distance_squared_to(p) < 1.0: return n
	nos.append(p)
	var key := cx + 4096 * cy
	if not _ngrid.has(key): _ngrid[key] = []
	_ngrid[key].append(nos.size() - 1)
	return nos.size() - 1

func _nova(a: int, b: int, pts: PackedVector2Array, L: Dictionary) -> int:
	var cat: String = L.cat
	arestas.append({"a": a, "b": b, "pts": pts, "cat": cat, "larg": float(L.get("larg", 8.0)), "nivel": int(L.get("nivel", 0)),
		"via": String(L.get("via", "")), "nome": String(L.get("nome", "")), "rank": int(Geo.RANK.get(cat, 2)),
		"intencional": bool(L.get("intencional", false)), "fim_ok": bool(L.get("fim_ok", false)), "comp": Geo.comprimento(pts), "morta": false})
	return arestas.size() - 1

func _refazer_adj() -> void:
	adj = []
	adj.resize(nos.size())
	for i in nos.size(): adj[i] = []
	for i in arestas.size():
		var e: Dictionary = arestas[i]
		if e.morta: continue
		adj[e.a].append(i)
		if e.b != e.a: adj[e.b].append(i)

func grau(n: int) -> int:
	return adj[n].size()

func outro(e: Dictionary, n: int) -> int:
	return e.b if e.a == n else e.a

## Direção da aresta saindo do vértice n.
func saida(ei: int, n: int) -> Vector2:
	var pts: PackedVector2Array = arestas[ei].pts
	var m := pts.size()
	if arestas[ei].a == n:
		for k in range(1, m):
			if pts[k].distance_to(pts[0]) > 2.0 or k == m - 1: return (pts[k] - pts[0]).normalized()
	for k in range(m - 2, -1, -1):
		if pts[k].distance_to(pts[m - 1]) > 2.0 or k == 0: return (pts[k] - pts[m - 1]).normalized()
	return Vector2.RIGHT

## Giro total da polilinha por metro (rad/m).
static func curvatura(pts: PackedVector2Array) -> float:
	var giro := 0.0
	for i in range(1, pts.size() - 1):
		var a := pts[i] - pts[i - 1]
		var b := pts[i + 1] - pts[i]
		if a.length_squared() > 1e-6 and b.length_squared() > 1e-6: giro += absf(a.angle_to(b))
	return giro / maxf(1.0, Geo.comprimento(pts))

# ------------------------------------------------------------------------------------ limpeza
func _rank_no(n: int) -> int:
	var r := 0
	for ei: int in adj[n]: r = maxi(r, arestas[ei].rank)
	return r

func _mover(n: int, p: Vector2) -> void:
	nos[n] = p
	for ei: int in adj[n]:
		var e: Dictionary = arestas[ei]
		var pts: PackedVector2Array = e.pts
		if e.a == n: pts[0] = p
		if e.b == n: pts[pts.size() - 1] = p
		e.pts = pts
		e.comp = Geo.comprimento(pts)

func _matar(ei: int) -> void:
	var e: Dictionary = arestas[ei]
	if e.morta: return
	e.morta = true
	adj[e.a].erase(ei)
	if e.b != e.a: adj[e.b].erase(ei)

## Funde o vértice b no a (que fica na posição dada).
func _fundir(a: int, b: int, pos: Vector2) -> void:
	for ei: int in adj[b].duplicate():
		var e: Dictionary = arestas[ei]
		if e.a == b: e.a = a
		if e.b == b: e.b = a
		if e.a == e.b and e.comp < 30.0:
			adj[b].erase(ei)
			e.morta = true
			adj[a].erase(ei)
			continue
		adj[a].append(ei)
	adj[b] = []
	_mover(a, pos)

## Cruzamentos colados (aresta curta entre dois cruzamentos) viram um só; pontas de sobra (o pedaço que passou
## do cruzamento) somem; arestas repetidas entre os mesmos vértices ficam só a mais importante.
func limpar(min_cruz := 7.0, min_ponta := 8.0) -> Dictionary:
	var st := {"fundidos": 0, "pontas_curtas": 0, "duplicadas": 0}
	var mudou := true
	var voltas := 0
	while mudou and voltas < 6:
		mudou = false
		voltas += 1
		for ei in arestas.size():
			var e: Dictionary = arestas[ei]
			if e.morta or e.a == e.b or e.comp >= min_cruz or e.nivel != 0: continue
			if grau(e.a) < 3 or grau(e.b) < 3: continue
			var ra := _rank_no(e.a)
			var rb := _rank_no(e.b)
			var pos: Vector2 = nos[e.a] if ra > rb else (nos[e.b] if rb > ra else (nos[e.a] + nos[e.b]) * .5)
			var b: int = e.b
			_matar(ei)
			_fundir(e.a, b, pos)
			st.fundidos += 1
			mudou = true
	for ei in arestas.size():
		var e: Dictionary = arestas[ei]
		if e.morta or e.comp >= min_ponta or e.rank >= 5: continue
		if (grau(e.a) == 1 and grau(e.b) >= 3) or (grau(e.b) == 1 and grau(e.a) >= 3):
			_matar(ei)
			st.pontas_curtas += 1
	var pares := {}
	for ei in arestas.size():
		var e: Dictionary = arestas[ei]
		if e.morta or e.a == e.b: continue
		var key := mini(e.a, e.b) * 4194304 + maxi(e.a, e.b)
		if pares.has(key):
			var oi: int = pares[key]
			var o: Dictionary = arestas[oi]
			if absf(o.comp - e.comp) > maxf(6.0, .3 * minf(o.comp, e.comp)) or o.nivel != e.nivel: continue   # dois caminhos diferentes
			var perde := ei if (e.rank < o.rank or (e.rank == o.rank and e.comp <= o.comp)) else oi
			_matar(perde)
			pares[key] = oi if perde == ei else ei
			st.duplicadas += 1
		else: pares[key] = ei
	return st

## Arestas que correm por cima de outra (paralelas a menos da soma das meias larguras): fica a de maior hierarquia.
func sobreposicoes() -> Array:
	var ge := _grade_arestas()
	var out := []
	for ei in arestas.size():
		var e: Dictionary = arestas[ei]
		if e.morta or e.nivel != 0 or e.comp < 14.0: continue
		var amostras := Geo.reamostrar(e.pts, 5.0)
		var conta := {}
		var total := 0
		for p in amostras:
			if p.distance_to(nos[e.a]) < 9.0 or p.distance_to(nos[e.b]) < 9.0: continue
			total += 1
			for oi: int in _arestas_perto(ge, p, 12.0):
				if oi == ei: continue
				var o: Dictionary = arestas[oi]
				if o.nivel != 0: continue
				var info := Geo.perto(p, o.pts)
				var lim: float = (e.larg + o.larg) * .5 * .75
				if info[0] > lim: continue
				var q: Vector2 = info[1]
				if q.distance_to(nos[o.a]) < 1.0 or q.distance_to(nos[o.b]) < 1.0: continue   # só a ponta: é continuação, não sobreposição
				var od: PackedVector2Array = o.pts
				var tan: Vector2 = (od[info[2] + 1] - od[info[2]]).normalized()
				var k := mini(amostras.find(p) + 1, amostras.size() - 1)
				var td := (amostras[k] - amostras[maxi(k - 1, 0)]).normalized()
				if absf(tan.dot(td)) < .8: continue
				conta[oi] = conta.get(oi, 0) + 1
		if total < 2: continue
		for oi in conta:
			if conta[oi] >= maxi(2, int(total * .5)): out.append([ei, oi])
	return out

func remover_sobrepostas() -> int:
	var n := 0
	for par in sobreposicoes():
		var e: Dictionary = arestas[par[0]]
		var o: Dictionary = arestas[par[1]]
		if e.morta or o.morta: continue
		var perde: int = par[0] if (e.rank < o.rank or (e.rank == o.rank and e.comp <= o.comp)) else par[1]
		if arestas[perde].rank >= 5: continue
		_matar(perde)
		n += 1
	return n

func _grade_arestas() -> Dictionary:
	var g := {}
	for ei in arestas.size():
		var e: Dictionary = arestas[ei]
		if e.morta: continue
		var pts: PackedVector2Array = e.pts
		for k in pts.size() - 1:
			var a := pts[k]
			var b := pts[k + 1]
			for y in range(floori(minf(a.y, b.y) / C), floori(maxf(a.y, b.y) / C) + 1):
				for x in range(floori(minf(a.x, b.x) / C), floori(maxf(a.x, b.x) / C) + 1):
					var key := x + 4096 * y
					if not g.has(key): g[key] = {}
					g[key][ei] = true
	return g

func _arestas_perto(ge: Dictionary, p: Vector2, r: float) -> Array:
	var vis := {}
	for y in range(floori((p.y - r) / C), floori((p.y + r) / C) + 1):
		for x in range(floori((p.x - r) / C), floori((p.x + r) / C) + 1):
			var c = ge.get(x + 4096 * y)
			if c == null: continue
			for ei in c: vis[ei] = true
	return vis.keys()

## Divide a aresta no ponto (o mais próximo da polilinha) e devolve o vértice novo.
func dividir(ei: int, p: Vector2) -> int:
	var e: Dictionary = arestas[ei]
	var pts: PackedVector2Array = e.pts
	var info := Geo.perto(p, pts)
	var q: Vector2 = info[1]
	var k: int = info[2]
	if q.distance_to(nos[e.a]) < 1.0: return e.a
	if q.distance_to(nos[e.b]) < 1.0: return e.b
	nos.append(q)
	adj.append([])
	var n := nos.size() - 1
	var p1 := pts.slice(0, k + 1)
	p1.append(q)
	var p2 := PackedVector2Array([q])
	p2.append_array(pts.slice(k + 1))
	var L := e.duplicate()
	_matar(ei)
	for par in [[e.a, n, p1], [n, e.b, p2]]:
		var ne: Dictionary = L.duplicate()
		ne.a = par[0]
		ne.b = par[1]
		ne.pts = par[2]
		ne.comp = Geo.comprimento(par[2])
		ne.morta = false
		arestas.append(ne)
		adj[ne.a].append(arestas.size() - 1)
		adj[ne.b].append(arestas.size() - 1)
	return n

func ligar_aresta(a: int, b: int, cat: String, larg: float, extra := {}) -> int:
	var L := {"cat": cat, "larg": larg, "nivel": 0}
	L.merge(extra)
	var i := _nova(a, b, PackedVector2Array([nos[a], nos[b]]), L)
	adj[a].append(i)
	adj[b].append(i)
	return i

## Raio a partir de p na direção d até a primeira aresta de chão (não quase paralela): [aresta, ponto] ou [].
func raio(ge: Dictionary, p: Vector2, d: Vector2, alcance: float, ignora: Array) -> Array:
	var b := p + d * alcance
	var best := []
	var bd := INF
	for ei in _arestas_perto(ge, (p + b) * .5, alcance * .5 + 2.0):
		if ignora.has(ei): continue
		var e: Dictionary = arestas[ei]
		if e.morta or e.nivel != 0 or e.cat == "expressa": continue
		var pts: PackedVector2Array = e.pts
		for k in pts.size() - 1:
			var x = Geometry2D.segment_intersects_segment(p + d * .5, b, pts[k], pts[k + 1])
			if x == null: continue
			var dd := p.distance_to(x)
			if dd < bd:
				var tan := (pts[k + 1] - pts[k]).normalized()
				if absf(tan.dot(d)) > .87: continue
				bd = dd
				best = [ei, x]
	return best

# ------------------------------------------------------------------------------------ conectividade
## Componente de cada vértice (-1: vértice sem aresta) e a lista de componentes por tamanho (em metros de via).
func componentes() -> Dictionary:
	var comp := PackedInt32Array()
	comp.resize(nos.size())
	comp.fill(-1)
	var tamanhos: Array = []
	for s in nos.size():
		if comp[s] != -1 or adj[s].is_empty(): continue
		var id := tamanhos.size()
		var metros := 0.0
		var pilha := [s]
		comp[s] = id
		while not pilha.is_empty():
			var n: int = pilha.pop_back()
			for ei: int in adj[n]:
				var e: Dictionary = arestas[ei]
				var o := outro(e, n)
				if n == e.a: metros += e.comp
				if comp[o] == -1:
					comp[o] = id
					pilha.append(o)
		tamanhos.append(metros)
	var principal := 0
	for i in tamanhos.size():
		if tamanhos[i] > tamanhos[principal]: principal = i
	return {"comp": comp, "metros": tamanhos, "principal": principal}

## Liga cada pedaço solto ao resto por um trecho curto e reto (sem atravessar água, relevo ou outra rua);
## pedaço pequeno que não dá para ligar some. Devolve {ligados, removidos, soltos}.
func ligar_componentes(terr, alcance := 70.0) -> Dictionary:
	var st := {"ligados": 0, "removidos": 0, "soltos": 0}
	for volta in 3:
		var info := componentes()
		var cp: PackedInt32Array = info.comp
		if info.metros.size() <= 1: break
		var ge := _grade_arestas()
		var feito := false
		for c in info.metros.size():
			if c == info.principal: continue
			var best := INF
			var par := []
			for n in nos.size():
				if cp[n] != c: continue
				for ei in _arestas_perto(ge, nos[n], alcance):
					var e: Dictionary = arestas[ei]
					if e.morta or e.nivel != 0 or e.cat == "expressa" or cp[e.a] == c: continue
					var q: Vector2 = Geo.perto(nos[n], e.pts)[1]
					var d := nos[n].distance_to(q)
					if d < best and d <= alcance and _trecho_livre(terr, ge, nos[n], q, [ei] + adj[n]):
						best = d
						par = [n, ei, q]
			if par.is_empty():
				if info.metros[c] < 160.0:
					for ei in arestas.size():
						var e: Dictionary = arestas[ei]
						if not e.morta and cp[e.a] == c: _matar(ei)
					st.removidos += 1
				else: st.soltos += 1
				continue
			var m := dividir(par[1], par[2])
			ligar_aresta(par[0], m, "local", 7.0, {"via": "ligacao"})
			st.ligados += 1
			feito = true
			break   # a grade de arestas mudou
		if not feito: break
	return st

func _trecho_livre(terr, ge: Dictionary, a: Vector2, b: Vector2, ignora: Array) -> bool:
	for p in Geo.reamostrar(PackedVector2Array([a, b]), 3.0):
		var c: int = terr.classe(p)
		if c != 1 and c != 8 and c != 7: return false
	for ei in _arestas_perto(ge, (a + b) * .5, a.distance_to(b) * .5 + 2.0):
		if ignora.has(ei): continue
		var pts: PackedVector2Array = arestas[ei].pts
		for k in pts.size() - 1:
			var x = Geometry2D.segment_intersects_segment(a, b, pts[k], pts[k + 1])
			if x != null and (x as Vector2).distance_to(a) > .5 and (x as Vector2).distance_to(b) > .5: return false
	return true

## Duas ruas quase paralelas que morrem lado a lado (no pé do morro, na beira do mar, na franja urbana)
## ganham um trecho de ligação entre as pontas, se o trecho é livre e corre de través às duas: o arruamento
## de pé de morro aparece aos pedaços, onde as ruas chegam, e não como contorno de bairro.
func unir_pontas(terr, campo, alcance := 80.0) -> int:
	var pontas: Array = []
	for n in nos.size():
		if grau(n) != 1: continue
		var e: Dictionary = arestas[adj[n][0]]
		if e.fim_ok or e.nivel != 0 or e.rank >= 6 or e.rank <= 2: continue
		if campo.val("beco", nos[n]) > .5: continue
		pontas.append(n)
	var pares: Array = []
	for i in pontas.size():
		for j in range(i + 1, pontas.size()):
			var a: int = pontas[i]
			var b: int = pontas[j]
			var dd := nos[a].distance_to(nos[b])
			if dd > alcance or dd < 12.0: continue
			pares.append([dd, a, b])
	pares.sort_custom(func(x, y): return x[0] < y[0])
	var ge := _grade_arestas()
	var usados := {}
	var n_ok := 0
	for par in pares:
		var a: int = par[1]
		var b: int = par[2]
		if usados.has(a) or usados.has(b) or grau(a) != 1 or grau(b) != 1: continue
		var ha := -saida(adj[a][0], a)
		var hb := -saida(adj[b][0], b)
		var c := (nos[b] - nos[a]).normalized()
		if absf(ha.dot(hb)) < .7 or absf(c.dot(ha)) > .55 or absf(c.dot(hb)) > .55: continue
		if not _trecho_livre(terr, ge, nos[a], nos[b], [adj[a][0], adj[b][0]]): continue
		var ea: Dictionary = arestas[adj[a][0]]
		ligar_aresta(a, b, "local", minf(ea.larg, 8.0), {"via": "pe_de_morro"})
		usados[a] = true
		usados[b] = true
		n_ok += 1
	return n_ok

## O ponto de aresta de chão mais próximo de p (até r), num ângulo de até 60° da direção d: [aresta, ponto] ou [].
func _mais_perto(ge: Dictionary, p: Vector2, r: float, d: Vector2, ignora: Array) -> Array:
	var best := []
	var bd := r
	for ei in _arestas_perto(ge, p, r):
		if ignora.has(ei): continue
		var e: Dictionary = arestas[ei]
		if e.morta or e.nivel != 0 or e.cat == "expressa": continue
		var q: Vector2 = Geo.perto(p, e.pts)[1]
		var dd := p.distance_to(q)
		if dd < 1.0 or dd >= bd: continue
		if (q - p).normalized().dot(d) < .5: continue
		bd = dd
		best = [ei, q]
	return best

## Pontas soltas que não são intencionais: encaixa na rua à frente (até alcance m) ou, se o toco até o
## último cruzamento é curto, apara. Devolve {encaixadas, aparadas, restantes}.
func tratar_pontas(terr, campo, alcance := 34.0, toco := 55.0) -> Dictionary:
	var st := {"encaixadas": 0, "aparadas": 0, "restantes": 0}
	for volta in 3:
		var ge := _grade_arestas()
		var mexeu := false
		for n in nos.size():
			if grau(n) != 1: continue
			var ei: int = adj[n][0]
			var e: Dictionary = arestas[ei]
			if e.intencional or e.fim_ok or e.nivel != 0 or e.rank >= 6: continue
			if campo.val("beco", nos[n]) > .5: continue
			var d := -saida(ei, n)
			var hit := raio(ge, nos[n], d, alcance, [ei])
			if not hit.is_empty() and _trecho_livre(terr, ge, nos[n], hit[1], [ei, hit[0]]):
				var m := dividir(hit[0], hit[1])
				ligar_aresta(n, m, e.cat, e.larg, {"via": e.via})
				st.encaixadas += 1
				mexeu = true
				ge = _grade_arestas()
				continue
			var perto := _mais_perto(ge, nos[n], 22.0, d, [ei] + adj[outro(e, n)])
			if not perto.is_empty() and _trecho_livre(terr, ge, nos[n], perto[1], [ei, perto[0]]):
				var m2 := dividir(perto[0], perto[1])
				ligar_aresta(n, m2, e.cat, e.larg, {"via": e.via})
				st.encaixadas += 1
				mexeu = true
				ge = _grade_arestas()
				continue
			if e.comp < toco and grau(outro(e, n)) >= 3 and e.rank <= 4:
				_matar(ei)
				st.aparadas += 1
				mexeu = true
		if not mexeu: break
	for n in nos.size():
		if grau(n) != 1: continue
		var e: Dictionary = arestas[adj[n][0]]
		if not (e.intencional or e.fim_ok) and campo.val("beco", nos[n]) <= .5: st.restantes += 1
	return st

## Tira as arestas mortas e os vértices sem aresta; recalcula direção e curvatura.
func compactar() -> void:
	var novo := PackedInt32Array()
	novo.resize(nos.size())
	novo.fill(-1)
	var nn := PackedVector2Array()
	var vivas: Array = []
	for e in arestas:
		if e.morta: continue
		for k in ["a", "b"]:
			if novo[e[k]] == -1:
				novo[e[k]] = nn.size()
				nn.append(nos[e[k]])
		vivas.append(e)
	for e in vivas:
		e.a = novo[e.a]
		e.b = novo[e.b]
		e.comp = Geo.comprimento(e.pts)
		e.curv = curvatura(e.pts)
		var pts: PackedVector2Array = e.pts
		e.dir = (pts[pts.size() - 1] - pts[0]).normalized()
	nos = nn
	arestas = vivas
	_ngrid = {}
	_refazer_adj()
