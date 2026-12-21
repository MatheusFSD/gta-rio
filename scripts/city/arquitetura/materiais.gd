extends RefCounted
## Materiais da arquitetura (Etapa 3). Um atlas de 16 camadas que ladrilham, reaproveitado por todas as edificações: a
## textura guarda só a razão entre a cor do ponto e a cor média; a cor vem da paleta de cada edificação (8 cores). Uma
## camada cobre sempre os mesmos metros (ESCALA; U = x / largura_real), em qualquer fachada.
enum { REBOCO, CONCRETO, TIJOLO, MACICO, PASTILHA, PEDRA, TELHA, FIBRO, MADEIRA, METAL, LAJE, AZULEJO, RUSTICA, GRANILITE, LAJOTA, LISO }
## m por repetição de cada camada (a mesma tabela está em shaders/arq_comum.gdshaderinc).
const ESCALA := [3.0, 2.4, 1.6, 1.2, .8, 2.4, 1.6, 1.77, 1.2, 1.5, 4.0, 1.2, 1.6, 1.5, 1.6, 3.0]
## As 8 cores da edificação: parede (a = estado de conservação), embasamento, acabamento (molduras, lajes, brises),
## esquadria, telhado ou laje, letreiro e toldo, porta, e uma extra (estrutura aparente, coroamento).
enum { PAREDE, BASE, ACAB, ESQ, COBERTURA, PLACA, PORTA, EXTRA }
## O que a parede tem de desenho próprio, além da textura: peitoril de outra cor, estrutura de concreto aparente, rústica
## em fiadas, caneluras, pintura pela metade, frisos por andar, barrado até 1,1 m.
enum { LISA, PEITORIL, ESTRUTURA, SULCOS, CANELURA, PINTURA, FRISOS, BARRADO }
## Trios de cores de um módulo de fachada: [esquadria, acabamento].
enum { T_NORMAL, T_LOJA, T_PORTA, T_CLARO }
const TRIO := [[ESQ, ACAB], [ESQ, PLACA], [PORTA, ACAB], [ESQ, PAREDE]]
const DIR := "res://assets/arquitetura/atlases/"

## Código de uma superfície: material + cor da paleta + desenho.
static func cod(mat: int, slot := PAREDE, desenho := LISA) -> int:
	return mat + slot * 16 + desenho * 128

static func _imagem(nome: String) -> Image:
	return Image.load_from_file(ProjectSettings.globalize_path(DIR + nome))

## Um atlas de quadros px x px em camadas (com mipmaps: nada vaza de um quadro para o outro). São imagens, e não a textura
## pronta, para o bake valer também sem placa de vídeo (--headless); lod.gd monta a Texture2DArray ao carregar.
static func camadas(nome: String, colunas: int, n: int, px := 256) -> Array[Image]:
	var img := _imagem(nome)
	img.convert(Image.FORMAT_RGBA8)
	var lista: Array[Image] = []
	for i in n:
		var q := img.get_region(Rect2i(i % colunas * px, i / colunas * px, px, px))
		q.generate_mipmaps()
		lista.append(q)
	return lista

static func textura(nome: String) -> ImageTexture:
	var img := _imagem(nome)
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## A média RGBA de cada camada (o último mipmap): a cor da fachada vista de muito longe (LOD 2) e a área de aberturas.
static func medias(lista: Array[Image]) -> Array[Color]:
	var out: Array[Color] = []
	for img in lista:
		var o := img.get_mipmap_offset(img.get_mipmap_count())
		var d := img.get_data()
		out.append(Color8(d[o], d[o + 1], d[o + 2], d[o + 3]))
	return out
