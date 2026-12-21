extends RefCounted
## A gramática: de uma edificação em dados (volumetria) ao projeto dela, E = B + P1..Pn + C. Decide o estilo (pesos do
## lugar x o que a tipologia admite), a receita da fachada, os materiais e as 8 cores. Determinístico: tudo sai de
## hash(semente da edificação, componente), então refazer um bairro não muda os outros, nem a ordem importa.
## Devolve um "projeto": {receita, estilo, classe, m, r, frente, lat, fundo, terreo, parede, base, coroa (códigos de
## superfície), mat_teto, coroamento, marquise, cores[8], conserva, letras...}, que fachadas.gd e coberturas.gd usam.
const G = preload("res://scripts/city/volumetria/geom.gd")
const PerfisUrb = preload("res://scripts/city/volumetria/perfis.gd")
const A = preload("res://scripts/city/arquitetura/perfis_arquitetonicos.gd")
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const SEMENTE := 1970
const PREDIOS_TIP := ["alinhado", "predio", "escalonado", "patio", "embasamento_torre", "predinho", "lamina", "torre"]
const CASAS_TIP := ["casa", "casa_l", "sobrado", "casarao", "geminada", "vila", "edicula", "casa_condominio", "casa_rural", "sede_da_fazenda"]

var campos                           # volumetria/campos.gd
var ruido := FastNoiseLite.new()     # manchas de ~150 m: conservação, ornamentação
var ruido2 := FastNoiseLite.new()    # manchas de ~40 m: cor

func _init(c) -> void:
	campos = c
	ruido.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ruido.frequency = .0065
	ruido.seed = SEMENTE + 307
	ruido2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ruido2.frequency = .026
	ruido2.seed = SEMENTE + 401

static func sorteio(e: Dictionary, componente: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = G.semente(SEMENTE, int(e.semente), componente)
	return r

static func _um(lista: Array, rng: RandomNumberGenerator) -> Variant:
	return lista[rng.randi() % lista.size()]

static func _pesado(pesos: Dictionary, rng: RandomNumberGenerator) -> String:
	var s := 0.0
	for k in pesos: s += maxf(0.0, float(pesos[k]))
	if s <= 0.0: return ""
	var x := rng.randf() * s
	for k in pesos:
		x -= maxf(0.0, float(pesos[k]))
		if x <= 0.0 and float(pesos[k]) > 0.0: return k
	return ""

## Uma cor da família, escolhida pelo ruído do lugar com um pouco de acaso (vizinhos se parecem, não se repetem).
func _cor(lista: Array, p: Vector2, rng: RandomNumberGenerator, solto := .55) -> Color:
	var x := clampf((ruido2.get_noise_2dv(p) + 1.0) * .5, 0.0, .999) * (1.0 - solto) + rng.randf() * solto
	var c := Color(String(lista[int(x * lista.size()) % lista.size()]))
	var k := 1.0 + rng.randf_range(-.045, .045)
	return Color(c.r * k, c.g * k, c.b * k * rng.randf_range(.98, 1.02))

## Pesos interpolados do lugar (campos.gd) x compatibilidade da tipologia e da altura.
func estilo(e: Dictionary, pf: String, onde: Dictionary, cl: String, rng: RandomNumberGenerator) -> String:
	var w := [0.0, 0.0, 0.0, 0.0, 0.0]
	for q in onde:
		var t: Array = A.PESOS.get(q, A.PESOS.suburbio)
		for i in 5: w[i] += float(t[i]) * float(onde[q])
	var pav := int(e.pav)
	if cl != "galpao": w[4] = 0.0
	if cl == "predio":
		if pav > 6: w[1] *= .22        # o eclético não passa de meia dúzia de andares
		if pav > 5: w[3] *= .3
		if pav <= 4 and pf == "centro":   # as manchas de sobrados
			w[0] *= .35
			w[1] *= 4.0
	return _pesado({"modernista": w[0], "classico": w[1], "deco": w[2], "popular": w[3], "industrial": w[4]}, rng)

static func classe(tip: String) -> String:
	if tip in PREDIOS_TIP: return "predio"
	if tip in CASAS_TIP: return "casa"
	if tip in ["barraco", "casebre"]: return "favela"
	if tip in ["comercio", "comercio_isolado"]: return "comercio"
	if tip in ["galpao", "armazem", "escritorio", "hangar"]: return "galpao"
	if tip in ["galpao_rural", "paiol", "celeiro", "estabulo"]: return "rural"
	return "especial"

func projetar(e: Dictionary) -> Dictionary:
	var pf := PerfisUrb.de(e.bairro)
	if pf == "": pf = "suburbio"
	var p := Vector2(e.pos.x, e.pos.z)
	var rng := sorteio(e, 1)
	var cl := classe(e.tip)
	var onde: Dictionary = campos.pesos(p.snapped(Vector2.ONE * campos.CEL), pf)    # no nó da grade dele: não depende de quem perguntou antes
	var R := {"perfil": pf, "classe": cl, "estilo": estilo(e, pf, onde, cl, rng), "receita": String(e.tip), "m": 2.6, "r": .35, "frente": ["jan_correr"], "sim": false, "lat": ["jan_banheiro", ""], "fundo": ["jan_basculante"],
		"terreo": "casa", "parede": Mat.cod(Mat.REBOCO), "base": Mat.cod(Mat.REBOCO), "coroa": Mat.cod(Mat.REBOCO), "mat_teto": Mat.LAJE, "coroamento": "lisa", "marquise": false, "toldo": false, "nobre": "", "friso": false,
		"porta": "porta_madeira", "arco": false, "contiguo": e.tip in ["alinhado", "patio", "escalonado"]}
	var n1 := (ruido.get_noise_2dv(p) + 1.0) * .5
	var cons := 0.0
	for q in onde: cons += float(A.CONSERVA.get(q, .5)) * float(onde[q])
	R["conserva"] = clampf(cons + (n1 - .5) * .5 + rng.randf_range(-.16, .16), .04, 1.0)
	R["ornato"] = clampf(n1 * .6 + rng.randf() * .4, 0.0, 1.0)
	R["letras"] = A.LETREIROS.get(pf, A.LETREIROS_NORTE)
	var c: Array[Color] = []
	c.resize(8)
	c[Mat.PAREDE] = _cor(A.CORES.industrial, p, rng)
	c[Mat.COBERTURA] = Color(String(_um(A.LAJES, rng)))
	c[Mat.PLACA] = _cor(A.PLACAS, p, rng, 1.0)
	c[Mat.PORTA] = _cor(A.PORTAS, p, rng, 1.0)
	c[Mat.ACAB] = _cor(A.ACABAMENTOS.neutro, p, rng, .8)
	c[Mat.ESQ] = _cor(A.ESQUADRIAS.aluminio, p, rng, .8)
	c[Mat.BASE] = _cor(A.BASES, p, rng, .8)
	c[Mat.EXTRA] = Color("a29a8c")
	match cl:
		"predio": _predio(e, R, c, p, pf, onde, rng)
		"casa": _casa(e, R, c, p, pf, rng)
		"comercio": _comercio(e, R, c, p, rng)
		"favela": _favela(e, R, c, p, rng)
		"galpao": _galpao(e, R, c, p, rng)
		"rural": _rural(R, c, p, rng)
	for k in 8:      # tinta ao sol: menos saturada que a da lata, e o claro nunca é branco puro
		var g := c[k].get_luminance()
		c[k] = c[k].lerp(Color(g, g, g), .06 if k != Mat.PLACA else 0.0)
		if g > .72: c[k] = c[k].darkened((g - .72) * .45)
	c[Mat.PAREDE] = Color(c[Mat.PAREDE], R.conserva)
	R["cores"] = c
	return R

func _acabamento(q: Dictionary, parede: Color, p: Vector2, rng: RandomNumberGenerator) -> Color:
	var k: String = q.get("acab", "neutro")
	if k == "tom":      # um tom mais escuro (ou mais claro) da própria parede: o déco
		return parede.darkened(rng.randf_range(.16, .34)) if rng.randf() < .6 else parede.lightened(.32)
	if k == "colonial": return Color(String(_um(A.ESQUADRIAS.colonial, rng)))
	return _cor(A.ACABAMENTOS[k], p, rng, .8)

func _predio(e: Dictionary, R: Dictionary, c: Array[Color], p: Vector2, pf: String, onde: Dictionary, rng: RandomNumberGenerator) -> void:
	var pesos := {}
	for k in A.PREDIOS:
		var q: Dictionary = A.PREDIOS[k]
		if q.est != R.estilo or int(e.pav) < int(q.get("min", 1)) or int(e.pav) > int(q.get("max", 99)): continue
		var w := 0.0
		for o in onde: w += float(q.onde.get(o, 0.0)) * float(onde[o])
		if w > 0.0: pesos[k] = w
	var nome := _pesado(pesos, rng)
	if nome == "": nome = {"popular": "predinho", "deco": "deco_faixa", "classico": "ecletico"}.get(R.estilo, "res_correr")
	var q: Dictionary = A.PREDIOS[nome]
	R.receita = nome
	R.m = q.m
	R.r = q.r
	var fr: Array = q.frente
	R.frente = _um(fr, rng) if fr[0] is Array else fr
	R.sim = q.get("sim", false)
	R.lat = q.lat
	R.fundo = q.fundo
	R.nobre = q.get("nobre", "")
	var parede := _cor(A.CORES[q.cor], p, rng)
	c[Mat.PAREDE] = parede
	c[Mat.ACAB] = _acabamento(q, parede, p, rng)
	c[Mat.ESQ] = _cor(A.ESQUADRIAS[q.esq], p, rng, .8)
	var mat: int = _um(q.mat, rng)
	var des: int = _um(q.des, rng)
	if des == Mat.PEITORIL and not q.has("acab"):   # a faixa do peitoril: outra pastilha, outro tom
		c[Mat.ACAB] = parede.lightened(.3) if rng.randf() < .45 else _cor(A.CORES[q.cor], p + Vector2(900, 0), rng, 1.0).darkened(.12)
	R.parede = Mat.cod(mat, Mat.PAREDE, des)
	R.coroa = Mat.cod(mat, Mat.PAREDE)
	var b: Array = q.get("base", [_um([Mat.PEDRA, Mat.GRANILITE, Mat.PEDRA, mat], rng), Mat.LISA])
	c[Mat.BASE] = _cor(A.PEDRAS, p, rng, .8) if int(b[0]) in [Mat.PEDRA, Mat.GRANILITE] else parede.darkened(.2)
	R.base = Mat.cod(int(b[0]), Mat.BASE, int(b[1]))
	R.coroamento = q.get("coroa", "lisa")
	var movimentada: bool = String(e.cat) in ["arterial", "coletora"]
	var t: String = q.terreo
	# O comércio desce para a calçada: quase sempre no Centro; na Zona Sul, nas avenidas e em parte das ruas; em Ipanema, menos.
	var chance: float = {"centro": .93, "copacabana": .9 if movimentada else .42, "ipanema": .7 if e.cat == "arterial" else .2, "botafogo": .75 if movimentada else .25,
		"zona_norte": .7 if movimentada else .15, "suburbio": .7 if movimentada else .15, "barra": .12}.get(pf, .2)
	if e.tip == "torre": t = "pilotis"
	elif t == "classico": t = "lojas" if rng.randf() < chance * .55 else t
	elif t == "deco": t = "lojas_deco" if rng.randf() < chance else t
	elif rng.randf() < chance: t = "lojas"
	elif t == "lojas": t = "residencial"
	elif pf in ["ipanema", "barra"] and rng.randf() < .55: t = "pilotis"
	R.terreo = t
	R.marquise = t.begins_with("lojas") and R.estilo != "classico" and rng.randf() < float({"centro": .8, "copacabana": .7}.get(pf, .45))
	R.toldo = not R.marquise and t == "lojas"

func _casa(e: Dictionary, R: Dictionary, c: Array[Color], p: Vector2, pf: String, rng: RandomNumberGenerator) -> void:
	var nome: String = {"modernista": "casa_moderna", "classico": "casa_ecletica", "deco": "casa_deco"}.get(R.estilo, "casa_popular")
	if R.estilo == "classico" and pf in ["rural", "vila"] or e.tip == "sede_da_fazenda": nome = "casa_colonial"
	if e.tip == "casa_condominio": nome = "casa_moderna"
	if e.tip == "vila" and R.estilo == "modernista": nome = "casa_popular"
	var q: Dictionary = A.CASAS[nome]
	R.receita = nome
	var jan: String = _um(q.jan, rng)
	R.frente = [jan]
	R.m = {"cobogo": 2.0, "jan_fita": 3.0, "deco_faixa": 2.9, "jan_popular": 2.3}.get(jan, 2.6)
	if jan in ["cobogo", "jan_fita"]: R.frente = [jan, "jan_correr"]
	R.r = .3
	R.lat = q.lat
	R.fundo = ["jan_basculante", "jan_banheiro"] if nome != "casa_colonial" else ["jan_colonial", ""]
	R.porta = _um(q.porta, rng)
	var parede := _cor(A.CORES[q.cor], p, rng, .7)
	c[Mat.PAREDE] = parede
	c[Mat.ACAB] = _acabamento(q, parede, p, rng)
	if q.cor == "colorida": c[Mat.ACAB] = parede.darkened(rng.randf_range(.2, .42)) if rng.randf() < .7 else parede.lightened(.4)
	c[Mat.ESQ] = _cor(A.ESQUADRIAS[q.esq], p, rng, 1.0)
	if nome == "casa_colonial" or rng.randf() < .4: c[Mat.PORTA] = c[Mat.ESQ]
	var mat: int = _um(q.mat, rng)
	var des: int = _um(q.des, rng)
	R.parede = Mat.cod(mat, Mat.PAREDE, des if des != Mat.BARRADO else Mat.LISA)
	R.coroa = Mat.cod(mat, Mat.PAREDE)
	R.base = Mat.cod(mat, Mat.PAREDE, des)
	if rng.randf() < .3 and nome != "casa_colonial":     # a frente de baixo em pedra, lajota ou granilite
		var b: Array = q.base
		R.base = Mat.cod(int(b[0]), Mat.BASE)
		c[Mat.BASE] = _cor(A.PEDRAS, p, rng, 1.0) if int(b[0]) != Mat.LAJOTA else Color("a5694c")
	if pf == "periferia" and rng.randf() < .3:    # casa por rebocar
		R.receita = "casa_tijolo"
		R.parede = Mat.cod(Mat.TIJOLO, Mat.EXTRA)
		R.base = R.parede
		R.coroa = R.parede
		c[Mat.EXTRA] = Color(A.TIJOLO)
	var laje: bool = e.vols[0].c == "laje"
	R.mat_teto = Mat.LAJE if laje else Mat.TELHA
	c[Mat.COBERTURA] = Color(String(_um(A.LAJES if laje else A.TELHAS, rng)))
	R.friso = bool(q.get("friso", false)) or nome == "casa_deco" and rng.randf() < .4
	R.coroamento = "platibanda" if laje else "beiral"

func _comercio(e: Dictionary, R: Dictionary, c: Array[Color], p: Vector2, rng: RandomNumberGenerator) -> void:
	R.receita = "comercio_" + String(R.estilo)
	R.terreo = "lojas" if e.tip == "comercio" else "vitrines"
	match R.estilo:
		"deco":
			R.frente = _um([["deco_faixa"], ["jan_basculante", "jan_basculante", "tijolo_vidro"]], rng)
			R.coroamento = "deco"
			c[Mat.PAREDE] = _cor(A.CORES.deco, p, rng)
			c[Mat.ACAB] = c[Mat.PAREDE].darkened(.28)
			c[Mat.ESQ] = _cor(A.ESQUADRIAS.ferro, p, rng)
		"classico":
			R.frente = _um([["porta_sacada"], ["jan_guilhotina"]], rng)
			R.m = 2.3
			R.coroamento = "cornija"
			c[Mat.PAREDE] = _cor(A.CORES.sobrado, p, rng)
			c[Mat.ACAB] = _cor(A.ACABAMENTOS.claro, p, rng)
			c[Mat.ESQ] = _cor(A.ESQUADRIAS.madeira, p, rng, 1.0)
		"modernista":
			R.frente = _um([["jan_correr"], ["jan_fita"], ["cobogo", "jan_correr", "jan_correr"]], rng)
			R.m = 2.9
			c[Mat.PAREDE] = _cor(A.CORES.pastilha, p, rng)
			R.parede = Mat.cod(_um([Mat.PASTILHA, Mat.REBOCO], rng), Mat.PAREDE)
		_:
			R.frente = _um([["jan_veneziana"], ["jan_popular"], ["jan_grade"], ["jan_correr"], ["varanda_grade", "jan_correr"]], rng)
			c[Mat.PAREDE] = _cor(A.CORES.colorida, p, rng, .7)
			c[Mat.ACAB] = c[Mat.PAREDE].lightened(.35)
			c[Mat.ESQ] = _cor(A.ESQUADRIAS.casa, p, rng, 1.0)
	R.coroa = R.parede
	R.base = Mat.cod(_um([Mat.AZULEJO, Mat.REBOCO, Mat.REBOCO, Mat.LAJOTA], rng), Mat.PAREDE)
	R.lat = ["jan_basculante", ""]
	R.fundo = ["jan_basculante", "jan_banheiro"]
	R.contiguo = e.tip == "comercio"
	R.marquise = rng.randf() < .45 and R.estilo != "classico"
	R.toldo = not R.marquise

func _favela(e: Dictionary, R: Dictionary, c: Array[Color], p: Vector2, rng: RandomNumberGenerator) -> void:
	var x := rng.randf()
	R.receita = "fav_tijolo" if x < .5 else ("fav_parcial" if x < .74 else ("fav_pintada" if x < .93 else "fav_madeira"))
	if int(e.pav) > 1 and R.receita == "fav_madeira": R.receita = "fav_tijolo"
	c[Mat.PAREDE] = _cor(A.CORES.favela, p, rng, .9)
	c[Mat.EXTRA] = Color(A.TIJOLO).lerp(Color("b9724c"), rng.randf())
	c[Mat.ESQ] = _cor(A.ESQUADRIAS.casa, p, rng, 1.0)
	c[Mat.ACAB] = _cor(A.LAJES, p, rng, 1.0)
	match R.receita:
		"fav_tijolo": R.parede = Mat.cod(Mat.TIJOLO, Mat.EXTRA, Mat.ESTRUTURA)
		"fav_parcial": R.parede = Mat.cod(Mat.REBOCO, Mat.PAREDE, Mat.PINTURA)
		"fav_pintada": R.parede = Mat.cod(Mat.REBOCO, Mat.PAREDE)
		"fav_madeira":
			R.parede = Mat.cod(Mat.MADEIRA, Mat.PAREDE)
			c[Mat.PAREDE] = _cor(["8a6f54", "9a8266", "6f5a46", "8f8a78", "7f8f86"], p, rng, 1.0)
	R.base = R.parede
	R.coroa = R.parede
	R.frente = _um([["jan_popular", "vao_tijolo"], ["vao_tijolo"], ["jan_grade", "jan_popular"], ["jan_popular"]], rng)
	R.lat = ["vao_tijolo", "", "jan_banheiro"]
	R.fundo = ["vao_tijolo", ""]
	R.m = 2.1
	R.r = .28
	R.porta = _um(["porta_ferro", "porta_ferro", "porta_madeira"], rng)
	R.terreo = "favela"
	R.coroamento = "laje"
	R["mat_agua"] = Mat.FIBRO if rng.randf() < .8 else Mat.METAL
	R["cor_agua"] = Color(String(_um(A.FIBROS, rng)))
	if e.vols.any(func(v): return v.c in ["uma", "duas"]): c[Mat.COBERTURA] = R.cor_agua

func _galpao(e: Dictionary, R: Dictionary, c: Array[Color], p: Vector2, rng: RandomNumberGenerator) -> void:
	var x := rng.randf()
	R.receita = "ind_tijolo" if x < .42 else ("ind_metal" if x < .66 else "ind_reboco")
	if e.tip == "hangar": R.receita = "ind_metal"
	if e.tip == "escritorio" and x > .6: R.receita = "ind_reboco"
	R.m = 4.2
	R.r = .5
	c[Mat.ESQ] = _cor(A.ESQUADRIAS.ferro, p, rng, 1.0)
	c[Mat.ACAB] = _cor(A.ACABAMENTOS.neutro, p, rng, 1.0)
	c[Mat.PORTA] = _cor(["5a6a62", "7a4a34", "4a5f70", "8a8578", "6a5a44"], p, rng, 1.0)
	match R.receita:
		"ind_tijolo":
			R.parede = Mat.cod(Mat.MACICO, Mat.PAREDE)
			c[Mat.PAREDE] = Color(A.MACICO).lerp(Color("a3603f"), rng.randf())
		"ind_metal":
			R.parede = Mat.cod(Mat.METAL, Mat.PAREDE)
			c[Mat.PAREDE] = _cor(A.CORES.metalica, p, rng)
		_:
			R.parede = Mat.cod(Mat.REBOCO, Mat.PAREDE, Mat.BARRADO)
			c[Mat.PAREDE] = _cor(A.CORES.industrial, p, rng)
			c[Mat.ACAB] = c[Mat.PAREDE].darkened(.35)
	R.base = R.parede
	R.coroa = R.parede
	R.arco = R.receita == "ind_tijolo" and rng.randf() < .6
	R.terreo = "galpao"
	if e.tip == "escritorio":
		R.terreo = "escritorio"
		R.frente = _um([["jan_basculante"], ["jan_correr"], ["vitro_industrial"]], rng)
		R.m = 2.6
		R.porta = "porta_ferro"
	var laje: bool = e.vols[0].c == "laje"
	R.mat_teto = Mat.LAJE if laje else (Mat.FIBRO if rng.randf() < .72 else Mat.METAL)
	c[Mat.COBERTURA] = Color(String(_um(A.LAJES if laje else A.FIBROS, rng)))

func _rural(R: Dictionary, c: Array[Color], p: Vector2, rng: RandomNumberGenerator) -> void:
	R.receita = "rur_madeira" if rng.randf() < .6 else "rur_caiado"
	c[Mat.ESQ] = _cor(A.ESQUADRIAS.colonial, p, rng, 1.0)
	c[Mat.PORTA] = Color("5f4430")
	c[Mat.ACAB] = Color("6f5238")
	R.parede = Mat.cod(Mat.MADEIRA, Mat.PAREDE)
	c[Mat.PAREDE] = _cor(["7a5a40", "8a6c50", "6a4c38", "8f7a62"], p, rng, 1.0)
	if R.receita == "rur_caiado":
		R.parede = Mat.cod(Mat.REBOCO, Mat.PAREDE, Mat.BARRADO)
		c[Mat.PAREDE] = _cor(A.CORES.caiada, p, rng, 1.0)
	R.base = R.parede
	R.coroa = R.parede
	R.terreo = "celeiro"
	R.frente = [""]
	R.lat = ["", "jan_colonial", ""]
	R.fundo = [""]
	R.coroamento = "beiral"
	R.mat_teto = Mat.TELHA
	c[Mat.COBERTURA] = Color(String(_um(A.TELHAS, rng)))
