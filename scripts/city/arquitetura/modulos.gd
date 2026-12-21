extends RefCounted
## A biblioteca de componentes feita no Blender (art/blender/arquitetura_modulos.py): a tabela, as malhas (LOD 0) e os
## quadros do atlas (LOD 1), que são a vista de frente dessas mesmas malhas.
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const DIR := "res://assets/arquitetura/"
const VAZIO := 255

var tab: Array = []          # {nome, w, h, estica, classe, quadro, tris}
var idx := {}                # nome -> índice
var malhas: Array[ArrayMesh] = []
var prof := PackedFloat32Array()     # m que o módulo avança da parede
var quadros: Array[Image] = []
var media: Array[Color] = []
var abertura := PackedFloat32Array() # fração do módulo que é vão (vidro, folha, porta)

func carregar() -> void:
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "modulos/modulos.json"))
	tab = j.modulos
	for i in tab.size(): idx[tab[i].nome] = i
	var por := glb(DIR + "modulos/modulos.glb")
	var n := 0
	for m in tab:
		var malha := _pesos_em_uv2(por[m.nome])
		malhas.append(malha)
		prof.append(malha.get_aabb().end.z)
		if int(m.quadro) >= 0: n += 1
	quadros = Mat.camadas("modulos.png", int(j.colunas), n)
	media = Mat.medias(quadros)
	for c in media: abertura.append(clampf((c.r + c.g) * 1.12, 0.0, 1.0))
	abertura[idx["portao_industrial"]] = .12     # folha de chapa fechada: conta como parede; o vão é só o visor

## Com MultiMesh de custom data e sem cor por instância, o Compatibility zera COLOR: a parte (0 escuro, 1 vidro, 2 esquadria,
## 3 acabamento) e a oclusão vão em UV2.
static func _pesos_em_uv2(de: ArrayMesh) -> ArrayMesh:
	var arr := de.surface_get_arrays(0)
	var uv2 := PackedVector2Array()
	for c: Color in arr[Mesh.ARRAY_COLOR]: uv2.append(Vector2(1.0 if c.r > .5 else (2.0 if c.g > .5 else (3.0 if c.b > .5 else 0.0)), c.a))
	arr[Mesh.ARRAY_COLOR] = null
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func w(i: int) -> float: return float(tab[i].w)
func h(i: int) -> float: return float(tab[i].h)
func estica(i: int) -> bool: return bool(tab[i].estica)

## Lê um GLB sem passar pela importação do editor: {nome do objeto: ArrayMesh sem tangentes}.
static func glb(caminho: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var out := {}
	if doc.append_from_file(ProjectSettings.globalize_path(caminho), st) != OK:
		push_error("arquitetura: não li " + caminho)
		return out
	var cena := doc.generate_scene(st)
	for no in cena.find_children("*", "MeshInstance3D", true, false):
		var de: Mesh = (no as MeshInstance3D).mesh
		var arr := de.surface_get_arrays(0)
		arr[Mesh.ARRAY_TANGENT] = null
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out[String(no.name)] = m
	cena.free()
	return out
