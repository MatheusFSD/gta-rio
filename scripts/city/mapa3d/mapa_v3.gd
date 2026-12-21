extends RefCounted
## O mapa V3 de ponta a ponta (Etapas 19 e 20: pré-processamento e integração).
##   planta V3 (city_plan_v3) -> rede viária 3D (rede3d) -> terreno ajustado (terreno3d) -> obras (construtor)
##   -> malhas por pedaço (malha) -> cena salva em assets/mapa_v3/mapa_v3.scn + layout da simulação (layout.dat)
## O jogo só carrega a cena pronta; se ela não existir (ou a versão mudou), gera de novo (~1 min) e salva.
## Tudo é determinístico: a mesma planta e as mesmas sementes dão o mesmo mapa.
const PlanV3 = preload("res://scripts/city/city_plan_v3.gd")
const PlanV2 = preload("res://scripts/city/city_plan_v2.gd")
const Geo = preload("res://scripts/city/planning/geo.gd")
const Rede = preload("res://scripts/city/mapa3d/rede3d.gd")
const Terreno = preload("res://scripts/city/mapa3d/terreno3d.gd")
const Construtor = preload("res://scripts/city/mapa3d/construtor.gd")
const Malha = preload("res://scripts/city/mapa3d/malha.gd")
const Contexto = preload("res://scripts/city/volumetria/contexto.gd")
const Volumetria = preload("res://scripts/city/volumetria/volumetria.gd")
const Arquitetura = preload("res://scripts/city/arquitetura/arquitetura.gd")
const SUPERFICIE := preload("res://shaders/superficie_v3.gdshader")
const AGUA := preload("res://shaders/agua_v3.gdshader")

const VERSAO := 4
const DIR := "res://assets/mapa_v3/"
const CENA := DIR + "mapa_v3.scn"
const DADOS := DIR + "layout.dat"
const QUADRAS := DIR + "quadras.json"
const CAMADA_MAPA := 1 << 9        # camada de física 10: o chão do mapa (os raios de altura só olham para ela)
const PROF_MURO := 1.2             # m de água: daí para o fundo o carro encontra o muro invisível da costa
const COR_AGUA := "3e6f86"
## Carros parados: bairro (ou a via), modelo e pintura. O primeiro é o do começo, na Av. das Américas.
const CARROS := [["barra", "sedan", 0], ["barra", "taxi", 0], ["serra", "wagon", 2], ["zona_norte", "hatch", 1], ["suburbio", "cruiser", 1],
	["centro", "taxi", 0], ["porto", "wagon", 0], ["copacabana", "hatch", 2], ["ipanema", "police", 0], ["botafogo", "sedan", 1],
	["industrial", "cruiser", 2], ["periferia", "hatch", 0], ["urca", "sedan", 2], ["aeroporto", "police", 0]]

## O layout do mapa V3 para a simulação (gera e salva a cena se preciso), com as edificações da volumetria (Etapa 2:
## scripts/city/volumetria), que têm o próprio cache: "edificacoes" = {cena, colisao, solo, partes convexas...}, e com a arquitetura delas (Etapa 3:
## scripts/city/arquitetura), também em cache próprio: "edificacoes.arquitetura" = {cena}.
static func layout() -> Dictionary:
	var L := _infraestrutura()
	if not OS.has_environment("GTA_SEM_EDIFICACOES"):   # (sem elas, ou só com os volumes brancos: para comparar em testes)
		L["edificacoes"] = Volumetria.dados(VERSAO)
		if not OS.has_environment("GTA_SEM_ARQUITETURA"): L.edificacoes["arquitetura"] = Arquitetura.dados(L.edificacoes)
	return L

static func _infraestrutura() -> Dictionary:
	if FileAccess.file_exists(DADOS) and ResourceLoader.exists(CENA):
		var f := FileAccess.open(DADOS, FileAccess.READ)
		var L: Variant = f.get_var()
		f.close()
		if L is Dictionary and int((L as Dictionary).get("versao_v3", 0)) == VERSAO: return L
	return assar().layout

static func _marca(tempos: Dictionary, nome: String, t0: int) -> int:
	var t := Time.get_ticks_msec()
	tempos[nome] = t - t0
	if OS.has_environment("GTA_DBG"): print("  mapa_v3: %s %d ms" % [nome, t - t0])
	return t

## Gera tudo e salva. Devolve {layout, d, rede, terreno, construtor, malha, tempos}.
static func assar() -> Dictionary:
	var tempos := {}
	var t := Time.get_ticks_msec()
	var d := PlanV3.gerar()
	t = _marca(tempos, "planta", t)
	var rede = Rede.new(d)
	rede.construir()
	t = _marca(tempos, "rede", t)
	var ter = Terreno.new(d, rede)
	ter.construir()
	t = _marca(tempos, "terreno", t)
	var m = Malha.new()
	ter.montar(m)
	ter.saia_borda(m)
	t = _marca(tempos, "malha_terreno", t)
	var cons = Construtor.new(d, rede, ter, m)
	cons.construir()
	t = _marca(tempos, "obras", t)
	var corredor := _corredores(rede, ter)
	var muros := _muros_costa(ter, m, corredor)
	t = _marca(tempos, "muros", t)
	var raiz := Node3D.new()
	raiz.name = "MapaV3"
	m.montar(raiz, _materiais(ter), {"obra": true})
	for body in raiz.get_node("Colisao").get_children():
		(body as StaticBody3D).collision_layer = 1 | CAMADA_MAPA
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var cena := PackedScene.new()
	cena.pack(raiz)
	var erro := ResourceSaver.save(cena, CENA, ResourceSaver.FLAG_COMPRESS)
	if erro != OK: push_error("mapa_v3: falha ao salvar a cena (%d)" % erro)
	raiz.free()
	t = _marca(tempos, "cena", t)
	var L := _layout(d, rede, ter, corredor)
	L["muros_costa"] = muros
	L["tris"] = m.tris
	L["tris_colisao"] = m.tris_col
	var f := FileAccess.open(DADOS, FileAccess.WRITE)
	f.store_var(L)
	f.close()
	_exportar_quadras(d)
	Volumetria.gravar_contexto(Contexto.extrair(d, rede, ter, Vector2(L.start[0], L.start[1]), cons.plataformas()))
	t = _marca(tempos, "layout", t)
	return {"layout": L, "d": d, "rede": rede, "terreno": ter, "construtor": cons, "malha": m, "tempos": tempos}

# ------------------------------------------------------------------------------------------- materiais
static func _materiais(ter) -> Dictionary:
	var terreno := ShaderMaterial.new()
	terreno.resource_name = "terreno_v3"   # city_world.gd acha por este nome e lhe dá o chão dos lotes
	terreno.shader = SUPERFICIE
	terreno.set_shader_parameter("grao", .09)
	terreno.set_shader_parameter("escala_grao", .7)
	var via := ShaderMaterial.new()
	via.shader = SUPERFICIE
	via.set_shader_parameter("grao", .05)
	via.set_shader_parameter("escala_grao", 2.4)
	via.set_shader_parameter("rugosidade", .88)
	var obra := ShaderMaterial.new()
	obra.shader = SUPERFICIE
	obra.set_shader_parameter("grao", .05)
	obra.set_shader_parameter("escala_grao", 1.3)
	var campo := _campo_agua(ter)
	var agua := ShaderMaterial.new()
	agua.shader = AGUA
	agua.set_shader_parameter("campo", campo)
	agua.set_shader_parameter("tamanho", ter.topo.size)
	var lagoa := agua.duplicate() as ShaderMaterial
	lagoa.set_shader_parameter("lagoa_malha", 1.0)
	return {"terreno": terreno, "tampa": terreno, "via": via, "obra": obra, "agua": agua, "lagoa": lagoa}

## Campo da água (8 m por texel): R distância à costa (/120 m), G fator oceano (a baía é o norte), B lagoa.
static func _campo_agua(ter) -> ImageTexture:
	var topo = ter.topo
	var w := int(ceil(topo.size.x / 8.0)) + 1
	var h := int(ceil(topo.size.y / 8.0)) + 1
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for j in h:
		for i in w:
			var p := Vector2(i * 8.0, j * 8.0)
			var c: float = topo.costa(p)
			var lg: float = topo.lagoa(p)
			var r := clampf(-c / 120.0, 0.0, 1.0)
			var b := 0.0
			if lg > 0.0:
				r = clampf(lg / 60.0, 0.0, 1.0)
				b = 1.0
			var g := smoothstep(800.0, 1400.0, p.y)
			img.set_pixel(i, j, Color(r, g, b))
	return ImageTexture.create_from_image(img)

# --------------------------------------------------------------------------------- água: muros e sólidos
## Vértices da grade do terreno sob estruturas sobre a água (pontes, elevados): ali não há muro nem sólido.
static func _corredores(rede, ter) -> Dictionary:
	var out := {}
	for T in rede.trechos:
		for f in T.estruturas:
			if f.tipo != "elevado": continue
			var ext: float = float(T.sec.meia) + float(T.sec.calcada) + 1.0
			var s: float = f.a
			while s <= f.b:
				var p: Vector2 = T.eixo.pos(s)
				var i0 := floori((p.x - ext) / Terreno.CEL)
				var j0 := floori((p.y - ext) / Terreno.CEL)
				for j in range(j0, floori((p.y + ext) / Terreno.CEL) + 2):
					for i in range(i0, floori((p.x + ext) / Terreno.CEL) + 2):
						if Vector2(i * Terreno.CEL, j * Terreno.CEL).distance_to(p) <= ext + 2.9: out[Vector2i(i, j)] = true
				s += 2.0
	return out

## Profundidade da água no vértice (k): nível do mar (0) ou da lagoa (.8) menos o terreno.
static func _prof(ter, i: int, j: int) -> float:
	var k: int = j * ter.nx + i
	var nivel := Rede.NIVEL_LAGOA if ter.topo.sdf_lagoa[k] > 0.0 else Rede.NIVEL_MAR
	return nivel - float(ter.hf[k])

## Muros invisíveis (só colisão dos carros) onde a água passa de PROF_MURO: marching squares na grade de 4 m.
static func _muros_costa(ter, m, corredor: Dictionary) -> int:
	var n := 0
	var cel: float = Terreno.CEL
	for j in ter.nz - 1:
		for i in ter.nx - 1:
			var v := [_prof(ter, i, j) - PROF_MURO, _prof(ter, i + 1, j) - PROF_MURO, _prof(ter, i + 1, j + 1) - PROF_MURO, _prof(ter, i, j + 1) - PROF_MURO]
			var pos := 0
			for x in v: if x > 0.0: pos += 1
			if pos == 0 or pos == 4: continue
			if corredor.has(Vector2i(i, j)) or corredor.has(Vector2i(i + 1, j + 1)): continue
			var cantos := [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]
			var pts: Array = []
			for e in 4:
				var a: float = v[e]
				var b: float = v[(e + 1) % 4]
				if (a > 0.0) != (b > 0.0):
					var t := a / (a - b)
					pts.append(((cantos[e] as Vector2).lerp(cantos[(e + 1) % 4], t)) * cel)
			for q in range(0, pts.size() - 1, 2):
				var A: Vector2 = pts[q]
				var B: Vector2 = pts[q + 1]
				var k := Malha.chave((A + B) * .5)
				var a0 := Vector3(A.x, -8.0, A.y)
				var b0 := Vector3(B.x, -8.0, B.y)
				var a1 := Vector3(A.x, 3.0, A.y)
				var b1 := Vector3(B.x, 3.0, B.y)
				m._col(k, a0, b0, b1)
				m._col(k, a0, b1, a1)
				n += 1
	return n

## Sólidos da simulação (quem anda a pé não entra na água): corridas de vértices molhados por linha da grade.
static func _solidos_agua(ter, corredor: Dictionary) -> Array:
	var out: Array = []
	var cel: float = Terreno.CEL
	for j in ter.nz:
		var ini := -1
		for i in ter.nx + 1:
			var molhado: bool = i < ter.nx and _prof(ter, i, j) > .25 and not corredor.has(Vector2i(i, j))
			if molhado and ini < 0: ini = i
			elif not molhado and ini >= 0:
				out.append({"r": [ini * cel - cel * .5, j * cel - cel * .5, (i - ini) * cel, cel], "h": .4, "type": "mar", "color": COR_AGUA})
				ini = -1
	return out

# ---------------------------------------------------------------------------------------------- layout
static func _trecho_bom(rede, d: Dictionary, filtro: Callable) -> Dictionary:
	var best := {}
	var bl := 0.0
	for T in rede.trechos:
		if not filtro.call(T): continue
		var ell: float = float(T.L) - float(T.ra) - float(T.rb)
		var meio: float = float(T.ra) + ell * .5
		if rede.estrutura_em(T, meio) != "": continue
		if ell > bl:
			bl = ell
			best = T
	return best

## Uma vaga na faixa da direita (mão direita: u > 0 andando no sentido de s), virada para a frente.
static func _vaga(rede, T: Dictionary, frac: float) -> Dictionary:
	var ell: float = float(T.L) - float(T.ra) - float(T.rb)
	var s: float = float(T.ra) + ell * frac
	var w: float = T.sec.meia
	var u := maxf(w - 1.7, 1.4)
	var p: Vector2 = T.eixo.pos(s) + T.eixo.nrm(s) * u
	var tg: Vector2 = T.eixo.tang(s)
	var y: float = rede.y_em(T, s) - float(T.sec.q) * minf(u, w) + .35
	return {"p": p, "angle": tg.angle(), "y": y, "s": s, "t": T.id}

static func _layout(d: Dictionary, rede, ter, corredor: Dictionary) -> Dictionary:
	var L := {"solids": _solidos_agua(ter, corredor), "enemies": [], "civilians": [], "houses": [], "cars": [], "ground": [], "marks": [],
		"boxes": [], "decks": [], "physics": [], "roofs": [], "map": [], "ribbons": [], "lines": [], "polys": [], "prisms": []}
	# Começo: Av. das Américas, na Barra; o carro na faixa da direita e o herói na calçada ao lado.
	var americas := _trecho_bom(rede, d, func(T): return String(T.nome).to_upper().contains("AMERICAS") and String(d.campo.bairro(T.eixo.pos(T.L * .5))) == "barra")
	if americas.is_empty(): americas = _trecho_bom(rede, d, func(T): return T.cat == "arterial" and String(d.campo.bairro(T.eixo.pos(T.L * .5))) == "barra")
	var v0 := _vaga(rede, americas, .5)
	var T0: Dictionary = americas
	var s_h: float = v0.s - 3.0
	var heroi: Vector2 = T0.eixo.pos(s_h) + T0.eixo.nrm(s_h) * (float(T0.sec.meia) + maxf(float(T0.sec.calcada) * .5, .8))
	var usados := {T0.id: true}
	for c in CARROS:
		var vaga: Dictionary
		if L.cars.is_empty(): vaga = v0
		elif c[0] == "barra":
			vaga = _vaga(rede, americas, .62)
		else:
			var alvo: String = c[0]
			var T := _trecho_bom(rede, d, func(T): return not usados.has(T.id) and T.cat in ["arterial", "coletora", "estrada"] and \
				(String(T.via) == "serra" if alvo == "serra" else String(d.campo.bairro(T.eixo.pos(T.L * .5))) == alvo))
			if T.is_empty(): continue
			usados[T.id] = true
			vaga = _vaga(rede, T, .5)
		L.cars.append({"p": [vaga.p.x, vaga.p.y], "angle": vaga.angle, "y": vaga.y, "kind": c[1], "paint": c[2]})
	# Túneis: a tampa (relevo sobre o tubo, teto e topo dos portais) some quando o herói está lá dentro.
	var tampas: Array = []
	for k in ter.tuneis.size():
		var tn: Dictionary = ter.tuneis[k]
		var T: Dictionary = rede.trechos[tn.t]
		var amostras: Array = []
		var poly_l := PackedVector2Array()
		var poly_r := PackedVector2Array()
		var s: float = float(tn.a) - Construtor.BOCA
		var lado: float = float(tn.W) + 14.0
		while true:
			var p: Vector2 = T.eixo.pos(s)
			var nrm: Vector2 = T.eixo.nrm(s)
			amostras.append([p.x, p.y, rede.y_em(T, s)])
			poly_l.append(p - nrm * lado)
			poly_r.append(p + nrm * lado)
			if s >= float(tn.b) + Construtor.BOCA: break
			s = minf(s + 8.0, float(tn.b) + Construtor.BOCA)
		poly_r.reverse()
		tampas.append({"no": tn.camada, "poly": poly_l + poly_r, "amostras": amostras, "nome": T.nome})
	L.merge({"name": "Ilha V3 (infraestrutura)", "bounds": [0, 0, ter.topo.size.x, ter.topo.size.y], "exit": [9999, 9999, 1, 1],
		"start": [heroi.x, heroi.y], "flee": [[heroi.x, heroi.y]], "lamps": [], "grade": "janela", "sem_cenario": true,
		"v3": true, "cena_v3": CENA, "versao_v3": VERSAO, "tampas": tampas, "camada_mapa": CAMADA_MAPA,
		"inicio_y": rede.y_em(T0, s_h) + float(T0.sec.meio_fio)})
	L["minimap"] = _minimapa(d, rede)
	return L

static func _minimapa(d: Dictionary, rede) -> Dictionary:
	var polys: Array = []
	for c in PlanV2.CONTINENTE: polys.append([Geo.suave(c, true, 12.0), "2f5a2c"])
	polys.append([d.ilha, "8fae62"])
	polys.append([d.serra, "35622f"])
	for mo in d.get("morros", []): polys.append([mo, "3f6a35"] if mo is PackedVector2Array else [mo.pts, "3f6a35"])
	polys.append([d.lagoa, "4d86a0"])
	var cores := {"expressa": "f2c94c", "ponte": "f2c94c", "arterial": "f4f1e8", "tunel": "f4f1e8", "estrada": "e0a070", "coletora": "d9d4c8",
		"terra": "9a7a55"}
	var linhas: Array = []
	for T in rede.trechos:
		if not cores.has(T.cat): continue
		linhas.append([T.pts, maxf(2.0 * float(T.sec.meia), 8.0), cores[T.cat]])
	linhas.append([d.trem, 6.0, "1c1c1c"])
	return {"range": 300.0, "agua": COR_AGUA, "polys": polys, "linhas": linhas}

# ---------------------------------------------------------------------------------------------- quadras
## As quadras (Etapa 17): área pela fórmula do laço (Shoelace), perímetro, compacidade Q = 4πA/P² e a
## classe (pelo bairro e pela forma), para as edificações de depois.
const CLASSE_BAIRRO := {"centro": "comercial", "porto": "industrial", "industrial": "industrial", "favela_morro": "favela", "mare": "favela",
	"copacabana": "residencial_alto", "ipanema": "residencial_alto", "botafogo": "residencial_alto", "urca": "residencial_alto",
	"barra": "residencial_alto", "zona_norte": "residencial", "suburbio": "residencial", "periferia": "residencial", "vila": "residencial",
	"aeroporto": "institucional", "rural": "rural"}

static func classificar(q: Dictionary) -> Dictionary:
	var pts: PackedVector2Array = q.pts
	var a := 0.0
	var per := 0.0
	for i in pts.size():
		var p := pts[i]
		var r := pts[(i + 1) % pts.size()]
		a += p.x * r.y - r.x * p.y
		per += p.distance_to(r)
	a = absf(a) * .5
	var Q := 4.0 * PI * a / maxf(per * per, 1e-6)
	var classe: String = CLASSE_BAIRRO.get(String(q.get("bairro", "")), "residencial")
	var forma := "regular" if Q >= .55 else ("alongada" if Q >= .3 else "irregular")
	var porte := "pequena" if a < 2500.0 else ("media" if a < 12000.0 else "grande")
	return {"area": a, "perimetro": per, "Q": Q, "classe": classe, "forma": forma, "porte": porte}

static func _exportar_quadras(d: Dictionary) -> void:
	var lista: Array = []
	for i in d.quadras.size():
		var q: Dictionary = d.quadras[i]
		var c := classificar(q)
		var pts: Array = []
		for p in (q.pts as PackedVector2Array): pts.append([snappedf(p.x, .01), snappedf(p.y, .01)])
		c.merge({"id": i, "bairro": String(q.get("bairro", "")), "pts": pts})
		c.area = snappedf(c.area, .1)
		c.perimetro = snappedf(c.perimetro, .1)
		c.Q = snappedf(c.Q, .001)
		lista.append(c)
	var f := FileAccess.open(QUADRAS, FileAccess.WRITE)
	f.store_string(JSON.stringify({"versao": VERSAO, "quadras": lista}))
	f.close()
