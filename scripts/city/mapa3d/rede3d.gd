extends RefCounted
## A rede viária em 3D a partir do grafo da planta V3 (Etapas 2 a 6 e 8 da infraestrutura).
##
## Grafo G = (V, E). Trecho: a cadeia de arestas entre dois vértices que não são "passantes" (um vértice de
## grau 2 entre arestas da mesma classe, largura e nível, com deflexão < 120° é só um ponto do eixo: a quina vira
## curva pela concordância do eixo, com o raio mínimo da classe ou o maior que couber). Cada trecho
## tem eixo (eixo.gd), seção (secoes.gd), portais nas duas pontas, perfil vertical Y(s) e faixas de estrutura.
## Cruzamento: entidade própria em cada vértice de ponta: braços ordenados pelo ângulo, portais (onde a fita
## do trecho começa), filetes de meio-fio d = R·cot(φ/2) e um plano Y = H + G·(p - nó) com |G| limitado pela
## classe (superfície compartilhada por todos os braços).
##
## Perfil de um trecho (s em [0, L]):
##  1. alvo: o terreno natural suavizado ao longo do eixo, a cada 5 m (no túnel, a reta entre os portais; sobre
##     a água, o vão livre da ponte; sob o viaduto, o tabuleiro da outra via + o vão);
##  2. envelope de greide pelos dois portais fixos e passes para frente e para trás com |dY/ds| ≤ i_max·0,92;
##  3. PVIs pelo Ramer-Douglas-Peucker em (s, Y) e curvas verticais parabólicas simétricas em cada PVI:
##       y(x) = y_PVC + g1·x + (g2 - g1)·x²/(2·Lv),  Lv = K·|A| (A em %), limitada pelas tangentes vizinhas;
##  4. transição C1 ao plano do cruzamento nos portais: y = lerp(plano(P(s)), y_PVI(s), smoothstep(t)) num
##     trecho B: no portal y e dy/ds são exatamente os do plano.
## As alturas dos vértices são relaxadas antes (|ΔH| ≤ 0,85·i_max·L de cada trecho).
const Geo = preload("res://scripts/city/planning/geo.gd")
const Eixo = preload("res://scripts/city/mapa3d/eixo.gd")
const Secoes = preload("res://scripts/city/mapa3d/secoes.gd")

const ANGULO_PASSANTE := 120.0   # graus; acima disso (grampo) o vértice continua sendo junção
const PASSO_PERFIL := 5.0
const DENSO := .5
const RECUO_FAIXA := 1.4      # m da boca do cruzamento ao começo da faixa de pedestres
const LARG_FAIXA := 3.0       # m (ao longo da via) da faixa de pedestres
const TRANSICAO_RAMPA := 1.3  # m de cada lado do rebaixamento da calçada
const NIVEL_MAR := 0.0
const NIVEL_LAGOA := .8
const ALTURA_PONTE := 9.0     # m: tabuleiro das pontes sobre a água funda
const COBERTURA_TUNEL := 7.0  # m de terreno sobre o greide: daí em diante é túnel
const ELEVADO := 1.0          # m acima do terreno natural: daí para cima é estrutura (tabuleiro ou aterro com muro)
const VAO_TREM := 6.2         # m do greide da rua ao topo do trilho na passagem inferior (vão 5,1 + tabuleiro 1,1)
const RAMPA_VIADUTO := .06    # greide máximo das rampas de viaduto (o do saneamento)

var d: Dictionary
var topo
var g
var trechos: Array = []
var juncoes: Array = []
var juncao_de := {}
var ferrovia := {}
var registro: Array = []
var estat := {"filetes_reduzidos": 0, "portais_reduzidos": 0, "poligonos_fallback": 0, "rampa_excedida": 0, "faixas_ped": 0,
	"bolsoes": 0, "trechos": 0, "cruzamentos": 0}

func _init(plano: Dictionary) -> void:
	d = plano
	topo = plano.topo
	g = plano.grafo

func _reg(tipo: String, p: Vector2, msg: String) -> void:
	registro.append({"tipo": tipo, "p": p, "msg": msg})

var tempos := {}
func _marca(nome: String, t0: int) -> int:
	var t := Time.get_ticks_msec()
	tempos[nome] = t - t0
	if OS.has_environment("GTA_DBG"): print("  rede: %s %d ms" % [nome, t - t0])
	return t

func construir() -> void:
	var t := Time.get_ticks_msec()
	_montar_trechos()
	t = _marca("trechos", t)
	_montar_juncoes()
	for J in juncoes: _portais(J)
	_limitar_portais()
	t = _marca("portais", t)
	for J in juncoes: _poligono(J)
	t = _marca("poligonos", t)
	_alturas()
	t = _marca("alturas", t)
	_perfis()
	t = _marca("perfis", t)
	for T in trechos: _estruturas(T)
	for J in juncoes: _faixas_pedestre(J)
	_conferir_faixas()
	t = _marca("estruturas", t)
	_ferrovia()
	t = _marca("ferrovia", t)
	estat.trechos = trechos.size()
	estat.cruzamentos = juncoes.filter(func(J): return J.bracos.size() >= 3).size()

# ================================================================================== trechos
func _vivas(n: int) -> Array:
	var out: Array = []
	for ei in g.adj[n]:
		if not g.arestas[ei].morta and g.arestas[ei].a != g.arestas[ei].b and not out.has(ei): out.append(ei)
	return out

func _passante(n: int) -> bool:
	var es := _vivas(n)
	if es.size() != 2: return false
	var a: Dictionary = g.arestas[es[0]]
	var b: Dictionary = g.arestas[es[1]]
	if a.cat != b.cat or absf(float(a.larg) - float(b.larg)) > .5 or a.nivel != b.nivel: return false
	var da: Vector2 = g.saida(es[0], n)
	var db: Vector2 = g.saida(es[1], n)
	return Geo.angulo(da, -db) < ANGULO_PASSANTE

func _pts_orientados(ei: int, de: int) -> PackedVector2Array:
	var e: Dictionary = g.arestas[ei]
	var pts: PackedVector2Array = (e.pts as PackedVector2Array).duplicate()
	if e.a != de: pts.reverse()
	return pts

func _montar_trechos() -> void:
	var usada := {}
	var passa := {}
	for n in g.nos.size(): passa[n] = _passante(n)
	for ei0 in g.arestas.size():
		var e0: Dictionary = g.arestas[ei0]
		if e0.morta or e0.a == e0.b or usada.has(ei0): continue
		usada[ei0] = true
		var seq: Array = [[ei0, int(e0.a)]]   # (aresta, vértice de onde ela sai no sentido do trecho)
		var fim: int = e0.b
		while passa[fim]:
			var prox := -1
			for ej in _vivas(fim):
				if not usada.has(ej): prox = ej
			if prox < 0: break
			usada[prox] = true
			seq.append([prox, fim])
			fim = g.outro(g.arestas[prox], fim)
		var ini: int = e0.a
		while passa[ini] and ini != fim:
			var prox := -1
			for ej in _vivas(ini):
				if not usada.has(ej): prox = ej
			if prox < 0: break
			usada[prox] = true
			var outro: int = g.outro(g.arestas[prox], ini)
			seq.push_front([prox, outro])
			ini = outro
		var pts := PackedVector2Array()
		var arestas: Array = []
		for par in seq:
			var p := _pts_orientados(par[0], par[1])
			arestas.append(par[0])
			if pts.is_empty(): pts.append_array(p)
			else: pts.append_array(p.slice(1))
		var limpo := PackedVector2Array([pts[0]])
		for q in pts:
			if q.distance_to(limpo[limpo.size() - 1]) > .05: limpo.append(q)
		if limpo.size() < 2: continue
		limpo[0] = g.nos[ini]
		limpo[limpo.size() - 1] = g.nos[fim]
		var cat := String(e0.cat)
		var sec := Secoes.secao(cat, float(e0.larg), String(e0.via))
		var eixo := Eixo.new(limpo, .2, float(sec.rmin))
		trechos.append({"id": trechos.size(), "arestas": arestas, "na": ini, "nb": fim, "pts": limpo, "cat": cat, "larg": float(e0.larg),
			"nivel": int(e0.nivel), "via": String(e0.via), "nome": String(e0.nome), "sec": sec, "eixo": eixo, "L": eixo.L,
			"ra": 0.0, "rb": 0.0, "ja": -1, "jb": -1, "faixas_ped": [], "estruturas": [], "max_rampa": 0.0, "y": PackedFloat32Array()})

# ================================================================================== cruzamentos
func _montar_juncoes() -> void:
	for T in trechos:
		for ponta in [0, 1]:
			var n: int = T.na if ponta == 0 else T.nb
			if not juncao_de.has(n):
				juncao_de[n] = juncoes.size()
				juncoes.append({"id": juncoes.size(), "no": n, "p": g.nos[n], "bracos": [], "H": 0.0, "G": Vector2.ZERO, "poly": PackedVector2Array(),
					"setores": [], "tipo": "", "cat_max": "", "urbano": true, "faixas": []})
			var J: Dictionary = juncoes[juncao_de[n]]
			var eixo = T.eixo
			var dir: Vector2 = eixo.tang(0.0) if ponta == 0 else -eixo.tang(eixo.L)
			J.bracos.append({"t": T.id, "ini": ponta == 0, "d": dir, "ang": dir.angle(), "w": float(T.sec.meia), "sw": float(T.sec.calcada),
				"hc": float(T.sec.meio_fio), "fil": float(T.sec.filete), "r": 0.0, "cat": T.cat})
			if ponta == 0: T.ja = J.id
			else: T.jb = J.id
	for J in juncoes:
		J.bracos.sort_custom(func(a, b): return a.ang < b.ang)
		var rk := -1
		for b in J.bracos:
			if int(Geo.RANK.get(b.cat, 3)) > rk:
				rk = int(Geo.RANK.get(b.cat, 3))
				J.cat_max = b.cat
		var bairro: String = d.campo.bairro(J.p)
		J.urbano = not (bairro in ["rural", "_fundo", "vila"] or bairro.begins_with("nucleo"))
		var n: int = J.bracos.size()
		if n >= 3: J.tipo = "cruzamento"
		elif n == 2: J.tipo = "transicao"
		else:
			var b: Dictionary = J.bracos[0]
			var T: Dictionary = trechos[b.t]
			if T.cat == "ponte": J.tipo = "barreira"
			elif T.cat in ["beco", "viela"]: J.tipo = "ponta"
			else: J.tipo = "bolsao"

## O ponto de interseção das linhas A + t·da e B + u·db: [t, u] (INF se paralelas).
static func _cruza(A: Vector2, da: Vector2, B: Vector2, db: Vector2) -> Vector2:
	var den := da.cross(db)
	if absf(den) < 1e-6: return Vector2(INF, INF)
	var w := B - A
	return Vector2(w.cross(db) / den, w.cross(da) / den)

## Portais pela geometria dos filetes: para cada par de braços vizinhos (i, j) no sentido do ângulo, as bordas
## do asfalto (i do lado +n, j do lado -n) se cruzam em X; o filete de raio R toca as duas bordas a
## T = R·cot(φ/2) de X. O portal do braço fica em max(t_X + T) dos dois lados (e nunca menos que um mínimo).
func _portais(J: Dictionary) -> void:
	var n: int = J.bracos.size()
	var c: Vector2 = J.p
	J.setores = []
	if n == 1:
		var b: Dictionary = J.bracos[0]
		b.r = 0.0
		if J.tipo == "bolsao":
			var Rb: float = maxf(float(b.w) + 3.0, 6.5)
			J["Rb"] = Rb
			b.r = minf(Rb * .8, float(trechos[b.t].L) * .45)
		return
	for b in J.bracos: b.r = maxf(1.5, .35 * b.w)
	for i in n:
		var bi: Dictionary = J.bracos[i]
		var bj: Dictionary = J.bracos[(i + 1) % n]
		var phi: float = fposmod(bj.ang - bi.ang, TAU)
		var ni := Eixo.normal_de(bi.d)
		var nj := Eixo.normal_de(bj.d)
		var setor := {"i": i, "j": (i + 1) % n, "phi": phi, "R": 0.0, "X": Vector2.INF, "T": 0.0, "ti": 0.0, "tj": 0.0}
		if phi < PI - .06 and phi > .05:
			var A: Vector2 = c + ni * float(bi.w)
			var B: Vector2 = c - nj * float(bj.w)
			var tu := _cruza(A, bi.d, B, bj.d)
			if tu.x != INF:
				var R := minf(float(bi.fil), float(bj.fil)) if bi.cat != bj.cat else float(bi.fil)
				var T := R / tan(phi * .5)
				setor.X = A + bi.d * tu.x
				setor.R = R
				setor.T = T
				setor.ti = tu.x
				setor.tj = tu.y
				bi.r = maxf(bi.r, tu.x + T)
				bj.r = maxf(bj.r, tu.y + T)
		elif phi >= PI - .06:
			# Lado reto ou reflexo: as bordas só precisam sair do outro braço.
			pass
		J.setores.append(setor)

## Os portais das duas pontas de um trecho não podem se cruzar: sobra ao menos 1 m de fita (ou a metade, se curto).
func _limitar_portais() -> void:
	for T in trechos:
		var A: Dictionary = juncoes[T.ja]
		var B: Dictionary = juncoes[T.jb]
		var ba := _braco(A, T.id, true)
		var bb := _braco(B, T.id, false)
		var ra: float = ba.r
		var rb: float = bb.r
		var L: float = T.L
		var livre := minf(1.0, L * .2)
		if ra + rb > L - livre:
			var k := (L - livre) / maxf(ra + rb, 1e-3)
			ra *= k
			rb *= k
			estat.portais_reduzidos += 1
			_reg("portal", T.eixo.pos(L * .5), "portais reduzidos no trecho %s de %.0f m" % [T.cat, L])
		ba.r = ra
		bb.r = rb
		T.ra = ra
		T.rb = rb
	# Refaz os filetes com o portal que sobrou (o raio cai se não couber).
	for J in juncoes:
		for st in J.setores:
			if st.R <= 0.0: continue
			var bi: Dictionary = J.bracos[st.i]
			var bj: Dictionary = J.bracos[st.j]
			var T_cabe := minf(float(bi.r) - float(st.ti), float(bj.r) - float(st.tj))
			if T_cabe < float(st.T) - .01:
				st.T = maxf(T_cabe, 0.0)
				st.R = st.T * tan(float(st.phi) * .5)
				estat.filetes_reduzidos += 1

func _braco(J: Dictionary, t: int, ini: bool) -> Dictionary:
	for b in J.bracos:
		if b.t == t and b.ini == ini: return b
	return J.bracos[0]

## Ponto e normal "para o lado de ângulo crescente" do portal de um braço (da fita real do trecho).
func portal(b: Dictionary) -> Dictionary:
	var T: Dictionary = trechos[b.t]
	var eixo = T.eixo
	var s: float = b.r if b.ini else eixo.L - float(b.r)
	var p: Vector2 = eixo.pos(s)
	var n: Vector2 = eixo.nrm(s) * (1.0 if b.ini else -1.0)
	return {"s": s, "p": p, "n": n, "esq": p + n * float(b.w), "dir": p - n * float(b.w)}

## O polígono do cruzamento: para cada braço o lado direito e o esquerdo do portal, e entre braços vizinhos o
## filete (arco tangente às duas bordas) ou a ligação reta (lado reto ou reflexo).
func _poligono(J: Dictionary) -> void:
	var n: int = J.bracos.size()
	var poly := PackedVector2Array()
	var c: Vector2 = J.p
	if n == 1:
		_bolsao(J)
		return
	for i in n:
		var bi: Dictionary = J.bracos[i]
		var pi_ := portal(bi)
		poly.append(pi_.dir)
		poly.append(pi_.esq)
		var st: Dictionary = J.setores[i]
		st["arco"] = PackedVector2Array()
		if st.R > .05 and st.X != Vector2.INF:
			var bj: Dictionary = J.bracos[st.j]
			var X: Vector2 = st.X
			var Ai: Vector2 = X + bi.d * float(st.T)
			var Aj: Vector2 = X + bj.d * float(st.T)
			var bis: Vector2 = (bi.d + bj.d).normalized()
			var C: Vector2 = X + bis * (float(st.R) / sin(float(st.phi) * .5))
			var a0 := (Ai - C).angle()
			var a1 := (Aj - C).angle()
			var da := wrapf(a1 - a0, -PI, PI)
			var nseg := maxi(2, ceili(absf(da) * float(st.R) / .8))
			var arco := PackedVector2Array()
			# Só os pontos aquém dos dois portais (o canto do portal vem do eixo real, que pode curvar: o ponto de
			# tangência na borda reta cairia alguns centímetros além dele e faria um espinho no polígono).
			for k in nseg + 1:
				var q := C + Vector2.from_angle(a0 + da * k / nseg) * float(st.R)
				if (q - c).dot(bi.d) > float(bi.r) - .05 or (q - c).dot(bj.d) > float(bj.r) - .05: continue
				arco.append(q)
			st.arco = arco
			st["C"] = C
			poly.append_array(arco)
	var limpo := PackedVector2Array()
	for q in poly:
		if limpo.is_empty() or q.distance_to(limpo[limpo.size() - 1]) > .02: limpo.append(q)
	if limpo.size() > 2 and limpo[0].distance_to(limpo[limpo.size() - 1]) < .02: limpo.resize(limpo.size() - 1)
	J.poly = limpo
	J["tri"] = Geometry2D.triangulate_polygon(limpo)
	if (J.tri as PackedInt32Array).is_empty():
		J["bruto"] = limpo
		var casco := Geometry2D.convex_hull(limpo)
		casco.resize(casco.size() - 1)
		J.poly = casco
		J.tri = Geometry2D.triangulate_polygon(casco)
		estat.poligonos_fallback += 1
		_reg("cruzamento", J.p, "poligono refeito pelo casco convexo (%d bracos)" % n)

## Ponta de via: bolsão de retorno (um círculo de asfalto em volta da ponta), barreira ou ponta reta.
func _bolsao(J: Dictionary) -> void:
	var b: Dictionary = J.bracos[0]
	var T: Dictionary = trechos[b.t]
	if J.tipo != "bolsao":
		J.poly = PackedVector2Array()
		J.tri = PackedInt32Array()
		return
	var Rb: float = J.Rb
	var pt := portal(b)
	var C: Vector2 = J.p
	var a_dir: float = ((pt.dir as Vector2) - C).angle()
	var a_esq: float = ((pt.esq as Vector2) - C).angle()
	# Do lado esquerdo do portal, dando a volta por trás da ponta, até o lado direito.
	var span := fposmod(a_dir - a_esq, TAU)
	var poly := PackedVector2Array([pt.dir, pt.esq])
	var nseg := maxi(8, ceili(span * Rb / 1.5))
	for k in range(1, nseg):
		var a: float = a_esq + span * k / nseg
		var rr := Rb
		poly.append(C + Vector2.from_angle(a) * rr)
	J.poly = poly
	J["tri"] = Geometry2D.triangulate_polygon(poly)
	estat.bolsoes += 1

# ================================================================================== alturas e perfis
func plano(J: Dictionary, p: Vector2) -> float:
	return float(J.H) + (J.G as Vector2).dot(p - (J.p as Vector2))

func _alturas() -> void:
	for J in juncoes:
		var h: float = topo.altura_suave(J.p, 10.0)
		h = maxf(h, NIVEL_MAR + 1.0)
		if topo.lagoa(J.p) > -30.0: h = maxf(h, NIVEL_LAGOA + .8)
		J.H = h
		J["H0"] = h
	# A ponta da ponte no continente fica na altura do tabuleiro (barreira diante do túnel em obras).
	for J in juncoes:
		if J.tipo == "barreira": J.H = maxf(float(J.H), ALTURA_PONTE)
	# Relaxação: |ΔH| entre as pontas de cada trecho cabe no greide da classe sobre o comprimento útil (entre os
	# portais), com folga para as transições aos planos dos cruzamentos.
	for it in 300:
		var mexeu := false
		for T in trechos:
			var A: Dictionary = juncoes[T.ja]
			var B: Dictionary = juncoes[T.jb]
			if T.ja == T.jb: continue
			var util := maxf(float(T.L) - float(T.ra) - float(T.rb), 1.0)
			var lim := .72 * float(T.sec.rampa) * util
			var dh: float = B.H - A.H
			if absf(dh) > lim + .005:
				var exc := (absf(dh) - lim) * signf(dh)
				var fa := 0.0 if A.tipo == "barreira" else (1.0 if B.tipo == "barreira" else .5)
				A.H += exc * fa
				B.H -= exc * (1.0 - fa)
				mexeu = true
		if not mexeu: break
	# Gradiente do plano: mínimos quadrados dos greides que os braços pedem até o vizinho, regularizado pelo
	# gradiente do terreno: min Σ (G·d_i - s_i)² + λ|G - G_terreno|², com |G| limitado pela classe.
	for J in juncoes:
		var gmax := Secoes.rampa_cruzamento(J.cat_max)
		if J.bracos.size() == 1: gmax = float(trechos[J.bracos[0].t].sec.rampa) * .5
		var gt: Vector2 = topo.gradiente(J.p, 10.0)
		var lam := .6
		var a11 := lam
		var a12 := 0.0
		var a22 := lam
		var b1 := lam * gt.x
		var b2 := lam * gt.y
		for br in J.bracos:
			var T: Dictionary = trechos[br.t]
			var outro: Dictionary = juncoes[T.jb if br.ini else T.ja]
			var si := 0.0 if outro.id == J.id else (float(outro.H) - float(J.H)) / maxf(float(T.L), 1.0)
			var dv: Vector2 = br.d
			a11 += dv.x * dv.x
			a12 += dv.x * dv.y
			a22 += dv.y * dv.y
			b1 += si * dv.x
			b2 += si * dv.y
		var det := a11 * a22 - a12 * a12
		var G := gt
		if absf(det) > 1e-9: G = Vector2((b1 * a22 - b2 * a12) / det, (a11 * b2 - a12 * b1) / det)
		J.G = G.limit_length(gmax)
		if J.tipo == "barreira": J.G = Vector2.ZERO

func _perfis() -> void:
	# Quem passa por baixo de um viaduto primeiro: o tabuleiro de cima depende do greide de baixo.
	var viads: Array = (d.saneamento.get("viadutos", []) as Array)
	var por_cima := {}
	for v in viads:
		var sob := _trecho_perto(v.p, false)
		var sobre := _trecho_perto(v.p, true)
		if sob < 0 or sobre < 0:
			_reg("viaduto", v.p, "sem trecho (sob %d, sobre %d)" % [sob, sobre])
			continue
		if not por_cima.has(sobre): por_cima[sobre] = []
		por_cima[sobre].append({"sob": sob, "p": v.p, "elev": float(v.elev), "meia": float(v.meia_sob)})
	for T in trechos:
		if not por_cima.has(T.id): _perfil(T, [])
	for T in trechos:
		if por_cima.has(T.id):
			var lim: Array = []
			for v in por_cima[T.id]:
				var S: Dictionary = trechos[v.sob]
				var ys := y_em(S, S.eixo.projetar(v.p).x)
				var s_v: float = T.eixo.projetar(v.p).x
				lim.append({"a": s_v - v.meia - 2.0, "b": s_v + v.meia + 2.0, "y": ys + v.elev})
			_perfil(T, lim)
			_reg("viaduto", T.eixo.pos(0.0), "%s com %d tabuleiro(s): %s" % [T.nome, lim.size(), str(lim)])

func _trecho_perto(p: Vector2, expressa: bool) -> int:
	var best := -1
	var bd := 3.0
	for T in trechos:
		if (T.cat == "expressa") != expressa: continue
		if not Geo.caixa(T.pts).grow(4.0).has_point(p): continue
		var dd: float = absf(T.eixo.projetar(p).y)
		if dd < bd:
			bd = dd
			best = T.id
	return best

## Y no eixo do trecho em s (do perfil denso).
func y_em(T: Dictionary, s: float) -> float:
	var y: PackedFloat32Array = T.y
	var f := clampf(s, 0.0, float(T.L)) / DENSO
	var i := mini(int(f), y.size() - 2)
	return lerpf(y[i], y[i + 1], f - i)

func rampa_em(T: Dictionary, s: float) -> float:
	return (y_em(T, s + .5) - y_em(T, s - .5)) / 1.0

## Altura natural "de projeto" ao longo do eixo: terreno suavizado, nunca abaixo da água.
func _natural(p: Vector2, r: float) -> float:
	var h: float = topo.altura_suave(p, r)
	if topo.lagoa(p) > -20.0: h = maxf(h, NIVEL_LAGOA + .8)
	return maxf(h, NIVEL_MAR + 1.0)

## O perfil de um trecho: tenta com o greide de projeto um pouco abaixo do limite e vai baixando até caber. Com
## tabuleiros (viaduto), a curva vertical do topo rebaixa o greide em |A|·L/8: a cota mínima sobe o que faltou
## e o perfil é refeito até o vão livre ficar garantido.
func _perfil(T: Dictionary, limites: Array) -> void:
	var lim0: float = float(T.sec.rampa)
	var lim := lim0
	var res := {}
	var lims: Array = limites.map(func(x): return (x as Dictionary).duplicate())
	var s0: float = T.ra
	var s1: float = float(T.L) - float(T.rb)
	var ya := plano(juncoes[T.ja], T.eixo.pos(s0))
	var yb := plano(juncoes[T.jb], T.eixo.pos(s1))
	var melhor := {}
	var melhor_falta := INF
	var melhor_lim := lim0
	for volta in 4:
		# Com tabuleiro, o limite passa a ser o da rampa de viaduto ou o que o vão exige a partir dos planos das
		# pontas (com 20% de folga para as curvas verticais), o que for maior.
		if not lims.is_empty():
			lim = maxf(lim0, RAMPA_VIADUTO)
			for lm in lims:
				var yl: float = float(lm.y) + .3
				lim = maxf(lim, 1.2 * (yl - ya) / maxf(float(lm.a) - s0, 1.0))
				lim = maxf(lim, 1.2 * (yl - yb) / maxf(s1 - float(lm.b), 1.0))
		res = {}
		for fator in [.92, .8, .68, .56, .45]:
			var r2 := _perfil_tentativa(T, lims, lim * fator)
			if res.is_empty() or float(r2.max) < float(res.max): res = r2
			if float(r2.max) <= lim + .002: break
		var falta := 0.0
		for k in lims.size():
			var y0: float = float(limites[k].y) + .3
			var s: float = lims[k].a
			while s <= float(lims[k].b):
				var i := mini(int(s / DENSO), (res.dense as PackedFloat32Array).size() - 1)
				falta = maxf(falta, y0 - float(res.dense[i]))
				s += DENSO
		if falta < melhor_falta:
			melhor = res
			melhor_falta = falta
			melhor_lim = lim
		if falta <= .01: break
		for lm in lims: lm.y = float(lm.y) + falta + .05
	res = melhor
	lim = melhor_lim
	if melhor_falta > .01: _reg("viaduto", T.eixo.pos(T.L * .5), "%s: faltam %.2f m de vão sob o tabuleiro" % [T.nome, melhor_falta])
	T.y = res.dense
	T["pvi"] = res.pvi
	T.max_rampa = res.max
	T["rampa_lim"] = lim
	if float(res.max) > lim + .005:
		estat.rampa_excedida += 1
		_reg("greide", T.eixo.pos(T.L * .5), "%s %s: greide %.1f%% > %.0f%% (L %.0f m)" % [T.cat, T.nome, float(res.max) * 100.0, lim * 100.0, T.L])

func _perfil_tentativa(T: Dictionary, limites: Array, gmax: float) -> Dictionary:
	var eixo = T.eixo
	var L: float = eixo.L
	var A: Dictionary = juncoes[T.ja]
	var B: Dictionary = juncoes[T.jb]
	var s0: float = T.ra
	var s1: float = L - float(T.rb)
	var ya := plano(A, eixo.pos(s0))
	var yb := plano(B, eixo.pos(s1))
	var ga: float = (A.G as Vector2).dot(eixo.tang(s0))
	var gb: float = (B.G as Vector2).dot(eixo.tang(s1))
	var ell := s1 - s0
	var cat: String = T.cat
	var pvi_s := PackedFloat32Array()
	var pvi_y := PackedFloat32Array()
	var lc := [0.0, 0.0]
	var curto := ell <= 40.0 and limites.is_empty() and cat != "ponte"
	if not curto:
		var n := maxi(3, ceili(ell / PASSO_PERFIL) + 1)
		var ss := PackedFloat32Array()
		var yt := PackedFloat32Array()
		var lo := PackedFloat32Array()
		for k in n:
			var s := s0 + ell * k / (n - 1)
			var p: Vector2 = eixo.pos(s)
			var alvo: float
			if cat == "tunel": alvo = lerpf(ya, yb, float(k) / (n - 1))
			elif cat == "ponte": alvo = clampf(_natural(p, 8.0), NIVEL_MAR + 2.0, ALTURA_PONTE)
			else: alvo = _natural(p, minf(float(T.sec.meia) + 3.0, 10.0))
			var piso := -1e9
			if topo.costa(p) < -60.0 and cat in ["ponte", "expressa", "arterial", "estrada"]: piso = ALTURA_PONTE
			elif topo.costa(p) < 0.0: piso = NIVEL_MAR + 1.5
			for lm in limites:
				if s >= lm.a and s <= lm.b: piso = maxf(piso, lm.y + .3)
			ss.append(s)
			yt.append(maxf(alvo, piso))
			lo.append(piso)
		# Cone das cotas mínimas (viável por construção: M[k] = max_j lo[j] - i·|s_k - s_j|).
		var M := lo.duplicate()
		for k in range(1, n): M[k] = maxf(M[k], M[k - 1] - gmax * (ss[k] - ss[k - 1]))
		for k in range(n - 2, -1, -1): M[k] = maxf(M[k], M[k + 1] - gmax * (ss[k + 1] - ss[k]))
		# Alvo suavizado (média móvel de ±15 m), envelope dos portais e passes de greide.
		var sm := yt.duplicate()
		for k in range(1, n - 1):
			var acc := 0.0
			var cnt := 0
			for jj in range(maxi(0, k - 3), mini(n, k + 4)):
				acc += yt[jj]
				cnt += 1
			sm[k] = maxf(acc / cnt, M[k])
		sm[0] = ya
		sm[n - 1] = yb
		for volta in 5:
			for k in range(1, n - 1):
				var ds := ss[k] - ss[0]
				var dsb := ss[n - 1] - ss[k]
				var mn := maxf(ya - gmax * ds, yb - gmax * dsb)
				var mx := minf(ya + gmax * ds, yb + gmax * dsb)
				sm[k] = maxf(clampf(sm[k], mn, maxf(mx, mn)), M[k])
			for k in range(1, n):
				var dd := ss[k] - ss[k - 1]
				sm[k] = clampf(sm[k], sm[k - 1] - gmax * dd, sm[k - 1] + gmax * dd)
			for k in range(n - 2, -1, -1):
				var dd := ss[k + 1] - ss[k]
				sm[k] = clampf(sm[k], sm[k + 1] - gmax * dd, sm[k + 1] + gmax * dd)
			sm[0] = ya
			sm[n - 1] = yb
		# As cotas mínimas (tabuleiros) por último: o máximo de duas funções de greide ≤ gmax ainda tem greide ≤ gmax.
		for k in range(1, n - 1): sm[k] = maxf(sm[k], M[k])
		# PVIs (RDP no plano s-y) e os PVIs virtuais dos portais: a curva vertical da ponta começa exatamente no
		# portal (PVC = s0) com o greide do plano do cruzamento (continuidade C1 com ele).
		var sy := PackedVector2Array()
		for k in n: sy.append(Vector2(ss[k], sm[k]))
		var pv := Geo.rdp(sy, .2)
		var Kc: float = T.sec.K
		var p1 := pv[1]
		var g1 := (p1.y - ya) / maxf(p1.x - s0, .01)
		var lca := clampf(Kc * absf(g1 - ga) * 100.0, 4.0, .35 * (p1.x - s0))
		var pm := pv[pv.size() - 2]
		var gm := (yb - pm.y) / maxf(s1 - pm.x, .01)
		var lcb := clampf(Kc * absf(gb - gm) * 100.0, 4.0, .35 * (s1 - pm.x))
		if pv.size() == 2:
			lca = minf(lca, ell * .3)
			lcb = minf(lcb, ell * .3)
		var va := Vector2(s0 + lca * .5, ya + ga * lca * .5)
		var vb := Vector2(s1 - lcb * .5, yb - gb * lcb * .5)
		var lista := PackedVector2Array([Vector2(s0, ya), va])
		for k in range(1, pv.size() - 1):
			if pv[k].x > va.x + 1.0 and pv[k].x < vb.x - 1.0: lista.append(pv[k])
		lista.append(vb)
		lista.append(Vector2(s1, yb))
		for q in lista:
			pvi_s.append(q.x)
			pvi_y.append(q.y)
		lc = [lca, lcb]
	else:
		pvi_s.append_array([s0, maxf(s1, s0 + .01)])
		pvi_y.append_array([ya, yb])
	# Curvas verticais parabólicas: forçadas nos PVIs virtuais, nas demais L = K·|A| limitada pelas tangentes.
	var m := pvi_s.size()
	var gr := PackedFloat32Array()
	for k in m - 1: gr.append((pvi_y[k + 1] - pvi_y[k]) / maxf(pvi_s[k + 1] - pvi_s[k], .01))
	var lv := PackedFloat32Array()
	lv.resize(m)
	lv.fill(0.0)
	var K: float = T.sec.K
	if not curto and m >= 4:
		lv[1] = float(lc[0])
		lv[m - 2] = float(lc[1])
	for k in range(2, m - 2):
		var Aperc := absf(gr[k] - gr[k - 1]) * 100.0
		var tan_in := pvi_s[k] - pvi_s[k - 1] - lv[k - 1] * .5
		var tan_out := pvi_s[k + 1] - pvi_s[k] - (lv[k + 1] * .5 if k + 1 == m - 2 else (pvi_s[k + 1] - pvi_s[k]) * .5)
		lv[k] = clampf(K * Aperc, 0.0, maxf(2.0 * minf(tan_in, tan_out) * .95, 0.0))
	var dense := PackedFloat32Array()
	var npts := int(ceil(L / DENSO)) + 1
	dense.resize(npts)
	for i in npts:
		var s := minf(i * DENSO, L)
		var y: float
		if s <= s0: y = plano(A, eixo.pos(s))
		elif s >= s1: y = plano(B, eixo.pos(s))
		elif curto:
			# Curto: Hermite cúbico entre os dois portais (valor e greide dos planos nas duas pontas).
			var t := (s - s0) / maxf(ell, .01)
			var h00 := 2 * t * t * t - 3 * t * t + 1
			var h10 := t * t * t - 2 * t * t + t
			var h01 := -2 * t * t * t + 3 * t * t
			var h11 := t * t * t - t * t
			y = h00 * ya + h10 * ell * ga + h01 * yb + h11 * ell * gb
		else:
			y = _y_pvi(s, pvi_s, pvi_y, gr, lv)
		dense[i] = y
	var mx := 0.0
	var k0 := int(ceil(s0 / DENSO))
	var k1 := int(floor(s1 / DENSO))
	for k in range(k0, k1 - 1): mx = maxf(mx, absf(dense[k + 2] - dense[k]) / (2.0 * DENSO))
	return {"dense": dense, "pvi": [pvi_s, pvi_y, lv], "max": mx}

static func _y_pvi(s: float, ps: PackedFloat32Array, py: PackedFloat32Array, gr: PackedFloat32Array, lv: PackedFloat32Array) -> float:
	var m := ps.size()
	var k := 0
	while k < m - 2 and s > ps[k + 1]: k += 1
	var y := py[k] + gr[k] * (s - ps[k])
	# Dentro da curva vertical do PVI k+1 (se houver) ou da do PVI k.
	for j in [k, k + 1]:
		if j <= 0 or j >= m - 1 or lv[j] <= .01: continue
		var pvc := ps[j] - lv[j] * .5
		if s >= pvc and s <= ps[j] + lv[j] * .5:
			var x := s - pvc
			var y_pvc := py[j] - gr[j - 1] * lv[j] * .5
			return y_pvc + gr[j - 1] * x + (gr[j] - gr[j - 1]) * x * x / (2.0 * lv[j])
	return y

# ================================================================================== estruturas
## Faixas de estrutura ao longo do trecho: "elevado" (greide > ELEVADO acima do terreno natural ou sobre a
## água: tabuleiro, guarda-corpo e pilares; nas pontas baixas, muro de aterro) e "tunel" (cobertura > 7 m).
func _estruturas(T: Dictionary) -> void:
	var eixo = T.eixo
	var L: float = eixo.L
	var passo := 2.0
	var tipo_ant := ""
	var ini := 0.0
	var faixas: Array = []
	var s := 0.0
	while true:
		var p: Vector2 = eixo.pos(s)
		var y := y_em(T, s)
		var hn: float = topo.altura(p)
		var tipo := ""
		if T.cat == "tunel" and hn - y > COBERTURA_TUNEL: tipo = "tunel"
		elif (T.cat in ["expressa", "ponte"] and y - hn > ELEVADO) or (topo.costa(p) < -1.0 and T.cat != "tunel"): tipo = "elevado"
		if tipo != tipo_ant:
			if tipo_ant != "": faixas.append({"tipo": tipo_ant, "a": ini, "b": s})
			ini = s
			tipo_ant = tipo
		if s >= L: break
		s = minf(s + passo, L)
	if tipo_ant != "": faixas.append({"tipo": tipo_ant, "a": ini, "b": L})
	var out: Array = []
	for f in faixas:
		if f.b - f.a < 6.0: continue
		if f.tipo == "elevado":
			f.a = maxf(f.a - 1.0, float(T.ra))
			f.b = minf(f.b + 1.0, L - float(T.rb))
		out.append(f)
	# Túnel: um só, entre o primeiro e o último trecho coberto.
	var tun := out.filter(func(f): return f.tipo == "tunel")
	if tun.size() > 1:
		var a: float = tun[0].a
		var b: float = tun[tun.size() - 1].b
		out = out.filter(func(f): return f.tipo != "tunel")
		out.append({"tipo": "tunel", "a": a, "b": b})
	T.estruturas = out

func estrutura_em(T: Dictionary, s: float) -> String:
	for f in T.estruturas:
		if s >= f.a and s <= f.b: return f.tipo
	return ""

# ================================================================================== faixas de pedestre
## Em cruzamento urbano de 3+ braços, em cada braço de classe com faixa de pedestres e calçada: a faixa fica
## na fita do braço, de r + RECUO a r + RECUO + LARG_FAIXA; a calçada rebaixa ali (rampas) e a linha de retenção
## fica logo depois, só na metade de quem chega (mão direita).
func _faixas_pedestre(J: Dictionary) -> void:
	if J.bracos.size() < 3 or not J.urbano: return
	for b in J.bracos:
		var T: Dictionary = trechos[b.t]
		if not bool(T.sec.faixa_ped) or float(T.sec.calcada) <= 0.0: continue
		var ell: float = float(T.L) - float(T.ra) - float(T.rb)
		if ell < 2.0 * (RECUO_FAIXA + LARG_FAIXA + 3.0): continue
		if estrutura_em(T, float(T.ra) + 2.0) != "" or estrutura_em(T, float(T.L) - float(T.rb) - 2.0) != "": continue
		var a: float
		if b.ini: a = float(b.r) + RECUO_FAIXA
		else: a = float(T.L) - float(b.r) - RECUO_FAIXA - LARG_FAIXA
		T.faixas_ped.append({"a": a, "b": a + LARG_FAIXA, "ini": b.ini, "j": J.id})
		J.faixas.append(b.t)
		estat.faixas_ped += 1

## Faixas mal postas saem (Etapa 3): as que acabam no asfalto de outra rua ou dentro de outro cruzamento em vez de numa
## calçada, e a segunda de um quarteirão curto demais (duas zebras coladas, sem lugar para um carro entre elas).
const ENTRE_FAIXAS := 14.0
func _conferir_faixas() -> void:
	var grade := {}   # célula de 32 m -> [[trecho, a, b, meia]]
	for T in trechos:
		var pts: PackedVector2Array = Geo.rdp(T.eixo.pd, .1)
		for i in pts.size() - 1:
			var c := Rect2(pts[i], Vector2.ZERO).expand(pts[i + 1]).grow(float(T.sec.meia) + 1.0)
			for y in range(floori(c.position.y / 32.0), floori(c.end.y / 32.0) + 1):
				for x in range(floori(c.position.x / 32.0), floori(c.end.x / 32.0) + 1):
					var k := Vector2i(x, y)
					if not grade.has(k): grade[k] = []
					grade[k].append([T.id, pts[i], pts[i + 1], float(T.sec.meia)])
	var ruim := func(T: Dictionary, f: Dictionary) -> bool:
		for s: float in [f.a, (float(f.a) + float(f.b)) * .5, f.b]:
			for lado: float in [-1.0, 1.0]:
				var p: Vector2 = T.eixo.pos(s) + T.eixo.nrm(s) * lado * (float(T.sec.meia) + float(T.sec.calcada) * .5)
				for g2 in grade.get(Vector2i(floori(p.x / 32.0), floori(p.y / 32.0)), []):
					if g2[0] == T.id or p.distance_to(Geometry2D.get_closest_point_to_segment(p, g2[1], g2[2])) > float(g2[3]) - .1: continue
					var o: Dictionary = trechos[g2[0]]
					if absf(y_em(o, o.eixo.projetar(p).x) - y_em(T, s)) < 2.5: return true
				for J in [juncoes[T.ja] if int(T.ja) >= 0 else {}, juncoes[T.jb] if int(T.jb) >= 0 else {}]:
					if not J.is_empty() and (J.poly as PackedVector2Array).size() >= 3 and Geometry2D.is_point_in_polygon(p, J.poly): return true
		return false
	estat["faixas_tiradas"] = 0
	for T in trechos:
		if T.faixas_ped.is_empty(): continue
		var fica: Array = T.faixas_ped.filter(func(f): return not ruim.call(T, f))
		if fica.size() == 2 and absf(float(fica[0].a) - float(fica[1].a)) - LARG_FAIXA < ENTRE_FAIXAS:
			# Fica a do cruzamento maior (na dúvida, a primeira).
			fica = [fica[1 if juncoes[fica[1].j].bracos.size() > juncoes[fica[0].j].bracos.size() else 0]]
		var saem: int = T.faixas_ped.size() - fica.size()
		if saem == 0: continue
		for f in T.faixas_ped:
			if not fica.has(f): (juncoes[f.j].faixas as Array).erase(T.id)
		T.faixas_ped = fica
		estat.faixas_ped -= saem
		estat.faixas_tiradas += saem

## Altura da calçada (acima do asfalto na borda) em s: o meio-fio inteiro, rebaixado nas faixas de pedestre.
func meio_fio_em(T: Dictionary, s: float) -> float:
	var hc: float = T.sec.meio_fio
	for f in T.faixas_ped:
		if s >= f.a - TRANSICAO_RAMPA and s <= f.b + TRANSICAO_RAMPA:
			var k := 1.0
			if s < f.a: k = (f.a - s) / TRANSICAO_RAMPA
			elif s > f.b: k = (s - f.b) / TRANSICAO_RAMPA
			else: k = 0.0
			hc = minf(hc, lerpf(.02, float(T.sec.meio_fio), clampf(k, 0.0, 1.0)))
	return hc

# ================================================================================== ferrovia
## O trilho (planta V3 + saneamento): topo do trilho = terreno suavizado + aterro e(s) do saneamento, com vão
## mínimo sobre as ruas das passagens inferiores e igual ao greide da rua na passagem em nível; greide ≤ 3,5%.
func _ferrovia() -> void:
	var trem: PackedVector2Array = d.trem
	if trem.size() < 2: return
	var eixo := Eixo.new(trem, .3)
	var L := eixo.L
	var pt: Dictionary = d.saneamento.perfil_trem
	var es: PackedFloat32Array = pt.s
	var ee: PackedFloat32Array = pt.e
	var n := int(ceil(L / 5.0)) + 1
	var ss := PackedFloat32Array()
	var base := PackedFloat32Array()
	for k in n:
		var s := minf(k * 5.0, L)
		ss.append(s)
		base.append(_natural(eixo.pos(s), 6.0))
	# Terreno de base suavizado (±40 m) e o aterro do saneamento.
	var y := PackedFloat32Array()
	y.resize(n)
	for k in n:
		var acc := 0.0
		var cnt := 0
		for j in range(maxi(0, k - 8), mini(n, k + 9)):
			acc += base[j]
			cnt += 1
		var e := 0.0
		if es.size() > 0:
			var f := clampf(ss[k] / 5.0, 0.0, es.size() - 1.001)
			e = lerpf(ee[int(f)], ee[mini(int(f) + 1, es.size() - 1)], f - int(f))
		y[k] = acc / cnt + e
	var fixos := {}
	var travessias: Array = []
	for t in d.saneamento.get("travessias_trem", []):
		var Tr := _trecho_perto_pts(t.p)
		var yr := y_em(trechos[Tr], trechos[Tr].eixo.projetar(t.p).x) if Tr >= 0 else _natural(t.p, 6.0)
		var st: float = eixo.projetar(t.p).x
		travessias.append({"s": st, "tipo": t.tipo, "meia": float(t.meia), "y_rua": yr, "trecho": Tr, "p": t.p})
		var k0 := int(round(st / 5.0))
		if t.tipo == "nivel":
			for k in range(maxi(0, k0 - 1), mini(n, k0 + 2)): fixos[k] = yr
		else:
			var alcance := int(ceil((float(t.meia) + 4.0) / 5.0))
			for k in range(maxi(0, k0 - alcance), mini(n, k0 + alcance + 1)): y[k] = maxf(y[k], yr + VAO_TREM)
	var gm := .035
	for volta in 6:
		for k in fixos: y[k] = fixos[k]
		for k in range(1, n): y[k] = clampf(y[k], y[k - 1] - gm * 5.0, y[k - 1] + gm * 5.0)
		for k in range(n - 2, -1, -1): y[k] = clampf(y[k], y[k + 1] - gm * 5.0, y[k + 1] + gm * 5.0)
	for k in fixos: y[k] = fixos[k]
	var dense := PackedFloat32Array()
	var nd := int(ceil(L / DENSO)) + 1
	for i in nd:
		var f := minf(i * DENSO, L) / 5.0
		var i0 := mini(int(f), n - 2)
		dense.append(lerpf(y[i0], y[i0 + 1], f - i0))
	# Vãos (passagens inferiores) e a faixa em aterro.
	var vaos: Array = []
	for t in travessias:
		if t.tipo == "inferior": vaos.append({"a": t.s - t.meia - 3.0, "b": t.s + t.meia + 3.0})
	ferrovia = {"eixo": eixo, "L": L, "y": dense, "travessias": travessias, "vaos": vaos}

func _trecho_perto_pts(p: Vector2) -> int:
	var best := -1
	var bd := 4.0
	for T in trechos:
		if not Geo.caixa(T.pts).grow(6.0).has_point(p): continue
		var dd: float = absf(T.eixo.projetar(p).y)
		if dd < bd:
			bd = dd
			best = T.id
	return best

func y_trem(s: float) -> float:
	var y: PackedFloat32Array = ferrovia.y
	var f := clampf(s, 0.0, float(ferrovia.L)) / DENSO
	var i := mini(int(f), y.size() - 2)
	return lerpf(y[i], y[i + 1], f - i)
