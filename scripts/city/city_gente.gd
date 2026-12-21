extends RefCounted
## Quem anda nas calçadas. São sempre QUANTOS pedestres (sim.civilians), reaproveitados: quem fica longe do herói, ou
## morto fora da vista, some e volta como outra pessoa sorteada (Pessoa.sortear) numa calçada perto dele, de preferência
## fora da tela. Assim a ilha inteira tem gente com o custo de um grupo só.
##
## O caminho é o contorno da quadra afastado para o meio da calçada, onde a rua ao lado tem calçada de verdade; a volta
## inteira quando dá, senão um trecho de ida e volta. Onde a quadra não encosta na rua, segue a própria calçada. Sai de assets/mapa_v3/contexto.dat uma vez (~1 s) e fica guardado em
## calcadas.dat, com a versão do mapa.
const Volumetria = preload("res://scripts/city/volumetria/volumetria.gd")
const Geo = preload("res://scripts/city/planning/geo.gd")
const VERSAO := 2
const DADOS := "res://assets/mapa_v3/calcadas.dat"
const QUANTOS := 18
const NASCE := Vector2(28.0, 85.0)   # m do herói onde alguém aparece
const LONGE := 95.0                  # m do herói além dos quais a pessoa é reaproveitada
const MORTO_LONGE := 45.0            # o corpo fora da vista some a partir daqui...
const MORTO_T := 20.0                # ...depois de tantos segundos
const TROCAS := 2                    # reaproveitados por vez (cada um custa ~0,1 ms)
const CALCADA_MIN := 1.1             # m
const AFASTA := .75                  # m da beira do lote
const TRECHO_MIN := 25.0             # m
const CEL := 32.0
var sim
var rng := RandomNumberGenerator.new()
var pessoas: Array[Pessoa] = []
var lacos: Array = []                # {pts: PackedVector2Array, fechado: bool}
var grade := {}                      # Vector2i -> Array de [laco, ponto]

func _init(simulacao) -> void:
	sim = simulacao
	rng.randomize()
	lacos = _calcadas(int(sim.layout.get("versao_v3", 0)))
	for l in lacos.size():
		var pts: PackedVector2Array = lacos[l].pts
		for i in pts.size():
			var c := Vector2i((pts[i] / CEL).floor())
			if not grade.has(c): grade[c] = []
			grade[c].append([l, i])
	# Lugares para a simulação criar as pessoas (reset); povoar() as espalha.
	var entradas: Array = []
	for i in (QUANTOS if not lacos.is_empty() else 0):
		entradas.append({"p": sim.layout.start, "route": [sim.layout.start], "leg": 0, "dir": 1})
		pessoas.append(Pessoa.sortear(rng))
	sim.layout.civilians = entradas

## Todos de uma vez, em volta do herói (começo e renascer): aqui podem nascer à vista. Devolve quem mudou.
func povoar() -> Array[int]:
	var mudou: Array[int] = []
	for i in pessoas.size():
		if not _colocar(i, Callable(), 14.0): sim.civilians[i].p = Vector2(-1000, -1000 - i)
		mudou.append(i)
	return mudou

## De tempos em tempos (city.gd): reaproveita quem ficou para trás. visivel(p) diz se um ponto está na tela.
func atualizar(visivel: Callable) -> Array[int]:
	var mudou: Array[int] = []
	for i in pessoas.size():
		if mudou.size() >= TROCAS: break
		var c: Dictionary = sim.civilians[i]
		var d := (c.p as Vector2).distance_to(sim.player.p)
		var troca := d > LONGE
		if not c.alive and not troca: troca = d > MORTO_LONGE and float(c.death_age) > MORTO_T and not visivel.call(c.p)
		if troca and _colocar(i, visivel, NASCE.x): mudou.append(i)
	return mudou

func _colocar(i: int, visivel: Callable, perto: float) -> bool:
	var h: Vector2 = sim.player.p
	var candidatos: Array = []
	var a := Vector2i(((h - Vector2.ONE * NASCE.y) / CEL).floor())
	var b := Vector2i(((h + Vector2.ONE * NASCE.y) / CEL).floor())
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1): candidatos.append_array(grade.get(Vector2i(x, y), []))
	for tentativa in 14:
		if candidatos.is_empty(): return false
		var k: Array = candidatos[rng.randi_range(0, candidatos.size() - 1)]
		var laco: Dictionary = lacos[k[0]]
		var p: Vector2 = laco.pts[k[1]]
		var d := p.distance_to(h)
		if d < perto or d > NASCE.y or (visivel.is_valid() and visivel.call(p)) or sim.blocked(p): continue
		if sim.civilians.any(func(o): return (o.p as Vector2).distance_to(p) < 3.0): continue
		_nascer(i, laco, int(k[1]))
		return true
	return false

func _nascer(i: int, laco: Dictionary, onde: int) -> void:
	var quem := Pessoa.sortear(rng)
	pessoas[i] = quem
	var volta: PackedVector2Array = laco.pts.duplicate()
	if not laco.fechado:
		for k in range(volta.size() - 2, 0, -1): volta.append(volta[k])   # ida e volta
	var c: Dictionary = sim.civilians[i]
	var dir := 1 if rng.randf() < .5 else -1
	var leg := posmod(onde + dir, volta.size())
	c.merge({"p": volta[onde], "loop": volta, "leg": leg, "dir": dir, "angle": (volta[leg] - volta[onde]).angle(), "alive": true, "state": "calm",
		"alerted": false, "flee_t": 0.0, "moving": false, "velocity": Vector2.ZERO, "death_age": 0.0, "gore": "", "down": 0.0, "rising": 0.0,
		"push": Vector2.ZERO, "surra": 0.0, "preso_t": 0.0, "floored": false, "speed": quem.passo(), "fuga": quem.fuga(), "massa": quem.massa()}, true)

# ------------------------------------------------------------------------------------ as calçadas

static func _calcadas(base: int) -> Array:
	if FileAccess.file_exists(DADOS):
		var f := FileAccess.open(DADOS, FileAccess.READ)
		var d: Variant = f.get_var()
		f.close()
		if d is Dictionary and int((d as Dictionary).get("versao", 0)) == VERSAO and int((d as Dictionary).get("base", 0)) == base: return d.lacos
	if not FileAccess.file_exists(Volumetria.CONTEXTO): return []
	var lacos := _gerar(Volumetria.contexto())
	var g := FileAccess.open(DADOS, FileAccess.WRITE)
	if g:
		g.store_var({"versao": VERSAO, "base": base, "lacos": lacos})
		g.close()
	return lacos

static func _gerar(ctx: Dictionary) -> Array:
	# Os trechos de rua com calçada, no chão, numa grade: [a, b, meia, ext].
	var ruas := {}
	for v in ctx.vias:
		if float(v.ext) - float(v.meia) < CALCADA_MIN or v.cat in ["expressa", "ponte", "tunel", "acesso"]: continue
		var pts: PackedVector2Array = v.pts
		var s := 0.0
		for i in pts.size() - 1:
			var passo := pts[i].distance_to(pts[i + 1])
			var meio := s + passo * .5
			s += passo
			if (v.elevado + v.tunel).any(func(f: Vector2): return meio > f.x - 4.0 and meio < f.y + 4.0): continue
			var bb := Rect2(pts[i], Vector2.ZERO).expand(pts[i + 1]).grow(float(v.ext) + 2.0)
			var item := [pts[i], pts[i + 1], float(v.meia), float(v.ext)]
			for x in range(floori(bb.position.x / CEL), floori(bb.end.x / CEL) + 1):
				for y in range(floori(bb.position.y / CEL), floori(bb.end.y / CEL) + 1):
					var c := Vector2i(x, y)
					if not ruas.has(c): ruas[c] = []
					ruas[c].append(item)
	var out: Array = []
	for q in ctx.quadras:
		var poly: PackedVector2Array = q.pts
		if poly.size() < 3: continue
		if Geometry2D.is_polygon_clockwise(poly):
			poly = poly.duplicate()
			poly.reverse()
		var fora := Geo.maior(Geometry2D.offset_polygon(poly, AFASTA, Geometry2D.JOIN_ROUND))
		if fora.size() < 3: continue
		fora = Geo.rdp(fora, .06)
		if fora.size() < 3: continue
		fora.append(fora[0])
		var linha := Geo.reamostrar(fora, 3.0)
		if linha.size() > 1 and linha[0].distance_to(linha[-1]) < 1.0: linha.remove_at(linha.size() - 1)
		var n := linha.size()
		if n < 8: continue
		var boa: Array[bool] = []
		for p in linha: boa.append(_na_calcada(p, ruas))
		if not boa.has(false):
			out.append({"pts": linha, "fechado": true})
			continue
		# Trechos seguidos de calçada, dando a volta a partir de um ponto sem ela.
		var de := boa.find(false)
		var trecho := PackedVector2Array()
		for k in range(1, n + 1):
			var i := (de + k) % n
			if boa[i]: trecho.append(linha[i])
			else:
				if Geo.comprimento(trecho) >= TRECHO_MIN: out.append({"pts": trecho, "fechado": false})
				trecho = PackedVector2Array()
	# Onde a quadra não encosta na rua (a orla, os lotes grandes da Barra): a própria calçada, de cada lado do eixo.
	var feito := {}
	for l in out:
		for p in l.pts: feito[Vector2i((p / 4.0).round())] = true
	for v in ctx.vias:
		if float(v.ext) - float(v.meia) < CALCADA_MIN or v.cat in ["expressa", "ponte", "tunel", "acesso"]: continue
		for lado in [-1.0, 1.0]:
			var linha := Geo.reamostrar(Geo.paralela(v.pts, lado * (float(v.meia) + float(v.ext)) * .5), 3.0)
			var trecho := PackedVector2Array()
			for i in linha.size() + 1:
				var serve := i < linha.size() and _na_calcada(linha[i], ruas)
				if serve:
					var c := Vector2i((linha[i] / 4.0).round())
					for x in [-1, 0, 1]:
						for y in [-1, 0, 1]: serve = serve and not feito.has(c + Vector2i(x, y))
				if serve: trecho.append(linha[i])
				else:
					if Geo.comprimento(trecho) >= TRECHO_MIN: out.append({"pts": trecho, "fechado": false})
					trecho = PackedVector2Array()
	return out

static func _na_calcada(p: Vector2, ruas: Dictionary) -> bool:
	var na_borda := false
	for r in ruas.get(Vector2i((p / CEL).floor()), []):
		var d := Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p)
		if d < float(r[2]) + .2: return false   # no asfalto de alguma rua
		# Na esquina a calçada faz a curva por fora das duas ruas: a folga ali é maior.
		if d < float(r[3]) + 2.2: na_borda = true
	return na_borda
