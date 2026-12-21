extends RefCounted
## A arquitetura da cidade (Etapa 3) de ponta a ponta, e o cache dela. É uma camada sobre a volumetria (Etapa 2): lê os
## volumes prontos (edificacoes_vol.dat) e devolve só o que se vê; a colisão, a navegação, a visão e os tiros continuam
## sendo os dos volumes, que não mudam.
##   gramatica.gd (estilo, receita, cores) -> fachadas.gd (grades, células, térreo, coroamento) + coberturas.gd +
##   especiais.gd (marcos e lugares) -> casca.gd (malhas, grade, instâncias) -> lod.gd (a cena)
##   -> assets/mapa_v3/arquitetura.scn, arquitetura.dat e arquitetura.json (estilo, receita e cores por edificação)
## Muda-se uma receita ou uma cor: subir VERSAO e só isto é refeito; a infraestrutura e os volumes ficam como estão. Os
## componentes e os marcos vêm do Blender (art/blender), e os materiais, de art/texturas (assets/arquitetura).
const Volumetria = preload("res://scripts/city/volumetria/volumetria.gd")
const Campos = preload("res://scripts/city/volumetria/campos.gd")
const GeradorVol = preload("res://scripts/city/volumetria/gerador.gd")
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const Modulos = preload("res://scripts/city/arquitetura/modulos.gd")
const Casca = preload("res://scripts/city/arquitetura/casca.gd")
const Gramatica = preload("res://scripts/city/arquitetura/gramatica.gd")
const Fachadas = preload("res://scripts/city/arquitetura/fachadas.gd")
const Coberturas = preload("res://scripts/city/arquitetura/coberturas.gd")
const Especiais = preload("res://scripts/city/arquitetura/especiais.gd")
const Lod = preload("res://scripts/city/arquitetura/lod.gd")
const Validacao = preload("res://scripts/city/arquitetura/validacao.gd")
const VERSAO := 1
const CENA := Volumetria.DIR + "arquitetura.scn"
const DADOS := Volumetria.DIR + "arquitetura.dat"
const META := Volumetria.DIR + "arquitetura.json"

## Para o jogo: {versao, volumetria, base, cena}. Refaz se a versão dela, a da volumetria ou a do mapa mudou.
static func dados(vol: Dictionary) -> Dictionary:
	if FileAccess.file_exists(DADOS) and ResourceLoader.exists(CENA):
		var f := FileAccess.open(DADOS, FileAccess.READ)
		var D: Variant = f.get_var()
		f.close()
		if D is Dictionary and int(D.get("versao", 0)) == VERSAO and int(D.get("volumetria", 0)) == int(vol.versao) and int(D.get("base", 0)) == int(vol.base): return D
	return assar(vol).dados

## Projeta e monta as edificações de `lista` (índices; vazia = todas). Devolve os objetos da montagem.
static func construir(edifs: Array, partes: Array, ctx: Dictionary, lista: Array = []) -> Dictionary:
	var mods = Modulos.new()
	mods.carregar()
	var casca = Casca.new()
	var gram = Gramatica.new(Campos.new(ctx, GeradorVol.SEMENTE))
	var fach = Fachadas.new(casca, mods, partes, ctx)
	var cob = Coberturas.new(casca, mods)
	var esp = Especiais.new(casca, mods, fach)
	var projetos := {}
	var alcance := {}         # id -> [primeira célula, fim, maior altura da casca]
	for i in (lista if not lista.is_empty() else range(edifs.size())):
		var e: Dictionary = edifs[i]
		if not e.has("t"): e["t"] = Vector2(e.frente.y, -e.frente.x) * -1.0      # frente = -normal(t)
		casca.comecar(e)
		var g0: int = casca.grade.size()
		var v0: int = casca.P.v.size()
		var R: Dictionary = gram.projetar(e)
		if not esp.vestir(e, R):
			for k in e.vols.size():
				var faces: Array = fach.vestir(e, R, k)
				if not faces.is_empty(): cob.cobrir(e, R, k, faces)
		projetos[e.id] = R
		var topo := -INF
		for k in range(v0, casca.P.v.size()): topo = maxf(topo, casca.P.v[k].y)
		alcance[e.id] = [g0, casca.grade.size(), topo - float(e.pos.y)]
	return {"mods": mods, "casca": casca, "gram": gram, "fach": fach, "cob": cob, "esp": esp, "projetos": projetos, "alcance": alcance, "edifs": edifs, "partes": partes, "ctx": ctx}

static func assar(vol: Dictionary) -> Dictionary:
	var tempos := {}
	var t := Time.get_ticks_msec()
	var C := construir(Volumetria.edificacoes(), vol.partes, Volumetria.contexto())
	tempos["projetar"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	var mats := materiais(C)
	var raiz = Lod.new()
	raiz.montar(C.casca, C.mods, C.esp, mats)
	for k in mats:
		var m: ShaderMaterial = mats[k]
		raiz.materiais.append(m)
		if m.has_meta("some"): raiz.por_dist.append(m)
	raiz.quadros = C.mods.quadros
	raiz.superficies = Mat.camadas("materiais.png", 4, 16)
	var cena := PackedScene.new()
	cena.pack(raiz)
	var erro := ResourceSaver.save(cena, CENA, ResourceSaver.FLAG_COMPRESS)
	if erro != OK: push_error("arquitetura: falha ao salvar a cena (%d)" % erro)
	tempos["cena"] = Time.get_ticks_msec() - t
	C["nos"] = raiz.get_child_count()
	raiz.free()
	var D := {"versao": VERSAO, "volumetria": int(vol.versao), "base": int(vol.base), "cena": CENA}
	var f := FileAccess.open(DADOS, FileAccess.WRITE)
	f.store_var(D)
	f.close()
	_metadados(C)
	t = Time.get_ticks_msec()
	var rel: Dictionary = Validacao.conferir(C)
	tempos["validar"] = Time.get_ticks_msec() - t
	return {"dados": D, "relatorio": rel, "tempos": tempos, "construcao": C}

static func materiais(C: Dictionary) -> Dictionary:
	var pal := _paleta(C)
	var ruido := Mat.textura("ruido.png")
	var out := {}
	var novo := func(nome: String, shader: String) -> ShaderMaterial:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % shader)
		if shader != "arq_longe":
			m.set_shader_parameter("paleta", pal)
			m.set_shader_parameter("ruido", ruido)
		out[nome] = m
		return m
	var c: ShaderMaterial = novo.call("casca", "arq_casca")
	c.set_shader_parameter("grade", ImageTexture.create_from_image(C.casca.imagem_grade()))
	c.set_shader_parameter("grade_larg", Casca.GRADE_L)
	var tab := PackedVector4Array()
	for m in C.mods.tab: tab.append(Vector4(m.w, 1.0 if m.estica else 0.0, m.h, 0.0))
	tab.resize(64)
	c.set_shader_parameter("tabela", tab)
	novo.call("longe", "arq_longe")
	for d in Lod.DEGRAUS:
		for tipo in ["modulo", "telhado"]:
			var m: ShaderMaterial = novo.call("%s_%d" % [tipo, int(d)], "arq_modulo")
			m.set_shader_parameter("some", d)
			m.set_shader_parameter("encolhe", 1.0 if tipo == "modulo" else 0.0)
			m.set_meta("some", d)
	var l: ShaderMaterial = novo.call("letreiro", "arq_letreiro")
	l.set_shader_parameter("letras", Mat.textura("letreiros.png"))
	l.set_shader_parameter("some", 90.0)
	l.set_meta("some", 90.0)
	for q in C.esp.marcos:
		var m: ShaderMaterial = novo.call("marco_%d" % q.id, "arq_marco")
		m.set_shader_parameter("id", q.id)
	return out

## 8 texels por edificação, 64 edificações por linha.
static func _paleta(C: Dictionary) -> ImageTexture:
	var img := Image.create(512, C.edifs.size() / 64 + 1, false, Image.FORMAT_RGBA8)
	for id in C.projetos:
		var cs: Array = C.projetos[id].cores
		for k in 8: img.set_pixel(int(id) % 64 * 8 + k, int(id) / 64, cs[k])
	return ImageTexture.create_from_image(img)

static func _metadados(C: Dictionary) -> void:
	var lista: Array = []
	for e in C.edifs:
		if not C.projetos.has(e.id): continue
		var R: Dictionary = C.projetos[e.id]
		lista.append({"building_id": e.id, "district_id": e.bairro, "typology": e.tip, "style": R.estilo, "recipe": R.receita, "ground_floor": R.terreo, "crown": R.coroamento, "condition": snappedf(R.conserva, .01),
			"colors": R.cores.map(func(c): return (c as Color).to_html(false))})
	var f := FileAccess.open(META, FileAccess.WRITE)
	f.store_string(JSON.stringify({"versao": VERSAO, "semente": Gramatica.SEMENTE, "edificacoes": lista}))
	f.close()
