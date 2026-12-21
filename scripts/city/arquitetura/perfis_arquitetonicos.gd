extends RefCounted
## O que cada bairro constrói: pesos dos estilos, receitas de fachada e cores. São os dados da gramática (gramatica.gd);
## mudar a cara de um bairro é mudar uma linha aqui e subir VERSAO em arquitetura.gd.
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")

## Modernista, clássico/eclético/colonial, déco, popular, industrial (%), por perfil urbanístico. Na divisa de dois
## bairros os pesos são interpolados com os da volumetria (campos.gd: smoothstep na distância) antes do sorteio.
const PESOS := {
	"centro": [40, 20, 35, 5, 0], "copacabana": [55, 5, 35, 5, 0], "ipanema": [80, 5, 10, 5, 0], "botafogo": [48, 22, 22, 8, 0], "urca": [38, 24, 32, 6, 0],
	"zona_norte": [20, 15, 10, 55, 0], "suburbio": [16, 11, 8, 65, 0], "periferia": [10, 5, 3, 82, 0], "favela": [0, 0, 0, 100, 0],
	"barra": [85, 0, 0, 15, 0], "porto": [5, 15, 5, 10, 65], "industrial": [6, 4, 2, 8, 80], "rural": [0, 65, 0, 35, 0], "vila": [4, 46, 0, 50, 0]}

## Conservação média (1 = nova, 0 = abandonada), que o ruído espacial varia.
const CONSERVA := {"centro": .58, "copacabana": .74, "ipanema": .90, "botafogo": .72, "urca": .82, "zona_norte": .52, "suburbio": .48, "periferia": .36, "favela": .26,
	"barra": .92, "porto": .30, "industrial": .30, "rural": .52, "vila": .46}
## Letreiros de cada lado da cidade: [primeiro, quantos] em letreiros.png.
const LETREIROS := {"centro": [0, 14], "copacabana": [28, 12], "ipanema": [28, 12], "botafogo": [28, 12], "urca": [28, 12], "barra": [28, 12]}
const LETREIROS_NORTE := [14, 14]

## Receitas dos prédios: onde (peso por perfil), a partir de quantos pavimentos, a largura do módulo (m), a margem até a
## quina, a sequência da frente (sim: espelhada no eixo), as laterais e os fundos livres, o material e o desenho da parede,
## o coroamento e o que há no térreo quando não é comércio.
const PREDIOS := {
	# ---- modernismo comercial
	"com_fita": {"est": "modernista", "onde": {"centro": 3.0, "botafogo": .8, "ipanema": .2, "barra": .3}, "m": 3.1, "r": .16, "frente": ["jan_fita"], "lat": ["jan_fita"], "fundo": ["jan_correr", "jan_basculante"],
		"mat": [Mat.PASTILHA, Mat.GRANILITE, Mat.CONCRETO], "des": [Mat.PEITORIL, Mat.PEITORIL, Mat.LISA], "cor": "comercial", "esq": "aluminio", "terreo": "lojas"},
	"com_pele": {"est": "modernista", "onde": {"centro": 1.5, "barra": .4}, "min": 7, "m": 3.0, "r": .12, "frente": ["pele_vidro"], "lat": ["pele_vidro"], "fundo": ["jan_fita"],
		"mat": [Mat.GRANILITE, Mat.PEDRA], "des": [Mat.LISA], "cor": "comercial", "esq": "bronze", "acab": "painel", "terreo": "lojas"},
	"com_brise_v": {"est": "modernista", "onde": {"centro": 1.9, "ipanema": .4, "botafogo": .4, "barra": .3}, "min": 4, "m": 3.1, "r": .2, "frente": ["brise_vertical"], "lat": [], "fundo": ["jan_fita"],
		"mat": [Mat.PASTILHA, Mat.CONCRETO], "des": [Mat.LISA], "cor": "comercial", "esq": "aluminio", "acab": "brise", "terreo": "lojas"},
	"com_brise_h": {"est": "modernista", "onde": {"centro": 1.3, "ipanema": .9, "barra": .4}, "min": 4, "m": 3.1, "r": .25, "frente": ["brise_horizontal"], "lat": [], "fundo": ["jan_correr"],
		"mat": [Mat.PASTILHA, Mat.CONCRETO], "des": [Mat.LISA], "cor": "comercial", "esq": "aluminio", "acab": "brise", "terreo": "lojas"},
	"com_grelha": {"est": "modernista", "onde": {"centro": 2.2, "copacabana": .3, "botafogo": .6, "barra": .7}, "m": 2.9, "r": .12, "frente": ["grelha"], "lat": ["grelha"], "fundo": ["jan_basculante", "jan_correr"],
		"mat": [Mat.CONCRETO, Mat.GRANILITE], "des": [Mat.LISA], "cor": "comercial", "esq": "painel", "acab": "claro", "terreo": "lojas"},
	# ---- modernismo residencial
	"res_correr": {"est": "modernista", "onde": {"copacabana": 3.0, "botafogo": 2.0, "ipanema": .7, "zona_norte": 2.0, "suburbio": 2.0, "periferia": 1.0, "centro": .5, "barra": .3, "urca": 1.0}, "m": 2.7, "r": .35,
		"frente": [["jan_correr", "jan_correr", "jan_banheiro"], ["jan_correr"], ["jan_correr", "jan_correr"]], "sim": true, "lat": ["jan_correr", "jan_banheiro"], "fundo": ["jan_basculante", "jan_correr", "cobogo"],
		"mat": [Mat.PASTILHA, Mat.PASTILHA, Mat.REBOCO], "des": [Mat.LISA, Mat.PEITORIL], "cor": "pastilha", "esq": "aluminio", "terreo": "residencial"},
	"res_varanda": {"est": "modernista", "onde": {"copacabana": 3.0, "ipanema": 2.6, "botafogo": 1.8, "barra": 3.0, "urca": 1.0}, "m": 3.2, "r": .3,
		"frente": [["varanda", "jan_correr"], ["varanda"], ["varanda", "varanda", "jan_correr"], ["jan_correr", "varanda"]], "sim": true, "lat": ["jan_correr", "", "jan_banheiro"], "fundo": ["jan_basculante", "cobogo", "jan_correr"],
		"mat": [Mat.PASTILHA, Mat.REBOCO], "des": [Mat.LISA], "cor": "pastilha", "esq": "aluminio", "terreo": "residencial"},
	"res_grade": {"est": "modernista", "onde": {"copacabana": 1.4, "ipanema": .8, "zona_norte": 1.4, "suburbio": 1.2, "botafogo": .8, "urca": .8}, "m": 3.1, "r": .3,
		"frente": [["varanda_grade", "jan_veneziana"], ["jan_veneziana", "varanda_grade", "jan_veneziana"]], "sim": true, "lat": ["jan_correr", "", "jan_banheiro"], "fundo": ["jan_basculante", "jan_correr"],
		"mat": [Mat.REBOCO, Mat.PASTILHA], "des": [Mat.LISA], "cor": "pastilha", "esq": "clara", "terreo": "residencial"},
	"res_cobogo": {"est": "modernista", "onde": {"ipanema": 1.8, "copacabana": .7, "botafogo": .8, "zona_norte": 1.0, "suburbio": .8, "barra": .6}, "m": 2.7, "r": .3,
		"frente": [["cobogo", "jan_correr", "jan_correr"], ["jan_fita", "jan_fita", "cobogo"]], "sim": true, "lat": ["", "jan_correr"], "fundo": ["cobogo", "jan_basculante"],
		"mat": [Mat.PASTILHA, Mat.REBOCO], "des": [Mat.LISA], "cor": "clara", "esq": "aluminio", "acab": "claro", "terreo": "pilotis"},
	"res_fita": {"est": "modernista", "onde": {"ipanema": 2.6, "barra": 1.2, "copacabana": .4, "botafogo": .5}, "m": 3.1, "r": .2, "frente": [["jan_fita"], ["jan_fita", "jan_fita", "varanda"]], "sim": true,
		"lat": ["", "jan_correr", "jan_banheiro"], "fundo": ["jan_basculante", "cobogo"],
		"mat": [Mat.PASTILHA, Mat.REBOCO, Mat.CONCRETO], "des": [Mat.PEITORIL, Mat.LISA], "cor": "clara", "esq": "aluminio", "terreo": "pilotis"},
	# ---- déco
	"deco_vertical": {"est": "deco", "onde": {"centro": 2.4, "copacabana": 1.3, "botafogo": 1.0, "ipanema": .5, "urca": .6}, "min": 3, "m": 2.5, "r": .5, "frente": ["deco_vertical"], "lat": ["jan_basculante"], "fundo": ["jan_basculante", "jan_banheiro"],
		"mat": [Mat.GRANILITE, Mat.REBOCO], "des": [Mat.LISA, Mat.CANELURA], "cor": "deco", "esq": "ferro", "acab": "tom", "coroa": "deco", "terreo": "deco"},
	"deco_faixa": {"est": "deco", "onde": {"copacabana": 2.4, "centro": 1.2, "botafogo": 1.0, "ipanema": 1.0, "zona_norte": 1.0, "suburbio": 1.0, "urca": 1.0}, "m": 2.9, "r": .2,
		"frente": [["deco_faixa"], ["deco_faixa", "deco_faixa", "tijolo_vidro"]], "sim": true, "lat": ["jan_basculante", ""], "fundo": ["jan_basculante", "jan_banheiro"],
		"mat": [Mat.REBOCO, Mat.GRANILITE], "des": [Mat.LISA], "cor": "deco", "esq": "ferro", "acab": "tom", "coroa": "deco", "terreo": "deco"},
	"deco_bascula": {"est": "deco", "onde": {"centro": 1.0, "copacabana": .8, "zona_norte": 1.4, "suburbio": 1.4, "porto": 1.0}, "m": 2.5, "r": .45, "frente": [["jan_basculante", "jan_basculante", "tijolo_vidro"], ["jan_basculante"]], "sim": true,
		"lat": ["jan_basculante", ""], "fundo": ["jan_basculante", "jan_banheiro"], "mat": [Mat.REBOCO], "des": [Mat.FRISOS], "cor": "deco", "esq": "ferro", "acab": "tom", "coroa": "deco", "terreo": "deco"},
	# ---- eclético
	"ecletico": {"est": "classico", "onde": {"centro": 3.0, "copacabana": 1.0, "botafogo": 1.0, "ipanema": 1.0, "porto": 1.0, "zona_norte": 1.0, "suburbio": 1.0, "urca": 1.0}, "m": 2.4, "r": .55, "frente": [["jan_guilhotina"], ["porta_sacada", "jan_guilhotina", "jan_guilhotina"]], "sim": true,
		"nobre": "porta_sacada", "lat": ["jan_guilhotina", ""], "fundo": ["jan_guilhotina"], "mat": [Mat.REBOCO], "des": [Mat.LISA], "cor": "ecletica", "esq": "madeira", "acab": "claro", "base": [Mat.PEDRA, Mat.SULCOS], "coroa": "cornija", "terreo": "classico"},
	"sobrado_colonial": {"est": "classico", "onde": {"centro": 2.6, "botafogo": .5, "porto": 1.0, "zona_norte": .8, "suburbio": .8}, "max": 4, "m": 2.3, "r": .5, "frente": [["porta_sacada"], ["jan_colonial"]], "sim": true, "lat": ["jan_guilhotina", ""],
		"fundo": ["jan_colonial"], "mat": [Mat.REBOCO], "des": [Mat.LISA], "cor": "sobrado", "esq": "madeira", "acab": "claro", "coroa": "cornija", "terreo": "classico"},
	# ---- popular
	"predinho": {"est": "popular", "onde": {"zona_norte": 2.0, "suburbio": 2.0, "periferia": 2.0, "centro": 1.0, "copacabana": 1.0, "ipanema": 1.0, "botafogo": 1.0, "barra": 1.0, "porto": 1.0, "vila": 1.0, "urca": 1.0}, "m": 2.5, "r": .4,
		"frente": [["jan_correr", "jan_banheiro"], ["jan_basculante", "jan_correr"], ["jan_veneziana", "jan_banheiro", "jan_veneziana"], ["varanda_grade", "jan_correr"]], "sim": true, "lat": ["jan_basculante", ""], "fundo": ["jan_basculante", "jan_banheiro"],
		"mat": [Mat.REBOCO, Mat.REBOCO, Mat.AZULEJO], "des": [Mat.LISA, Mat.BARRADO, Mat.PEITORIL], "cor": "colorida", "esq": "clara", "terreo": "residencial"},
}

## Casas: a janela da frente (uma por casa), a porta, a parede e o pé dela.
const CASAS := {
	"casa_popular": {"jan": ["jan_veneziana", "jan_grade", "jan_popular", "jan_correr", "jan_basculante"], "lat": ["jan_basculante", "", "jan_banheiro"], "porta": ["porta_ferro", "porta_madeira", "porta_ferro"], "mat": [Mat.REBOCO], "des": [Mat.LISA, Mat.BARRADO, Mat.BARRADO],
		"cor": "colorida", "esq": "casa", "base": [Mat.LAJOTA, Mat.LISA]},
	"casa_moderna": {"jan": ["jan_fita", "jan_correr", "cobogo"], "lat": ["jan_correr", "", "jan_banheiro"], "porta": ["porta_madeira", "porta_vidro"], "mat": [Mat.REBOCO, Mat.REBOCO, Mat.PASTILHA], "des": [Mat.LISA], "cor": "clara", "esq": "aluminio", "base": [Mat.RUSTICA, Mat.LISA]},
	"casa_ecletica": {"jan": ["jan_guilhotina"], "lat": ["jan_guilhotina", ""], "porta": ["porta_madeira"], "mat": [Mat.REBOCO], "des": [Mat.LISA], "cor": "ecletica", "esq": "madeira", "acab": "claro", "base": [Mat.PEDRA, Mat.LISA], "friso": true},
	"casa_deco": {"jan": ["jan_basculante", "deco_faixa"], "lat": ["jan_basculante", ""], "porta": ["porta_ferro"], "mat": [Mat.REBOCO], "des": [Mat.FRISOS], "cor": "deco", "esq": "ferro", "acab": "tom", "base": [Mat.GRANILITE, Mat.LISA]},
	"casa_colonial": {"jan": ["jan_colonial"], "lat": ["jan_colonial", ""], "porta": ["porta_madeira"], "mat": [Mat.REBOCO], "des": [Mat.LISA, Mat.BARRADO], "cor": "caiada", "esq": "colonial", "acab": "colonial", "base": [Mat.REBOCO, Mat.BARRADO]},
}

## Cores (sRGB). Paredes por família; as listas vão de um tom a outro, e o ruído espacial escolhe perto de quem é vizinho.
const CORES := {
	"comercial": ["bdb6a6", "c9c2b2", "a9a69c", "b7b2a8", "9fa5a3", "cdc5b0", "b3a995", "8f9694", "c4bba8", "aaa08c"],
	"pastilha": ["ddd5c2", "d3cbb8", "c5cfcb", "d6c4a6", "bccac8", "dbccab", "b3c0bb", "e0d9c9", "cdb894", "c9c3b5", "a9bcc0", "d8c2ae"],
	"clara": ["e8e4d9", "ddd8cb", "e9e6de", "d3cec0", "dcd2be", "e4ddcc", "cfd3cf", "eae2d0"],
	"deco": ["d9c9a6", "cfb896", "d9bda3", "c7c4b0", "e0d5bc", "c9ab8c", "b9b7a4", "d6cbb4", "d2b7a2", "bfae92"],
	"ecletica": ["d8c39a", "cba57e", "c98f74", "b9b793", "d9ccae", "a9b3a4", "cf9f80", "dcd2ba", "b8a88a"],
	"sobrado": ["e0d6bd", "d7b26c", "b9654a", "8fa7a8", "d4c7a4", "c98a5e", "9fae90", "e3dccb", "7f98a6", "d39c78"],
	"colorida": ["e2d3a0", "d2ae84", "bfcaa6", "adc4c8", "d9b098", "d8caa8", "c1ae8c", "dfd7c1", "9fb8a0", "cf9b7c", "b9bd96", "dfc284", "c6a4a0", "a8b4c6"],
	"caiada": ["e9e4d6", "e6dcc4", "e2d2ae", "e8e6de", "dcd6c6"],
	"favela": ["b9c8b4", "8fb4b8", "d8b87c", "cb8a6c", "aebd84", "d8d0ba", "82a2b4", "cd9f96", "c9c6b6"],
	"industrial": ["bdb39c", "a89a80", "b7b2a4", "9aa09a", "c8bfa8", "a39c90"],
	"metalica": ["9aa3a0", "8a9aa0", "a8a698", "7f9086", "b0aa9c"],
}
const ESQUADRIAS := {
	"aluminio": ["a9abaa", "b9bbb8", "8f9291", "c3c4c0"], "bronze": ["4a3b2c", "5a4632", "38332c"], "ferro": ["3a4240", "4a4c48", "2f3a3c", "5b5e58", "37463e"], "clara": ["d9d6ca", "cfcdc4", "b4b8b4", "8a9a90"],
	"madeira": ["34523f", "5b3c28", "2f4a5c", "6b4a32", "7a2f26", "e0dccf"], "casa": ["d6d2c4", "5f7a68", "3f6178", "7b5436", "8c8f8a", "a34a38", "4c4c48"], "colonial": ["2f5f86", "2f6a4a", "7a4a2c", "35525e", "86382c"],
	"painel": ["5f7a80", "7a6a58", "40565e", "8f8468", "6d7f70", "8a5a42"]}
const ACABAMENTOS := {"claro": ["e4decd", "d9d3c2", "e8e4d8"], "brise": ["c9c6ba", "8fa3a0", "b9a98a", "d6d2c6", "7c8c8e"], "painel": ["3f4a4c", "5b5a54", "6a5a48", "45585c"], "neutro": ["cfcabb", "bdb8aa", "d8d3c5", "aba798"]}
const TELHAS := ["a8623f", "b06a46", "95553a", "9a6248", "b4744e", "85503a"]
const LAJES := ["8d8980", "9a958a", "7e7b73", "a39e92", "87857f"]
const FIBROS := ["8c8c86", "7d7d78", "9a9890", "85807a"]
const PLACAS := ["8e2f26", "24465e", "d8b04a", "2f5a44", "e0dac8", "b5502e", "33312e", "7a2f4a", "c8c2b0", "3f6f86"]
const PORTAS := ["6b4630", "4f3524", "3e5a48", "7a7d7a", "35566a", "8a3b2c", "9a9688"]
const PEDRAS := ["8f8878", "a39a88", "7b766c", "b0a591", "6f665c"]
const BASES := ["7c7568", "8f8574", "6a5e52", "9b9282", "5f6462"]
const TIJOLO := "a8603f"
const MACICO := "8f4a34"
