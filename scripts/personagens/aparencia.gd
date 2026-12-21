class_name Aparencia
extends RefCounted
## A aparência de uma pessoa da cidade: pele, cabelo, barba e roupa de rua, tudo sorteado. Um modelo só (hero.glb) e
## duas imagens sem cor (personagem_detalhe.png = luz e sombra; personagem_regioes.png = a que parte do corpo cada
## pixel pertence): o shader personagem.gdshader pinta cada região com uma cor.
## A roupa é a do Rio dos anos 70: camisa de cor forte ou clara, muita manga curta, jeans, calça de tergal, bermuda na rua.
##
##   var ap := Aparencia.sortear(rng)     # pessoa nova
##   Aparencia.pintar(material, ap)       # muda as cores de um material já criado

const SHADER := preload("res://shaders/personagem.gdshader")
const TEXTURA_DETALHE := preload("res://assets/personagens/personagem_detalhe.png")
const TEXTURA_REGIOES := preload("res://assets/personagens/personagem_regioes.png")

## Ordem dos índices no mapa de regiões (canal R = índice * 16). Não reordenar: a imagem depende dela.
const REGIOES := ["pele", "cabelo", "camisa", "calca", "cinto", "sapato", "faixas", "metal",
	"barba", "queixo", "bigode", "gola"]
const PARTES_DO_ESTILO := {
	"sem": [],
	"bigode": ["bigode"],
	"cavanhaque": ["bigode", "queixo"],
	"cheia": ["bigode", "queixo", "barba"],
}

const PELES := [Color("f1c9a5"), Color("e0ac84"), Color("c68863"), Color("a86a48"), Color("8a5236"), Color("6b3e28"), Color("4f2d1d")]
const CABELOS := [Color("c9a063"), Color("a8743f"), Color("7a5230"), Color("5a3a22"), Color("3a2618"), Color("2a1c14"), Color("1f1611"),
	Color("141110")]
const CABELO_GRISALHO := Color("8a8580")
const CAMISAS := [Color("f0ece0"), Color("e3d6b4"), Color("c98a2b"), Color("b8502a"), Color("8c2f2a"), Color("6b7f3a"), Color("3f6b5a"),
	Color("7fa8c4"), Color("3d5f8c"), Color("6e4a35"), Color("d9b8a0"), Color("5a3d5c"), Color("2f3338"), Color("d8c25a")]
const CALCAS := [Color("3a4f73"), Color("4c6690"), Color("6b86a8"), Color("5b4632"), Color("8a7a5c"), Color("c2b490"), Color("2b2d33"),
	Color("6a3b2a"), Color("50563a"), Color("d8d2c2")]
const SAPATOS := [Color("3b2417"), Color("5c3a22"), Color("1c1a19"), Color("e8e4d8"), Color("7a4a2a")]
const CINTOS := [Color("2a1a12"), Color("4a2f1c"), Color("191817"), Color("7b5a34")]
const FIVELAS := [Color("b89a4a"), Color("a3a4a2")]

const ESTILOS_BARBA := {"sem": 0.45, "bigode": 0.27, "cavanhaque": 0.1, "cheia": 0.18}
const CHANCE_GRISALHO := 0.12
const CHANCE_MANGA_CURTA := 0.72
const CHANCE_BERMUDA := 0.16
## Até onde o pano vai, na pose de repouso (m): a manga pela distância ao meio do corpo, a calça pela altura.
const MANGA_CURTA := Vector2(.33, .39)
const MANGA_LONGA := 9.0
const BERMUDA := Vector2(.50, .60)


static func _escolher(lista: Array, rng: RandomNumberGenerator) -> Color:
	return lista[rng.randi_range(0, lista.size() - 1)]


static func sortear_peso(rng: RandomNumberGenerator, pesos: Dictionary) -> String:
	var total := 0.0
	for e in pesos: total += pesos[e]
	var sorteio := rng.randf() * total
	for e in pesos:
		sorteio -= pesos[e]
		if sorteio < 0.0: return e
	return pesos.keys()[-1]


## A barba do estilo pedido, na cor do cabelo.
static func pintar_barba(ap: Dictionary, estilo: String) -> void:
	ap["estilo_barba"] = estilo
	for parte in ["barba", "queixo", "bigode"]:
		ap[parte] = ap["cabelo"] if (PARTES_DO_ESTILO[estilo] as Array).has(parte) else ap["pele"]


static func sortear(rng: RandomNumberGenerator) -> Dictionary:
	var ap := {}
	ap["pele"] = _escolher(PELES, rng)
	ap["cabelo"] = CABELO_GRISALHO if rng.randf() < CHANCE_GRISALHO else _escolher(CABELOS, rng)
	# O pano nunca sai todo igual: um pouco mais claro ou escuro, como roupa lavada.
	ap["camisa"] = _escolher(CAMISAS, rng).lightened(rng.randf_range(0.0, .12)).darkened(rng.randf_range(0.0, .12))
	ap["calca"] = _escolher(CALCAS, rng).lightened(rng.randf_range(0.0, .1))
	ap["gola"] = (ap["camisa"] as Color).darkened(.16) if rng.randf() < .75 else Color("ece7da")
	ap["faixas"] = ap["calca"]
	ap["cinto"] = _escolher(CINTOS, rng)
	ap["sapato"] = _escolher(SAPATOS, rng)
	ap["metal"] = _escolher(FIVELAS, rng)
	ap["manga"] = rng.randf_range(MANGA_CURTA.x, MANGA_CURTA.y) if rng.randf() < CHANCE_MANGA_CURTA else MANGA_LONGA
	ap["barra"] = rng.randf_range(BERMUDA.x, BERMUDA.y) if rng.randf() < CHANCE_BERMUDA else -1.0
	pintar_barba(ap, sortear_peso(rng, ESTILOS_BARBA))
	return ap


static func criar_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("textura_detalhe", TEXTURA_DETALHE)
	m.set_shader_parameter("textura_regioes", TEXTURA_REGIOES)
	m.set_shader_parameter("aspereza_tecido", 0.9)
	return m


static func pintar(mat: ShaderMaterial, ap: Dictionary) -> void:
	for r in REGIOES:
		mat.set_shader_parameter("cor_" + r, ap.get(r, ap["pele"]))
	mat.set_shader_parameter("manga", float(ap.get("manga", MANGA_LONGA)))
	mat.set_shader_parameter("barra", float(ap.get("barra", -1.0)))


## Põe o material em todas as malhas com esqueleto do modelo (o corpo). As armas ficam como estão.
static func aplicar(modelo: Node, mat: ShaderMaterial) -> void:
	for no in modelo.find_children("*", "MeshInstance3D", true, false):
		var mi := no as MeshInstance3D
		if mi.mesh == null or mi.skin == null: continue
		for s in mi.mesh.get_surface_count(): mi.set_surface_override_material(s, mat)
