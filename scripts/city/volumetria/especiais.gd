extends RefCounted
## Os lugares especiais, resolvidos antes dos lotes: cada um reserva o seu chão (nenhum lote entra) e, quando é prédio,
## vira volumes simples pelo mesmo caminho das outras edificações (mesma validação, malha e colisão).
##   Centro: Central do Brasil (a torre do relógio), terminal de ônibus, Praça XV (Paço e estação das barcas), a praça
##   arborizada do miolo. Presidente Vargas: segue via, com as testadas dela dando os prédios maiores (campos.gd).
##   Fora do Centro: estádio, campo da feira, refinaria, fazenda, aeroporto e uma praça em cada bairro grande.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Tip = preload("res://scripts/city/volumetria/tipologias.gd")
const Perfis = preload("res://scripts/city/volumetria/perfis.gd")

var urb            # gerador.gd
var uso := {}      # quadra -> uso reservado
var nomes: Array = []

func _init(gerador) -> void:
	urb = gerador

func _marco(nome: String) -> Vector2:
	for m in urb.ctx.marcos:
		if String(m.nome).begins_with(nome): return m.p
	return Vector2.INF

func _quadra(p: Vector2, amin := 0.0, amax := INF, bairro := "", dmax := 160.0) -> int:
	var best := -1
	var bd := dmax
	for i in urb.ctx.quadras.size():
		var q: Dictionary = urb.ctx.quadras[i]
		if uso.has(i) or float(q.area) < amin or float(q.area) > amax or (bairro != "" and q.bairro != bairro): continue
		var d := 0.0 if Geometry2D.is_point_in_polygon(p, q.pts) else G.dist_borda(q.pts, p)
		if d < bd:
			bd = d
			best = i
	return best

func _area_de(i: int) -> PackedVector2Array:
	return G.maior(urb.area_construivel(i))

func _dir(p: PackedVector2Array) -> Vector2:   # a direção do lado mais comprido (a rua principal da quadra)
	var best := 0.0
	var d := Vector2.RIGHT
	var q := Geo.rdp(p + PackedVector2Array([p[0]]), 1.5)
	for k in q.size() - 1:
		if q[k].distance_to(q[k + 1]) > best:
			best = q[k].distance_to(q[k + 1])
			d = (q[k + 1] - q[k]).normalized()
	return d

var _lotes := {}
func _por(nome: String, bairro: String, pegada: PackedVector2Array, vols: Array, t: Vector2, pav := 1, quadra := -1, lote: PackedVector2Array = PackedVector2Array()) -> bool:
	var pr := Perfis.perfil(Perfis.de(bairro) if Perfis.de(bairro) != "" else "vila")
	var pl := lote if lote.size() >= 3 else pegada
	var c := Geo.caixa(pegada).get_center()
	var l := {"poly": pl, "area": Geo.area(pl), "t": t, "n": G.normal(t), "meio": c, "via": urb.res.via_mais_perto(c), "larg": 0.0, "prof": 0.0, "esquina": false}
	var e := Tip.edif(nome, pegada, vols, pav, pr, l, [0.0, 0.0, 0.0])
	# As peças de um mesmo lugar dividem um lote só.
	var ch := "%d|%s" % [quadra, pl[0]]
	if not _lotes.has(ch): _lotes[ch] = urb.novo_lote(l, bairro, quadra, false)
	return urb.aceitar(e, l, bairro, quadra, _lotes[ch], true)

func construir() -> void:
	_central()
	_praca_xv()
	_praca_miolo()
	_estadio()
	_feira()
	_refinaria()
	_fazenda()
	_aeroporto()
	_pracas_de_bairro()

func _reservar(i: int, nome: String, classe: int) -> void:
	uso[i] = nome
	nomes.append(nome)
	for P in urb.area_construivel(i): urb.chao(P, classe)

func _central() -> void:
	var trem: PackedVector2Array = urb.ctx.trem
	if trem.size() < 2: return
	var fim := trem[0]
	var i := _quadra(fim + (trem[0] - trem[1]).normalized() * 30.0, 700.0, 6000.0, "centro")
	if i < 0: return
	var P := _area_de(i)
	_reservar(i, "central_do_brasil", 2)
	var R := G.melhor_inscrito(P, _dir(P), 1.0, [0.0, 90.0])
	if R.is_empty(): return
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var w := minf(62.0, float(R.u1) - float(R.u0) - 1.0)
	var d := minf(30.0, float(R.v1) - float(R.v0) - 1.0)
	var c := u * ((float(R.u0) + float(R.u1)) * .5) + v * ((float(R.v0) + float(R.v1)) * .5)
	var p := G.ret(c, u, w * .5, d * .5)
	var td := minf(12.0, minf(w, d) - 3.0)
	var tc := c - u * (w * .5 - td * .5 - 1.5)
	_por("central_do_brasil", "centro", p, [Tip.vol(p, 0.0, 15.4), Tip.vol(G.ret(tc, u, td * .5, td * .5), 15.4, 48.4), Tip.vol(G.ret(tc, u, td * .36, td * .36), 48.4, 54.0)], u, 5, i, P)
	# O terminal de ônibus, na quadra vizinha: coberturas baixas em fileiras, com as pistas entre elas.
	var j := _quadra(c + u * 78.0, 900.0, 5000.0, "centro", 90.0)
	if j < 0: j = _quadra(c - u * 78.0, 900.0, 5000.0, "centro", 90.0)
	if j < 0: return
	var Q := _area_de(j)
	_reservar(j, "terminal_de_onibus", 5)
	var S := G.melhor_inscrito(Q, _dir(Q), 1.0)
	if S.is_empty(): return
	var su: Vector2 = S.ax
	var sv: Vector2 = S.az
	var fundo := float(S.v1) - float(S.v0)
	var n := clampi(floori(fundo / 10.0), 1, 4)
	for k in n:
		var cc := su * ((float(S.u0) + float(S.u1)) * .5) + sv * (float(S.v0) + fundo * (k + .5) / n)
		var q := G.ret(cc, su, (float(S.u1) - float(S.u0)) * .5 - 4.0, 1.6)
		_por("plataforma_onibus", "centro", q, [Tip.vol(q, 0.0, 3.4)], su, 1, j, Q)

## A Praça XV: o chão entre a Beira-Mar e a baía, no fim da Presidente Vargas, composto pelo eixo dela. No fundo do eixo,
## na beira d'água, a estação das barcas; de um lado o Paço, do outro o palácio da assembleia (os dois volumes mais
## largos e baixos do Centro, de frente um para o outro); no vazio entre eles, o chafariz da pirâmide e o obelisco.
func _praca_xv() -> void:
	var m := _marco("PRACA XV")
	if m == Vector2.INF: return
	nomes.append("praca_xv")
	var u := Vector2(1, 0).rotated(deg_to_rad(-1.8))
	var v := G.normal(u)
	var o := Vector2(2722, 585)          # a ponta da Presidente Vargas
	var piso := G.ret(o + u * 16.0 + v * 2.0, u, 52.0, 72.0)
	for P in urb.res.livre(piso):
		var Q: PackedVector2Array = G.maior(Geometry2D.intersect_polygons(P, urb.ilha_in))
		if Q.size() >= 3 and Geo.area(Q) > 200.0: urb.chao(Q, 4)
	for q in [[10.0, 7.0, 66.0], [30.0, 5.0, 60.0]]:   # as faixas de pedra portuguesa que amarram os dois palácios
		var F: PackedVector2Array = G.maior(urb.res.livre(G.ret(o + u * float(q[0]) + v * 2.0, u, q[1], q[2])))
		if F.size() >= 3: urb.chao(F, 7)
	# [nome, ao longo do eixo, de través, meia largura (u), meia profundidade (v), a frente olha para -v ou +v]
	for dx in [0.0, 3.0, -3.0, 6.0]:
		var c := o + u * (-4.0 + float(dx)) - v * 44.0
		var p := G.ret(c, -u, 19.0, 12.5)   # o Paço, ao norte, de frente para o sul
		if urb.res.conflito(p) == "" and G.fora(p, urb.ilha_in) < .01 and \
			_por("paco", "centro", p, [Tip.vol(p, 0.0, 10.5, "quatro", 14.0)], -u, 2): break
	for dx in [0.0, 4.0, 8.0]:
		var c := o + u * (2.0 + float(dx)) + v * 42.0
		var p := G.ret(c, u, 22.0, 12.0)    # o palácio da assembleia, ao sul, de frente para o norte (daí para baixo é a faixa livre da pista)
		var tambor := G.regular(c + v * 1.0, 7.0, 12)
		if urb.res.conflito(p) == "" and _por("palacio_da_assembleia", "centro", p, [Tip.vol(p, 0.0, 15.0), Tip.vol(tambor, 15.0, 20.0), Tip.vol(G.regular(c + v * 1.0, 5.2, 12), 20.0, 24.5)], u, 3): break
	for dx in [36.0, 34.0, 32.0, 30.0, 27.0]:
		var c := o + u * float(dx) + v * 2.0
		var p := G.ret(c, v, 15.0, 7.0)     # a estação das barcas, atravessada no fim do eixo, de frente para a praça
		if urb.res.conflito(p) == "" and G.fora(p, urb.ilha_in) < .01 and _por("estacao_das_barcas", "centro", p, [Tip.vol(p, 0.0, 8.0), Tip.vol(G.ret(c, v, 3.0, 3.0), 8.0, 19.0)], -v, 2): break
	for q in [["chafariz_da_piramide", 14.0, 24.0, 2.6, 9.0], ["obelisco", 14.0, -21.0, 2.0, 14.0]]:
		var c := o + u * float(q[1]) + v * float(q[2])
		var p := G.ret(c, u, q[3], q[3])
		if urb.res.conflito(p) == "": _por(q[0], "centro", p, [Tip.vol(p, 0.0, 1.6), Tip.vol(G.ret(c, u, float(q[3]) * .45, float(q[3]) * .45), 1.6, q[4])], u, 1)

func _igreja(P: PackedVector2Array, bairro: String, i: int, escala := 1.0) -> void:
	var u := _dir(P)
	var R := G.melhor_inscrito(P, u, 1.0)
	if R.is_empty(): return
	var c := u * ((float(R.u0) + float(R.u1)) * .5) + (R.az as Vector2) * ((float(R.v0) + float(R.v1)) * .5)
	c += u * (float(R.u1) - float(R.u0)) * .22
	var comp := 11.0 * escala
	var meia := 5.0 * escala
	var nave := G.ret(c, u, comp, meia)
	var torre := G.ret(c - u * (comp - 2.2 * escala) + (R.az as Vector2) * (meia + 2.0 * escala), u, 2.2 * escala, 2.0 * escala)
	var pegada: PackedVector2Array = G.limpar(G.maior(Geometry2D.merge_polygons(nave, G.maior(Geometry2D.offset_polygon(torre, .02)))))
	_por("igreja", bairro, pegada, [Tip.vol(nave, 0.0, 8.0 * escala, "duas", 11.5 * escala), Tip.vol(torre, 0.0, 19.0 * escala)], u, 1, i, P)

func _praca_miolo() -> void:
	var i := _quadra(Vector2(2375, 645), 2500.0, 9000.0, "centro")   # o Campo de Santana: entre a Central e a Presidente Vargas
	if i < 0: return
	_reservar(i, "campo_de_santana", 1)
	var j := _quadra(Vector2(2520, 735), 1100.0, 4000.0, "centro")
	if j < 0: return
	_reservar(j, "largo_do_centro", 4)
	_igreja(_area_de(j), "centro", j, 1.15)

## O estádio: arquibancada em anel, em 20 gomos convexos com o topo escalonado para fora, e o campo no meio.
func _estadio() -> void:
	var m := _marco("ESTADIO")
	# A quadra larga mais próxima do marco: o anel precisa de um bom retângulo, não de área em tira.
	var i := -1
	var nota := -INF
	for k in urb.ctx.quadras.size():
		var q: Dictionary = urb.ctx.quadras[k]
		if uso.has(k) or float(q.area) < 5000.0: continue
		var dist := G.dist_borda(q.pts, m)
		if dist > 340.0: continue
		var Q := _area_de(k)
		if Q.size() < 3: continue
		var I := G.melhor_inscrito(Q, _dir(Q), 4.0)
		if I.is_empty(): continue
		var lado := minf(minf(float(I.u1) - float(I.u0), float(I.v1) - float(I.v0)), 130.0)
		if lado < 55.0: continue
		if lado - dist * .12 > nota:
			nota = lado - dist * .12
			i = k
	if i < 0: return
	var P := _area_de(i)
	var u := _dir(P)
	var R := G.melhor_inscrito(P, u, 2.0)
	if R.is_empty(): return
	_reservar(i, "estadio", 5)
	var c := (R.ax as Vector2) * ((float(R.u0) + float(R.u1)) * .5) + (R.az as Vector2) * ((float(R.v0) + float(R.v1)) * .5)
	var a := minf(80.0, (float(R.u1) - float(R.u0)) * .5 - 1.0)
	var b := minf(64.0, (float(R.v1) - float(R.v0)) * .5 - 1.0)
	var fora := PackedVector2Array()
	var meio := PackedVector2Array()
	var dentro := PackedVector2Array()
	var n := 24
	for k in n:
		var d := Vector2.from_angle(TAU * k / n)
		var e := minf(a, b) * .42
		fora.append(c + u * d.x * a + G.normal(u) * d.y * b)
		meio.append(c + u * d.x * (a - e * .5) + G.normal(u) * d.y * (b - e * .5))
		dentro.append(c + u * d.x * (a - e) + G.normal(u) * d.y * (b - e))
	urb.chao(dentro, 1)
	for k in n:
		if k in [0, 12]: continue   # os túneis de acesso ao campo
		var j := (k + 1) % n
		var g := PackedVector2Array([dentro[k], fora[k], fora[j], dentro[j]])
		_por("estadio", "zona_norte", g, [Tip.vol(PackedVector2Array([dentro[k], meio[k], meio[j], dentro[j]]), 0.0, 6.0), Tip.vol(PackedVector2Array([meio[k], fora[k], fora[j], meio[j]]), 0.0, 13.0)], u, 1, i, P)

## O campo da feira: a quadra fica aberta, com o pavilhão baixo e duas fileiras de barracas.
func _feira() -> void:
	var i := _quadra(_marco("CAMPO"), 2000.0)
	if i < 0: return
	var P := _area_de(i)
	_reservar(i, "campo_da_feira", 3)
	var R := G.melhor_inscrito(P, _dir(P), 1.0)
	if R.is_empty(): return
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var w := float(R.u1) - float(R.u0)
	var d := float(R.v1) - float(R.v0)
	var c := u * (float(R.u0) + minf(w * .28, 26.0)) + v * (float(R.v0) + d * .5)
	var pav := G.regular(c, minf(20.0, minf(w * .25, d * .4)), 12)
	_por("pavilhao", "suburbio", pav, [Tip.vol(pav, 0.0, 7.5)], u, 1, i, P)
	for fila in [.3, .7]:
		var x := float(R.u0) + w * .58
		while x < float(R.u1) - 5.0:
			var p := G.ret(u * (x + 2.0) + v * (float(R.v0) + d * float(fila)), u, 2.0, 1.4)
			_por("barraca", "suburbio", p, [Tip.vol(p, 0.0, 2.6)], u, 1, i, P)
			x += 6.0

func _refinaria() -> void:
	var i := _quadra(_marco("REFINARIA"), 3000.0, INF, "industrial")
	if i < 0: return
	var P := _area_de(i)
	_reservar(i, "refinaria", 2)
	var R := G.melhor_inscrito(P, _dir(P), 1.5)
	if R.is_empty(): return
	var u: Vector2 = R.ax
	var v: Vector2 = R.az
	var rng: RandomNumberGenerator = urb.sorteio(9001, i)
	var y := float(R.v0) + 13.0
	while y < float(R.v1) - 8.0:
		var x := float(R.u0) + 13.0
		while x < float(R.u1) - 8.0:
			var c := u * x + v * y
			var s := rng.randf()
			if s < .68:
				var p := G.regular(c, rng.randf_range(6.5, 9.0), 14)
				_por("tanque", "industrial", p, [Tip.vol(p, 0.0, rng.randf_range(8.0, 12.0))], u, 1, i, P)
			elif s < .82:
				var p := G.ret(c, u, 7.0, 4.5)
				_por("casa_de_maquinas", "industrial", p, [Tip.vol(p, 0.0, 6.0), Tip.vol(G.regular(c + u * 3.5, 1.3, 8), 6.0, 26.0)], u, 1, i, P)
			else:
				var p := G.regular(c, 2.4, 10)
				_por("torre_de_destilacao", "industrial", p, [Tip.vol(p, 0.0, rng.randf_range(16.0, 24.0))], u, 1, i, P)
			x += 22.0
		y += 21.0

func _fazenda() -> void:
	var m := _marco("FAZENDA")
	if m == Vector2.INF: return
	nomes.append("fazenda")
	var u := Vector2(0, 1).rotated(deg_to_rad(8.0))
	var w := G.normal(u)
	var pecas := [["sede_da_fazenda", Vector2(0, 0), 13.0, 7.0, 4.2, "quatro"], ["celeiro", Vector2(-34, -14), 14.0, 7.5, 5.0, "duas"], ["paiol", Vector2(-30, 22), 6.0, 4.0, 3.0, "duas"], ["estabulo", Vector2(-58, 6), 18.0, 4.5, 3.2, "duas"]]
	# Para dentro da ilha, do outro lado da estrada: a oeste da vila é a praia.
	var o := m
	for dx in [62.0, 76.0, 90.0, 104.0, 118.0]:
		o = m + Vector2(dx, 8.0)
		if urb.res.conflito(G.ret(o + Vector2(34, 6), w, 52.0, 38.0)) == "": break
	for q in pecas:
		var c: Vector2 = o - Vector2((q[1] as Vector2).x, -(q[1] as Vector2).y)
		var p := G.ret(c, u, q[2], q[3])
		if urb.res.conflito(p) == "": _por(q[0], "rural", p, [Tip.vol(p, 0.0, q[4], q[5], float(q[4]) + float(q[3]) * .45)], u, 1)
	urb.reservar_area(G.ret(o + Vector2(28, 6), w, 52.0, 38.0), "reserva")

## O aeroporto: terminal comprido e hangares entre a Beira-Mar e a pista, virados para ela.
func _aeroporto() -> void:
	if urb.ctx.pista.is_empty(): return
	var a := Vector2(2735, 655)
	var b := Vector2(2790, 865)
	var t := (b - a).normalized()
	var n := G.normal(t)
	if n.x > 0.0: n = -n   # para oeste, o lado da cidade
	nomes.append("aeroporto")
	var pecas := [["terminal_do_aeroporto", .47, 58.0, 30.0, 9.0, "laje", 9.5], ["hangar", .16, 58.0, 15.0, 13.0, "duas", 8.0], ["hangar", .78, 56.0, 15.0, 13.0, "duas", 8.0], ["hangar", .94, 56.0, 13.0, 12.0, "duas", 7.5]]
	for q in pecas:
		for recuo in [0.0, -6.0, -12.0, 6.0]:
			var c: Vector2 = a.lerp(b, q[1]) + n * (float(q[2]) + float(recuo))
			var p := G.ret(c, t, q[3], q[4])
			if urb.res.conflito(p) != "" or G.fora(p, urb.ilha_in) > .01: continue
			var vols := [Tip.vol(p, 0.0, q[6], q[5], float(q[6]) + (3.2 if q[5] == "duas" else 0.0))]
			if q[0] == "terminal_do_aeroporto": vols.append(Tip.vol(G.ret(c + t * 20.0, t, 3.0, 3.0), q[6], 21.0))
			if _por(q[0], "aeroporto", p, vols, t, 2): break

const PRACAS := [["suburbio", 1890, 520, false], ["suburbio", 2160, 890, true], ["zona_norte", 1330, 500, true], ["zona_norte", 1500, 830, false],
	["periferia", 930, 560, true], ["copacabana", 2370, 1480, true], ["ipanema", 1760, 1640, true], ["botafogo", 2330, 1060, false], ["vila", 440, 860, true]]
func _pracas_de_bairro() -> void:
	for q in PRACAS:
		var i := _quadra(Vector2(q[1], q[2]), 1000.0 if q[0] != "vila" else 300.0, 4200.0, q[0])
		if i < 0: continue
		_reservar(i, "praca_" + String(q[0]), 1 if not q[3] else 4)
		if q[3]: _igreja(_area_de(i), q[0], i, .8 if q[0] in ["vila", "periferia"] else 1.0)
