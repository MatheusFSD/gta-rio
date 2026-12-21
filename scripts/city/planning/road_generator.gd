extends RefCounted
## Gerador da rede viária da planta v2, em ordem hierárquica e numa rede só (nenhuma grade por bairro):
##  1. vias dadas (expressas, arteriais, túneis, pontes) e estradas de menor custo (A*), vindas do plano;
##  2. marginais da Av. Brasil com acessos, ruas ao longo do muro do trem (barreiras físicas, não fronteiras);
##  3. coletoras: linhas de corrente do campo tensorial semeadas nas arteriais a cada ~300-450 m, que
##     atravessam bairros livremente, passam por viaduto sobre o trem e a Av. Brasil;
##  4. locais: linhas de corrente semeadas, perpendiculares, ao longo de cada rua já traçada, no espaçamento
##     local do campo; param em obstáculo, ao encostar numa paralela, ou (transversais) em T com a
##     probabilidade de desencontro do bairro; a ponta solta tenta encaixar numa rua à frente;
##  5. becos: na Maré pelo próprio campo (espaçamento mínimo, vagueio forte, largos vazios); no morro por
##     crescimento dendrítico seguindo a curva de nível; ramos sem saída intencionais na periferia.
## Cada linha traçada começa numa rua existente, então a rede nasce conectada. Linhas são dicionários
## {pts, cat, larg, nivel, via, nome, para, snap, intencional, fim_ok}; o grafo sai em road_graph.gd.
const Geo = preload("geo.gd")
const T = preload("terrain.gd")

const HC := 20.0

var terr
var campo
var rng := RandomNumberGenerator.new()
var _nz := FastNoiseLite.new()
var linhas: Array = []
var travessias: Array = []   # {p, tipo: viaduto|cancela, barreira: trem|expressa, linha}
var largos: Array = []       # [centro, raio]
var barreiras := {}          # "trem" / "expressa": PackedVector2Array
var hp := PackedVector2Array()
var hh := PackedVector2Array()
var hl := PackedInt32Array()
var grade := {}
var fila: Array = []
var _pend: Array = []
var _max_forcado := 0.0
var contagem := {}
var motivos := {}
var debug: Array = []   # [ponto, motivo] das sementes (para a planta de depuração)
var _sem := Vector2.ZERO

func _motivo(k: String) -> void:
	motivos[k] = motivos.get(k, 0) + 1
	debug.append([_sem, k])

func _init(t, c, semente: int) -> void:
	terr = t
	campo = c
	rng.seed = semente
	_nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_nz.frequency = 1.0
	_nz.seed = semente + 5

func adicionar(pts: PackedVector2Array, cat: String, larg: float, extra := {}) -> int:
	var l := {"pts": pts, "cat": cat, "larg": larg, "nivel": extra.get("nivel", 0), "via": extra.get("via", ""),
		"nome": extra.get("nome", ""), "para": extra.get("para", false), "snap": extra.get("snap", 1.5),
		"intencional": extra.get("intencional", false), "fim_ok": extra.get("fim_ok", false)}
	linhas.append(l)
	var i := linhas.size() - 1
	if l.nivel == 0: _registrar(i)
	contagem[cat] = contagem.get(cat, 0) + 1
	return i

# ------------------------------------------------------------------------------------ grade espacial
func _registrar(i: int) -> void:
	var pts: PackedVector2Array = linhas[i].pts
	if pts.size() < 2: return
	for s in pts.size() - 1:
		var a := pts[s]
		var b := pts[s + 1]
		var L := a.distance_to(b)
		if L < 1e-3: continue
		var d := (b - a) / L
		var k := maxi(1, ceili(L / 6.0))
		for j in k: _ponto(a.lerp(b, float(j) / k), d, i)
	_ponto(pts[pts.size() - 1], (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized(), i)

func _ponto(p: Vector2, d: Vector2, i: int) -> void:
	hp.append(p)
	hh.append(d)
	hl.append(i)
	var key := floori(p.x / HC) + 4096 * floori(p.y / HC)
	if not grade.has(key): grade[key] = []
	grade[key].append(hp.size() - 1)

func _celulas(p: Vector2, r: float) -> Array:
	var out := []
	for y in range(floori((p.y - r) / HC), floori((p.y + r) / HC) + 1):
		for x in range(floori((p.x - r) / HC), floori((p.x + r) / HC) + 1):
			var c = grade.get(x + 4096 * y)
			if c != null: out.append(c)
	return out

## O primeiro cruzamento do segmento a-b com uma rua já registrada (de outra linha): {p, linha, dir}.
func _cruza(a: Vector2, b: Vector2, eu: int, ignora: float) -> Dictionary:
	var best := {}
	var bd := INF
	var n := hp.size()
	for c in _celulas((a + b) * .5, a.distance_to(b) * .5 + 7.0):
		for j: int in c:
			var l := hl[j]
			if l == eu or j + 1 >= n or hl[j + 1] != l: continue
			var x = Geometry2D.segment_intersects_segment(a, b, hp[j], hp[j + 1])
			if x == null: continue
			var d := a.distance_to(x)
			if d < ignora or d >= bd: continue
			bd = d
			best = {"p": x, "linha": l, "dir": hh[j]}
	return best

## Há rua paralela a d a menos de r de q? frente: só conta o que está adiante ou ao lado.
func _paralela(q: Vector2, d: Vector2, eu: int, r: float, frente := false) -> bool:
	var r2 := r * r
	for c in _celulas(q, r):
		for j: int in c:
			if hl[j] == eu: continue
			var dq := hp[j] - q
			if dq.length_squared() > r2: continue
			if absf(hh[j].dot(d)) < .88: continue
			if frente and dq.dot(d) < -1.0: continue
			return true
	return false

## Já existe rua paralela a d no corredor à frente de p (até lat de cada lado, até lon adiante)?
func _paralela_adiante(p: Vector2, d: Vector2, lat: float, lon: float) -> bool:
	var c0 := p + d * lon * .5
	for c in _celulas(c0, sqrt(lat * lat + lon * lon * .25)):
		for j: int in c:
			var dq := hp[j] - p
			var ao_longo := dq.dot(d)
			if ao_longo < 1.0 or ao_longo > lon: continue
			if absf(dq.cross(d)) > lat: continue
			if absf(hh[j].dot(d)) < .88: continue
			return true
	return false

func _perto_de_rua(q: Vector2, r: float) -> bool:
	for c in _celulas(q, r):
		for j: int in c:
			if hp[j].distance_squared_to(q) < r * r: return true
	return false

func _em_largo(q: Vector2) -> bool:
	for lg in largos:
		if q.distance_squared_to(lg[0]) < lg[1] * lg[1]: return true
	return false

func _livre(q: Vector2, cat: String) -> bool:
	if terr.classe(q) != T.TERRA: return false
	if terr.barreira(q) != 0: return false
	if not largos.is_empty() and _em_largo(q): return false
	return campo.val("dens", q) >= (.35 if cat == "coletora" else .5)

func _chao(q: Vector2) -> bool:
	return terr.classe(q) == T.TERRA and terr.barreira(q) == 0

# ------------------------------------------------------------------------------------ traçado
## Uma meia rua: de p0 na direção d0, seguindo o campo pelo método do ponto médio (RK2), até parar.
## Devolve {pts, fim, comp}: fim "cruz" quando acabou numa rua (cruzamento em T ou encaixe).
func _meia(p0: Vector2, d0: Vector2, cat: String, eu: int) -> Dictionary:
	var col := cat == "coletora"
	var beco := cat == "beco"
	var passo := 4.0 if beco else 6.0
	var pts := PackedVector2Array([p0])
	var p := p0
	var d := d0
	var comp := 0.0
	var maxlen: float = 2400.0 if col else campo.val("maxlen", p0) * rng.randf_range(.75, 1.25)
	if _max_forcado > 0.0: maxlen = _max_forcado
	var fim := "livre"
	var k := 0
	var cos_curva := cos(deg_to_rad(26.0 if beco else 17.0))
	var transversal: bool = not col and not campo.longa(p0, d0)
	while comp < maxlen:
		var d1: Vector2 = campo.direcao(p, d)
		var d2: Vector2 = campo.direcao(p + d1 * passo * .5, d1)
		var wv: float = campo.val("wander", p)
		if wv > .001: d2 = d2.rotated(_nz.get_noise_2d(float(eu) * 13.37, comp / 28.0) * wv)
		if d2.dot(d) < cos_curva:
			fim = "curva"
			break
		var q := p + d2 * passo
		if not _livre(q, cat) or not _livre(p + d2 * passo * .5, cat):
			if col:
				var s := _salto(p, d2, eu)
				if not s.is_empty():
					pts.append(s.p)
					comp += p.distance_to(s.p)
					p = s.p
					d = d2
					k += 1
					continue
			fim = "obst"
			var cq: int = terr.classe(q)
			if cq != T.TERRA or terr.barreira(q) != 0: fim = "natural"   # pé do morro, mar, lagoa, trem
			break
		var x := _cruza(p, q, eu, .5 if k == 0 else 0.0)
		if not x.is_empty():
			var l: Dictionary = linhas[x.linha]
			pts.append(x.p)
			if absf(d2.dot(x.dir)) > .86:   # chegou a menos de 30° da outra: para nela
				fim = "cruz"
				break
			if not col and l.para:
				fim = "cruz"
				break
			if transversal and comp > 18.0 and rng.randf() < campo.val("desenc", x.p):
				fim = "cruz"
				break
		if k % 2 == 1:
			var dt := clampf(campo.espaco(q, d2) * .5, 5.0, 40.0)
			if col: dt = clampf(campo.val("col", q) * .22, 15.0, 60.0)
			if _paralela(q, d2, eu, dt):
				fim = "sep"
				break
		pts.append(q)
		p = q
		d = d2
		comp += passo
		k += 1
	if fim != "cruz" and fim != "curva":
		var sn = _encaixe(p, d, eu, cat)
		if sn != null:
			pts.append(sn)
			comp += p.distance_to(sn)
			fim = "cruz"
	return {"pts": pts, "fim": fim, "comp": comp}

## A ponta solta segue reta até uma rua à frente (que não seja quase paralela), se houver chão.
func _encaixe(p: Vector2, d: Vector2, eu: int, cat: String):
	var alcance: float = 45.0 if cat == "coletora" else clampf(campo.espaco(p, d) * .6, 8.0, 30.0)
	var a := p
	var t := 0.0
	while t < alcance:
		var b := a + d * 3.0
		var x := _cruza(a, b, eu, 0.0)
		if not x.is_empty():
			if absf(d.dot(x.dir)) > .86: return null
			return x.p
		if not _chao(b): return null
		a = b
		t += 3.0
	return null

## Coletora atravessando o trem ou a Av. Brasil: segue reta por cima (viaduto) ou pela cancela, se o ângulo
## é bom, há chão do outro lado e não há outra travessia perto.
func _salto(p: Vector2, d: Vector2, eu: int) -> Dictionary:
	var q0 := p + d * 6.0
	var b: int = terr.barreira(q0)
	if b == 0 or terr.classe(q0) != T.TERRA: return {}
	var tipo := "trem" if b & T.B_TREM else "expressa"
	var linha: PackedVector2Array = barreiras[tipo]
	var info := Geo.perto(q0, linha)
	var tan: Vector2 = (linha[info[2] + 1] - linha[info[2]]).normalized()
	if absf(tan.dot(d)) > .6: return {}
	var minimo := 300.0 if tipo == "trem" else 420.0
	for t in travessias + _pend:
		if t.barreira == tipo and t.p.distance_to(info[1]) < minimo: return {}
	var q := p
	var s := 0.0
	while s < 90.0:
		q += d * 3.0
		s += 3.0
		if terr.barreira(q) == 0: break
	if s >= 90.0: return {}
	q += d * 4.0
	if not _livre(q, "coletora"): return {}
	var tipo_t := "cancela" if tipo == "trem" and rng.randf() < .35 else "viaduto"
	_pend.append({"p": info[1], "tipo": tipo_t, "barreira": tipo, "linha": eu})
	return {"p": q}

## Sementes de ruas filhas ao longo da linha i, dos dois lados, no espaçamento local (perpendiculares a ela,
## na direção do campo). O segundo lado é defasado pelo desencontro do bairro.
func _semear(i: int, cat: String) -> void:
	var L: Dictionary = linhas[i]
	if L.nivel != 0: return
	var pts := Geo.reamostrar(L.pts, 4.0)
	if pts.size() < 3: return
	var fase := rng.randf()
	for lado in [1.0, -1.0]:
		var acc := -1.0
		var esp_ini := 0.0
		for j in range(1, pts.size() - 1):
			var p := pts[j]
			var t := (pts[j + 1] - pts[j - 1]).normalized()
			var dfilho: Vector2 = campo.direcao(p, Vector2(-t.y, t.x) * lado)
			var esp: float = campo.val("col", p) if cat == "coletora" else campo.espaco(p, dfilho)
			if acc < 0.0:
				esp_ini = esp
				var f := fase if lado > 0.0 else fposmod(fase + campo.val("desenc", p) * rng.randf() * .6, 1.0)
				acc = esp * (1.0 - f)
			acc += 4.0
			if acc < esp: continue
			acc = 0.0
			if cat == "coletora" and esp < 100.0: continue
			if absf(dfilho.dot(t)) > .5: continue
			fila.append([p, dfilho, cat])

func _processar() -> void:
	var qi := 0
	while qi < fila.size():
		var s: Array = fila[qi]
		qi += 1
		var p: Vector2 = s[0]
		var d: Vector2 = s[1]
		var cat: String = s[2]
		if cat == "local" and campo.val("larg", p) < 5.0: cat = "beco"
		_sem = p
		if not _livre(p + d * 3.0, cat):
			_motivo("chao")
			continue
		var esp: float = campo.val("col", p) if cat == "coletora" else campo.espaco(p, d)
		if cat == "coletora" and esp < 100.0: continue
		if _paralela_adiante(p, d, esp * .5, minf(esp, 70.0)):
			_motivo("paralela")
			continue
		var eu := linhas.size()
		_pend.clear()
		var r := _meia(p, d, cat, eu)
		var minimo := 60.0 if cat == "coletora" else (8.0 if cat == "beco" else clampf(esp * .35, 12.0, 40.0))
		_motivo(cat + "_fim_" + String(r.fim))
		if r.comp < minimo:
			_motivo(cat + "_curta")
			continue
		var larg: float = 12.0 if cat == "coletora" else campo.val("larg", p)
		var catf := cat
		var intenc: bool = r.fim != "cruz" and (campo.val("beco", p) > .5 or r.fim == "natural")
		adicionar(Geo.rdp(r.pts, .35), catf, larg, {"intencional": intenc})
		travessias.append_array(_pend)
		_pend.clear()
		_semear(eu, cat if cat != "beco" else "local")
	fila.clear()

# ------------------------------------------------------------------------------------ etapas
## Paralelas a uma barreira (a marginal da Av. Brasil, a rua do muro do trem), só onde há cidade em volta.
func paralelas(linha: PackedVector2Array, off: float, cat: String, larg: float, nome: String, min_len: float) -> Array:
	var novas := []
	var base := Geo.reamostrar(linha, 6.0)
	for lado in [1.0, -1.0]:
		var pts := Geo.paralela(base, off * lado)
		var run := PackedVector2Array()
		for i in pts.size() + 1:
			var ok := i < pts.size() and _livre(pts[i], "local")
			if ok:
				run.append(pts[i])
				continue
			if Geo.comprimento(run) >= min_len:
				novas.append(adicionar(Geo.rdp(run, .4), cat, larg, {"nome": nome, "para": true, "via": nome}))
			run = PackedVector2Array()
	return novas

## Acessos inclinados da marginal para a expressa (e de volta), a cada ~intervalo metros, e nas duas pontas
## da marginal (ela desemboca na expressa em vez de acabar).
func acessos(marginais: Array, expressa: PackedVector2Array, intervalo: float) -> void:
	for i: int in marginais:
		var pts := Geo.reamostrar(linhas[i].pts, 5.0)
		if pts.size() > 12:
			for ponta in [[pts[pts.size() - 1], pts[pts.size() - 1] - pts[pts.size() - 6]], [pts[0], pts[0] - pts[5]]]:
				var t: Vector2 = (ponta[1] as Vector2).normalized()
				var alvo0: Vector2 = Geo.perto(ponta[0] + t * 60.0, expressa)[1]
				var ok := true
				for q in Geo.reamostrar(PackedVector2Array([ponta[0], alvo0]), 4.0):
					if terr.classe(q) == T.AGUA: ok = false
				if ok: adicionar(PackedVector2Array([ponta[0], alvo0]), "acesso", 7.0, {"snap": 2.0})
		var L := Geo.comprimento(pts)
		if L < intervalo * .6: continue
		var s := 0.0
		var prox := intervalo * .5
		for j in range(1, pts.size()):
			s += pts[j].distance_to(pts[j - 1])
			if s < prox or j + 14 >= pts.size(): continue
			prox = s + intervalo
			var alvo: Vector2 = Geo.perto(pts[j + 14], expressa)[1]
			adicionar(PackedVector2Array([pts[j], alvo]), "acesso", 7.0, {"snap": 2.0})

func coletoras() -> void:
	for i in linhas.size():
		if linhas[i].nivel == 0 and linhas[i].cat in ["arterial", "estrada", "coletora"]: _semear(i, "coletora")
	_processar()

## Os largos e campinhos das favelas: círculos onde nenhuma viela entra (espaço comunitário).
func gerar_largos() -> void:
	var passo := 85.0
	var y := 40.0
	while y < terr.size.y:
		var x := 40.0
		while x < terr.size.x:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
			if campo.val("largos", p) > .6 and terr.classe(p) == T.TERRA and rng.randf() < .5:
				var r := rng.randf_range(12.0, 24.0)
				if not _perto_de_rua(p, r + 5.0): largos.append([p, r])
			x += passo
		y += passo

func locais() -> void:
	for i in linhas.size():
		if linhas[i].nivel == 0 and linhas[i].cat in ["arterial", "estrada", "coletora", "local", "terra"]: _semear(i, "local")
	_processar()

## Ramos curtos sem saída (intencionais) saindo das ruas locais onde o bairro cresce por ramificação.
func ramos() -> void:
	var n := linhas.size()
	for i in n:
		var L: Dictionary = linhas[i]
		if L.cat != "local" and L.cat != "beco": continue
		var pts := Geo.reamostrar(L.pts, 6.0)
		var acc := rng.randf() * 60.0
		for j in range(1, pts.size() - 1):
			acc += 6.0
			if acc < 60.0: continue
			acc = 0.0
			var p := pts[j]
			var pr: float = campo.val("ramo", p)
			if pr < .05 or rng.randf() > pr: continue
			var t := (pts[j + 1] - pts[j - 1]).normalized()
			var d := Vector2(-t.y, t.x) * (1.0 if rng.randf() < .5 else -1.0)
			d = d.rotated(rng.randf_range(-.35, .35))
			if not _livre(p + d * 4.0, "local") or _paralela(p + d * 3.0, d, -1, 14.0, true): continue
			var eu := linhas.size()
			_max_forcado = rng.randf_range(24.0, 55.0)
			var r := _meia(p, d, "beco", eu)
			_max_forcado = 0.0
			if r.comp < 14.0: continue
			adicionar(Geo.rdp(r.pts, .35), "beco", 4.0, {"intencional": true})

## Becos do morro: crescimento dendrítico a partir das ruas no pé da encosta, seguindo a curva de nível
## com alguma subida, ramificando; param na borda da área, no barranco íngreme ou ao tocar outro beco.
func dendritica(area: PackedVector2Array) -> void:
	var box := Geo.caixa(area).grow(16.0)
	var raizes: Array = []
	for j in hp.size():
		var p := hp[j]
		if not box.has_point(p) or Geometry2D.is_point_in_polygon(p, area): continue
		var dist: float = Geo.perto(p, area + PackedVector2Array([area[0]]))[0]
		if dist > 30.0: continue
		var longe := true
		for r in raizes:
			if r.distance_to(p) < 16.0:
				longe = false
				break
		if longe: raizes.append(p)
	var centro := Geo.ponto_interno(area)
	var ramos_f: Array = []
	for r: Vector2 in raizes: ramos_f.append([r, (centro - r).normalized(), 0])
	var qi := 0
	while qi < ramos_f.size() and qi < 400:
		var b: Array = ramos_f[qi]
		qi += 1
		var p: Vector2 = b[0]
		var d: Vector2 = b[1]
		var prof: int = b[2]
		var eu := linhas.size()
		var pts := PackedVector2Array([p])
		var comp := 0.0
		var filhos: Array = []
		var prox_ramo := rng.randf_range(10.0, 18.0)
		var lado_sobe := 1.0 if rng.randf() < .5 else -1.0
		var maxlen := rng.randf_range(60.0, 130.0) / (1.0 + prof * .3)
		while comp < maxlen:
			var g: Vector2 = terr.gradiente(p)
			var sobe := g.normalized() if g.length() > 1e-4 else d
			var nivel := Vector2(-sobe.y, sobe.x)
			if nivel.dot(d) < 0.0: nivel = -nivel
			var alvo := (nivel * .85 + sobe * (.45 if prof % 2 == 0 else .1) * lado_sobe).normalized()
			if prof == 0 and not Geometry2D.is_point_in_polygon(p, area): alvo = (centro - p).normalized()
			d = d.lerp(alvo, .3).normalized().rotated(_nz.get_noise_2d(float(eu) * 7.1, comp / 14.0) * .5)
			var q := p + d * 3.5
			var c: int = terr.classe(q)
			if c != T.ENCOSTA and c != T.TERRA: break
			if not Geometry2D.is_point_in_polygon(q, area) and (prof > 0 or comp > 40.0): break
			if g.length() > 2.6: break
			var x := _cruza(p, q, eu, .5 if pts.size() == 1 else 0.0)
			if not x.is_empty():
				pts.append(x.p)
				break
			if pts.size() % 2 == 0 and _paralela(q, d, eu, 4.5): break
			pts.append(q)
			p = q
			comp += 3.5
			if comp > prox_ramo and prof < 4:
				prox_ramo = comp + rng.randf_range(10.0, 20.0)
				if rng.randf() < .75:
					var sinal := 1.0 if rng.randf() < .5 else -1.0
					filhos.append([p, d.rotated(sinal * rng.randf_range(1.15, 1.75)), prof + 1])
		if Geo.comprimento(pts) < 7.0: continue
		var cat := "beco" if prof <= 1 else "viela"
		adicionar(Geo.rdp(pts, .3), cat, 3.0 if prof <= 1 else 2.2, {"intencional": true})
		ramos_f.append_array(filhos)

## Onde as vias cruzam o trem: viaduto para expressa, arterial e estrada; o que vier de terra, cancela.
## (As coletoras já registraram a sua ao saltar a barreira.)
func travessias_trem(trem: PackedVector2Array) -> void:
	for i in linhas.size():
		var L: Dictionary = linhas[i]
		if L.nivel != 0 or not L.cat in ["expressa", "arterial", "estrada", "terra"]: continue
		var pts: PackedVector2Array = L.pts
		for s in pts.size() - 1:
			for k in trem.size() - 1:
				var x = Geometry2D.segment_intersects_segment(pts[s], pts[s + 1], trem[k], trem[k + 1])
				if x != null:
					travessias.append({"p": x, "tipo": "cancela" if L.cat == "terra" else "viaduto", "barreira": "trem", "linha": i})
