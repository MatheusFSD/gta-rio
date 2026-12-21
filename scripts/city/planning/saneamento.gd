extends RefCounted
## Saneamento matemático da planta V2 → V3 (Etapa 0). Opera sobre o grafo da V2 (road_graph.gd), sem refazer a
## cidade: cada correção é local e registrada (tipo, posição, o que foi feito) para o relatório e a planta de
## diagnóstico. Ordem:
##  1. passagens: cruzamento de nível diferente que na verdade é ponta encostada (vira cruzamento em nível);
##  2. pontas soltas involuntárias: extensão até a rua à frente (leque de raios), encaixe no vértice mais perto,
##     poda do toco curto, ou retorno (cul-de-sac) assumido; becos, vielas, rural, pé de morro e beira-mar ficam;
##  3. encontros agudos (< 25°): o ramo de menor hierarquia é recuado até haver folga e religado por uma Bézier
##     cúbica que sai tangente a ele e chega perpendicular à outra via (cruzamento em T, ângulo ≥ 60°);
##  4. cruzamentos colados (mais perto que a soma das meias larguras das vias que chegam): fundidos;
##  5. zona rural: tocos sem função somem; os que sobram levam a um destino (sítio, fazenda) registrado;
##  6. Estrada da Serra: retraçada sobre a topografia (rota_serra.gd) entre o último vértice antes do pé da serra
##     e o primeiro depois, passando pelo mirante;
##  7. Av. Brasil × coletoras sem vértice: viaduto da expressa (rampas ≤ RAMPA_VIADUTO); se a rampa invadir um
##     cruzamento em nível da própria expressa, a coletora é cortada (vira dois T nas marginais);
##  8. trem: cada via que cruza a linha vira passagem inferior (trecho urbano, trem em aterro) ou passagem em nível
##     (trecho rural, trem no chão, cancela).
const Geo = preload("geo.gd")
const T = preload("terrain.gd")
const RotaSerra = preload("rota_serra.gd")

const VAO_LIVRE := 4.8          # m: altura livre sob viaduto (a van mede ~2,3 m; folga de sobra)
const TABULEIRO := 1.1          # m: espessura do tabuleiro
const RAMPA_VIADUTO := .06
const RAMPA_TREM := .035
const ATERRO_TREM := VAO_LIVRE + TABULEIRO + .5

var d: Dictionary
var g
var terr
var campo
var topo
var registro: Array = []           # [{tipo, p, acao}]
var destinos: Array = []        # [{p, tipo}]
var viadutos: Array = []        # [{p, sob: aresta, sobre: aresta, s}]
var travessias_trem: Array = []  # [{p, aresta, s, tipo: inferior|nivel}]
var perfil_trem := {}            # {s: PackedFloat32Array, e: PackedFloat32Array} elevação do trilho sobre o chão
var serra_rel := {}

func _init(dados: Dictionary, topografia) -> void:
	d = dados
	g = dados.grafo
	terr = dados.terreno
	campo = dados.campo
	topo = topografia

func _reg(tipo: String, p: Vector2, acao: String) -> void:
	registro.append({"tipo": tipo, "p": p, "acao": acao})

func executar() -> Dictionary:
	_passagens_encostadas()
	_pontas_soltas()
	_cruzamentos_colados()
	_angulos_agudos()
	_rural()
	_serra()
	g.limpar(0.0, 0.0)
	var sob: int = g.remover_sobrepostas()
	if sob > 0: _reg("sobreposicao", Vector2.ZERO, "removidos %d trecho(s) de menor hierarquia correndo sobre outro" % sob)
	g.compactar()
	_viadutos_expressa()
	g.compactar()
	_trem()
	var conta := {}
	for x in registro: conta[x.tipo + ":" + x.acao.get_slice(" ", 0)] = conta.get(x.tipo + ":" + x.acao.get_slice(" ", 0), 0) + 1
	return {"log": registro, "conta": conta, "destinos": destinos, "viadutos": viadutos, "travessias_trem": travessias_trem,
		"perfil_trem": perfil_trem, "serra": serra_rel}

# ------------------------------------------------------------------------------------ utilidades
func _meia(e: Dictionary) -> float:
	return float(e.larg) * .5

## Pontos da aresta orientados a partir do vértice n.
func _de(ei: int, n: int) -> PackedVector2Array:
	var e: Dictionary = g.arestas[ei]
	var pts: PackedVector2Array = (e.pts as PackedVector2Array).duplicate()
	if e.a != n: pts.reverse()
	return pts

## O ponto a distância s ao longo da polilinha.
static func _em(pts: PackedVector2Array, s: float) -> Vector2:
	var acc := 0.0
	for i in pts.size() - 1:
		var L := pts[i].distance_to(pts[i + 1])
		if acc + L >= s: return pts[i].lerp(pts[i + 1], (s - acc) / maxf(L, 1e-6))
		acc += L
	return pts[pts.size() - 1]

## Posição ao longo da polilinha (arco) do ponto mais próximo de p.
static func arco(pts: PackedVector2Array, p: Vector2) -> float:
	var info := Geo.perto(p, pts)
	var acc := 0.0
	for i in int(info[2]): acc += pts[i].distance_to(pts[i + 1])
	return acc + pts[int(info[2])].distance_to(info[1])

static func bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, n := 14) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in n + 1:
		var t := float(k) / n
		var u := 1.0 - t
		out.append(u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3)
	return out

func _viva(ei: int) -> bool:
	return ei >= 0 and ei < g.arestas.size() and not g.arestas[ei].morta

func _definir_pts(ei: int, pts: PackedVector2Array) -> void:
	var e: Dictionary = g.arestas[ei]
	pts[0] = g.nos[e.a]
	pts[pts.size() - 1] = g.nos[e.b]
	e.pts = pts
	e.comp = Geo.comprimento(pts)

# ------------------------------------------------------------------------------------ 1. passagens encostadas
## Uma ponta de via que termina em cima da expressa (a Estrada do Oeste começa no nó da Av. Brasil) não é passagem
## em desnível: é cruzamento. Liga, dividindo a expressa no ponto.
func _passagens_encostadas() -> void:
	var novas: Array = []
	for ps in g.passagens:
		var x: Vector2 = ps.p
		var feito := false
		for n in g.nos.size():
			if g.grau(n) == 0 or g.nos[n].distance_to(x) > 3.0: continue
			for ei in g.arestas.size():
				var e: Dictionary = g.arestas[ei]
				if e.morta or e.nivel != 0 or e.a == n or e.b == n: continue
				if Geo.perto(x, e.pts)[0] > 1.0: continue
				var m: int = g.dividir(ei, g.nos[n])
				if m != n:
					g._fundir(m, n, g.nos[m])
				_reg("passagem", x, "ligada (ponta sobre a via: cruzamento em nivel)")
				feito = true
				break
			if feito: break
		if not feito: novas.append(ps)
	g.passagens = novas

# ------------------------------------------------------------------------------------ 2. pontas soltas
func _involuntaria(n: int) -> bool:
	if g.grau(n) != 1: return false
	var ei: int = g.adj[n][0]
	var e: Dictionary = g.arestas[ei]
	if e.intencional or e.fim_ok or e.nivel != 0 or e.cat in ["beco", "viela"]: return false
	if campo.val("beco", g.nos[n]) > .5: return false
	var dd: Vector2 = -g.saida(ei, n)
	for k in range(1, 6):
		var q: Vector2 = g.nos[n] + dd * 4.0 * k
		if terr.classe(q) != T.TERRA or terr.barreira(q) != 0: return false
	return true

func _pontas_soltas() -> void:
	var ge: Dictionary = g._grade_arestas()
	for n in g.nos.size():
		if not _involuntaria(n): continue
		var ei: int = g.adj[n][0]
		var e: Dictionary = g.arestas[ei]
		var p: Vector2 = g.nos[n]
		var dd: Vector2 = -g.saida(ei, n)
		# a) leque de raios até 55 m: a rua continua reta até a próxima.
		var best := []
		for ang in [0.0, -.18, .18, -.35, .35]:
			var hit: Array = g.raio(ge, p, dd.rotated(ang), 55.0, [ei])
			if hit.is_empty() or not g._trecho_livre(terr, ge, p, hit[1], [ei, hit[0]]): continue
			if best.is_empty() or p.distance_to(hit[1]) < p.distance_to(best[1]): best = hit
		if not best.is_empty():
			var m: int = g.dividir(best[0], best[1])
			var ni: int = g.ligar_aresta(n, m, e.cat, e.larg, {"via": e.via, "nome": e.nome})
			_definir_pts(ni, PackedVector2Array([p, g.nos[m]]))
			_reg("ponta_solta", p, "estendida %.0f m ate a rua a frente" % p.distance_to(g.nos[m]))
			ge = g._grade_arestas()
			continue
		# b) o vértice mais perto (até 40 m), à frente.
		var alvo := -1
		var bd := 40.0
		for o in g.nos.size():
			if o == n or g.grau(o) == 0 or o == g.outro(e, n): continue
			var dist: float = g.nos[o].distance_to(p)
			if dist >= bd or (g.nos[o] - p).normalized().dot(dd) < .3: continue
			if not g._trecho_livre(terr, ge, p, g.nos[o], [ei] + g.adj[o]): continue
			bd = dist
			alvo = o
		if alvo >= 0:
			var ni2: int = g.ligar_aresta(n, alvo, e.cat, e.larg, {"via": e.via, "nome": e.nome})
			var p3: Vector2 = g.nos[alvo]
			_definir_pts(ni2, bezier(p, p + dd * bd * .4, p3.lerp(p, .4), p3, 8))
			_reg("ponta_solta", p, "religada ao cruzamento a %.0f m" % bd)
			ge = g._grade_arestas()
			continue
		# c) toco curto preso num cruzamento: some.
		if e.comp < 70.0 and g.grau(g.outro(e, n)) >= 3 and e.rank <= 4:
			g._matar(ei)
			_reg("ponta_solta", p, "aparada (toco de %.0f m)" % e.comp)
			continue
		# d) rua sem saída assumida, com retorno.
		e.intencional = true
		e["retorno"] = true
		_reg("ponta_solta", p, "retorno (rua sem saida com balao)")

# ------------------------------------------------------------------------------------ 3. ângulos agudos
func _angulos_agudos() -> void:
	for volta in 2:
		for n in g.nos.size():
			var lst: Array = g.adj[n]
			if lst.size() < 3: continue
			var feito := false
			for a in lst.size():
				for b in range(a + 1, lst.size()):
					var ea: int = lst[a]
					var eb: int = lst[b]
					var A: Dictionary = g.arestas[ea]
					var B: Dictionary = g.arestas[eb]
					if A.nivel != 0 or B.nivel != 0: continue
					if A.cat == "acesso" or B.cat == "acesso": continue   # rampa de incorporação: aguda por projeto
					if Geo.angulo(g.saida(ea, n), g.saida(eb, n)) >= 22.0: continue
					# o ramo que cede: o de menor hierarquia (empate: o mais curto)
					var i := ea
					var j := eb
					if B.rank < A.rank or (B.rank == A.rank and B.comp < A.comp):
						i = eb
						j = ea
					feito = _recuar(n, i, j)
					if feito: break
				if feito: break

func _recuar(n: int, i: int, j: int) -> bool:
	var Ei: Dictionary = g.arestas[i]
	var Ej: Dictionary = g.arestas[j]
	var pi := _de(i, n)
	var pj := _de(j, n)
	var folga := (float(Ei.larg) + float(Ej.larg)) * .5 + 6.0
	var corte := -1.0
	var L: float = Ei.comp
	var s := 8.0
	while s <= minf(L * .75, 90.0):
		if Geo.perto(_em(pi, s), pj)[0] >= folga:
			corte = s
			break
		s += 2.0
	var p0: Vector2 = g.nos[n]
	if corte < 0.0:
		if Ei.rank <= 4 and g.grau(g.outro(Ei, n)) >= 2:
			g._matar(i)
			_reg("angulo_agudo", p0, "removido o ramo paralelo (%s, %.0f m)" % [Ei.cat, L])
			return true
		_reg("angulo_agudo", p0, "mantido (sem folga para religar)")
		return false
	var pc := _em(pi, corte)
	var info := Geo.perto(pc, pj)
	var q: Vector2 = info[1]
	var sq := arco(pj, q)
	if sq < 12.0:
		q = _em(pj, 12.0)
	var ge: Dictionary = g._grade_arestas()
	if not g._trecho_livre(terr, ge, pc, q, [i, j]):
		_reg("angulo_agudo", p0, "mantido (religacao cruzaria outra rua)")
		return false
	var m: int = g.dividir(i, pc)
	for ei in g.adj[m].duplicate():   # o pedaço entre o cruzamento e o corte sai
		if g.outro(g.arestas[ei], m) == n:
			g._matar(ei)
			break
	var jq := -1
	for ei in g.adj[n]:
		if g.arestas[ei].via == Ej.via and Geo.perto(q, g.arestas[ei].pts)[0] < .5: jq = ei
	if jq < 0: jq = j
	var mq: int = g.dividir(jq, q)
	var ni: int = g.ligar_aresta(m, mq, Ei.cat, Ei.larg, {"via": Ei.via, "nome": Ei.nome})
	var P0: Vector2 = g.nos[m]
	var P3: Vector2 = g.nos[mq]
	var t0 := (p0 - P0).normalized()
	for ei in g.adj[m]:   # tangente local da rua que fica (continuidade G1 no ponto de corte)
		if ei != ni: t0 = -g.saida(ei, m)
	var tj: Vector2 = (pj[mini(int(info[2]) + 1, pj.size() - 1)] - pj[int(info[2])]).normalized()
	var nside := Vector2(-tj.y, tj.x)
	if nside.dot(P0 - P3) < 0.0: nside = -nside
	var k := P0.distance_to(P3) * .45
	_definir_pts(ni, bezier(P0, P0 + t0 * k, P3 + nside * k, P3))
	_reg("angulo_agudo", p0, "religado em T por Bezier (recuo %.0f m)" % corte)
	return true

# ------------------------------------------------------------------------------------ 4. cruzamentos colados
func _raio_no(n: int, exceto: int) -> float:
	var r := 0.0
	for ei in g.adj[n]:
		if ei != exceto: r = maxf(r, _meia(g.arestas[ei]))
	return r + 1.5

func _cruzamentos_colados() -> void:
	var mudou := true
	var voltas := 0
	while mudou and voltas < 4:
		mudou = false
		voltas += 1
		for ei in g.arestas.size():
			var e: Dictionary = g.arestas[ei]
			if e.morta or e.a == e.b or e.nivel != 0 or e.cat in ["tunel", "ponte"]: continue
			if g.grau(e.a) < 3 or g.grau(e.b) < 3: continue
			var req := _raio_no(e.a, ei) + _raio_no(e.b, ei)
			if e.comp >= req or e.comp >= 24.0: continue
			var ra: int = g._rank_no(e.a)
			var rb: int = g._rank_no(e.b)
			var pos: Vector2 = g.nos[e.a] if ra > rb else (g.nos[e.b] if rb > ra else (g.nos[e.a] + g.nos[e.b]) * .5)
			var b: int = e.b
			g._matar(ei)
			g._fundir(e.a, b, pos)
			_reg("cruzamento_colado", pos, "fundidos (%.1f m < %.1f m)" % [e.comp, req])
			mudou = true

# ------------------------------------------------------------------------------------ 5. zona rural
func _rural() -> void:
	for n in g.nos.size():
		if g.grau(n) != 1: continue
		var ei: int = g.adj[n][0]
		var e: Dictionary = g.arestas[ei]
		if e.nivel != 0 or not e.cat in ["local", "terra", "beco"]: continue
		var b: String = campo.bairro(g.nos[n])
		if not (b == "rural" or b == "_fundo" or b.begins_with("nucleo") or b == "vila"): continue
		if e.comp < 45.0 and g.grau(g.outro(e, n)) >= 3:
			g._matar(ei)
			_reg("rural", g.nos[n], "toco sem funcao removido (%.0f m)" % e.comp)
			continue
		e.intencional = true
		destinos.append({"p": g.nos[n], "tipo": "sitio", "dir": -g.saida(ei, n)})
		_reg("rural", g.nos[n], "acesso a sitio (destino registrado)")

# ------------------------------------------------------------------------------------ 6. Estrada da Serra
func _serra() -> void:
	var rota_v2: PackedVector2Array = d.vias_pts["serra"]
	var mir := Vector2(1320, 1260)
	for m in d.get("marcos", []):
		if m.nome == "MIRANTE": mir = Geo.v(m.p)
	var s_m := arco(rota_v2, mir)
	var ids: Array = []
	for ei in g.arestas.size():
		if not g.arestas[ei].morta and g.arestas[ei].via == "serra": ids.append(ei)
	# Os vértices da via, pela posição ao longo da rota v2.
	var nos_s := {}
	for ei in ids:
		for k in ["a", "b"]: nos_s[g.arestas[ei][k]] = arco(rota_v2, g.nos[g.arestas[ei][k]])
	var en := -1
	var es := -1
	for n in nos_s:
		var s: float = nos_s[n]
		var fora: bool = topo.serra(g.nos[n]) < -6.0
		if not fora: continue
		if s < s_m and (en < 0 or s > nos_s[en]): en = n
		if s > s_m and (es < 0 or s < nos_s[es]): es = n
	if en < 0 or es < 0:
		serra_rel["erro"] = "sem vertices de entrada/saida"
		return
	# Remove o trecho de montanha da v2.
	var removidas := 0
	for ei in ids:
		var e: Dictionary = g.arestas[ei]
		if e.morta: continue
		var sa: float = nos_s[e.a]
		var sb: float = nos_s[e.b]
		if minf(sa, sb) >= nos_s[en] - .1 and maxf(sa, sb) <= nos_s[es] + .1:
			g._matar(ei)
			removidas += 1
	var pa: Vector2 = g.nos[en]
	var pb: Vector2 = g.nos[es]
	var d_in := (_em(rota_v2, nos_s[en] + 12.0) - pa).normalized()
	var d_out := (pb - _em(rota_v2, nos_s[es] - 12.0)).normalized()
	# Região permitida: a serra e a borda dela, longe de outras ruas (salvo junto às pontas), em terra.
	var ge: Dictionary = g._grade_arestas()
	var regiao := Geo.caixa(PackedVector2Array([pa, pb, mir])).grow(260.0)
	var permitido := func(p: Vector2) -> bool:
		if topo.costa(p) < 25.0 or topo.lagoa(p) > -20.0: return false
		var no_corredor: bool = Geo.perto(p, rota_v2)[0] < 30.0   # a aproximação urbana segue o alinhamento original
		var perto_ponta := p.distance_to(pa) < 30.0 or p.distance_to(pb) < 30.0 \
			or (no_corredor and (p.distance_to(pa) < 110.0 or p.distance_to(pb) < 110.0))
		if topo.serra(p) < -45.0 and not perto_ponta and not no_corredor: return false
		if perto_ponta: return true
		for oi in g._arestas_perto(ge, p, 14.0):
			var o: Dictionary = g.arestas[oi]
			if o.morta or o.nivel != 0: continue
			if Geo.perto(p, o.pts)[0] < 14.0: return false
		return true
	var r := RotaSerra.new(topo, regiao, permitido)
	var pts: PackedVector2Array = r.rota([pa, mir, pb], d_in, d_out)
	serra_rel = r.relatorio
	serra_rel["removidas_v2"] = removidas
	serra_rel["entrada"] = pa
	serra_rel["saida"] = pb
	serra_rel["comprimento_v2"] = absf(nos_s[es] - nos_s[en])
	# Divide no mirante (vértice de grau 2) e cria as duas arestas.
	var im := 0
	for k in pts.size():
		if pts[k].distance_to(mir) < pts[im].distance_to(mir): im = k
	g.nos.append(pts[im])
	g.adj.append([])
	var nm: int = g.nos.size() - 1
	var extra := {"via": "serra", "nome": "ESTRADA DA SERRA"}
	var e1: int = g.ligar_aresta(en, nm, "estrada", 10.0, extra)
	_definir_pts(e1, pts.slice(0, im + 1))
	var e2: int = g.ligar_aresta(nm, es, "estrada", 10.0, extra)
	_definir_pts(e2, pts.slice(im))
	destinos.append({"p": pts[im], "tipo": "mirante", "dir": (pts[mini(im + 1, pts.size() - 1)] - pts[maxi(im - 1, 0)]).normalized()})
	# A rota v2 da via, refeita (para a validação de continuidade).
	var nova := PackedVector2Array()
	nova.append_array(rota_v2.slice(0, Geo.perto(pa, rota_v2)[2] + 1))
	nova.append_array(pts)
	nova.append_array(rota_v2.slice(Geo.perto(pb, rota_v2)[2] + 1))
	d.vias_pts["serra"] = nova
	_reg("serra", mir, "retracada por A* com rumo (%.0f m; raio min %.0f m)" % [float(serra_rel.get("comprimento", 0.0)), float(serra_rel.get("raio_minimo", 0.0))])

# ------------------------------------------------------------------------------------ 7. viadutos da Av. Brasil
## A expressa como cadeia ordenada de arestas: [{ei, s0, s1, de_a}] e o comprimento total; e os vértices dela com
## a posição s.
func _cadeia_expressa() -> Dictionary:
	var ids: Array = []
	for ei in g.arestas.size():
		if g.arestas[ei].cat == "expressa" and g.arestas[ei].nivel == 0: ids.append(ei)
	var linha: PackedVector2Array = d.vias_pts.get("brasil", PackedVector2Array())
	var nos := {}
	for ei in ids:
		for k in ["a", "b"]: nos[g.arestas[ei][k]] = arco(linha, g.nos[g.arestas[ei][k]])
	return {"ids": ids, "linha": linha, "nos": nos}

func _viadutos_expressa() -> void:
	var cad := _cadeia_expressa()
	var linha: PackedVector2Array = cad.linha
	if linha.size() < 2: return
	var elev := VAO_LIVRE + TABULEIRO
	var rampa := elev / RAMPA_VIADUTO
	# Cruzamentos sem vértice entre a expressa e as demais vias de chão.
	var cruzes: Array = []
	for ei in g.arestas.size():
		var e: Dictionary = g.arestas[ei]
		if e.nivel != 0 or e.cat == "expressa": continue
		var pts: PackedVector2Array = e.pts
		for xi in cad.ids:
			var x: Dictionary = g.arestas[xi]
			var xp: PackedVector2Array = x.pts
			if not Geo.caixa(xp).intersects(Geo.caixa(pts)): continue
			for s1 in pts.size() - 1:
				for s2 in xp.size() - 1:
					var c = Geometry2D.segment_intersects_segment(pts[s1], pts[s1 + 1], xp[s2], xp[s2 + 1])
					if c == null: continue
					var perto_no := false
					for nn in [e.a, e.b, x.a, x.b]:
						if (c as Vector2).distance_to(g.nos[nn]) < 2.0: perto_no = true
					if not perto_no: cruzes.append({"p": c, "sob": ei, "sobre": xi})
	for c in cruzes:
		var s := arco(linha, c.p)
		var meia_sob: float = _meia(g.arestas[c.sob]) + 3.0
		var a0 := s - meia_sob - rampa - 14.0
		var a1 := s + meia_sob + rampa + 14.0
		var conflito := -1
		for n in cad.nos:
			var sn: float = cad.nos[n]
			if sn < a0 or sn > a1: continue
			var outros := 0
			for ei in g.adj[n]:
				if g.arestas[ei].cat != "expressa": outros += 1
			if outros > 0:
				conflito = n
				break
		if conflito >= 0:
			var sob: Dictionary = g.arestas[c.sob]
			g._matar(c.sob)
			_reg("viaduto", c.p, "coletora cortada na expressa (rampa invadiria o cruzamento a %.0f m; %s de %.0f m)" % [
				absf(float(cad.nos[conflito]) - s), sob.cat, sob.comp])
		else:
			viadutos.append({"p": c.p, "s": s, "sob": c.sob, "sobre": c.sobre, "elev": elev, "rampa": RAMPA_VIADUTO, "meia_sob": meia_sob})
			_reg("viaduto", c.p, "viaduto da expressa sobre %s (rampas de %.0f m)" % [g.arestas[c.sob].cat, rampa])
	# Os índices mudam em compactar(): guarda a geometria para reencontrar as arestas depois.
	for v in viadutos:
		v["pts_sob"] = g.arestas[v.sob].pts
		v["pts_sobre"] = g.arestas[v.sobre].pts

# ------------------------------------------------------------------------------------ 8. trem
func _trem() -> void:
	var trem: PackedVector2Array = d.trem
	var Ltrem := Geo.comprimento(trem)
	for ei in g.arestas.size():
		var e: Dictionary = g.arestas[ei]
		if e.nivel != 0: continue
		var pts: PackedVector2Array = e.pts
		if not Geo.caixa(pts).intersects(Geo.caixa(trem)): continue
		for s1 in pts.size() - 1:
			for k in trem.size() - 1:
				var c = Geometry2D.segment_intersects_segment(pts[s1], pts[s1 + 1], trem[k], trem[k + 1])
				if c == null: continue
				var b: String = campo.bairro(c)
				var rural: bool = e.cat == "terra" or b == "rural" or b == "_fundo" or b == "vila" or b.begins_with("nucleo")
				travessias_trem.append({"p": c, "aresta": ei, "s": arco(trem, c), "tipo": "nivel" if rural else "inferior",
					"meia": _meia(e), "pts": pts})
	# Perfil do trilho: em aterro (ATERRO_TREM) do começo (Central) até a última passagem inferior, rampa de
	# RAMPA_TREM até o chão, e no chão em toda passagem em nível.
	var ult := -1.0
	var prim_nivel := Ltrem + 1.0
	for t in travessias_trem:
		if t.tipo == "inferior": ult = maxf(ult, t.s + t.meia + 8.0)
	for t in travessias_trem:
		if t.tipo == "nivel" and t.s > ult: prim_nivel = minf(prim_nivel, t.s - t.meia - 10.0)
	var rampa := ATERRO_TREM / RAMPA_TREM
	var inclinacao := RAMPA_TREM
	if prim_nivel - ult < rampa:
		inclinacao = ATERRO_TREM / maxf(prim_nivel - ult, 1.0)
	var ss := PackedFloat32Array()
	var ee := PackedFloat32Array()
	var s := 0.0
	while s <= Ltrem + .01:
		var e := ATERRO_TREM if s <= ult else maxf(0.0, ATERRO_TREM - (s - ult) * inclinacao)
		if ult < 0.0: e = 0.0
		ss.append(s)
		ee.append(e)
		s += 5.0
	perfil_trem = {"s": ss, "e": ee, "inclinacao": inclinacao, "fim_aterro": ult, "comprimento": Ltrem}
	for t in travessias_trem:
		_reg("trem", t.p, ("passagem inferior (trem em aterro)" if t.tipo == "inferior" else "passagem em nivel (cancela)"))
	if inclinacao > RAMPA_TREM + 1e-4:
		_reg("trem", Vector2.ZERO, "rampa do trilho elevada para %.1f%% (pouco espaco ate a passagem em nivel)" % (inclinacao * 100.0))
