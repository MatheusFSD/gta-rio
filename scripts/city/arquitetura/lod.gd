extends Node3D
## Os níveis de detalhe da arquitetura. A distância de cada peça sai do tamanho dela na tela:
##   perspectiva  p = (H · R) / (2 · d · tan(FOV/2))      ortográfica  p = (H · R) / altura_visível
## com H a medida que conta (o relevo da peça na parede, ou o porte dela no telhado), R a resolução vertical e p o mínimo
## de pixels que ainda se percebe. LOD 0: os componentes 3D; LOD 1: a casca com as fachadas desenhadas; LOD 2: um quad por
## face, na cor média. As distâncias são gravadas para FOV 62 e 1080 linhas; se a câmera muda, tudo é reescalado aqui. A
## histerese é a margem de visibility_range (um pedaço não fica trocando de nível na divisa).
const Casca = preload("res://scripts/city/arquitetura/casca.gd")
const REF_FOV := 62.0
const REF_R := 1080.0
const PX_RELEVO := 2.2       # px do relevo
const PX_PECA := 7.0         # px da peça solta
const DEGRAUS := [40.0, 60.0, 90.0, 130.0, 170.0]    # m: distâncias possíveis (um material para cada)
const LONGE := 640.0         # m: da casca para o LOD 2 (janela de 1,3 m com menos de 2 px)
const M_DIAG := 45.3         # meia diagonal de uma célula de MultiMesh de 64 m

@export var materiais: Array[ShaderMaterial] = []     # todos os que leem "ocultos"
@export var por_dist: Array[ShaderMaterial] = []      # os que têm "some" (m)
@export var quadros: Array[Image] = []                # os módulos de fachada, camada a camada
@export var superficies: Array[Image] = []            # os 16 materiais
var fator := 1.0
var espera := 0.0

static func distancia(tamanho: float, px: float) -> float:
	var d := tamanho * REF_R / (2.0 * px * tan(deg_to_rad(REF_FOV * .5)))
	var best: float = DEGRAUS[0]
	for q in DEGRAUS:
		if absf(q - d) < absf(best - d): best = q
	return best

func _ready() -> void:
	var a := Texture2DArray.new()
	a.create_from_images(quadros)
	var b := Texture2DArray.new()
	b.create_from_images(superficies)
	for m in materiais:
		m.set_shader_parameter("modulos", a)     # (só a casca usa)
		m.set_shader_parameter("materiais", b)
	quadros = []
	superficies = []

func definir_ocultos(t: Texture2D) -> void:
	for m in materiais: m.set_shader_parameter("ocultos", t)

func _process(dt: float) -> void:
	espera -= dt
	if espera > 0.0: return
	espera = .3
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var r := float(get_viewport().get_visible_rect().size.y)
	var k := r / REF_R
	if cam.projection == Camera3D.PROJECTION_PERSPECTIVE: k *= tan(deg_to_rad(REF_FOV * .5)) / tan(deg_to_rad(cam.fov * .5))
	else: k *= tan(deg_to_rad(REF_FOV * .5)) * 2.0 * maxf(cam.global_position.y, 1.0) / maxf(cam.size, 1.0)
	k = clampf(k, .55, 2.2)
	if absf(k / fator - 1.0) < .12: return
	fator = k
	for m in por_dist: m.set_shader_parameter("some", float(m.get_meta("some")) * k)
	for no in get_children():
		var g := no as GeometryInstance3D
		if g == null or not g.has_meta("d"): continue
		var d := float(g.get_meta("d"))
		if g.has_meta("longe"): g.visibility_range_begin = d * k
		elif g is MultiMeshInstance3D: g.visibility_range_end = d * k + M_DIAG
		else: g.visibility_range_end = d * k

# ============================================================================================ montagem (no bake)
## Os nós: C_x_z (casca), L_x_z (longe), M_x_z_tipo (componentes) e os marcos.
func montar(casca, mods, esp, mats: Dictionary) -> void:
	name = "Visual"
	for k: Vector2i in casca.pedacos:
		var P = casca.pedacos[k]
		if P.i.size() > 0:
			var mi := _no("C_%d_%d" % [k.x, k.y], Casca.malha(P), mats.casca)
			mi.visibility_range_end = LONGE
			mi.visibility_range_end_margin = 45.0
			mi.set_meta("d", LONGE)
		if P.li.size() > 0:
			var ml := _no("L_%d_%d" % [k.x, k.y], Casca.malha_longe(P), mats.longe)
			ml.visibility_range_begin = LONGE
			ml.visibility_range_begin_margin = 45.0
			ml.set_meta("d", LONGE)
			ml.set_meta("longe", true)
	for k: Vector3i in casca.instancias:
		var buf: PackedFloat32Array = casca.instancias[k]
		var nome: String = mods.tab[k.z].nome
		var solta: bool = mods.tab[k.z].classe == "solta"
		var d := 90.0
		if nome == "letreiro": d = 270.0      # o shader corta os das lojas antes; os das empenas vão mais longe
		elif nome in ["marquise", "coroa_deco", "caixa_dagua_torre", "torre_resfriamento", "lanternim"]: d = 170.0
		elif nome in ["antena", "vergalhoes", "pinha"]: d = 60.0
		elif nome in ["cano", "friso"]: d = 40.0
		elif solta: d = distancia(float(mods.h(k.z)), PX_PECA)
		else: d = distancia(mods.prof[k.z], PX_RELEVO)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mods.malhas[k.z]
		mm.instance_count = buf.size() / 16
		mm.buffer = buf
		var no := MultiMeshInstance3D.new()
		no.name = "M_%d_%d_%s" % [k.x, k.y, nome]
		no.multimesh = mm
		no.material_override = mats.letreiro if nome == "letreiro" else mats[("telhado_%d" if _no_telhado(nome) else "modulo_%d") % int(d)]
		no.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mods.prof[k.z] > .6 or solta and mods.h(k.z) > 1.0 and nome != "antena" and nome != "letreiro" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		no.visibility_range_end = d + M_DIAG
		no.visibility_range_end_margin = 6.0
		no.set_meta("d", d)
		add_child(no)
		no.owner = self
	for m in esp.marcos:
		var mi := _no("Marco_%s_%d" % [m.nome, m.id], esp.malhas[m.nome], mats["marco_%d" % m.id])
		mi.transform = m.onde

static func _no_telhado(nome: String) -> bool:
	return nome in ["caixa_dagua", "caixa_dagua_torre", "antena", "chamine", "exaustor", "torre_resfriamento", "vergalhoes", "lanternim", "pinha"]

func _no(nome: String, malha: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nome
	mi.mesh = malha
	mi.material_override = mat
	add_child(mi)
	mi.owner = self
	return mi
