class_name Pessoa
extends RefCounted
## Uma pessoa gerada: a aparência (Aparencia), o corte de cabelo (Cabelo) e o corpo, em quatro notas de 1 a 5 com
## distribuição Beta correlacionada (Atributos): o forte tende a ser pesado, o pesado cansa mais, quem tem fôlego corre bem.
## A simulação só lê os métodos: fuga() e passo() (m/s), massa() (divide todo empurrão) e soco() (m/s do arremesso).
const CORTES := {"careca": .07, "raspado": .13, "lateral": .15, "topete": .14, "franja": .12, "cacheado": .13, "afro": .14,
	"espetado": .05, "coque": .07}

var aparencia: Dictionary = {}
var corte := ""
var notas: Dictionary = {}


static func sortear(rng: RandomNumberGenerator) -> Pessoa:
	var p := Pessoa.new()
	p.aparencia = Aparencia.sortear(rng)
	p.notas = Atributos.sortear(rng)
	var cortes := CORTES.duplicate()
	if (p.aparencia.cabelo as Color).is_equal_approx(Aparencia.CABELO_GRISALHO):
		cortes.careca += .3
		cortes.raspado += .15
		cortes.espetado = 0.0
	p.corte = Aparencia.sortear_peso(rng, cortes)
	return p


## Alguém definido à mão (o protagonista): o que não vier em `ap` sai da semente.
static func definida(semente: int, ap: Dictionary, corte_fixo: String, estilo_barba: String) -> Pessoa:
	var rng := RandomNumberGenerator.new()
	rng.seed = semente
	var p := sortear(rng)
	p.aparencia.merge(ap, true)
	p.aparencia["faixas"] = p.aparencia["calca"]
	Aparencia.pintar_barba(p.aparencia, estilo_barba)
	p.corte = corte_fixo
	return p


func nota(nome: String) -> float:
	return float(notas.get(nome, 3.0))


## Passeando: ~0,95 a 1,5 m/s; o pesado anda mais devagar.
func passo() -> float:
	return clampf(1.2 + .08 * (nota("impulsao") - 3.0) - .06 * (nota("peso") - 3.0), .95, 1.5)


## Fugindo: 3,0 m/s com pouco fôlego, 4,6 com muito.
func fuga() -> float:
	return 2.6 + .4 * nota("folego")


## Massa relativa: 1 no peso 3; de 0,7 a 1,3.
func massa() -> float:
	return .55 + .15 * nota("peso")


## Velocidade com que o soco desta pessoa joga quem leva (m/s), antes da massa do outro.
func soco() -> float:
	return 1.4 + .9 * nota("forca")
