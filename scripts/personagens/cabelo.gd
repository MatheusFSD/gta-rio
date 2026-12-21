class_name Cabelo
extends RefCounted
## Os cortes de cabelo no modelo 3D (Pessoa.corte). Vieram do "Fall Guys Round 6", onde as malhas são
## modeladas por tools/blender/cabelos/modelar_cabelos.py, no espaço de repouso do modelo.
##
## O cabelo não é um nó: BodyParts soma a malha dele à da cabeça, presa ao osso da cabeça. Assim não há
## desenho a mais por pessoa, e o cabelo cai com o corpo mole, vai junto com a cabeça arrancada e fica no
## pedaço de cima do corte ao meio sem ninguém cuidar disso.
##
## Careca e raspado não têm malha: é só o couro cabeludo, pintado no shader (COURO).
const ARQUIVO := "res://assets/personagens/cabelos.glb"
## Marca do cabelo no CUSTOM0 (o shader reconhece por repouso.y): x = claro/escuro, z = elástico do coque.
const MARCA := 10.0
## Quanto do couro cabeludo pintado aparece como cabelo: [no alto, dos lados e atrás]. Sem o corte aqui: 1.
const COURO := {"careca": [0.0, 0.0], "raspado": [.62, .62], "moicano": [.3, .3]}
const COROA_GRISALHA := .85   # o careca grisalho ainda tem cabelo dos lados

static var malhas: Dictionary = {}


static func pintar(mat: ShaderMaterial, corte: String, ap: Dictionary) -> void:
	var couro: Array = (COURO.get(corte, [1.0, 1.0]) as Array).duplicate()
	if corte == "careca" and (ap.get("cabelo", Color.BLACK) as Color).is_equal_approx(Aparencia.CABELO_GRISALHO):
		couro[1] = COROA_GRISALHA
	mat.set_shader_parameter("couro_alto", couro[0])
	mat.set_shader_parameter("couro_lados", couro[1])


static func malha(corte: String) -> Array:
	## Os arrays da malha do corte, ou [] se ele não tem malha. Lidos do arquivo uma vez só.
	if malhas.is_empty():
		var cena: Node = (load(ARQUIVO) as PackedScene).instantiate()
		for no in cena.find_children("*", "MeshInstance3D", true, false):
			malhas[String(no.name)] = (no as MeshInstance3D).mesh.surface_get_arrays(0)
		cena.free()
	return malhas.get(corte, [])


static func somar(cabeca: Array, ids: PackedInt32Array, indices: PackedInt32Array, corte: String, osso: int) -> Dictionary:
	## Junta os vértices da cabeça (ids, com os triângulos em indices) e o cabelo numa superfície só.
	## Devolve {mesh, arrays, indices}: a malha, e o cabelo sozinho no formato de BodyParts.triangles.
	var fios := malha(corte)
	if fios.is_empty():
		return {}
	var n := (fios[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var por_vertice := int((cabeca[Mesh.ARRAY_BONES] as PackedInt32Array).size() / (cabeca[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	var cores: PackedColorArray = fios[Mesh.ARRAY_COLOR]
	var marca := PackedFloat32Array()
	var ossos := PackedInt32Array()
	var pesos := PackedFloat32Array()
	ossos.resize(n * por_vertice)
	pesos.resize(n * por_vertice)
	for i in n:
		marca.append_array([cores[i].r * 2.0, MARCA, cores[i].g])
		ossos[i * por_vertice] = osso
		pesos[i * por_vertice] = 1.0
	var cabelo := []
	cabelo.resize(Mesh.ARRAY_MAX)
	for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		cabelo[a] = fios[a]
	cabelo[Mesh.ARRAY_CUSTOM0] = marca
	cabelo[Mesh.ARRAY_BONES] = ossos
	cabelo[Mesh.ARRAY_WEIGHTS] = pesos

	# A cabeça, só com os vértices dela (a malha do corpo guarda os de todo mundo em cada parte).
	var novo := {}
	var v := PackedVector3Array()
	var nor := PackedVector3Array()
	var uv := PackedVector2Array()
	var rep := PackedFloat32Array()
	var os := PackedInt32Array()
	var pe := PackedFloat32Array()
	for id in ids:
		novo[id] = v.size()
		v.append(cabeca[Mesh.ARRAY_VERTEX][id])
		nor.append(cabeca[Mesh.ARRAY_NORMAL][id])
		uv.append(cabeca[Mesh.ARRAY_TEX_UV][id])
		rep.append_array((cabeca[Mesh.ARRAY_CUSTOM0] as PackedFloat32Array).slice(id * 3, id * 3 + 3))
		os.append_array((cabeca[Mesh.ARRAY_BONES] as PackedInt32Array).slice(id * por_vertice, (id + 1) * por_vertice))
		pe.append_array((cabeca[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array).slice(id * por_vertice, (id + 1) * por_vertice))
	var base := v.size()
	v.append_array(cabelo[Mesh.ARRAY_VERTEX])
	nor.append_array(cabelo[Mesh.ARRAY_NORMAL])
	uv.append_array(cabelo[Mesh.ARRAY_TEX_UV])
	rep.append_array(marca)
	os.append_array(ossos)
	pe.append_array(pesos)
	var todos := PackedInt32Array()
	for id in indices:
		todos.append(novo[id])
	for id in (fios[Mesh.ARRAY_INDEX] as PackedInt32Array):
		todos.append(base + id)
	var junto := []
	junto.resize(Mesh.ARRAY_MAX)
	junto[Mesh.ARRAY_VERTEX] = v
	junto[Mesh.ARRAY_NORMAL] = nor
	junto[Mesh.ARRAY_TEX_UV] = uv
	junto[Mesh.ARRAY_CUSTOM0] = rep
	junto[Mesh.ARRAY_BONES] = os
	junto[Mesh.ARRAY_WEIGHTS] = pe
	junto[Mesh.ARRAY_INDEX] = todos
	var formato: int = Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if por_vertice == 8:
		formato |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, junto, [], {}, formato)
	return {"mesh": mesh, "arrays": cabelo, "indices": fios[Mesh.ARRAY_INDEX]}
