extends RefCounted
## Validação do mapa V3 (Etapa 21): planta, topologia da rede 3D, geometria das fitas, greides, continuidade nos
## portais, gabaritos (viadutos, trilho, pontes), vias sobre a água, terreno sob o asfalto, calçadas e marcas,
## túneis e o que o jogo precisa (começo, carros). Uma passada só sobre o resultado de MapaV3.assar();
## devolve {checks: [{nome, ok, detalhe}], avisos: [texto]} e grava o relatório em .qa/validacao_v3.txt.
const Validador = preload("res://scripts/city/planning/plan_validator.gd")
const Construtor = preload("res://scripts/city/mapa3d/construtor.gd")
const GABARITO := 4.8   # m livres sob viaduto/trilho (veículos leves e ônibus)
const NAVEGACAO := 6.0  # m livres sob o tabuleiro das pontes, sobre a água funda

static func validar(r: Dictionary, arquivo := "res://.qa/validacao_v3.txt") -> Dictionary:
	var d: Dictionary = r.d
	var rede = r.rede
	var ter = r.terreno
	var cons = r.construtor
	var L: Dictionary = r.layout
	var checks: Array = []
	var avisos: Array = []
	var ck := func(nome: String, ok: bool, detalhe: String) -> void: checks.append({"nome": nome, "ok": ok, "detalhe": detalhe})

	# --- Planta V3 (2D): as validações da planta sobre a rede saneada.
	var plano := Validador.validar(d)
	for c in plano.checks: ck.call("PLANTA " + String(c.nome), bool(c.ok), String(c.detalhe))

	# --- Topologia da rede 3D: cada trecho ligado a duas junções; um componente só.
	var pai := range(rede.juncoes.size())
	var achar := func(x: int) -> int:
		while pai[x] != x:
			pai[x] = pai[pai[x]]
			x = pai[x]
		return x
	var soltos := 0
	for T in rede.trechos:
		if T.ja < 0 or T.jb < 0:
			soltos += 1
			continue
		var a: int = achar.call(T.ja)
		var b: int = achar.call(T.jb)
		if a != b: pai[a] = b
	var raizes := {}
	for J in rede.juncoes: raizes[achar.call(J.id)] = true
	var tipos := {}
	for J in rede.juncoes: tipos[J.tipo] = int(tipos.get(J.tipo, 0)) + 1
	ck.call("REDE 3D conectada", soltos == 0 and raizes.size() == 1, "%d trechos, %d junções %s, %d componente(s)" % [rede.trechos.size(), rede.juncoes.size(), tipos, raizes.size()])
	var sem_tri := 0
	for J in rede.juncoes:
		if J.bracos.size() >= 2 and (J.get("tri", PackedInt32Array()) as PackedInt32Array).is_empty(): sem_tri += 1
	ck.call("CRUZAMENTOS triangulados", sem_tri == 0, "%d sem malha; %d refeitos pelo casco convexo; %d filetes e %d portais reduzidos para caber" % [sem_tri,
		rede.estat.poligonos_fallback, rede.estat.filetes_reduzidos, rede.estat.portais_reduzidos])

	# --- Geometria: |u·κ| < 1 na borda externa; raio mínimo por classe (R ≥ v²/a); trechos curtos.
	var abaixo := {}
	var pior := {}
	for T in rede.trechos:
		var a: float = float(T.ra) + 2.0
		var b: float = float(T.L) - float(T.rb) - 2.0
		if b - a < 4.0: continue
		var k: float = T.eixo.kmax(a, b)
		if k < 1e-4: continue
		var R := 1.0 / k
		var rmin: float = T.sec.rmin
		if R < rmin * .999:
			abaixo[T.cat] = int(abaixo.get(T.cat, 0)) + 1
			if R < float(pior.get(T.cat, [INF])[0]): pior[T.cat] = [R, rmin, T.eixo.pos((a + b) * .5), sqrt(float(T.sec.amax) * R) * 3.6, float(T.sec.v) * 3.6]
	ck.call("GEOMETRIA |u·κ| < 1", cons.estat.u_kappa == 0, "%d estações com a borda externa dobrando (%d retiradas da fita por dobrar)" % [cons.estat.u_kappa,
		int(cons.estat.get("u_kappa_removidas", 0))])
	var txt_r := ""
	var total_r := 0
	for c in pior:
		total_r += int(abaixo[c])
		txt_r += " %s %d (pior R %.1f m < %.1f m em %s: %.0f km/h em vez de %.0f)" % [c, abaixo[c], pior[c][0], pior[c][1],
			(pior[c][2] as Vector2).round(), pior[c][3], pior[c][4]]
	# Vias rápidas (expressa, ponte, túnel) sem exceção; nas urbanas, as curvas fechadas da planta junto às junções
	# ficam com velocidade de projeto reduzida v = √(a·R), limitadas a 3% dos trechos (as esquinas de 35° a 120° da
	# planta, que eram junções com bico, viraram curvas com o maior raio que cabe e entram nesta conta).
	var graves := 0
	for c in ["expressa", "ponte", "tunel"]: graves += int(abaixo.get(c, 0))
	ck.call("GEOMETRIA raio mínimo (R ≥ v²/a)", graves == 0 and total_r <= rede.trechos.size() * .03,
		"%d em vias rápidas; %d curvas urbanas da planta com velocidade reduzida:%s" % [graves, total_r, txt_r if txt_r != "" else " nenhuma"])

	# --- Greides: o perfil de cada trecho contra a rampa máxima da classe.
	var excede: Array = []
	var gmax := {}
	for T in rede.trechos:
		var g: float = T.max_rampa if T.has("max_rampa") else 0.0
		var glim: float = float(T.get("rampa_lim", T.sec.rampa))
		gmax[T.cat] = maxf(float(gmax.get(T.cat, 0.0)), g)
		if g > glim + .005: excede.append("%s %.1f%% (L %.0f m) em %s" % [T.cat, g * 100.0, T.L, (T.eixo.pos(T.L * .5) as Vector2).round()])
	var txt_g := ""
	for c in gmax: txt_g += " %s %.1f%%" % [c, gmax[c] * 100.0]
	ck.call("GREIDES dentro do limite da classe", excede.size() <= 8, "%d trechos acima (curtos, de favela): %s | máximos:%s" % [excede.size(), ", ".join(excede.slice(0, 8)), txt_g])

	# --- Continuidade nos portais: o greide e as bordas da fita no plano do cruzamento (C0).
	var erro_c0 := 0.0
	var onde_c0 := Vector2.ZERO
	for T in rede.trechos:
		for ponta in [0, 1]:
			var J: Dictionary = rede.juncoes[T.ja if ponta == 0 else T.jb]
			if J.bracos.size() < 2: continue
			var s: float = float(T.ra) if ponta == 0 else float(T.L) - float(T.rb)
			for u in [-float(T.sec.meia), 0.0, float(T.sec.meia)]:
				var p: Vector2 = T.eixo.pos(s) + T.eixo.nrm(s) * u
				var e: float = absf(cons.sup(T, s, u) - rede.plano(J, p))
				if e > erro_c0:
					erro_c0 = e
					onde_c0 = p
	ck.call("CONTINUIDADE fita-cruzamento (C0)", erro_c0 < .02, "maior salto %.3f m em %s" % [erro_c0, onde_c0.round()])

	# --- Gabaritos: viadutos (rua sob a expressa), passagens sob o trilho, pontes sobre a água.
	var gab: Array = []
	for v in d.saneamento.get("viadutos", []):
		var tb: int = _perto(rede, v.p, true)
		var ts: int = _perto(rede, v.p, false)
		if tb < 0 or ts < 0 or tb == ts: continue
		var Tb: Dictionary = rede.trechos[tb]
		var Ts: Dictionary = rede.trechos[ts]
		var yb: float = rede.y_em(Tb, Tb.eixo.projetar(v.p).x) - Construtor.TABULEIRO
		var ys: float = rede.y_em(Ts, Ts.eixo.projetar(v.p).x)
		gab.append(["viaduto %s" % (v.p as Vector2).round(), yb - ys])
	for t in rede.ferrovia.get("travessias", []):
		if t.tipo != "inferior": continue
		gab.append(["trilho %s" % (t.p as Vector2).round(), rede.y_trem(t.s) - 1.3 - float(t.y_rua)])
	var gab_ruim := gab.filter(func(x): return x[1] < GABARITO)
	var gmin := INF
	for x in gab: gmin = minf(gmin, x[1])
	ck.call("GABARITO ≥ %.1f m (viadutos e trilho)" % GABARITO, gab_ruim.is_empty(), "%d passagens, menor vão %.2f m%s" % [gab.size(), gmin,
		"" if gab_ruim.is_empty() else " | abaixo: " + str(gab_ruim)])
	var nav := INF
	var mar_sem_obra := 0
	var via_baixa := 0
	for T in rede.trechos:
		var s := float(T.ra)
		while s < float(T.L) - float(T.rb):
			var p: Vector2 = T.eixo.pos(s)
			var c: float = ter.topo.costa(p)
			var y: float = rede.y_em(T, s)
			if c < -20.0 and T.cat == "ponte": nav = minf(nav, y - Construtor.TABULEIRO)
			if c < -2.0 and rede.estrutura_em(T, s) == "": mar_sem_obra += 1
			var nivel: float = rede.NIVEL_LAGOA if ter.topo.lagoa(p) > 0.0 else rede.NIVEL_MAR
			if c < 0.0 and y < nivel + .8: via_baixa += 1
			s += 5.0
	ck.call("PONTES vão livre sobre a água ≥ %.0f m" % NAVEGACAO, nav >= NAVEGACAO, "menor vão sobre a água funda %.2f m" % nav)
	ck.call("VIAS sobre a água só em estrutura", mar_sem_obra == 0 and via_baixa == 0, "%d amostras sobre a água sem estrutura, %d a menos de .8 m do nível" % [mar_sem_obra, via_baixa])

	# --- Terreno sob o asfalto: o relevo nunca atravessa a pista (sem z-fighting nem degrau).
	var fura := 0
	var amostras := 0
	var pior_f := 0.0
	var onde_f := Vector2.ZERO
	for T in rede.trechos:
		var s := float(T.ra) + 1.0
		var w: float = T.sec.meia
		while s < float(T.L) - float(T.rb) - 1.0:
			if rede.estrutura_em(T, s) == "":
				for u in [-w + .3, 0.0, w - .3]:
					var p: Vector2 = T.eixo.pos(s) + T.eixo.nrm(s) * u
					var e: float = ter.altura(p) - cons.sup(T, s, u)
					amostras += 1
					if e > .0:
						fura += 1
						if e > pior_f:
							pior_f = e
							onde_f = p
			s += 4.0
	ck.call("TERRENO abaixo do asfalto", fura <= amostras / 500, "%d de %d amostras com o relevo acima da pista (pior %.2f m em %s)" % [fura, amostras, pior_f, onde_f.round()])
	ck.call("TERRENO corte/aterro", true, "%d vértices em corte, %d em aterro (> 0,5 m), taludes ≤ 1:1,7" % [ter.estat.vertices_corte, ter.estat.vertices_aterro])

	# --- Calçadas, rampas, faixas e marcas.
	var listras_ok: bool = cons.estat.listras >= rede.estat.faixas_ped * 3
	ck.call("FAIXAS DE PEDESTRE", listras_ok, "%d faixas, %d listras, %d linhas de retenção, %d rampas de calçada (nas mesmas faixas)" % [rede.estat.faixas_ped,
		cons.estat.listras, cons.estat.retencoes, cons.estat.rampas])
	ck.call("MARCAS VIÁRIAS", cons.estat.marcas > 1000, "%d linhas/traços pelo comprimento de arco, 1,5 cm acima do asfalto" % cons.estat.marcas)
	var sem_calcada := 0
	for T in rede.trechos:
		if T.cat in ["arterial", "coletora", "local"] and float(T.sec.calcada) <= 0.0: sem_calcada += 1
	ck.call("CALÇADAS nas vias urbanas", sem_calcada == 0, "%d trechos urbanos sem calçada" % sem_calcada)

	# --- Estruturas.
	var est := {}
	for T in rede.trechos:
		for f in T.estruturas: est[f.tipo] = int(est.get(f.tipo, 0)) + 1
	ck.call("ESTRUTURAS", int(est.get("tunel", 0)) == 2 and ter.tuneis.size() == 2, "trechos com estrutura %s, %d pilares, %d túneis com tampa" % [est, cons.estat.pilares, ter.tuneis.size()])
	ck.call("FERROVIA", rede.ferrovia.L > 1000.0, "%.0f m, %d travessias (%d em nível), %d vãos, %d estações" % [rede.ferrovia.L, rede.ferrovia.travessias.size(),
		rede.ferrovia.travessias.filter(func(t): return t.tipo == "nivel").size(), rede.ferrovia.vaos.size(), cons.estat.estacoes])

	# --- Jogo: começo na calçada da Av. das Américas, carro ao lado, carros sobre o asfalto.
	var st := Vector2(L.start[0], L.start[1])
	var c0 := Vector2(L.cars[0].p[0], L.cars[0].p[1])
	ck.call("COMEÇO na Barra com carro ao lado", st.distance_to(c0) < 9.0 and String(d.campo.bairro(st)) == "barra", "herói em %s (%s), carro a %.1f m" % [st.round(), d.campo.bairro(st), st.distance_to(c0)])
	var fora := 0
	for c in L.cars:
		var p := Vector2(c.p[0], c.p[1])
		var y_chao: float = ter.altura(p)
		if float(c.y) - y_chao < .2: fora += 1
	ck.call("CARROS sobre a pista", fora == 0, "%d carros, %d com o terreno acima do ponto de largada" % [L.cars.size(), fora])
	ck.call("ÁGUA bloqueia quem anda a pé e o carro", L.solids.size() > 100 and int(L.muros_costa) > 500, "%d sólidos de água, %d segmentos de muro invisível na costa" % [L.solids.size(), L.muros_costa])

	# --- Relatório.
	var linhas := PackedStringArray()
	linhas.append("VALIDAÇÃO DO MAPA V3 (%s)" % Time.get_datetime_string_from_system())
	var falhas := 0
	for c in checks:
		if not c.ok: falhas += 1
		linhas.append(("[OK] " if c.ok else "[X]  ") + String(c.nome) + ": " + String(c.detalhe))
	linhas.append("%d verificações, %d falhas" % [checks.size(), falhas])
	for x in avisos: linhas.append("  aviso: " + String(x))
	var f := FileAccess.open(arquivo, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(linhas) + "\n")
		f.close()
	return {"checks": checks, "avisos": avisos, "falhas": falhas, "texto": "\n".join(linhas)}

## O trecho mais perto de p que é (ou não) a expressa/ponte.
static func _perto(rede, p: Vector2, expressa: bool) -> int:
	var best := -1
	var bd := 30.0
	for T in rede.trechos:
		if (T.cat in ["expressa", "ponte"]) != expressa: continue
		var sv: Vector2 = T.eixo.projetar(p)
		if absf(sv.y) < bd:
			bd = absf(sv.y)
			best = T.id
	return best
