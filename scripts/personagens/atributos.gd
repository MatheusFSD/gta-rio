class_name Atributos
extends RefCounted
## Sorteio dos atributos de uma pessoa (fôlego, força, peso, impulsão), lidos por Pessoa.
##
## Cada nota segue uma distribuição Beta(BETA_A, BETA_B) esticada de 1 a 5: a maioria fica no meio,
## mas sai gente horrível (tudo perto de 1) e gente roubada (tudo perto de 5). Não há soma fixa.
##
## As quatro notas são correlacionadas por uma CÓPULA GAUSSIANA: sorteiam-se quatro normais com a
## matriz CORRELACAO (pelo fator de Cholesky), cada uma vira um quantil uniforme pela normal
## acumulada (Φ) e o quantil vira a nota pela inversa da Beta. Assim cada atributo continua Beta, e
## os pares andam juntos como num corpo de verdade: quem é forte tende a ser pesado, o pesado tende a
## cansar e a pular menos, e quem tem fôlego tende a pular bem.
##
## Custo: quatro inversas da Beta por pessoa (bissecção sobre a Beta incompleta), ~1,3 ms: sorteia-se ao
## criar a pessoa, nunca por quadro.
const ORDEM := ["folego", "forca", "peso", "impulsao"]
const BETA_A := 1.8
const BETA_B := 1.8
const NOTA_MIN := 1.0
const NOTA_MAX := 5.0
## Correlação entre as normais, na ORDEM acima (tem de ser simétrica e positiva definida).
const CORRELACAO := [
	[1.0, -0.10, -0.45, 0.30],
	[-0.10, 1.0, 0.60, -0.10],
	[-0.45, 0.60, 1.0, -0.55],
	[0.30, -0.10, -0.55, 1.0]]

static var _fator: Array = []   # Cholesky de CORRELACAO, feito uma vez


## As quatro notas de uma pessoa nova: {folego, forca, peso, impulsao}, de 1 a 5.
static func sortear(rng: RandomNumberGenerator) -> Dictionary:
	var l := fator()
	var normais: Array[float] = []
	for i in ORDEM.size():
		normais.append(rng.randfn())
	var notas := {}
	for i in ORDEM.size():
		var z := 0.0
		for j in i + 1:
			z += float(l[i][j]) * normais[j]
		var u := phi(z)
		notas[ORDEM[i]] = NOTA_MIN + (NOTA_MAX - NOTA_MIN) * beta_quantil(u, BETA_A, BETA_B)
	return notas


static func fator() -> Array:
	## Fator de Cholesky (triangular de baixo) de CORRELACAO.
	if not _fator.is_empty():
		return _fator
	var n := CORRELACAO.size()
	var l := []
	for i in n:
		l.append([])
		for j in n:
			l[i].append(0.0)
	for i in n:
		for j in i + 1:
			var soma := float(CORRELACAO[i][j])
			for k in j:
				soma -= float(l[i][k]) * float(l[j][k])
			if i == j:
				assert(soma > 0.0, "CORRELACAO não é positiva definida")
				l[i][j] = sqrt(soma)
			else:
				l[i][j] = soma / float(l[j][j])
	_fator = l
	return l


# --- Funções de distribuição ----------------------------------------------------------------------

static func phi(z: float) -> float:
	## Normal acumulada: Φ(z) = (1 + erf(z/√2)) / 2.
	return .5 * (1.0 + erf(z / sqrt(2.0)))


static func erf(x: float) -> float:
	## Abramowitz e Stegun 7.1.26 (erro abaixo de 1,5e-7: de sobra para sortear uma nota).
	var s := signf(x)
	x = absf(x)
	var t := 1.0 / (1.0 + .3275911 * x)
	var y := 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - .284496736) * t + .254829592) * t * exp(-x * x)
	return s * y


static func beta_quantil(u: float, a: float, b: float) -> float:
	## Inversa da Beta acumulada por bissecção: o x em que I_x(a, b) = u.
	var lo := 0.0
	var hi := 1.0
	for i in 40:
		var mid := (lo + hi) * .5
		if beta_acumulada(mid, a, b) < u:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * .5


static func beta_acumulada(x: float, a: float, b: float) -> float:
	## Beta incompleta regularizada I_x(a, b), pela fração contínua (Numerical Recipes, betai).
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	var frente := exp(ln_gama(a + b) - ln_gama(a) - ln_gama(b) + a * log(x) + b * log(1.0 - x))
	if x < (a + 1.0) / (a + b + 2.0):
		return frente * _fracao(x, a, b) / a
	return 1.0 - frente * _fracao(1.0 - x, b, a) / b


static func _fracao(x: float, a: float, b: float) -> float:
	## Fração contínua da Beta incompleta (método de Lentz).
	const PEQUENO := 1e-30
	var qab := a + b
	var qap := a + 1.0
	var qam := a - 1.0
	var c := 1.0
	var d := 1.0 - qab * x / qap
	if absf(d) < PEQUENO:
		d = PEQUENO
	d = 1.0 / d
	var h := d
	for m in range(1, 200):
		var m2 := 2.0 * m
		var aa := m * (b - m) * x / ((qam + m2) * (a + m2))
		d = 1.0 + aa * d
		if absf(d) < PEQUENO:
			d = PEQUENO
		c = 1.0 + aa / c
		if absf(c) < PEQUENO:
			c = PEQUENO
		d = 1.0 / d
		h *= d * c
		aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
		d = 1.0 + aa * d
		if absf(d) < PEQUENO:
			d = PEQUENO
		c = 1.0 + aa / c
		if absf(c) < PEQUENO:
			c = PEQUENO
		d = 1.0 / d
		var delta := d * c
		h *= delta
		if absf(delta - 1.0) < 3e-7:
			break
	return h


static func ln_gama(z: float) -> float:
	## ln Γ(z) pela aproximação de Lanczos (g = 7), para z > 0.
	const G := [0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313,
		-176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7]
	if z < .5:
		return log(PI / absf(sin(PI * z))) - ln_gama(1.0 - z)
	z -= 1.0
	var x: float = G[0]
	for i in range(1, 9):
		x += float(G[i]) / (z + i)
	var t := z + 7.5
	return .5 * log(TAU) + (z + .5) * log(t) - t + log(x)
