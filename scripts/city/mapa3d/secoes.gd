extends RefCounted
## Seções transversais e parâmetros de projeto por classe de via (Etapa 3 da infraestrutura).
## Uma seção: meia (meia largura do asfalto, m), calcada (largura da calçada de cada lado; 0 = acostamento de
## terra/grama, sem meio-fio), meio_fio (altura do meio-fio), faixas (por sentido), canteiro (meia largura do
## canteiro central; 0 = sem), q (caimento transversal do abaulamento, m/m), v (velocidade de projeto, m/s),
## amax (aceleração lateral admitida, m/s²) → Rmin = v²/amax, rampa (greide máximo), K (parâmetro da curva
## vertical: L = K·|A|, A em %), filete (raio do meio-fio nas esquinas), marcas (estilo da sinalização),
## faixa_ped (recebe faixa de pedestres nos cruzamentos urbanos), piso (cor do pavimento).

const ASFALTO := Color("4b4e53")
const ASFALTO_VELHO := Color("58595c")
const CONCRETO := Color("8a867d")
const CALCADA := Color("8e897f")
const MEIO_FIO := Color("a8a399")
const TERRA := Color("8a6a4a")
const PEDRA := Color("7f7a70")
const BRANCO := Color("eeeeea")
const AMARELO := Color("e8b923")

const BASE := {
	"expressa": {"faixas": 3, "lane": 3.5, "canteiro": 1.0, "acost": 1.0, "calcada": 1.5, "meio_fio": .15, "q": .02, "v": 25.0, "amax": 4.2, "rampa": .05, "K": 30.0, "filete": 9.0, "marcas": "expressa", "faixa_ped": false, "piso": "asfalto"},
	"ponte": {"faixas": 2, "lane": 3.5, "canteiro": .6, "acost": 1.0, "calcada": 1.0, "meio_fio": .2, "q": .015, "v": 25.0, "amax": 4.2, "rampa": .05, "K": 30.0, "filete": 9.0, "marcas": "expressa", "faixa_ped": false, "piso": "asfalto"},
	"tunel": {"faixas": 2, "lane": 3.25, "canteiro": 0.0, "acost": .25, "calcada": .8, "meio_fio": .2, "q": .015, "v": 20.0, "amax": 4.0, "rampa": .05, "K": 20.0, "filete": 8.0, "marcas": "tunel", "faixa_ped": false, "piso": "asfalto"},
	"arterial": {"faixas": 2, "lane": 3.25, "canteiro": 0.0, "acost": .25, "calcada": 2.25, "meio_fio": .15, "q": .02, "v": 17.0, "amax": 4.8, "rampa": .07, "K": 15.0, "filete": 8.0, "marcas": "arterial", "faixa_ped": true, "piso": "asfalto"},
	"coletora": {"faixas": 1, "lane": 3.5, "canteiro": 0.0, "acost": .5, "calcada": 2.0, "meio_fio": .15, "q": .02, "v": 14.0, "amax": 5.6, "rampa": .09, "K": 10.0, "filete": 6.0, "marcas": "coletora", "faixa_ped": true, "piso": "asfalto"},
	"acesso": {"faixas": 1, "lane": 3.5, "canteiro": 0.0, "acost": .75, "calcada": .5, "meio_fio": .15, "q": .02, "v": 14.0, "amax": 4.9, "rampa": .06, "K": 12.0, "filete": 6.0, "marcas": "acesso", "faixa_ped": false, "piso": "asfalto"},
	"local": {"faixas": 1, "lane": 3.0, "canteiro": 0.0, "acost": 0.0, "calcada": 1.8, "meio_fio": .15, "q": .02, "v": 11.0, "amax": 8.0, "rampa": .12, "K": 6.0, "filete": 4.5, "marcas": "local", "faixa_ped": true, "piso": "asfalto_velho"},
	"estrada": {"faixas": 1, "lane": 3.5, "canteiro": 0.0, "acost": .25, "calcada": 0.0, "meio_fio": 0.0, "q": .025, "v": 14.0, "amax": 7.8, "rampa": .10, "K": 10.0, "filete": 6.0, "marcas": "estrada", "faixa_ped": false, "piso": "asfalto"},
	"terra": {"faixas": 1, "lane": 2.6, "canteiro": 0.0, "acost": 0.0, "calcada": 0.0, "meio_fio": 0.0, "q": .03, "v": 10.0, "amax": 8.3, "rampa": .14, "K": 5.0, "filete": 3.0, "marcas": "nenhuma", "faixa_ped": false, "piso": "terra"},
	"beco": {"faixas": 1, "lane": 2.5, "canteiro": 0.0, "acost": 0.0, "calcada": 0.0, "meio_fio": 0.0, "q": .015, "v": 6.0, "amax": 6.0, "rampa": .18, "K": 3.0, "filete": 1.5, "marcas": "nenhuma", "faixa_ped": false, "piso": "concreto"},
	"viela": {"faixas": 1, "lane": 1.1, "canteiro": 0.0, "acost": 0.0, "calcada": 0.0, "meio_fio": 0.0, "q": .01, "v": 4.0, "amax": 6.0, "rampa": .20, "K": 2.0, "filete": 1.0, "marcas": "nenhuma", "faixa_ped": false, "piso": "concreto"},
}

## A seção de uma via (categoria + largura da planta + nome, para os casos com nome: Américas, Niemeyer).
static func secao(cat: String, larg: float, via := "") -> Dictionary:
	var b: Dictionary = (BASE.get(cat, BASE["local"]) as Dictionary).duplicate()
	b["cat"] = cat
	var meia := float(b.faixas) * float(b.lane) + float(b.canteiro) + float(b.acost)
	match cat:
		"local":
			b.calcada = clampf(.2 * larg, 1.2, 2.5)
			meia = clampf((larg - 2.0 * float(b.calcada)) * .5, 2.5, 4.0)
		"beco":
			meia = clampf(larg * .5, 1.6, 3.0)
		"viela":
			meia = 1.1
		"arterial":
			if larg >= 21.0:   # Av. das Américas: 3 faixas por sentido com canteiro
				b.faixas = 3
				b.canteiro = 1.0
				meia = 3.0 * 3.25 + 1.0 + .25
				b.calcada = 2.5
		"estrada":
			if larg >= 11.0:   # Av. Niemeyer: calçada do lado do mar
				b.calcada = 1.2
				b.meio_fio = .15
	if via == "serra":
		b.marcas = "serra"
	b["meia"] = meia
	b["rmin"] = float(b.v) * float(b.v) / float(b.amax)
	b["externa"] = meia + float(b.calcada)
	return b

static func cor_piso(sec: Dictionary) -> Color:
	match String(sec.piso):
		"asfalto_velho": return ASFALTO_VELHO
		"terra": return TERRA
		"concreto": return CONCRETO
	return ASFALTO

## Inclinação máxima do plano de um cruzamento, pela classe mais alta que chega nele.
static func rampa_cruzamento(cat: String) -> float:
	match cat:
		"expressa", "ponte", "tunel", "acesso": return .03
		"arterial": return .045
		"coletora", "estrada": return .06
		"local", "terra": return .08
	return .12
