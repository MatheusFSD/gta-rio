extends RefCounted
## Das paredes às fachadas. Para cada volume: a grade vertical (térreo ht, pavimentos hp, coroamento hc: y(k) = ht +
## (k-1)·hp), comum a todas as faces, e para cada face A->B:
##   L = |B-A|, n = piso((L-2r)/m), s = (L-2r)/n, x(i) = r + s·(i+0,5); n = 0: parede sem aberturas.
## O papel da face (frente, esquina, lateral, fundo) sai da rua que ela vê; o que está encostado nela sai do recorte da
## linha da face, a 0,3, 0,9 e 1,7 m para fora, contra os volumes vizinhos: onde há parede colada não há janela, e onde o
## vão é apertado só cabe janela pequena. A casca (casca.gd) guarda o módulo de cada célula; os mesmos módulos entram em
## 3D por instância onde o herói pode chegar perto.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Casca = preload("res://scripts/city/arquitetura/casca.gd")
const Modulos = preload("res://scripts/city/arquitetura/modulos.gd")
const Mat = preload("res://scripts/city/arquitetura/materiais.gd")
const Gram = preload("res://scripts/city/arquitetura/gramatica.gd")
const Solo = preload("res://scripts/city/volumetria/solo.gd")
const Mundo = preload("res://scripts/city/city_world.gd")
enum { FRENTE, ESQUINA, LATERAL, FUNDO }
const CEL := 16.0
const AFASTA := [[.3, 0], [.9, 0], [1.7, 1]]     # m para fora da face; 0 = colado, 1 = apertado
## Do que não se repete igual em todas as células: a mesma janela com aparelho de ar, com a veneziana fechada...
const VARIA := {"jan_correr": ["jan_correr", "jan_correr", "jan_correr", "jan_ac"], "jan_veneziana": ["jan_veneziana", "jan_veneziana", "jan_veneziana_fechada"], "vao_tijolo": ["vao_tijolo", "vao_tijolo", "jan_popular"],
	"jan_colonial": ["jan_colonial", "jan_colonial", "jan_veneziana_fechada"]}
const LOJAS := {"norte": ["porta_aco", "porta_aco", "porta_aco_meia", "porta_aco_meia", "boteco", "boteco", "vitrine"], "centro": ["vitrine", "vitrine", "vitrine", "porta_aco", "porta_aco_meia", "porta_aco_meia", "boteco"],
	"sul": ["vitrine", "vitrine", "vitrine", "vitrine", "boteco", "porta_aco_meia", "porta_aco"]}
const VIDRO_LONGE := Color(.075, .092, .105)

var casca                       # casca.gd
var mods                        # modulos.gd
var partes: Array = []
var grade := {}
var via := PackedByteArray()
var via_l := 0
var via_a := 0
var aberturas := {}             # tipologia -> [área de vãos, área de fachada] das faces de rua
var vaos := PackedFloat32Array()     # [id, x, z, altura do meio, nx, nz, meia largura] de cada abertura (validação)
var n_faces := [0, 0, 0, 0]
var n_celulas := 0
var _soma := Color(0, 0, 0)     # a cor média da face, para o LOD 2
var _area := 0.0

func _init(c, m, p: Array, ctx: Dictionary) -> void:
	casca = c
	mods = m
	partes = p
	for i in partes.size():
		var bb: Rect2 = partes[i].bb
		for yy in range(floori(bb.position.y / CEL), floori(bb.end.y / CEL) + 1):
			for xx in range(floori(bb.position.x / CEL), floori(bb.end.x / CEL) + 1):
				var k := Vector2i(xx, yy)
				if not grade.has(k): grade[k] = PackedInt32Array()
				grade[k].append(i)
	# As ruas (asfalto e calçada) numa imagem de 2 m por texel: é ela que diz se uma face olha para a rua.
	var img := Image.create(ceili(ctx.size.x / 2.0), ceili(ctx.size.y / 2.0), false, Image.FORMAT_R8)
	for v in ctx.vias:
		var pts: PackedVector2Array = v.pts
		for i in pts.size() - 1:
			var d := (pts[i + 1] - pts[i]).normalized()
			var w := G.normal(d) * float(v.ext)
			Solo._poligono(img, PackedVector2Array([(pts[i] - d + w) * .5, (pts[i] - d - w) * .5, (pts[i + 1] + d - w) * .5, (pts[i + 1] + d + w) * .5]), Color.WHITE)
	for j in ctx.juncoes:
		var q := PackedVector2Array()
		for z: Vector2 in j.poly: q.append(z * .5)
		Solo._poligono(img, q, Color.WHITE)
	via = img.get_data()
	via_l = img.get_width()
	via_a = img.get_height()

func e_rua(p: Vector2) -> bool:
	var x := int(p.x * .5)
	var z := int(p.y * .5)
	return x >= 0 and z >= 0 and x < via_l and z < via_a and via[z * via_l + x] > 0

## A rua está a até `alcance` m à frente da face, sem outra edificação no caminho.
func ve_rua(c: Vector2, n: Vector2, alcance: float) -> bool:
	var d := 1.2
	while d <= alcance:
		var q := c + n * d
		if e_rua(q): return true
		for i in grade.get(Vector2i(floori(q.x / CEL), floori(q.y / CEL)), []):
			var P: Dictionary = partes[i]
			if (P.bb as Rect2).has_point(q) and Geometry2D.is_point_in_polygon(q, P.p): return false
		d += 1.6
	return false

## O que há junto da face: retângulos [x0, x1, y0, y1, aperto] nas coordenadas dela (y acima da soleira).
func obstaculos(o: Vector2, u: Vector2, n: Vector2, L: float, y: float) -> Array:
	var out: Array = []
	var box := Rect2(o, Vector2.ZERO).expand(o + u * L).grow(1.75)
	var vistos := {}
	for yy in range(floori(box.position.y / CEL), floori(box.end.y / CEL) + 1):
		for xx in range(floori(box.position.x / CEL), floori(box.end.x / CEL) + 1):
			for i in grade.get(Vector2i(xx, yy), []):
				if vistos.has(i): continue
				vistos[i] = true
				var P: Dictionary = partes[i]
				if not (P.bb as Rect2).intersects(box): continue
				for a in AFASTA:
					var t: Vector2 = Mundo.recorte(P, o + n * float(a[0]), u * L, 0.0)
					if (t.y - t.x) * L > .05: out.append([t.x * L, t.y * L, float(P.y0) - y, float(P.y1) - y, int(a[1])])
	return out

## 0 = livre, 1 = apertado, 2 = tapado.
static func situacao(obs: Array, x0: float, x1: float, y0: float, y1: float) -> int:
	var r := 0
	for q in obs:
		if q[0] < x1 - .1 and q[1] > x0 + .1 and q[2] < y1 and q[3] > y0: r = maxi(r, 2 - int(q[4]))
	return r

## Quanto da face (0..1) está colada em outra parede (só as primeiras linhas de recorte; soma sem descontar sobreposição).
static func _colada(obs: Array, L: float, y0: float, y1: float) -> float:
	var s := 0.0
	for q in obs:
		if int(q[4]) == 0: s += maxf(0.0, minf(q[1], L) - maxf(q[0], 0.0)) * maxf(0.0, minf(q[3], y1) - maxf(q[2], y0))
	return minf(1.0, s / maxf(L * (y1 - y0), .01))

static func _meia(x: float) -> float:   # o valor como o meio-float do vértice o guarda: a casca e as instâncias coincidem
	var b := PackedByteArray([0, 0])
	b.encode_half(0, x)
	return b.decode_half(0)

# ============================================================================================ o volume
## A grade vertical: {ht, hp, k, hc}. O que sobra acima do último pavimento inteiro é o coroamento.
static func grade_vertical(e: Dictionary, R: Dictionary, v: Dictionary) -> Dictionary:
	var alt := float(v.z1) - float(v.z0)
	if R.terreo in ["galpao", "celeiro"]: return {"ht": alt, "hp": 3.0, "k": 0, "hc": 0.0}
	var ht := 0.0
	if float(v.z0) < .05:
		ht = 3.8 if e.tip == "comercio" else (4.2 if e.tip == "comercio_isolado" else float(e.ht))
		ht = minf(ht, alt)
	var pd := float(e.pd)
	var resto := alt - ht
	var k := floori((resto + .06) / pd)
	var hc := maxf(0.0, resto - k * pd)
	var hp := pd
	if hc > 1.3:
		if hc > 2.1:
			k += 1
			hp = resto / k
			hc = 0.0
		elif k > 0:
			hp = (resto - .3) / k
			hc = .3
		elif ht > 0.0:
			ht += hc - .3
			hc = .3
	return {"ht": ht, "hp": hp, "k": k, "hc": hc}

func vestir(e: Dictionary, R: Dictionary, k: int) -> Array:
	var v: Dictionary = e.vols[k]
	var p: PackedVector2Array = v.p
	var m := p.size()
	if m < 3: return []
	var z0 := float(v.z0)
	var z1 := float(v.z1)
	var chao := z0 < .05
	var gv := grade_vertical(e, R, v)
	var pe: float = float(e.base) - float(e.pos.y) if chao else z0
	# Casa de máquinas e tampas de prédio: paredes lisas.
	var tampo: bool = k > 0 and z0 > 6.0 and z1 - z0 < 4.5 and Geo.area(p) < 60.0
	var alpendre: bool = R.classe == "casa" and k > 0 and chao and z1 < 2.75
	var rng := Gram.sorteio(e, 100 + k)
	var faces: Array = []
	var maior := -1
	for i in m:
		var a := p[i]
		var b := p[(i + 1) % m]
		var L := a.distance_to(b)
		if L < .04:
			faces.append({})
			continue
		var u := (a - b) / L
		var n := Vector2(-u.y, u.x)
		var meio := (a + b) * .5
		var f := n.dot(e.frente)
		var papel := LATERAL
		if f > .72: papel = FRENTE
		elif L > 1.5 and ve_rua(meio, n, float(e.recuos[0]) + 4.2): papel = ESQUINA
		elif f < -.6: papel = FUNDO
		faces.append({"o": b, "u": u, "n": n, "L": L, "papel": papel, "obs": obstaculos(b, u, n, L, e.pos.y)})
		if papel == FRENTE and (maior < 0 or L > float(faces[maior].L)): maior = i
	for i in m:
		if faces[i].is_empty(): continue
		n_faces[faces[i].papel] += 1
		faces[i]["principal"] = i == maior
		faces[i]["viz"] = [faces[(i + 1) % m], faces[(i + m - 1) % m]]      # à esquerda e à direita de quem olha
		_soma = Color(0, 0, 0)
		_area = 0.0
		if tampo: _lisa(faces[i], pe, z1, R.coroa, R)
		elif alpendre: _alpendre(e, R, faces[i], pe, z1, rng)
		else: _face(e, R, faces[i], v, gv, pe, rng, k)
		_de_longe(faces[i], pe, z1, R)
	return faces

func _de_longe(F: Dictionary, a: float, b: float, R: Dictionary) -> void:
	var c := _soma * (1.0 / maxf(_area, .01)) * (1.0 - .26 * (1.0 - float(R.conserva)))
	c.a = 1.0
	c = c.linear_to_srgb()
	var o: Vector2 = F.o
	var q: Vector2 = o + F.u * float(F.L)
	var y: float = casca.y
	casca.longe(PackedVector3Array([Vector3(o.x, y + a, o.y), Vector3(q.x, y + a, q.y), Vector3(q.x, y + b, q.y), Vector3(o.x, y + b, o.y)]), Vector3(F.n.x, 0, F.n.y), c)

func _cor_linear(R: Dictionary, k: int) -> Color:
	return (R.cores[k] as Color).srgb_to_linear()

func _lisa(F: Dictionary, a: float, b: float, cod: int, R: Dictionary) -> void:
	casca.parede(F.o, F.u, 0.0, F.L, a, b, cod)
	var s := float(F.L) * (b - a)
	_soma += _cor_linear(R, (cod >> 4) & 7) * s
	_area += s

# ============================================================================================ a face
func _face(e: Dictionary, R: Dictionary, F: Dictionary, v: Dictionary, gv: Dictionary, pe: float, rng: RandomNumberGenerator, kv: int) -> void:
	var z0 := float(v.z0)
	var z1 := float(v.z1)
	var L: float = F.L
	var rua: bool = F.papel <= ESQUINA
	var chao := z0 < .05
	var colada := _colada(F.obs, L, maxf(z0, 0.0), z1)
	if L < 1.45 or z1 - z0 < 2.1 or colada > .97:
		_lisa(F, pe, z1, R.parede if not rua or R.classe == "favela" else R.base, R)
		return
	if R.terreo in ["galpao", "celeiro"]:
		_galpao(e, R, F, pe, z1, rng)
		return
	# A parede do meio (geminada ou no alinhamento do vizinho): empena, no máximo umas janelinhas acima dele.
	var empena: bool = F.papel == LATERAL and (R.contiguo or colada > .3) or F.papel == FUNDO and colada > .45
	F["empena"] = empena
	var ht: float = gv.ht
	var topo := z0 + ht + float(gv.k) * float(gv.hp)
	if empena and (R.contiguo and rng.randf() < .62 or R.classe != "predio" and R.classe != "comercio"):
		_lisa(F, pe, topo, _sem_barra(R.parede), R)
		_anuncio(e, R, F, z0, topo, rng)
		_coroa(e, R, F, v, topo, z1, rng, kv)
		return
	if chao and ht > 0.0: _terreo(e, R, F, pe, ht, rng)
	if int(gv.k) > 0:
		var lista: Array = ["", "jan_banheiro", ""] if empena else (R.frente if rua else (R.lat if F.papel == LATERAL else R.fundo))
		var m: float = float(R.m) if rua else 2.7
		var r: float = float(R.r) if rua else .45
		var nomes := _colunas(lista, L, m, r, rua and R.sim, R.classe == "casa")
		_faixa(e, R, F, z0 + ht if chao else pe, topo, z0 + ht, gv.hp, gv.k, nomes, _margem(nomes, L, r), R.parede, rng, R.nobre if rua and chao else "")
	_coroa(e, R, F, v, topo, z1, rng, kv)

static func _sem_barra(cod: int) -> int:
	return cod % 128 if cod >> 7 in [Mat.BARRADO, Mat.FRISOS, Mat.CANELURA] else cod

## Os módulos de uma fiada: n colunas da lista repetida; espelhada no eixo se `sim`: M(i) = M(n-1-i).
static func _colunas(lista: Array, L: float, m: float, r: float, sim: bool, casa := false) -> Array:
	var out: Array = []
	if lista.is_empty(): return out
	var n := floori((L - 2.0 * r) / m)
	if casa and n < 2 and L > 3.5: n = 2
	if n < 1 and L >= 2.0: n = 1
	for i in n: out.append(lista[(mini(i, n - 1 - i) if sim else i) % lista.size()])
	return out

static func _margem(nomes: Array, L: float, r: float) -> float:
	return minf(r, L * .12) if nomes.size() > 0 else 0.0

## Uma faixa da fachada (o quad de ya a yb) com `linhas` fiadas de células a partir de y0; trios: um por coluna (ou [0]).
func _faixa(e: Dictionary, R: Dictionary, F: Dictionary, ya: float, yb: float, y0: float, hp: float, linhas: int, nomes: Array, r: float, cod: int, rng: RandomNumberGenerator, nobre := "", trios: Array = [0]) -> void:
	var L: float = F.L
	var f = Casca.Faixa.new()
	f.y0 = _meia(y0)
	f.hp = _meia(hp)
	f.linhas = linhas
	var parede := _cor_linear(R, (cod >> 4) & 7)
	if (cod >> 7) == Mat.PEITORIL: parede = parede.lerp(_cor_linear(R, Mat.ACAB), .3)
	var tot := L * (yb - ya)
	var vazada := 0.0
	var n := nomes.size()
	if n > 0:
		f.n = n
		f.r = _meia(r)
		f.s = _meia((L - 2.0 * f.r) / n)
		var rua: bool = F.papel <= ESQUINA
		var cel := PackedByteArray()
		var algum := false
		var ab := 0.0
		var o: Vector2 = F.o
		var u: Vector2 = F.u
		var nr: Vector2 = F.n
		for j in linhas:
			var y: float = f.y0 + j * f.hp
			for i in n:
				var nome: String = nomes[i]
				if nobre != "" and j == 0 and nome != "": nome = nobre
				if VARIA.has(nome):
					var vr: Array = VARIA[nome]
					nome = vr[rng.randi() % vr.size()]
				var sorte := rng.randi() % 64
				if nome == "":
					cel.append(Modulos.VAZIO)
					cel.append(0)
					continue
				var t: int = mods.idx[nome]
				var x: float = f.r + f.s * (i + .5)
				var larg: float = f.s if mods.estica(t) else minf(mods.w(t), f.s)
				var andar: bool = mods.tab[t].classe == "andar"
				var st := situacao(F.obs, x - larg * .5, x + larg * .5, y + (.22 if andar else .05) * f.hp, y + .85 * f.hp)
				if st == 1 and andar and (mods.prof[t] > .5 or larg > 2.1):     # vão apertado: a janela pequena
					t = mods.idx["jan_banheiro"]
					larg = minf(mods.w(t), f.s)
				if st == 2 or st == 1 and not andar:
					cel.append(Modulos.VAZIO)
					cel.append(0)
					continue
				var trio: int = trios[i % trios.size()]
				var dado := trio * 64 + sorte
				cel.append(t)
				cel.append(dado)
				algum = true
				n_celulas += 1
				var q := o + u * x
				var area: float = larg * f.hp
				ab += area * mods.abertura[t]
				vaos.append_array([float(e.id), q.x, q.y, y + f.hp * .55, nr.x, nr.y, larg * .5])
				var md: Color = mods.media[t]
				_soma += (VIDRO_LONGE * md.r + _cor_linear(R, Mat.TRIO[trio][0]) * md.g + _cor_linear(R, Mat.TRIO[trio][1]) * md.b) * area
				vazada += area * md.a
				# Em 3D: tudo o que o herói vê de perto; no alto, só o que avança da parede.
				var fundo: float = mods.prof[t]
				if y < (17.0 if rua else 7.5) or fundo > .5 and y < 46.0:
					casca.instancia(t, q, y, nr, Vector3(larg / mods.w(t), f.hp / mods.h(t), 1.0), dado)
		if algum: f.base = casca.celulas(cel)
		else: f.n = 0
		if rua:
			if not aberturas.has(e.tip): aberturas[e.tip] = [0.0, 0.0]
			aberturas[e.tip][0] += ab
			aberturas[e.tip][1] += L * (yb - maxf(ya, 0.0))
	casca.parede(F.o, F.u, 0.0, L, ya, yb, cod, f)
	_soma += parede * maxf(0.0, tot - vazada)
	_area += tot

# ============================================================================================ o térreo
func _lado(R: Dictionary) -> String:
	return "centro" if R.perfil == "centro" else ("sul" if int(R.letras[0]) == 28 else "norte")

func _terreo(e: Dictionary, R: Dictionary, F: Dictionary, pe: float, ht: float, rng: RandomNumberGenerator) -> void:
	var L: float = F.L
	var tipo: String = R.terreo
	var rua: bool = F.papel <= ESQUINA
	var porta: bool = F.principal
	var nomes: Array = []
	var trios: Array = [Mat.T_NORMAL]
	var r := .3
	var cod: int = R.base if rua else R.parede
	if not rua:
		if tipo in ["casa", "favela", "escritorio"]:
			nomes = _colunas(R.lat if F.papel == LATERAL else R.fundo, L, maxf(float(R.m), 2.3), R.r, false)
			if F.papel == FUNDO and nomes.size() > 1:
				nomes[0] = "porta_ferro"
				trios = [Mat.T_PORTA]
				for i in nomes.size() - 1: trios.append(Mat.T_NORMAL)
		elif not F.get("empena", false): nomes = _colunas(["", "terreo_servico", ""] if F.papel == LATERAL else ["terreo_servico", ""], L, 2.8, .4, false)
		_faixa(e, R, F, pe, ht, 0.0, ht, 1, nomes, _margem(nomes, L, .4), _sem_barra(cod) if F.get("empena", false) else cod, rng, "", trios)
		return
	match tipo:
		"lojas", "lojas_deco", "vitrines":
			r = .22
			nomes = _colunas([""], L, 3.9, r, false)
			trios = []
			var lista: Array = LOJAS[_lado(R)] if tipo != "vitrines" else ["vitrine"]
			var entrada := -1
			if porta and int(e.pav) > 1 and nomes.size() > 1: entrada = nomes.size() / 2 if rng.randf() < .5 else (0 if rng.randf() < .5 else nomes.size() - 1)
			elif porta and int(e.pav) > 3 and nomes.size() == 1: entrada = 0
			for i in nomes.size():
				if i == entrada: nomes[i] = {"deco": "portal_deco", "classico": "portal_classico"}.get(R.estilo, "portaria")
				else: nomes[i] = lista[rng.randi() % lista.size()]
				trios.append(Mat.T_NORMAL if i == entrada else Mat.T_LOJA)
		"pilotis", "residencial", "classico", "deco":
			var m: float = {"pilotis": 4.0, "residencial": 2.8, "classico": 3.1, "deco": 3.0}[tipo]
			var par: String = {"pilotis": "pilotis", "residencial": "terreo_grade" if rng.randf() < .7 else "terreo_servico", "classico": "arcada" if L > 7.0 and rng.randf() < .6 else "terreo_grade", "deco": "terreo_grade"}[tipo]
			nomes = _colunas([par], L, m, r, false)
			trios = []
			var n := nomes.size()
			for i in n: trios.append(Mat.T_NORMAL)
			if porta and n > 0:
				nomes[n / 2] = {"classico": "portal_classico", "deco": "portal_deco"}.get(tipo, "portaria")
				if tipo == "classico": trios[n / 2] = Mat.T_PORTA
				if n >= 4 and tipo != "classico":
					var g := 0 if rng.randf() < .5 else n - 1
					nomes[g] = "garagem"
					trios[g] = Mat.T_PORTA
		"favela":
			if porta and L > 2.4 and L < 6.0 and rng.randf() < .07:
				nomes = ["boteco"]
				trios = [Mat.T_LOJA]
			else: nomes = _de_casa(R, F, L, trios, rng)
		_: nomes = _de_casa(R, F, L, trios, rng)
	r = _margem(nomes, L, r)
	_faixa(e, R, F, pe, ht, 0.0, ht, 1, nomes, r, cod, rng, "", trios)
	if tipo in ["lojas", "lojas_deco", "vitrines"] or nomes == ["boteco"]: _comercio(e, R, F, nomes, trios, r, ht, rng)
	if R.friso or tipo == "classico": _friso(F, ht - .1)

## A frente de uma casa: uma porta e as janelas; trios recebe as cores por coluna.
func _de_casa(R: Dictionary, F: Dictionary, L: float, trios: Array, rng: RandomNumberGenerator) -> Array:
	var nomes := _colunas(R.frente, L, R.m, R.r, false, R.classe == "casa")
	trios.clear()
	for i in nomes.size(): trios.append(Mat.T_NORMAL)
	if nomes.is_empty(): trios.append(Mat.T_NORMAL)
	elif F.principal:
		var k := (0 if rng.randf() < .5 else nomes.size() - 1) if nomes.size() < 3 else 1 + rng.randi() % (nomes.size() - 2)
		nomes[k] = R.porta
		trios[k] = Mat.T_PORTA
		if R.classe == "casa" and nomes.size() > 3 and rng.randf() < .35:
			var g := nomes.size() - 1 if k < nomes.size() / 2 else 0
			nomes[g] = "garagem"
			trios[g] = Mat.T_PORTA
	return nomes

## Letreiros, toldos, marquise e placas das lojas.
func _comercio(e: Dictionary, R: Dictionary, F: Dictionary, nomes: Array, trios: Array, r: float, ht: float, rng: RandomNumberGenerator) -> void:
	var L: float = F.L
	var k := ht / 4.0
	var s := (L - 2.0 * r) / maxf(nomes.size(), 1.0)
	var o: Vector2 = F.o
	var u: Vector2 = F.u
	var n: Vector2 = F.n
	for i in nomes.size():
		if int(trios[i % trios.size()]) != Mat.T_LOJA: continue
		var x := r + s * (i + .5)
		if situacao(F.obs, x - s * .4, x + s * .4, .2, ht * .9) > 0: continue
		var txt := int(R.letras[0]) + rng.randi() % int(R.letras[1])
		casca.instancia(mods.idx["letreiro"], o + u * x + n * .2, 3.09 * k, n, Vector3(s * .9, .56 * k, 1.0), txt)
		if R.toldo and nomes[i] != "porta_aco" and rng.randf() < .55:
			casca.instancia(mods.idx["toldo"], o + u * x + n * .04, 1.93 * k, n, Vector3(s * .92 / 3.0, k, 1.0), Mat.T_LOJA * 64)
	if R.marquise and L > 3.0 and situacao(F.obs, .5, L - .5, ht * .7, ht) == 0:
		var y := 3.8 * k
		casca.barra(o, u, .06, L - .06, y + .02, y + .13, 1.64, Mat.cod(Mat.CONCRETO, Mat.ACAB))
		casca.instancia(mods.idx["marquise"], o + u * L * .5, y, n, Vector3(L - .1, 1.0, 1.0), Mat.T_NORMAL * 64)
	elif R.perfil in ["centro", "copacabana", "zona_norte", "suburbio"] and int(e.pav) > 1 and L > 6.0 and rng.randf() < .3:
		casca.instancia(mods.idx["placa_vertical"], o + u * (r + s * (.2 if rng.randf() < .5 else nomes.size() - .2)), ht + .25, n, Vector3(1, .9, 1), Mat.T_LOJA * 64)

func _friso(F: Dictionary, y: float) -> void:
	casca.barra(F.o, F.u, 0.0, F.L, y + .02, y + .12, .1, Mat.cod(Mat.REBOCO, Mat.ACAB), true, false)
	casca.instancia(mods.idx["friso"], F.o + F.u * float(F.L) * .5, y, F.n, Vector3(F.L, 1, 1), 0)

func _alpendre(e: Dictionary, R: Dictionary, F: Dictionary, pe: float, z1: float, rng: RandomNumberGenerator) -> void:
	var L: float = F.L
	var nomes: Array = []
	if L > 1.3 and _colada(F.obs, L, 0.0, z1) < .6:
		for i in maxi(1, roundi(L / 2.6)): nomes.append("alpendre")
	_faixa(e, R, F, pe, z1, 0.0, z1, 1, nomes, .04, R.coroa, rng)

# ============================================================================================ galpões e celeiros
func _galpao(e: Dictionary, R: Dictionary, F: Dictionary, pe: float, z1: float, rng: RandomNumberGenerator) -> void:
	var L: float = F.L
	var rua: bool = F.papel <= ESQUINA
	var hb := minf(z1, 5.0 if z1 > 8.0 or R.terreo == "galpao" and z1 > 5.6 else 6.6)
	var nomes: Array = []
	var trios: Array = []
	if R.terreo == "celeiro":
		nomes = _colunas([""] if F.papel == FRENTE else R.lat, L, 3.4, .6, false)
		if F.papel == FRENTE and nomes.size() > 0: nomes[nomes.size() / 2] = "portao_industrial" if L > 5.0 else "porta_madeira"
		for q in nomes: trios.append(Mat.T_PORTA if q in ["portao_industrial", "porta_madeira"] else Mat.T_NORMAL)
	else:
		var jan: String = "vitro_arco" if R.arco else ("vitro_alto" if R.receita != "ind_metal" else "veneziana_industrial")
		nomes = _colunas([jan] if rng.randf() < .2 and not rua else ["", jan, "", ""], L, 5.6 if rua else 4.6, .6, false)
		var n := nomes.size()
		for i in n: trios.append(Mat.T_NORMAL)
		if e.tip == "hangar" and rua:
			for i in n: nomes[i] = "portao_industrial"
			trios = [Mat.T_PORTA]
		elif rua and n > 0:
			var passo := 6 if n > 6 else 9      # um portão a cada ~34 m
			for i in range(n / 2 % passo, n, passo):
				if F.papel == FRENTE or i == n / 2:
					nomes[i] = "portao_industrial"
					trios[i] = Mat.T_PORTA
		elif n > 2 and rng.randf() < .4: nomes[n / 2] = "portao_industrial"
	if trios.is_empty(): trios = [Mat.T_NORMAL]
	_faixa(e, R, F, pe, hb, 0.0, hb, 1, nomes, _margem(nomes, L, .6), R.parede, rng, "", trios)
	if z1 - hb > .02:
		var alto: Array = _colunas(["vitro_industrial"], L, 4.6, .6, false) if z1 - hb > 2.9 and R.terreo == "galpao" and rng.randf() < .3 else []
		_faixa(e, R, F, hb, z1, z1 - 3.1, 3.0, 1, alto, _margem(alto, L, .6), _sem_barra(R.parede), rng)
	if R.receita == "ind_tijolo" and not F.obs.is_empty() or R.receita == "ind_tijolo" and rua:   # as fiadas de concreto (cinta e verga)
		casca.barra(F.o, F.u, 0.0, L, hb - .12, hb + .1, .07, Mat.cod(Mat.CONCRETO, Mat.ACAB), true, false)
	if rng.randf() < .3 and not rua: casca.instancia(mods.idx["cano"], F.o + F.u * minf(.5, L * .5), 0.0, F.n, Vector3(1.4, z1, 1.4), 0)

# ============================================================================================ o coroamento
## A faixa do último pavimento ao topo e o que a remata: cornija e balaustrada, coroa déco, rufo, a beira da laje.
func _coroa(e: Dictionary, R: Dictionary, F: Dictionary, v: Dictionary, a: float, b: float, rng: RandomNumberGenerator, kv: int) -> void:
	var L: float = F.L
	var rua: bool = F.papel <= ESQUINA
	if b - a > .015: _lisa(F, a, b, R.coroa, R)
	var tampo: bool = v.c == "laje" or (v.p as PackedVector2Array).size() != 4
	if R.classe == "favela":
		if tampo and L > 1.0: casca.barra(F.o, F.u, -.08, L + .08, b - .13, b + .02, .14, Mat.cod(Mat.CONCRETO, Mat.ACAB))
		return
	if not tampo or not rua: return
	var livre := situacao(F.obs, L * .2, L * .8, b - .8, b) == 0
	if not livre: return
	var o: Vector2 = F.o
	var u: Vector2 = F.u
	var n: Vector2 = F.n
	match R.coroamento:
		"cornija":
			var y := b - maxf(b - a, .62)
			var e0: float = .46 if not F.viz[0].is_empty() and F.viz[0].papel <= ESQUINA else 0.0
			var e1: float = .46 if not F.viz[1].is_empty() and F.viz[1].papel <= ESQUINA else 0.0
			casca.barra(o, u, -e0 * .8, L + e1 * .8, y + .26, y + .54, .40, Mat.cod(Mat.REBOCO, Mat.ACAB))
			var x0 := -e0
			var x1 := L + e1
			casca.instancia(mods.idx["cornija"], o + u * (x0 + x1) * .5, y, n, Vector3(x1 - x0, 1, 1), 0)
			if float(R.ornato) > .5 and L > 3.0 and int(e.pav) <= 6:
				var k := maxi(1, roundi(L / 2.0))
				for i in k: casca.instancia(mods.idx["balaustrada"], o + u * L * (i + .5) / k - n * .14, b, n, Vector3(L / k / 2.0, .8, 1), 0)
				if float(R.ornato) > .62:
					for x in [.2, L - .2]: casca.instancia(mods.idx["pinha"], o + u * x - n * .14, b, n, Vector3(1.1, 1.1, 1.1), 0)
		"deco":
			for i in 3: casca.barra(o, u, 0.0, L, b - .16 - i * .22, b - .06 - i * .22, .07, Mat.cod(Mat.REBOCO, Mat.ACAB), true, false)
			if F.principal and L > 4.0:
				var k := clampf(L / 9.0, .8, 1.7)
				casca.instancia(mods.idx["coroa_deco"], o + u * L * .5 - n * .1, b - .35, n, Vector3(k * 1.3, k, 1), 0)
		_:
			casca.barra(o, u, 0.0, L, b - .14, b + .015, .06, Mat.cod(Mat.CONCRETO, Mat.ACAB), true, false)
			if kv == 0 and R.classe == "casa" and R.friso: _friso(F, a)

## As empenas cegas mais altas levam anúncio pintado; as outras, o cano da calha.
func _anuncio(e: Dictionary, R: Dictionary, F: Dictionary, z0: float, z1: float, rng: RandomNumberGenerator) -> void:
	var L: float = F.L
	if rng.randf() < .3: casca.instancia(mods.idx["cano"], F.o + F.u * .3, z0, F.n, Vector3(1.2, z1 - z0, 1.2), 0)
	if L < 7.0 or not (R.perfil in ["centro", "copacabana", "botafogo", "zona_norte", "suburbio"]) or rng.randf() > .3: return
	var base := z0
	for q in F.obs: base = maxf(base, minf(float(q[3]), z1))
	if z1 - base < 5.0: return
	var w := minf(L * .82, 11.0)
	casca.instancia(mods.idx["letreiro"], F.o + F.u * L * .5, z1 - 1.0 - w / 5.12, F.n, Vector3(w, w / 5.12, 1.0), 64 + int(R.letras[0]) + rng.randi() % int(R.letras[1]))
