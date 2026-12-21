extends RefCounted
## Terreno da planta v2, em grade: a classe do chão a cada 5 m (água, terra, serra, morro, lagoa, praia,
## pista, orla, encosta ocupada), as barreiras lineares (trem, via expressa) e uma altitude a cada 10 m.
## Não há topografia de verdade: a altitude sobe suave a partir do pé do relevo (distância até a borda, por
## chanfro 3-4), o que basta para as estradas de serra serpentearem e os becos do morro seguirem a curva de nível.
## Traz também o A* de menor custo (distância, rampa, relevo, barreira, água intransponível).
const Geo = preload("geo.gd")

const AGUA := 0
const TERRA := 1
const SERRA := 2
const MORRO := 3
const LAGOA := 4
const PRAIA := 5
const PISTA := 6
const ENCOSTA := 7   # a favela do morro: chão ocupável (becos), com a altitude do morro
const ORLA := 8      # os 6 m junto ao mar: terra, mas nenhuma rua encosta na água
const NOMES := ["agua", "terra", "serra", "morro", "lagoa", "praia", "pista", "encosta", "orla"]

const B_TREM := 1
const B_EXPRESSA := 2

var size := Vector2.ZERO
var cel := 5.0
var w := 0
var h := 0
var cls := PackedByteArray()
var bar := PackedByteArray()
var rel := PackedByteArray()   # o desenho cru do relevo (1 serra, 2 morro), com a encosta da favela
var acel := 10.0
var aw := 0
var ah := 0
var alt := PackedFloat32Array()
var tipo_a := PackedByteArray()   # A*: 0 intransponível, 1 terra, 2 relevo
var bar_a := PackedByteArray()
var _hf := PackedFloat32Array()
var _hi := PackedInt32Array()

func _init(sz: Vector2) -> void:
	size = sz
	w = ceili(sz.x / cel)
	h = ceili(sz.y / cel)
	cls.resize(w * h)
	bar.resize(w * h)
	rel.resize(w * h)
	aw = ceili(sz.x / acel)
	ah = ceili(sz.y / acel)

func classe(p: Vector2) -> int:
	var x := int(p.x / cel)
	var y := int(p.y / cel)
	if p.x < 0.0 or p.y < 0.0 or x >= w or y >= h: return AGUA
	return cls[y * w + x]

func barreira(p: Vector2) -> int:
	var x := int(p.x / cel)
	var y := int(p.y / cel)
	if p.x < 0.0 or p.y < 0.0 or x >= w or y >= h: return 0
	return bar[y * w + x]

func relevo(p: Vector2) -> int:
	var x := int(p.x / cel)
	var y := int(p.y / cel)
	if p.x < 0.0 or p.y < 0.0 or x >= w or y >= h: return 0
	return rel[y * w + x]

## Pinta o polígono (scanline, par-ímpar). alvo 0: classe (só onde a classe atual está em so_em, se dado);
## 1: OU de bits nas barreiras; 2: relevo cru.
func pintar(poly: PackedVector2Array, valor: int, alvo := 0, so_em: Array = []) -> void:
	var n := poly.size()
	if n < 3: return
	var ymin := INF
	var ymax := -INF
	for q in poly:
		ymin = minf(ymin, q.y)
		ymax = maxf(ymax, q.y)
	var r0 := maxi(0, floori(ymin / cel))
	var r1 := mini(h - 1, ceili(ymax / cel))
	var xs := PackedFloat32Array()
	for r in range(r0, r1 + 1):
		var y := (r + .5) * cel
		xs.clear()
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			if (a.y <= y) != (b.y <= y): xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
		if xs.size() < 2: continue
		xs.sort()
		var k := 0
		var base := r * w
		while k + 1 < xs.size():
			var c0 := maxi(0, ceili(xs[k] / cel - .5))
			var c1 := mini(w - 1, floori(xs[k + 1] / cel - .5))
			for c in range(c0, c1 + 1):
				var i := base + c
				if alvo == 0:
					if so_em.is_empty() or so_em.has(cls[i]): cls[i] = valor
				elif alvo == 1: bar[i] = bar[i] | valor
				else: rel[i] = valor
			k += 2

## Monta a grade. Todos os polígonos já suavizados; praias e pista como polígonos; trem e expressas como linhas.
func construir(ilha: PackedVector2Array, serra: PackedVector2Array, morros: Array, favela: PackedVector2Array,
		lagoa: PackedVector2Array, praias: Array, pista: Array, trem: PackedVector2Array, expressas: Array) -> void:
	pintar(ilha, ORLA)
	for p in Geo.solidos(Geometry2D.offset_polygon(ilha, -6.0)): pintar(p, TERRA)
	pintar(serra, SERRA, 0, [TERRA, ORLA])
	pintar(serra, 1, 2)
	for m: PackedVector2Array in morros:
		pintar(m, MORRO, 0, [TERRA, ORLA])
		pintar(m, 2, 2)
	pintar(favela, ENCOSTA, 0, [MORRO, TERRA])
	pintar(favela, 2, 2)
	pintar(lagoa, LAGOA)
	for pr: PackedVector2Array in praias: pintar(pr, PRAIA, 0, [TERRA, ORLA])
	for pp: PackedVector2Array in pista: pintar(pp, PISTA)
	for p in Geo.faixa(trem, 10.0, true): pintar(p, B_TREM, 1)
	for e: PackedVector2Array in expressas:
		for p in Geo.faixa(e, 22.0, true): pintar(p, B_EXPRESSA, 1)
	_altitude()
	_custos()

func _altitude() -> void:
	var n := aw * ah
	var dentro := PackedFloat32Array()
	var fora := PackedFloat32Array()
	var tipo := PackedByteArray()
	dentro.resize(n)
	fora.resize(n)
	tipo.resize(n)
	for y in ah:
		for x in aw:
			var i := y * aw + x
			var r := relevo(Vector2((x + .5) * acel, (y + .5) * acel))
			tipo[i] = r
			dentro[i] = 1e9 if r > 0 else 0.0
			fora[i] = 0.0 if r > 0 else 1e9
	dentro = _chanfro(dentro)
	fora = _chanfro(fora)
	var nz := FastNoiseLite.new()
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.frequency = 1.0 / 170.0
	nz.seed = 77
	alt.resize(n)
	for y in ah:
		for x in aw:
			var i := y * aw + x
			var p := Vector2((x + .5) * acel, (y + .5) * acel)
			if tipo[i] > 0:
				var serra := tipo[i] == 1
				var amp := 230.0 if serra else 110.0
				var raio := 260.0 if serra else 90.0
				alt[i] = 20.0 + amp * smoothstep(0.0, raio, dentro[i]) * (.82 + .18 * nz.get_noise_2d(p.x, p.y))
			else:
				alt[i] = 20.0 * exp(-fora[i] / 60.0) + 1.5 * nz.get_noise_2d(p.x, p.y)

## Transformada de distância por chanfro (duas passadas, vizinhança 8): metros até a célula zero mais próxima.
func _chanfro(src: PackedFloat32Array) -> PackedFloat32Array:
	var d := src.duplicate()
	var a := acel
	var b := acel * 1.4142
	for y in ah:
		for x in aw:
			var i := y * aw + x
			var v := d[i]
			if v == 0.0: continue
			if x > 0: v = minf(v, d[i - 1] + a)
			if y > 0:
				v = minf(v, d[i - aw] + a)
				if x > 0: v = minf(v, d[i - aw - 1] + b)
				if x < aw - 1: v = minf(v, d[i - aw + 1] + b)
			d[i] = v
	for y in range(ah - 1, -1, -1):
		for x in range(aw - 1, -1, -1):
			var i := y * aw + x
			var v := d[i]
			if v == 0.0: continue
			if x < aw - 1: v = minf(v, d[i + 1] + a)
			if y < ah - 1:
				v = minf(v, d[i + aw] + a)
				if x < aw - 1: v = minf(v, d[i + aw + 1] + b)
				if x > 0: v = minf(v, d[i + aw - 1] + b)
			d[i] = v
	return d

func altitude(p: Vector2) -> float:
	var fx := clampf(p.x / acel - .5, 0.0, aw - 1.001)
	var fy := clampf(p.y / acel - .5, 0.0, ah - 1.001)
	var x0 := int(fx)
	var y0 := int(fy)
	var tx := fx - x0
	var ty := fy - y0
	var i := y0 * aw + x0
	return lerpf(lerpf(alt[i], alt[i + 1], tx), lerpf(alt[i + aw], alt[i + aw + 1], tx), ty)

## Gradiente da altitude (m/m): aponta morro acima.
func gradiente(p: Vector2) -> Vector2:
	var e := 6.0
	return Vector2(altitude(p + Vector2(e, 0)) - altitude(p - Vector2(e, 0)), altitude(p + Vector2(0, e)) - altitude(p - Vector2(0, e))) / (2.0 * e)

func _custos() -> void:
	tipo_a.resize(aw * ah)
	bar_a.resize(aw * ah)
	for y in ah:
		for x in aw:
			var t := 1
			var b := 0
			for sy in 2:
				for sx in 2:
					var p := Vector2(x * acel + (sx + .5) * cel, y * acel + (sy + .5) * cel)
					var c := classe(p)
					if c in [AGUA, LAGOA, PRAIA, PISTA, ORLA]: t = 0
					elif (c == SERRA or c == MORRO) and t != 0: t = 2
					b |= barreira(p)
			tipo_a[y * aw + x] = t
			bar_a[y * aw + x] = b

# ------------------------------------------------------------------------------------ A*
const VIZ := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	Vector2i(1, 2), Vector2i(2, 1), Vector2i(-1, 2), Vector2i(-2, 1), Vector2i(1, -2), Vector2i(2, -1), Vector2i(-1, -2), Vector2i(-2, -1)]

## Caminho de menor custo passando pelos pontos dados, já simplificado e suavizado (Catmull-Rom), e
## conferido: se a curva suavizada encostar em água, praia ou pista, fica a versão menos suavizada.
## relevo: multiplicador de custo dentro da serra/morro; rampa: peso da inclinação ao quadrado;
## barreira: custo extra por metro sobre trem ou via expressa (atravessar vira viaduto).
func caminho(pontos: Array, relevo_mult := 3.0, rampa := 40.0, barreira_pen := 8.0) -> PackedVector2Array:
	var bruto := PackedVector2Array()
	for i in pontos.size() - 1:
		var trecho := _astar(pontos[i], pontos[i + 1], relevo_mult, rampa, barreira_pen)
		if trecho.is_empty(): trecho = PackedVector2Array([pontos[i], pontos[i + 1]])
		if not bruto.is_empty(): trecho = trecho.slice(1)
		bruto.append_array(trecho)
	for tol in [7.0, 4.0, 2.0]:
		var s := Geo.suave(Geo.rdp(bruto, tol), false, 6.0)
		if _transitavel(s): return s
	return bruto

func _transitavel(pts: PackedVector2Array) -> bool:
	for p in Geo.reamostrar(pts, 3.0):
		if classe(p) in [AGUA, LAGOA, PRAIA, PISTA]: return false
	return true

func _ai(p: Vector2) -> int:
	return clampi(int(p.y / acel), 0, ah - 1) * aw + clampi(int(p.x / acel), 0, aw - 1)

func _astar(a: Vector2, b: Vector2, relevo_mult: float, rampa: float, barreira_pen: float) -> PackedVector2Array:
	var n := aw * ah
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(1e20)
	var de := PackedInt32Array()
	de.resize(n)
	de.fill(-1)
	var fechado := PackedByteArray()
	fechado.resize(n)
	var ia := _ai(a)
	var ib := _ai(b)
	var pb := Vector2((ib % aw + .5) * acel, (ib / aw + .5) * acel)
	g[ia] = 0.0
	_hf.clear()
	_hi.clear()
	_push(0.0, ia)
	var achou := false
	while not _hi.is_empty():
		var cur := _pop()
		if cur == ib:
			achou = true
			break
		if fechado[cur]: continue
		fechado[cur] = 1
		var cx := cur % aw
		var cy := cur / aw
		var hc := alt[cur]
		for v: Vector2i in VIZ:
			var nx := cx + v.x
			var ny := cy + v.y
			if nx < 0 or ny < 0 or nx >= aw or ny >= ah: continue
			var ni := ny * aw + nx
			if fechado[ni]: continue
			var t := tipo_a[ni]
			if t == 0 and ni != ib: continue
			if absi(v.x) + absi(v.y) == 3:
				var m1 := Vector2i(v.x / 2 if absi(v.x) == 2 else 0, v.y / 2 if absi(v.y) == 2 else 0)
				var m2 := Vector2i(v.x if absi(v.x) == 1 else v.x / 2, v.y if absi(v.y) == 1 else v.y / 2)
				if tipo_a[(cy + m1.y) * aw + cx + m1.x] == 0 or tipo_a[(cy + m2.y) * aw + cx + m2.x] == 0: continue
			var L := acel * Vector2(v).length()
			var slope := (alt[ni] - hc) / L
			var c := L * (1.0 + (relevo_mult - 1.0 if t == 2 else 0.0) + rampa * slope * slope)
			if bar_a[ni] != 0: c += L * barreira_pen
			var ng := g[cur] + c
			if ng < g[ni]:
				g[ni] = ng
				de[ni] = cur
				var pn := Vector2((nx + .5) * acel, (ny + .5) * acel)
				_push(ng + pn.distance_to(pb), ni)
	if not achou: return PackedVector2Array()
	var rev := PackedVector2Array()
	var k := ib
	while k != -1:
		rev.append(Vector2((k % aw + .5) * acel, (k / aw + .5) * acel))
		k = de[k]
	rev.reverse()
	rev[0] = a
	rev[rev.size() - 1] = b
	return rev

func _push(f: float, i: int) -> void:
	_hf.append(f)
	_hi.append(i)
	var k := _hf.size() - 1
	while k > 0:
		var p := (k - 1) >> 1
		if _hf[p] <= _hf[k]: break
		var tf := _hf[p]
		_hf[p] = _hf[k]
		_hf[k] = tf
		var ti := _hi[p]
		_hi[p] = _hi[k]
		_hi[k] = ti
		k = p

func _pop() -> int:
	var top := _hi[0]
	var last := _hf.size() - 1
	_hf[0] = _hf[last]
	_hi[0] = _hi[last]
	_hf.resize(last)
	_hi.resize(last)
	var k := 0
	while true:
		var l := 2 * k + 1
		if l >= last: break
		var m := l
		if l + 1 < last and _hf[l + 1] < _hf[l]: m = l + 1
		if _hf[k] <= _hf[m]: break
		var tf := _hf[m]
		_hf[m] = _hf[k]
		_hf[k] = tf
		var ti := _hi[m]
		_hi[m] = _hi[k]
		_hi[k] = ti
		k = m
	return top
