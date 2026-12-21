extends RefCounted
## A volumetria urbana (Etapa 2) de ponta a ponta, e o cache dela:
##   contexto.dat (gravado pelo bake do mapa) -> gerador.gd -> malha_volumes.gd + solo.gd
##   -> assets/mapa_v3/edificacoes.scn (as malhas brancas), edificacoes_col.scn (a colisão), edificacoes.dat (partes convexas para a simulação e a câmera),
##      solo.res (o chão dos lotes) e edificacoes.json (um registro por edificação, para as próximas etapas).
## Muda-se um perfil (perfis.gd) ou uma regra: subir VERSAO e só isto é refeito (~20 s); a infraestrutura fica como está.
const Gerador = preload("res://scripts/city/volumetria/gerador.gd")
const Malha = preload("res://scripts/city/volumetria/malha_volumes.gd")
const Solo = preload("res://scripts/city/volumetria/solo.gd")
const Validacao = preload("res://scripts/city/volumetria/validacao_vol.gd")
const VERSAO := 3
const DIR := "res://assets/mapa_v3/"
const CONTEXTO := DIR + "contexto.dat"
const CENA := DIR + "edificacoes.scn"        # só o desenho: a maquete branca, que a arquitetura (Etapa 3) veste e substitui
const COLISAO := DIR + "edificacoes_col.scn"
const DADOS := DIR + "edificacoes.dat"
const SOLO := DIR + "solo.res"
const META := DIR + "edificacoes.json"
const EDIFS := DIR + "edificacoes_vol.dat"   # os mesmos registros do JSON em precisão cheia, para a arquitetura (Etapa 3)

## Os dados para o jogo: {versao, base, n, cena, colisao, solo, partes}. Gera de novo se a versão (ou a do mapa, "base") mudou.
static func dados(base: int) -> Dictionary:
	if FileAccess.file_exists(DADOS) and ResourceLoader.exists(CENA) and ResourceLoader.exists(COLISAO) and ResourceLoader.exists(SOLO):
		var f := FileAccess.open(DADOS, FileAccess.READ)
		var D: Variant = f.get_var()
		f.close()
		if D is Dictionary and int((D as Dictionary).get("versao", 0)) == VERSAO and int((D as Dictionary).get("base", 0)) == base: return D
	return assar(base).dados

## As edificações em dados (as do último bake): [{id, bairro, tip, pos, yaw, pegada, vols, pav, pd, ht, h, frente, semente...}].
static func edificacoes() -> Array:
	var f := FileAccess.open(EDIFS, FileAccess.READ)
	var D: Dictionary = f.get_var()
	f.close()
	return D.edifs

static func contexto() -> Dictionary:
	var f := FileAccess.open(CONTEXTO, FileAccess.READ)
	var c: Dictionary = f.get_var()
	f.close()
	return c

static func gravar_contexto(c: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var f := FileAccess.open(CONTEXTO, FileAccess.WRITE)
	f.store_var(c)
	f.close()

## Gera, monta, valida e salva. Devolve {dados, gerador, malha, relatorio, tempos}.
static func assar(base: int) -> Dictionary:
	var tempos := {}
	var t := Time.get_ticks_msec()
	var g = Gerador.new(contexto())
	g.gerar()
	tempos["gerar"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	var m = Malha.new()
	m.montar(g.edifs)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/volumetria.gdshader")
	for q in [[m.cena_visual(mat), CENA], [m.cena_colisao(), COLISAO]]:
		var cena := PackedScene.new()
		cena.pack(q[0])
		var erro := ResourceSaver.save(cena, q[1], ResourceSaver.FLAG_COMPRESS)
		if erro != OK: push_error("volumetria: falha ao salvar %s (%d)" % [q[1], erro])
		q[0].free()
	tempos["malha"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	ResourceSaver.save(ImageTexture.create_from_image(Solo.pintar(g.ctx, g.chao_base + g.chao_lote)), SOLO, ResourceSaver.FLAG_COMPRESS)
	tempos["solo"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	var D := {"versao": VERSAO, "base": base, "n": g.edifs.size(), "cena": CENA, "colisao": COLISAO, "solo": SOLO, "tam": g.ctx.size, "partes": m.partes}
	var f := FileAccess.open(DADOS, FileAccess.WRITE)
	f.store_var(D)
	f.close()
	_metadados(g)
	f = FileAccess.open(EDIFS, FileAccess.WRITE)
	f.store_var({"versao": VERSAO, "base": base, "edifs": g.edifs})
	f.close()
	tempos["dados"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	var rel: Dictionary = Validacao.conferir(g, m)
	tempos["validar"] = Time.get_ticks_msec() - t
	return {"dados": D, "gerador": g, "malha": m, "relatorio": rel, "tempos": tempos}

static func _pts(p: PackedVector2Array) -> Array:
	var out: Array = []
	for q in p: out.append([snappedf(q.x, .01), snappedf(q.y, .01)])
	return out

## Um registro por edificação (os campos pedidos para as próximas etapas: fachadas, interiores, propriedades).
static func _metadados(g) -> void:
	var lista: Array = []
	for e in g.edifs:
		var vols: Array = []
		for v in e.vols: vols.append({"poligono": _pts(v.p), "z0": snappedf(v.z0, .01), "z1": snappedf(v.z1, .01), "cobertura": v.c, "cumeeira": snappedf(v.z2, .01)})
		lista.append({"building_id": e.id, "district_id": e.bairro, "lot_id": e.lote, "block_id": e.quadra, "typology": e.tip,
			"position": [snappedf(e.pos.x, .01), snappedf(e.pos.y, .01), snappedf(e.pos.z, .01)], "rotation": snappedf(e.yaw, .0001), "footprint": _pts(e.pegada),
			"width": snappedf(e.larg, .01), "depth": snappedf(e.prof, .01), "height": snappedf(e.h, .01), "floors": e.pav,
			"street_front": {"street_id": e.via, "name": e.rua, "category": e.cat, "direction": [snappedf(e.frente.x, .001), snappedf(e.frente.y, .001)]},
			"setbacks": {"front": snappedf(e.recuos[0], .01), "side": snappedf(e.recuos[1], .01), "rear": snappedf(e.recuos[2], .01)},
			"coverage": snappedf(e.to, .001), "far": snappedf(e.ca, .01), "seed": e.semente, "special": e.especial, "volumes": vols})
	var lotes: Array = []
	for l in g.lotes: lotes.append({"lot_id": l.id, "district_id": l.bairro, "block_id": l.quadra, "area": snappedf(l.area, .1), "street_id": l.via, "corner": l.esquina, "vacant": l.vago, "polygon": _pts(l.poly)})
	var f := FileAccess.open(META, FileAccess.WRITE)
	f.store_string(JSON.stringify({"versao": VERSAO, "semente": Gerador.SEMENTE, "edificacoes": lista, "lotes": lotes, "quadras": g.quadras}))
	f.close()
