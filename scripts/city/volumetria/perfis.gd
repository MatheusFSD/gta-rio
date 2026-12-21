extends RefCounted
## Os perfis urbanísticos (parâmetros artísticos, anos 1970). Números: entram na interpolação entre bairros vizinhos
## (campos.gd); tip: peso de cada tipologia, também interpolado.
##   h: altura mínima e máxima (m); base: altura típica do tecido; ruido: amplitude do ruído espacial (m); f: 1/m do ruído
##   to: taxa de ocupação; ca: coeficiente de aproveitamento máximo; frente, prof: do lote (m); rec: recuos frontal,
##   lateral e de fundos (m); vazio: chance de terreno vago; contiguo: chance de encostar nos vizinhos;
##   (Centro e Zona Sul se separam já no volume: no Centro a altura varia muito de lote a lote, com torres sobre
##   embasamento; em Copacabana o gabarito é quase uma linha só, com os prédios encostados; em Ipanema eles se soltam.)
##   pd: pé-direito do pavimento tipo; terreo: do térreo (m); banda: faixa de transição (m); solo: chão do lote
const NUM := ["h_min", "h_max", "base", "ruido", "to", "ca", "frente_min", "frente_max", "prof_min", "prof_max", "rec_frente", "rec_lado", "rec_fundo",
	"vazio", "contiguo", "pd", "terreo"]

const PADRAO := {"h_min": 3.0, "h_max": 9.0, "base": 4.5, "ruido": 1.5, "f": .006, "to": .5, "ca": 1.5, "frente_min": 8.0, "frente_max": 13.0, "prof_min": 14.0,
	"prof_max": 26.0, "rec_frente": 3.0, "rec_lado": 1.4, "rec_fundo": 4.0, "vazio": .08, "contiguo": .2, "pd": 2.8, "terreo": 3.0, "banda": 90.0, "solo": "quintal", "tip": {}}

const PERFIS := {
	"centro": {"h_min": 12.0, "h_max": 60.0, "base": 21.0, "ruido": 15.0, "f": .010, "to": .90, "ca": 15.0, "frente_min": 9.0, "frente_max": 18.0,
		"prof_min": 12.0, "prof_max": 30.0, "rec_frente": 0.0, "rec_lado": 0.0, "rec_fundo": 1.2, "vazio": .04, "contiguo": .96, "pd": 3.2, "terreo": 4.6, "banda": 90.0,
		"solo": "concreto", "tip": {"alinhado": .34, "embasamento_torre": .36, "escalonado": .16, "patio": .14}},
	"copacabana": {"h_min": 15.0, "h_max": 38.0, "base": 28.5, "ruido": 2.6, "f": .008, "to": .74, "ca": 9.5, "frente_min": 15.0, "frente_max": 27.0,
		"prof_min": 15.0, "prof_max": 25.0, "rec_frente": 1.2, "rec_lado": .2, "rec_fundo": 3.0, "vazio": .03, "contiguo": .92, "pd": 3.0, "terreo": 4.0, "banda": 80.0,
		"solo": "concreto", "tip": {"alinhado": .66, "escalonado": .16, "patio": .14, "embasamento_torre": .04}},
	"ipanema": {"h_min": 12.0, "h_max": 42.0, "base": 16.0, "ruido": 7.0, "f": .010, "to": .60, "ca": 7.0, "frente_min": 15.0, "frente_max": 26.0,
		"prof_min": 16.0, "prof_max": 27.0, "rec_frente": 3.6, "rec_lado": 2.4, "rec_fundo": 4.5, "vazio": .05, "contiguo": .18, "pd": 3.0, "terreo": 3.6, "banda": 90.0,
		"solo": "jardim", "tip": {"predio": .55, "lamina": .2, "escalonado": .15, "alinhado": .1}},
	"botafogo": {"h_min": 6.0, "h_max": 36.0, "base": 14.0, "ruido": 9.0, "f": .011, "to": .62, "ca": 6.0, "frente_min": 12.0, "frente_max": 24.0,
		"prof_min": 16.0, "prof_max": 28.0, "rec_frente": 2.6, "rec_lado": 1.8, "rec_fundo": 4.0, "vazio": .06, "contiguo": .35, "pd": 3.0, "terreo": 3.6, "banda": 90.0,
		"solo": "jardim", "tip": {"predio": .42, "alinhado": .22, "casarao": .2, "escalonado": .16}},
	"urca": {"h_min": 5.0, "h_max": 13.0, "base": 8.0, "ruido": 2.5, "f": .012, "to": .48, "ca": 1.8, "frente_min": 11.0, "frente_max": 17.0,
		"prof_min": 14.0, "prof_max": 24.0, "rec_frente": 3.0, "rec_lado": 1.8, "rec_fundo": 3.5, "vazio": .06, "contiguo": .1, "pd": 3.0, "terreo": 3.2, "banda": 70.0,
		"solo": "jardim", "tip": {"casarao": .5, "sobrado": .35, "predinho": .15}},
	"zona_norte": {"h_min": 3.0, "h_max": 12.0, "base": 5.4, "ruido": 2.4, "f": .010, "to": .58, "ca": 2.2, "frente_min": 7.5, "frente_max": 12.5,
		"prof_min": 14.0, "prof_max": 25.0, "rec_frente": 2.2, "rec_lado": 1.2, "rec_fundo": 3.5, "vazio": .06, "contiguo": .35, "pd": 2.9, "terreo": 3.2, "banda": 100.0,
		"solo": "quintal", "tip": {"casa": .2, "casa_l": .12, "sobrado": .3, "geminada": .2, "vila": .06, "predinho": .12}},
	"suburbio": {"h_min": 3.0, "h_max": 9.0, "base": 4.4, "ruido": 1.6, "f": .010, "to": .50, "ca": 1.4, "frente_min": 8.0, "frente_max": 12.0,
		"prof_min": 14.0, "prof_max": 26.0, "rec_frente": 3.2, "rec_lado": 1.5, "rec_fundo": 4.5, "vazio": .07, "contiguo": .2, "pd": 2.8, "terreo": 3.0, "banda": 100.0,
		"solo": "quintal", "tip": {"casa": .32, "casa_l": .2, "sobrado": .2, "geminada": .16, "vila": .07, "predinho": .05}},
	"periferia": {"h_min": 3.0, "h_max": 7.0, "base": 3.4, "ruido": .9, "f": .009, "to": .40, "ca": .8, "frente_min": 9.0, "frente_max": 16.0,
		"prof_min": 15.0, "prof_max": 28.0, "rec_frente": 3.8, "rec_lado": 1.8, "rec_fundo": 5.0, "vazio": .24, "contiguo": .08, "pd": 2.7, "terreo": 2.9, "banda": 110.0,
		"solo": "terra", "tip": {"casa": .52, "casa_l": .24, "geminada": .12, "sobrado": .1, "vila": .02}},
	"porto": {"h_min": 5.0, "h_max": 15.0, "base": 8.5, "ruido": 2.5, "f": .006, "to": .68, "ca": 1.4, "frente_min": 28.0, "frente_max": 66.0,
		"prof_min": 26.0, "prof_max": 62.0, "rec_frente": 5.0, "rec_lado": 3.5, "rec_fundo": 4.0, "vazio": .1, "contiguo": .1, "pd": 5.0, "terreo": 7.0, "banda": 60.0,
		"solo": "patio", "tip": {"galpao": .5, "armazem": .3, "patio_carga": .2}},
	"industrial": {"h_min": 5.0, "h_max": 15.0, "base": 9.0, "ruido": 3.0, "f": .006, "to": .58, "ca": 1.2, "frente_min": 34.0, "frente_max": 70.0,
		"prof_min": 30.0, "prof_max": 66.0, "rec_frente": 7.0, "rec_lado": 5.0, "rec_fundo": 5.0, "vazio": .12, "contiguo": .05, "pd": 5.0, "terreo": 7.0, "banda": 60.0,
		"solo": "patio", "tip": {"galpao": .55, "armazem": .2, "patio_carga": .25}},
	"barra": {"h_min": 4.0, "h_max": 48.0, "base": 7.0, "ruido": 4.0, "f": .008, "to": .26, "ca": 2.6, "frente_min": 38.0, "frente_max": 76.0,
		"prof_min": 34.0, "prof_max": 68.0, "rec_frente": 9.0, "rec_lado": 6.0, "rec_fundo": 6.0, "vazio": .34, "contiguo": 0.0, "pd": 3.0, "terreo": 4.0, "banda": 110.0,
		"solo": "restinga", "tip": {"torre": .3, "lamina": .2, "condominio": .36, "comercio_isolado": .14}},
	"rural": {"h_min": 3.0, "h_max": 6.0, "base": 3.4, "ruido": .6, "f": .008, "to": .10, "ca": .12, "frente_min": 36.0, "frente_max": 92.0,
		"prof_min": 32.0, "prof_max": 62.0, "rec_frente": 9.0, "rec_lado": 5.0, "rec_fundo": 6.0, "vazio": .5, "contiguo": 0.0, "pd": 2.8, "terreo": 3.0, "banda": 110.0,
		"solo": "pasto", "tip": {"sitio": .72, "galpao_rural": .28}},
	"vila": {"h_min": 3.0, "h_max": 7.0, "base": 3.6, "ruido": 1.2, "f": .012, "to": .42, "ca": .9, "frente_min": 9.0, "frente_max": 15.0,
		"prof_min": 12.0, "prof_max": 24.0, "rec_frente": 1.6, "rec_lado": 1.4, "rec_fundo": 4.0, "vazio": .18, "contiguo": .3, "pd": 2.8, "terreo": 3.0, "banda": 50.0,
		"solo": "terra", "tip": {"casa": .5, "casa_l": .2, "geminada": .18, "sobrado": .12}},
	"favela": {"h_min": 3.0, "h_max": 12.0, "base": 5.0, "ruido": 3.0, "f": .016, "to": .88, "ca": 3.4, "frente_min": 3.0, "frente_max": 7.0,
		"prof_min": 3.0, "prof_max": 8.0, "rec_frente": 0.0, "rec_lado": 0.0, "rec_fundo": 0.0, "vazio": .05, "contiguo": .8, "pd": 2.6, "terreo": 2.7, "banda": 0.0,
		"solo": "terra", "tip": {"barraco": 1.0}},
}
## Bairro da planta -> perfil. Os que não estão aqui não recebem lotes (aeroporto: só o que especiais.gd põe lá).
const DO_BAIRRO := {"centro": "centro", "copacabana": "copacabana", "ipanema": "ipanema", "botafogo": "botafogo", "urca": "urca", "zona_norte": "zona_norte",
	"suburbio": "suburbio", "periferia": "periferia", "porto": "porto", "industrial": "industrial", "barra": "barra", "rural": "rural", "vila": "vila",
	"mare": "favela", "favela_morro": "favela", "nucleo_0": "vila", "nucleo_1": "vila", "nucleo_2": "vila", "nucleo_3": "vila", "_fundo": "urca"}
## Perfis que não se misturam com os vizinhos (o traçado e as regras são outros).
const SEM_MISTURA := ["favela", "vila"]

## Centralidades: G(d) = A·exp(-d²/(2σ²)), somadas à altura do tecido. so: em que perfis valem e com que peso
## (um ponto de interesse não cria arranha-céu em bairro baixo). via: as vias da planta com esse id; pts: pontos.
const CENTRALIDADES := [
	{"nome": "Presidente Vargas", "via": ["pres_vargas"], "A": 24.0, "sigma": 34.0, "so": {"centro": 1.0}},
	{"nome": "núcleo financeiro", "pts": [[2585, 700]], "A": 19.0, "sigma": 85.0, "so": {"centro": 1.0}},
	{"nome": "Cinelândia", "pts": [[2570, 850]], "A": 12.0, "sigma": 60.0, "so": {"centro": 1.0}},
	{"nome": "Beira-Mar", "via": ["beira_mar"], "A": 9.0, "sigma": 34.0, "so": {"centro": .6, "botafogo": 1.5}},
	{"nome": "orla de Copacabana", "via": ["atlantica"], "A": 13.0, "sigma": 62.0, "so": {"copacabana": 1.0}},
	{"nome": "orla de Ipanema", "via": ["vieira_souto"], "A": 17.0, "sigma": 58.0, "so": {"ipanema": 1.0}},
	{"nome": "margem da Lagoa", "via": ["lagoa"], "A": 9.0, "sigma": 45.0, "so": {"ipanema": 1.0}},
	{"nome": "túnel novo", "via": ["tunel_novo_s"], "A": 5.0, "sigma": 40.0, "so": {"copacabana": 1.0}},
	{"nome": "estações", "estacoes": true, "A": 3.4, "sigma": 95.0, "so": {"suburbio": 1.0, "zona_norte": 1.1, "periferia": .7}},
	{"nome": "Av. Suburbana", "via": ["suburbana"], "A": 2.6, "sigma": 32.0, "so": {"suburbio": 1.0, "zona_norte": 1.1, "periferia": .7}},
	{"nome": "eixos norte-sul", "via": ["porto_reboucas", "zn_norte_sul", "industrial_sul", "centro_botafogo"], "A": 2.4, "sigma": 26.0, "so": {"suburbio": 1.0, "zona_norte": 1.0, "periferia": .7}},
	{"nome": "núcleo da Barra 1", "pts": [[905, 1665]], "A": 36.0, "sigma": 78.0, "so": {"barra": 1.0}},
	{"nome": "núcleo da Barra 2", "pts": [[1160, 1690]], "A": 24.0, "sigma": 55.0, "so": {"barra": 1.0}},
]

static func de(bairro: String) -> String:
	return DO_BAIRRO.get(bairro, "")

static func perfil(nome: String) -> Dictionary:
	var p := PADRAO.duplicate()
	p.merge(PERFIS.get(nome, {}), true)
	return p
