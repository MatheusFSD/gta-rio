extends RefCounted
## A geometria das obras (Etapas 9, 11 a 15 e 16): fitas das vias, cruzamentos, calçadas, meios-fios, rampas,
## sinalização, estruturas (tabuleiros, pilares, muros de aterro, túneis), ferrovia, barreiras e água.
##
## Seção de uma fita em (s, u), u para o lado de N (a direita de quem anda no sentido de s):
##     y(s, u) = Y(s) + (1-β)·(-q·min(|u|, w)) + β·(G·N)·u
## q: abaulamento da classe; β = 1 no portal e 0 a 12 m dele (smoothstep): no portal a seção é exatamente o
## plano do cruzamento (Y = H + G·(p - nó)), e a junção fita/cruzamento é contínua (C0) sem degrau.
## Calçada: y(s, ±w) + hc(s), hc rebaixado nas faixas de pedestre (rampas). Marcas: 1,5 cm acima do asfalto.
const Geo = preload("res://scripts/city/planning/geo.gd")
const Secoes = preload("res://scripts/city/mapa3d/secoes.gd")
const PlanV2 = preload("res://scripts/city/city_plan_v2.gd")

const ACIMA := .015          # marcas sobre o asfalto
const SAIA := 1.3            # saia da calçada (esconde a borda contra o terreno)
const PARAPEITO := .9
const TABULEIRO := 1.2
const PILAR_CADA := 30.0
const TUBO_ALT := 6.0
const BOCA := 6.0            # m do bloco do portal para cada lado da boca do túnel
const CHANFRO := .5     # m de rampa do meio-fio na colisão (o visual é vertical)
const COR_TERRA := Color("6e5a44")
const COR_MURO := Color("8a857b")
const COR_TUBO := Color("948f85")
const COR_LASTRO := Color("766f65")
const COR_DORMENTE := Color("5a4632")
const COR_TRILHO := Color("8d8f92")

var rede
var terreno
var d: Dictionary
var m   # malha.gd
var estat := {"marcas": 0, "listras": 0, "retencoes": 0, "pilares": 0, "u_kappa": 0, "u_kappa_removidas": 0, "rampas": 0, "estacoes": 0}
var tampas: Array = []   # {camada, poly (2D), y_teto}

func _init(plano: Dictionary, r, t, malha) -> void:
	d = plano
	rede = r
	terreno = t
	m = malha

func construir() -> void:
	for T in rede.trechos: _fita(T)
	for J in rede.juncoes: _juncao(J)
	_ferrovia()
	_agua()

# ================================================================================== seção
func _beta(T: Dictionary, s: float) -> Array:
	var ba := 1.0 - smoothstep(float(T.ra), float(T.ra) + 12.0, s)
	var bb := 1.0 - smoothstep(float(T.L) - float(T.rb), float(T.L) - float(T.rb) - 12.0, s)
	if ba >= bb: return [ba, rede.juncoes[T.ja]]
	return [bb, rede.juncoes[T.jb]]

## Altura da superfície em (s, u): a seção abaulada (Y - q·min(|u|, w)) puxada para o plano do cruzamento perto
## do portal, y = (1-β)·seção + β·plano(J, p): no portal (β = 1) a fita está exatamente no plano (C0 garantido).
func sup(T: Dictionary, s: float, u: float) -> float:
	var base: float = rede.y_em(T, s) - float(T.sec.q) * minf(absf(u), float(T.sec.meia))
	var bg := _beta(T, s)
	var beta: float = bg[0]
	if beta <= 0.0: return base
	var p: Vector2 = T.eixo.pos(s) + T.eixo.nrm(s) * u
	return lerpf(base, rede.plano(bg[1], p), beta)

func _p3(T: Dictionary, s: float, u: float, dy := 0.0) -> Vector3:
	var p: Vector2 = T.eixo.pos(s) + T.eixo.nrm(s) * u
	return Vector3(p.x, sup(T, s, u) + dy, p.y)

# ================================================================================== fitas
func _fita(T: Dictionary) -> void:
	var eixo = T.eixo
	var s0: float = T.ra
	var s1: float = float(T.L) - float(T.rb)
	if s1 - s0 < .05: return
	var fixas: Array = [s0 + 12.0, s1 - 12.0]
	for f in T.faixas_ped: fixas.append_array([f.a - 1.3, f.a, f.b, f.b + 1.3])
	for f in T.estruturas: fixas.append_array([f.a, f.b])
	var est: PackedFloat32Array = eixo.amostras(s0, s1, .03, 6.0, .75, fixas)
	# Verificação |u·κ| < 1 na borda externa (calçada): a estação onde a borda do lado de dentro da curva dobraria
	# sobre si mesma sai da fita (as vizinhas fecham a curva sem cruzar).
	var ext: float = float(T.sec.meia) + float(T.sec.calcada)
	var filtradas := PackedFloat32Array()
	for k in est.size():
		if k > 0 and k < est.size() - 1 and absf(float(eixo.curv(est[k]))) * ext >= .98:
			estat.u_kappa_removidas += 1
			continue
		filtradas.append(est[k])
	est = filtradas
	for s in est:
		if absf(float(eixo.curv(s))) * ext >= .98: estat.u_kappa += 1
	# Corridas por tipo de estrutura (a estação de fronteira entra nas duas).
	var corridas: Array = []
	var atual := ""
	var lista := PackedFloat32Array()
	for k in est.size():
		var s := est[k]
		var tipo: String = rede.estrutura_em(T, s if k == 0 else (s + est[k - 1]) * .5)
		if k > 0 and tipo != atual:
			corridas.append({"tipo": atual, "s": lista})
			lista = PackedFloat32Array([est[k - 1]])
		atual = tipo
		lista.append(s)
	corridas.append({"tipo": atual, "s": lista})
	var w: float = T.sec.meia
	var piso := Secoes.cor_piso(T.sec)
	for c in corridas:
		var ss: PackedFloat32Array = c.s
		if ss.size() < 2: continue
		for lado in [-1.0, 1.0]:
			var asf_a := PackedVector3Array()
			var asf_b := PackedVector3Array()
			for s in ss:
				asf_a.append(_p3(T, s, 0.0))
				asf_b.append(_p3(T, s, lado * w))
			m.fita("via", asf_a, asf_b, piso, Vector3.UP)
			_lateral(T, ss, lado, c.tipo)
		if c.tipo == "tunel": _tubo(T, ss, true)
		if c.tipo == "elevado": _pilares(T, ss)
	if T.cat == "expressa" or (T.cat == "arterial" and float(T.sec.canteiro) > 0.0): _canteiro(T, est)
	_marcas(T, est)
	_faixas(T)
	# Ponta seca (beco, barreira): tampa vertical no fim da fita.
	for ponta in [0, 1]:
		var J: Dictionary = rede.juncoes[T.ja if ponta == 0 else T.jb]
		if J.tipo in ["ponta", "barreira"]:
			var s := s0 if ponta == 0 else s1
			var a := _p3(T, s, -ext)
			var b := _p3(T, s, ext)
			var dirv: Vector2 = T.eixo.tang(s) * (-1.0 if ponta == 0 else 1.0)
			m.quad("via", a, b, b - Vector3(0, SAIA, 0), a - Vector3(0, SAIA, 0), COR_TERRA, Vector3(dirv.x, 0, dirv.y), false)
	for f in T.estruturas:
		if f.tipo == "tunel":
			for boca in [[f.a, 1.0], [f.b, -1.0]]:
				var sb: float = boca[0]
				var sentido: float = boca[1]
				var s_fora := clampf(sb - sentido * BOCA, s0, s1)
				var ext_ss := PackedFloat32Array()
				for i in 7: ext_ss.append(lerpf(minf(s_fora, sb), maxf(s_fora, sb), i / 6.0))
				_tubo(T, ext_ss, false)
				for lado in [-1.0, 1.0]: _lateral(T, ext_ss, lado, "tubo")
				_portal_tunel(T, sb, sentido)

## Meio-fio, calçada, saia (chão); guarda-corpo e muro/fáscia (elevado); calçada de serviço (túnel).
func _lateral(T: Dictionary, ss: PackedFloat32Array, lado: float, tipo: String) -> void:
	var w: float = T.sec.meia
	var sw: float = T.sec.calcada
	var ext := w + sw
	var n := ss.size()
	var borda := PackedVector3Array()
	var topo_in := PackedVector3Array()
	var topo_out := PackedVector3Array()
	var hint_in := PackedVector3Array()
	var hint_out := PackedVector3Array()
	for s in ss:
		var hc: float = rede.meio_fio_em(T, s) if sw > 0.0 else 0.0
		var nrm: Vector2 = T.eixo.nrm(s)
		borda.append(_p3(T, s, lado * w))
		topo_in.append(_p3(T, s, lado * w, hc))
		topo_out.append(_p3(T, s, lado * ext, hc))
		hint_in.append(Vector3(-nrm.x * lado, 0, -nrm.y * lado))
		hint_out.append(Vector3(nrm.x * lado, 0, nrm.y * lado))
	var fora := topo_out if sw > 0.0 else borda
	if tipo == "tubo":
		# Só as paredes do prolongamento do tubo dentro do bloco do portal (a calçada já veio da fita normal).
		var p_a := PackedVector3Array()
		var p_b := PackedVector3Array()
		for k in n:
			var q: Vector3 = fora[k]
			p_a.append(q)
			p_b.append(Vector3(q.x, rede.y_em(T, ss[k]) + TUBO_ALT, q.z))
		m.fita("obra", p_a, p_b, COR_TUBO, hint_in)
		return
	if sw > 0.0:
		m.fita("via", borda, topo_in, Secoes.MEIO_FIO, hint_in, false)
		m.fita("via", topo_in, topo_out, Secoes.CALCADA if tipo != "tunel" else Secoes.CONCRETO, Vector3.UP, false)
		_calcada_col(borda, topo_in, topo_out)
	if tipo == "elevado":
		# Guarda-corpo: face de dentro, topo e face de fora descendo até a fáscia (ou até o chão, no aterro baixo).
		var g_in := PackedVector3Array()
		var g_top_in := PackedVector3Array()
		var g_top_out := PackedVector3Array()
		var g_base := PackedVector3Array()
		for k in n:
			var nrm: Vector2 = T.eixo.nrm(ss[k])
			var o := Vector3(nrm.x, 0, nrm.y) * lado * .3
			var q: Vector3 = fora[k]
			g_in.append(q + Vector3(0, PARAPEITO, 0))
			g_top_out.append(q + o + Vector3(0, PARAPEITO, 0))
			var p2 := Vector2(q.x + o.x, q.z + o.z)
			var hn: float = terreno.altura(p2)
			var baixo := q.y - TABULEIRO
			if q.y - hn < 3.5 and terreno.topo.costa(p2) > 0.0: baixo = hn - .5
			g_base.append(q + o + Vector3(0, baixo - q.y, 0))
			g_top_in.append(q)
		m.fita("obra", g_top_in, g_in, Secoes.CONCRETO, hint_in)
		m.fita("obra", g_in, g_top_out, Secoes.CONCRETO, Vector3.UP)
		m.fita("obra", g_top_out, g_base, Secoes.CONCRETO, hint_out)
		# Fundo do tabuleiro (meia largura deste lado).
		var f_a := PackedVector3Array()
		var f_b := PackedVector3Array()
		for k in n:
			f_a.append(_p3(T, ss[k], 0.0, -TABULEIRO))
			var nrm: Vector2 = T.eixo.nrm(ss[k])
			f_b.append(fora[k] + Vector3(nrm.x, 0, nrm.y) * lado * .3 + Vector3(0, -TABULEIRO, 0))
		m.fita("obra", f_a, f_b, COR_MURO, Vector3.DOWN, false)
	elif tipo == "tunel":
		var p_a := PackedVector3Array()
		var p_b := PackedVector3Array()
		for k in n:
			var q: Vector3 = fora[k]
			p_a.append(q)
			p_b.append(Vector3(q.x, rede.y_em(T, ss[k]) + TUBO_ALT, q.z))
		m.fita("obra", p_a, p_b, COR_TUBO, hint_in)
	else:
		var s_a := PackedVector3Array()
		var s_b := PackedVector3Array()
		for q in fora:
			s_a.append(q)
			s_b.append(q - Vector3(0, SAIA, 0))
		m.fita("via", s_a, s_b, COR_TERRA, hint_out, false)

## Teto do túnel (camada da tampa: some junto com o relevo de cima quando o carro está dentro).
func _tubo(T: Dictionary, ss: PackedFloat32Array, registrar: bool) -> void:
	var ext: float = float(T.sec.meia) + float(T.sec.calcada)
	var idx := -1
	for k in terreno.tuneis.size():
		if terreno.tuneis[k].t == T.id: idx = k
	var camada := "tampa_%d" % maxi(idx, 0)
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var poly_l := PackedVector2Array()
	var poly_r := PackedVector2Array()
	var yt := -INF
	for s in ss:
		var p: Vector2 = T.eixo.pos(s)
		var nrm: Vector2 = T.eixo.nrm(s)
		var y: float = rede.y_em(T, s) + TUBO_ALT
		a.append(Vector3(p.x - nrm.x * ext, y, p.y - nrm.y * ext))
		b.append(Vector3(p.x + nrm.x * ext, y, p.y + nrm.y * ext))
		poly_l.append(p - nrm * (ext + 8.0))
		poly_r.append(p + nrm * (ext + 8.0))
		yt = maxf(yt, y)
	m.fita(camada, a, b, COR_TUBO, Vector3.DOWN, false)
	if not registrar: return
	poly_r.reverse()
	tampas.append({"camada": camada, "poly": poly_l + poly_r, "trecho": T.id, "nome": T.nome})

## Bloco do portal (emboque): caixa de 2·BOCA m centrada na boca, com a abertura do tubo nas faces da frente e
## de trás; cobre o furo do terreno em volta da boca. O topo vai na camada da tampa (some com o carro dentro).
func _portal_tunel(T: Dictionary, s: float, sentido: float) -> void:
	var ext: float = float(T.sec.meia) + float(T.sec.calcada)
	var lado := ext + 14.0
	var p: Vector2 = T.eixo.pos(s)
	var tg: Vector2 = T.eixo.tang(s) * sentido   # para dentro do túnel
	var nrm := Vector2(-tg.y, tg.x)
	var y: float = rede.y_em(T, s)
	var topo_y := y + TUBO_ALT + 1.5
	for dk in [-BOCA, 0.0, BOCA]:
		for k in range(-2, 3):
			topo_y = maxf(topo_y, terreno.altura(p + tg * dk + nrm * k * lado * .5) + .3)
	topo_y = minf(topo_y, y + 22.0)
	var P := func(dist: float, u: float, h: float) -> Vector3:
		var q := p + tg * dist + nrm * u
		return Vector3(q.x, h, q.y)
	var camada := "obra"
	for k in terreno.tuneis.size():
		if terreno.tuneis[k].t == T.id: camada = "tampa_%d" % k
	for face in [-BOCA, BOCA]:
		var ys := rede.y_em(T, s + sentido * face) as float
		var fundo := ys - 1.6
		var teto := ys + TUBO_ALT
		var dirf := -tg if face < 0.0 else tg
		var F := Vector3(dirf.x, 0, dirf.y)
		m.quad("obra", P.call(face, -lado, fundo), P.call(face, -ext, fundo), P.call(face, -ext, topo_y), P.call(face, -lado, topo_y), COR_MURO, F)
		m.quad("obra", P.call(face, ext, fundo), P.call(face, lado, fundo), P.call(face, lado, topo_y), P.call(face, ext, topo_y), COR_MURO, F)
		m.quad("obra", P.call(face, -ext, teto), P.call(face, ext, teto), P.call(face, ext, topo_y), P.call(face, -ext, topo_y), COR_MURO, F)
	m.quad(camada, P.call(-BOCA, -lado, topo_y), P.call(-BOCA, lado, topo_y), P.call(BOCA, lado, topo_y), P.call(BOCA, -lado, topo_y), COR_MURO, Vector3.UP, false)
	for u in [-lado, lado]:
		var nn := nrm * signf(u)
		var fundo := y - 3.0
		m.quad("obra", P.call(-BOCA, u, fundo), P.call(BOCA, u, fundo), P.call(BOCA, u, topo_y), P.call(-BOCA, u, topo_y), COR_MURO, Vector3(nn.x, 0, nn.y))
	# Faixa escura (testa) sobre a abertura da frente.
	var ys0 := rede.y_em(T, s - sentido * BOCA) as float
	m.quad("obra", P.call(-BOCA - .05, -ext - .4, ys0 + TUBO_ALT), P.call(-BOCA - .05, ext + .4, ys0 + TUBO_ALT), P.call(-BOCA - .05, ext + .4, ys0 + TUBO_ALT + .7), P.call(-BOCA - .05, -ext - .4, ys0 + TUBO_ALT + .7), Color("4a4842"), -Vector3(tg.x, 0, tg.y), false)

## Pilares a cada PILAR_CADA m onde o tabuleiro está alto ou sobre a água (fora de outra via).
func _pilares(T: Dictionary, ss: PackedFloat32Array) -> void:
	var a := ss[0]
	var b := ss[ss.size() - 1]
	var ext: float = float(T.sec.meia) + float(T.sec.calcada)
	var s := a + PILAR_CADA * .5
	while s < b - 5.0:
		var p: Vector2 = T.eixo.pos(s)
		var y: float = rede.y_em(T, s) - TABULEIRO
		var hn: float = terreno.altura(p)
		var agua: bool = terreno.topo.costa(p) < 0.0
		var k: int = (roundi(p.y / 4.0)) * terreno.nx + roundi(p.x / 4.0)
		var sob_via: bool = k >= 0 and k < terreno.pri.size() and terreno.pri[k] < 1.0
		if (y - hn > 2.5 or agua) and not sob_via:
			var tg: Vector2 = T.eixo.tang(s)
			var base := minf(hn, terreno.topo.altura(p)) - .8
			_caixa("obra", Vector3(p.x, (y + base) * .5, p.y), Vector3(1.6, y - base, ext * 1.3), -tg.angle(), Secoes.CONCRETO, true)
			estat.pilares += 1
		s += PILAR_CADA

## Mureta central (New Jersey) da expressa e das avenidas com canteiro, afastada dos cruzamentos.
func _canteiro(T: Dictionary, est: PackedFloat32Array) -> void:
	var a: float = float(T.ra) + 10.0
	var b: float = float(T.L) - float(T.rb) - 10.0
	if b - a < 6.0: return
	var ss := PackedFloat32Array()
	for s in est:
		if s >= a and s <= b: ss.append(s)
	if ss.size() < 2: return
	var meia := .3
	var alt := .8
	for lado in [-1.0, 1.0]:
		var p_a := PackedVector3Array()
		var p_b := PackedVector3Array()
		var hint := PackedVector3Array()
		for s in ss:
			var nrm: Vector2 = T.eixo.nrm(s)
			p_a.append(_p3(T, s, lado * meia))
			p_b.append(_p3(T, s, lado * meia, alt))
			hint.append(Vector3(nrm.x * lado, 0, nrm.y * lado))
		m.fita("obra", p_a, p_b, Secoes.CONCRETO, hint)
	var t_a := PackedVector3Array()
	var t_b := PackedVector3Array()
	for s in ss:
		t_a.append(_p3(T, s, -meia, alt))
		t_b.append(_p3(T, s, meia, alt))
	m.fita("obra", t_a, t_b, Secoes.MEIO_FIO, Vector3.UP)

# ================================================================================== sinalização
func _marcas(T: Dictionary, est: PackedFloat32Array) -> void:
	var estilo := String(T.sec.marcas)
	if estilo == "nenhuma": return
	var w: float = T.sec.meia
	var a: float = float(T.ra) + 1.0
	var b: float = float(T.L) - float(T.rb) - 1.0
	for f in T.faixas_ped:
		if f.ini: a = maxf(a, f.b + 1.3)
		else: b = minf(b, f.a - 1.3)
	if b - a < 4.0: return
	var faixas: int = T.sec.faixas
	var lane: float = T.sec.lane
	var cant: float = T.sec.canteiro
	match estilo:
		"expressa", "tunel":
			if cant > 0.0:
				for lado in [-1.0, 1.0]: _linha(T, lado * (cant - .15), .12, Secoes.AMARELO, a, b, est, 0.0, 0.0)
			else:
				_linha(T, -.12, .1, Secoes.AMARELO, a, b, est, 0.0, 0.0)
				_linha(T, .12, .1, Secoes.AMARELO, a, b, est, 0.0, 0.0)
			for lado in [-1.0, 1.0]:
				for k in range(1, faixas): _linha(T, lado * (cant + k * lane), .12, Secoes.BRANCO, a, b, est, 4.0, 8.0)
				_linha(T, lado * (cant + faixas * lane + .1), .15, Secoes.BRANCO, a, b, est, 0.0, 0.0)
		"arterial":
			if cant > 0.0:
				for lado in [-1.0, 1.0]: _linha(T, lado * (cant - .15), .12, Secoes.AMARELO, a, b, est, 0.0, 0.0)
			else:
				_linha(T, -.12, .1, Secoes.AMARELO, a, b, est, 0.0, 0.0)
				_linha(T, .12, .1, Secoes.AMARELO, a, b, est, 0.0, 0.0)
			for lado in [-1.0, 1.0]:
				for k in range(1, faixas): _linha(T, lado * (cant + k * lane), .12, Secoes.BRANCO, a, b, est, 3.0, 6.0)
		"coletora":
			_linha(T, 0.0, .12, Secoes.AMARELO, a, b, est, 3.0, 6.0)
		"local":
			if w >= 2.75: _linha(T, 0.0, .1, Secoes.AMARELO, a, b, est, 2.0, 4.0)
		"estrada":
			_linha(T, 0.0, .12, Secoes.AMARELO, a, b, est, 3.0, 6.0)
			for lado in [-1.0, 1.0]: _linha(T, lado * (w - .3), .12, Secoes.BRANCO, a, b, est, 0.0, 0.0)
		"serra":
			_linha(T, -.12, .1, Secoes.AMARELO, a, b, est, 0.0, 0.0)
			_linha(T, .12, .1, Secoes.AMARELO, a, b, est, 0.0, 0.0)
			for lado in [-1.0, 1.0]: _linha(T, lado * (w - .3), .12, Secoes.BRANCO, a, b, est, 0.0, 0.0)
		"acesso":
			for lado in [-1.0, 1.0]: _linha(T, lado * (w - .3), .12, Secoes.BRANCO, a, b, est, 0.0, 0.0)

## Uma linha em u constante entre a e b: contínua (pelas estações da fita) ou tracejada (traço/vão pelo
## comprimento de arco absoluto do trecho).
func _linha(T: Dictionary, u: float, larg: float, cor: Color, a: float, b: float, est: PackedFloat32Array, traco: float, vao: float) -> void:
	var pedacos: Array = []
	if traco <= 0.0: pedacos.append([a, b])
	else:
		var per := traco + vao
		var x := ceilf(a / per) * per
		while x < b:
			var x1 := minf(x + traco, b)
			if x1 - x > .3: pedacos.append([x, x1])
			x += per
	for pc in pedacos:
		var ss := PackedFloat32Array([pc[0]])
		for s in est:
			if s > pc[0] + .2 and s < pc[1] - .2: ss.append(s)
		if traco > 0.0:
			ss = PackedFloat32Array([pc[0]])
			var k := ceili((pc[1] - pc[0]) / 2.0)
			for i in range(1, k): ss.append(pc[0] + (pc[1] - pc[0]) * i / k)
		ss.append(pc[1])
		var la := PackedVector3Array()
		var lb := PackedVector3Array()
		for s in ss:
			la.append(_p3(T, s, u - larg * .5, ACIMA))
			lb.append(_p3(T, s, u + larg * .5, ACIMA))
		m.fita("via", la, lb, cor, Vector3.UP, false)
		estat.marcas += 1

## Faixas de pedestre (zebrada) e linhas de retenção (só na metade de quem chega ao cruzamento: mão direita).
##   n = floor((W - 2·m + g) / (b + g)),  listras de b = 0,5 m com vão g = 0,5 m e margem m = 0,5 m.
func _faixas(T: Dictionary) -> void:
	var w: float = T.sec.meia
	for f in T.faixas_ped:
		var W := 2.0 * w
		var mm := .5
		var bb := .5
		var gg := .5
		var n := floori((W - 2.0 * mm + gg) / (bb + gg))
		if n < 1: continue
		var total := n * bb + (n - 1) * gg
		var u0 := -total * .5
		for k in n:
			var ua := u0 + k * (bb + gg)
			var la := PackedVector3Array()
			var lb := PackedVector3Array()
			for i in 4:
				var s: float = lerpf(f.a, f.b, i / 3.0)
				la.append(_p3(T, s, ua, ACIMA + .001))
				lb.append(_p3(T, s, ua + bb, ACIMA + .001))
			m.fita("via", la, lb, Secoes.BRANCO, Vector3.UP, false)
			estat.listras += 1
		# Retenção.
		var r_a: float = f.b + .5 if f.ini else f.a - .9
		var u_a := -w + .2 if f.ini else 0.0
		var u_b := 0.0 if f.ini else w - .2
		var la2 := PackedVector3Array([_p3(T, r_a, u_a, ACIMA), _p3(T, r_a, u_b, ACIMA)])
		var lb2 := PackedVector3Array([_p3(T, r_a + .4, u_a, ACIMA), _p3(T, r_a + .4, u_b, ACIMA)])
		m.fita("via", la2, lb2, Secoes.BRANCO, Vector3.UP, false)
		estat.retencoes += 1
		estat.rampas += 2

# ================================================================================== cruzamentos
func _juncao(J: Dictionary) -> void:
	var poly: PackedVector2Array = J.poly
	if J.tipo == "barreira":
		_barreira(J)
		return
	if poly.size() < 3: return
	var p3 := PackedVector3Array()
	for q in poly: p3.append(Vector3(q.x, rede.plano(J, q), q.y))
	var cor := Secoes.cor_piso(Secoes.secao(J.cat_max, 10.0))
	m.poligono("via", p3, J.tri, cor, Vector3.UP, true)
	if J.bracos.size() == 1:
		_esquina_bolsao(J)
		return
	var centro := Vector2.ZERO
	for q in poly: centro += q
	centro /= poly.size()
	for st in J.setores:
		var bi: Dictionary = J.bracos[st.i]
		var bj: Dictionary = J.bracos[st.j]
		var pi_: Dictionary = rede.portal(bi)
		var pj: Dictionary = rede.portal(bj)
		var dentro := PackedVector2Array([pi_.esq])
		var arco: PackedVector2Array = st.get("arco", PackedVector2Array())
		dentro.append_array(arco)
		dentro.append(pj.dir)
		var fora := PackedVector2Array()
		var nn := dentro.size()
		var swi: float = bi.sw
		var swj: float = bj.sw
		var tem_c: bool = st.has("C") and float(st.R) > .05 and arco.size() > 0
		for k in nn:
			var t := float(k) / maxf(nn - 1, 1)
			var swt := lerpf(swi, swj, t)
			var q: Vector2 = dentro[k]
			if k == 0: fora.append(q + (pi_.n as Vector2) * swi)
			elif k == nn - 1: fora.append(q - (pj.n as Vector2) * swj)
			elif tem_c:
				var C: Vector2 = st.C
				var R: float = st.R
				fora.append(C + (q - C) * maxf(R - swt, .3) / R)
			else: fora.append(q + (q - centro).normalized() * swt)
		var hc_i: float = bi.hc if swi > 0.0 else 0.0
		var hc_j: float = bj.hc if swj > 0.0 else 0.0
		_anel(J, dentro, fora, hc_i, hc_j, swi > 0.0 or swj > 0.0, centro)

## Colisão da calçada com o meio-fio chanfrado: da borda do asfalto sobe em rampa até a altura da calçada a
## CHANFRO metros para dentro (o visual continua com a face vertical). O chassi do carro, a ~14 cm do chão, sobe na
## calçada como num jogo do gênero em vez de enroscar na quina; quem anda a pé afunda no máximo a altura do meio-fio
## na faixa de CHANFRO junto à borda.
func _calcada_col(base: PackedVector3Array, t_in: PackedVector3Array, t_out: PackedVector3Array) -> void:
	var meio := PackedVector3Array()
	for k in base.size():
		var larg := maxf(Vector2(t_out[k].x - t_in[k].x, t_out[k].z - t_in[k].z).length(), .01)
		meio.append(t_in[k].lerp(t_out[k], minf(CHANFRO / larg, .9)))
	m.fita_col(base, meio)
	m.fita_col(meio, t_out)

func _anel(J: Dictionary, dentro: PackedVector2Array, fora: PackedVector2Array, hc_i: float, hc_j: float, calcada: bool, centro: Vector2) -> void:
	var nn := dentro.size()
	var base := PackedVector3Array()
	var t_in := PackedVector3Array()
	var t_out := PackedVector3Array()
	var h_in := PackedVector3Array()
	var h_out := PackedVector3Array()
	for k in nn:
		var t := float(k) / maxf(nn - 1, 1)
		var hc := lerpf(hc_i, hc_j, t)
		var q: Vector2 = dentro[k]
		var o: Vector2 = fora[k]
		var y: float = rede.plano(J, q)
		base.append(Vector3(q.x, y, q.y))
		t_in.append(Vector3(q.x, y + hc, q.y))
		t_out.append(Vector3(o.x, rede.plano(J, o) + hc, o.y))
		var para := (centro - q).normalized()
		h_in.append(Vector3(para.x, 0, para.y))
		h_out.append(Vector3(-para.x, 0, -para.y))
	if calcada:
		m.fita("via", base, t_in, Secoes.MEIO_FIO, h_in, false)
		m.fita("via", t_in, t_out, Secoes.CALCADA, Vector3.UP, false)
		_calcada_col(base, t_in, t_out)
		var s_b := PackedVector3Array()
		for q in t_out: s_b.append(q - Vector3(0, SAIA, 0))
		m.fita("via", t_out, s_b, COR_TERRA, h_out, false)
	else:
		var s_b := PackedVector3Array()
		for q in base: s_b.append(q - Vector3(0, SAIA, 0))
		m.fita("via", base, s_b, COR_TERRA, h_out, false)

func _esquina_bolsao(J: Dictionary) -> void:
	var b: Dictionary = J.bracos[0]
	var poly: PackedVector2Array = J.poly
	var pt: Dictionary = rede.portal(b)
	var C: Vector2 = J.p
	var Rb: float = J.get("Rb", 7.0)
	var sw: float = b.sw
	var dentro := PackedVector2Array([pt.esq])
	for k in range(2, poly.size()): dentro.append(poly[k])
	dentro.append(pt.dir)
	var fora := PackedVector2Array()
	for k in dentro.size():
		var q: Vector2 = dentro[k]
		if k == 0: fora.append(q + (pt.n as Vector2) * sw)
		elif k == dentro.size() - 1: fora.append(q - (pt.n as Vector2) * sw)
		else: fora.append(C + (q - C) * (Rb + sw) / Rb)
	_anel(J, dentro, fora, float(b.hc) if sw > 0.0 else 0.0, float(b.hc) if sw > 0.0 else 0.0, sw > 0.0, C)

## Fim da ponte no continente: barreira listrada atravessada e, atrás, a boca de um túnel em obras.
func _barreira(J: Dictionary) -> void:
	var b: Dictionary = J.bracos[0]
	var T: Dictionary = rede.trechos[b.t]
	var s: float = 0.0 if b.ini else float(T.L)
	var dentro: float = 1.0 if b.ini else -1.0
	var p: Vector2 = T.eixo.pos(s + dentro * 3.0)
	var tg: Vector2 = -T.eixo.tang(s) * dentro   # para fora da ponte (continente adentro)
	var y: float = rede.y_em(T, s)
	var larg: float = 2.0 * (float(T.sec.meia) + float(T.sec.calcada))
	var yaw := -Vector2(-tg.y, tg.x).angle()
	_caixa("obra", Vector3(p.x, y + .6, p.y), Vector3(larg, 1.2, .8), yaw, Color("e8e4d8"), true)
	for hh in [.35, .95]: _caixa("obra", Vector3(p.x, y + hh, p.y) + Vector3(tg.x, 0, tg.y) * -.03, Vector3(larg + .05, .3, .84), yaw, Color("c0392b"), false)
	var massa := p + tg * 16.0
	var topo_m: float = maxf(y + 12.0, terreno.topo.altura(massa) + 2.0)
	_caixa("obra", Vector3(massa.x, (topo_m + y - 2.0) * .5, massa.y), Vector3(larg + 14.0, topo_m - y + 2.0, 20.0), yaw, Color("6f6a60"), true)
	var vao := p + tg * 5.9
	_caixa("obra", Vector3(vao.x, y + 3.5, vao.y), Vector3(larg - 6.0, 7.0, .3), yaw, Color("15161a"), false)

func _caixa(camada: String, c: Vector3, tam: Vector3, yaw: float, cor: Color, colide: bool) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var h := tam * .5
	var P := func(x: float, y: float, z: float) -> Vector3: return c + bs * Vector3(x * h.x, y * h.y, z * h.z)
	var faces := [[Vector3.UP, [Vector3(-1, 1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]],
		[Vector3.RIGHT, [Vector3(1, -1, -1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(1, 1, -1)]],
		[Vector3.LEFT, [Vector3(-1, -1, -1), Vector3(-1, -1, 1), Vector3(-1, 1, 1), Vector3(-1, 1, -1)]],
		[Vector3.BACK, [Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]],
		[Vector3.FORWARD, [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1)]]]
	for f in faces:
		var q: Array = f[1]
		m.quad(camada, P.call(q[0].x, q[0].y, q[0].z), P.call(q[1].x, q[1].y, q[1].z), P.call(q[2].x, q[2].y, q[2].z), P.call(q[3].x, q[3].y, q[3].z), cor, bs * (f[0] as Vector3), colide)

# ================================================================================== ferrovia
func _ferrovia() -> void:
	var F: Dictionary = rede.ferrovia
	if F.is_empty(): return
	var eixo = F.eixo
	var L: float = F.L
	var ss := PackedFloat32Array()
	var s := 0.0
	while s < L:
		ss.append(s)
		s += 2.5
	ss.append(L)
	var MEIA := 4.2
	var nivel: Array = (F.travessias as Array).filter(func(t): return t.tipo == "nivel")
	var em_vao := func(x: float) -> bool:
		for v in F.vaos:
			if x >= v.a and x <= v.b: return true
		return false
	var em_nivel := func(x: float) -> bool:
		for t in nivel:
			if absf(x - float(t.s)) < float(t.meia) + 1.0: return true
		return false
	# Lastro (topo) e muros do aterro / fáscia do vão.
	var top_l := PackedVector3Array()
	var top_r := PackedVector3Array()
	var cores := PackedColorArray()
	for x in ss:
		var p: Vector2 = eixo.pos(x)
		var nrm: Vector2 = eixo.nrm(x)
		var y: float = rede.y_trem(x) - .3
		top_l.append(Vector3(p.x - nrm.x * MEIA, y, p.y - nrm.y * MEIA))
		top_r.append(Vector3(p.x + nrm.x * MEIA, y, p.y + nrm.y * MEIA))
		cores.append(COR_LASTRO)
	m.fita("obra", top_l, top_r, cores, Vector3.UP)
	for lado in [-1.0, 1.0]:
		var a := PackedVector3Array()
		var b := PackedVector3Array()
		var hint := PackedVector3Array()
		for k in ss.size():
			var x := ss[k]
			var q: Vector3 = top_r[k] if lado > 0.0 else top_l[k]
			var hn: float = terreno.altura(Vector2(q.x, q.z))
			var baixo := hn - .5
			if em_vao.call(x): baixo = q.y - 1.3
			elif q.y - hn < .2: baixo = q.y - .6
			a.append(q)
			b.append(Vector3(q.x, baixo, q.z))
			var nrm: Vector2 = eixo.nrm(x)
			hint.append(Vector3(nrm.x * lado, 0, nrm.y * lado))
		m.fita("obra", a, b, COR_MURO, hint)
	# Cabeceiras dos vãos e fundo do tabuleiro.
	for v in F.vaos:
		for xs in [v.a, v.b]:
			var p: Vector2 = eixo.pos(xs)
			var nrm: Vector2 = eixo.nrm(xs)
			var tg: Vector2 = eixo.tang(xs) * (1.0 if xs == v.a else -1.0)
			var y: float = rede.y_trem(xs) - 1.3
			var hn: float = terreno.altura(p)
			var A := Vector3(p.x - nrm.x * MEIA, y, p.y - nrm.y * MEIA)
			var B := Vector3(p.x + nrm.x * MEIA, y, p.y + nrm.y * MEIA)
			m.quad("obra", A, B, Vector3(B.x, hn - .5, B.z), Vector3(A.x, hn - .5, A.z), COR_MURO, Vector3(tg.x, 0, tg.y))
		var fa := PackedVector3Array()
		var fb := PackedVector3Array()
		var x := float(v.a)
		while x <= v.b + .01:
			var p: Vector2 = eixo.pos(x)
			var nrm: Vector2 = eixo.nrm(x)
			var y: float = rede.y_trem(x) - 1.3
			fa.append(Vector3(p.x - nrm.x * MEIA, y, p.y - nrm.y * MEIA))
			fb.append(Vector3(p.x + nrm.x * MEIA, y, p.y + nrm.y * MEIA))
			x += 2.0
		m.fita("obra", fa, fb, COR_MURO, Vector3.DOWN, false)
	# Trilhos (duas vias) e dormentes.
	for via in [-2.0, 2.0]:
		for bitola in [-.8, .8]:
			var u: float = via + bitola
			var a := PackedVector3Array()
			var b := PackedVector3Array()
			for x in ss:
				var p: Vector2 = eixo.pos(x)
				var nrm: Vector2 = eixo.nrm(x)
				var y: float = rede.y_trem(x) + .01
				a.append(Vector3(p.x + nrm.x * (u - .04), y, p.y + nrm.y * (u - .04)))
				b.append(Vector3(p.x + nrm.x * (u + .04), y, p.y + nrm.y * (u + .04)))
			m.fita("via", a, b, COR_TRILHO, Vector3.UP, false)
		var x := .3
		while x < L:
			if not em_nivel.call(x):
				var p: Vector2 = eixo.pos(x)
				var nrm: Vector2 = eixo.nrm(x)
				var tg: Vector2 = eixo.tang(x)
				var c: Vector2 = p + nrm * float(via)
				var y: float = rede.y_trem(x) - .14
				var A: Vector2 = c - nrm * 1.3 - tg * .12
				var B: Vector2 = c + nrm * 1.3 - tg * .12
				var C2: Vector2 = c + nrm * 1.3 + tg * .12
				var D: Vector2 = c - nrm * 1.3 + tg * .12
				m.quad("via", Vector3(A.x, y, A.y), Vector3(B.x, y, B.y), Vector3(C2.x, y, C2.y), Vector3(D.x, y, D.y), COR_DORMENTE, Vector3.UP, false)
			x += .65
	# Cancelas na passagem em nível.
	for t in nivel:
		var p: Vector2 = eixo.pos(t.s)
		var tg: Vector2 = eixo.tang(t.s)
		var nrm: Vector2 = eixo.nrm(t.s)
		var y: float = rede.y_trem(t.s)
		for lado in [-1.0, 1.0]:
			var alcance: float = float(t.meia) + .6
			var q: Vector2 = p + tg * lado * alcance + nrm * lado * (MEIA + 1.2)
			_caixa("obra", Vector3(q.x, y + .7, q.y), Vector3(.3, 1.4, .3), -tg.angle(), Color("e8e4d8"), true)
			var braco: Vector2 = p + tg * lado * alcance * .5 + nrm * lado * (MEIA + 1.2)
			_caixa("obra", Vector3(braco.x, y + 1.2, braco.y), Vector3(alcance, .12, .12), -tg.angle(), Color("c0392b"), false)
	# Estações: plataformas dos dois lados.
	for e in PlanV2.ESTACOES:
		var pe := Vector2(e.p[0], e.p[1])
		var sv: Vector2 = eixo.projetar(pe)
		if absf(sv.y) > 40.0: continue
		var s_e: float = _vaga_estacao(F, clampf(sv.x, 40.0, L - 40.0), L)
		if s_e < 0.0: continue
		var p: Vector2 = eixo.pos(s_e)
		var tg: Vector2 = eixo.tang(s_e)
		var nrm: Vector2 = eixo.nrm(s_e)
		var y: float = rede.y_trem(s_e)
		for lado in [-1.0, 1.0]:
			var c: Vector2 = p + nrm * lado * (MEIA + 2.2)
			var hn: float = terreno.altura(c)
			var base := minf(hn - .5, y - .4)
			_caixa("obra", Vector3(c.x, (y + .9 + base) * .5, c.y), Vector3(70.0, y + .9 - base, 4.4), -tg.angle(), Secoes.CONCRETO, true)
			var borda: Vector2 = p + nrm * lado * (MEIA + .25)
			_caixa("obra", Vector3(borda.x, y + .905, borda.y), Vector3(70.0, .01, .4), -tg.angle(), Secoes.AMARELO, false)
		estat.estacoes += 1

# ================================================================================== água
## Mar: ladrilhos de 128 m com grade de 16 m (ondas de Gerstner no vértice), onde há água e em volta do mapa.
## Lagoa: o espelho no nível próprio (ondas só na normal).
func _agua() -> void:
	var topo = terreno.topo
	var passo := 16.0
	var cx0 := -5
	var cx1 := int(ceil(topo.size.x / 128.0)) + 5
	var cz0 := -5
	var cz1 := int(ceil(topo.size.y / 128.0)) + 5
	for cz in range(cz0, cz1):
		for cx in range(cx0, cx1):
			var x0 := cx * 128.0
			var z0 := cz * 128.0
			var fora: bool = x0 < 0.0 or z0 < 0.0 or x0 + 128.0 > topo.size.x or z0 + 128.0 > topo.size.y
			var tem := fora
			if not fora:
				var zz := z0
				while zz <= z0 + 128.0 and not tem:
					var xx := x0
					while xx <= x0 + 128.0:
						if terreno.altura(Vector2(xx, zz)) < .4:
							tem = true
							break
						xx += 16.0
					zz += 16.0
			if not tem: continue
			var n := int(128.0 / passo)
			for j in n:
				var a := PackedVector3Array()
				var b := PackedVector3Array()
				for i in n + 1:
					a.append(Vector3(x0 + i * passo, 0.0, z0 + j * passo))
					b.append(Vector3(x0 + i * passo, 0.0, z0 + (j + 1) * passo))
				m.fita("agua", a, b, Color("3e6f86"), Vector3.UP, false)
	var lagoa: PackedVector2Array = d.lagoa
	var idx := Geometry2D.triangulate_polygon(lagoa)
	var p3 := PackedVector3Array()
	for q in lagoa: p3.append(Vector3(q.x, rede.NIVEL_LAGOA, q.y))
	m.poligono("lagoa", p3, idx, Color("4d86a0"), Vector3.UP, false)

## A estação (70 m de plataforma) não pode tampar uma rua que passa sob o trilho ou cruza em nível: procura o
## lugar livre mais perto (até 150 m) do ponto da planta; -1 se não houver.
## Onde ficaram as plataformas das estações: [{p, t}] (para a volumetria não construir em cima).
func plataformas() -> Array:
	var out: Array = []
	var F: Dictionary = rede.ferrovia
	if F.is_empty(): return out
	for e in PlanV2.ESTACOES:
		var s := _vaga_estacao(F, clampf(F.eixo.projetar(Vector2(e.p[0], e.p[1])).x, 40.0, F.L - 40.0), F.L)
		if s >= 0.0: out.append({"p": F.eixo.pos(s), "t": F.eixo.tang(s)})
	return out

func _vaga_estacao(F: Dictionary, s0: float, L: float) -> float:
	for passo in range(0, 31):
		for sinal in [1.0, -1.0]:
			var s: float = s0 + float(sinal) * passo * 5.0
			if s < 40.0 or s > L - 40.0: continue
			var livre := true
			for t in F.travessias:
				if absf(float(t.s) - s) < 36.0 + float(t.meia) + 3.0: livre = false
			if livre: return s
	return -1.0
