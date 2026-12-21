extends RefCounted
## Geometria da volumetria (só funções estáticas). As do retângulo inscrito vieram do gerador antigo do Centro
## (city_centro.gd, apagado com o mapa em faixas): _ret, _fora, _melhor, _extensao, _inscrito e _melhor_inscrito.
## Metros, plano (x, z). Polígono "sólido" = área assinada positiva (não horário para o Godot): andando de a para b
## a normal para DENTRO é (-d.y, d.x).
const Geo = preload("res://scripts/city/planning/geo.gd")

static func normal(u: Vector2) -> Vector2:
	return Vector2(-u.y, u.x)

## O yaw do desenho (Basis(Vector3.UP, yaw)) que leva o eixo x local à direção t no plano: theta = atan2(t.z, t.x), yaw = -theta.
static func yaw(t: Vector2) -> float:
	return -atan2(t.y, t.x)

## Retângulo de meios-lados hx (ao longo de ax) e hz, como polígono sólido.
static func ret(c: Vector2, ax: Vector2, hx: float, hz: float) -> PackedVector2Array:
	var az := normal(ax)
	return PackedVector2Array([c - ax * hx - az * hz, c + ax * hx - az * hz, c + ax * hx + az * hz, c - ax * hx + az * hz])

static func regular(c: Vector2, r: float, n: int, fase := 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n: out.append(c + Vector2.from_angle(fase + TAU * i / n) * r)
	return out

static func maior(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var ba := 0.0
	for p: PackedVector2Array in polys:
		if p.size() < 3: continue
		var a := Geo.area_assinada(p)
		if a > ba:
			ba = a
			best = p
	return best

## Área de a que fica fora de b (a testa de contenção).
static func fora(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var s := 0.0
	for p: PackedVector2Array in Geometry2D.clip_polygons(a, b): s += Geo.area_assinada(p)
	return maxf(s, 0.0)

static func area_comum(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var s := 0.0
	for p: PackedVector2Array in Geometry2D.intersect_polygons(a, b): s += Geo.area_assinada(p)
	return maxf(s, 0.0)

static func recuar(p: PackedVector2Array, r: float) -> PackedVector2Array:
	if r <= 0.0: return p
	return limpar(maior(Geometry2D.offset_polygon(p, -r, Geometry2D.JOIN_MITER)))

## Sem vértices repetidos nem colineares.
static func limpar(p: PackedVector2Array, tol := .04) -> PackedVector2Array:
	var n := p.size()
	if n < 3: return p
	var a := PackedVector2Array()
	for q in p:
		if a.is_empty() or a[a.size() - 1].distance_to(q) > tol: a.append(q)
	while a.size() > 1 and a[a.size() - 1].distance_to(a[0]) <= tol: a.remove_at(a.size() - 1)
	n = a.size()
	if n < 4: return a
	var out := PackedVector2Array()
	for i in n:
		var u := a[(i + n - 1) % n]
		var v := a[(i + 1) % n]
		var d := v - u
		if d.length() < 1e-4 or absf(d.cross(a[i] - u)) / d.length() > tol: out.append(a[i])
	return out if out.size() >= 3 else a

static func quina_minima(p: PackedVector2Array) -> float:   # o menor ângulo interno (graus)
	var best := 360.0
	var n := p.size()
	for i in n:
		best = minf(best, rad_to_deg(absf((p[(i + n - 1) % n] - p[i]).angle_to(p[(i + 1) % n] - p[i]))))
	return best

## Abertura: recua r e volta. Sem as agulhas e lascas que os recortes deixam, e as quinas agudas ficam cortadas. O resultado
## está dentro de p (e a ordem de inclusão se mantém: volume dentro da pegada continua dentro).
static func abrir(p: PackedVector2Array, r: float) -> PackedVector2Array:
	var q := maior(Geometry2D.offset_polygon(p, -r, Geometry2D.JOIN_MITER))
	if q.size() < 3: return PackedVector2Array()
	q = maior(Geometry2D.offset_polygon(q, r, Geometry2D.JOIN_SQUARE))
	return limpar(maior(Geometry2D.intersect_polygons(q, p)), .12)

static func convexo(p: PackedVector2Array) -> bool:
	var n := p.size()
	for i in n:
		if (p[(i + 1) % n] - p[i]).cross(p[(i + 2) % n] - p[(i + 1) % n]) < -1e-3: return false
	return true

## O polígono em pedaços convexos sólidos (para a simulação e a colisão).
static func convexos(p: PackedVector2Array) -> Array:
	if convexo(p): return [p]
	var out: Array = []
	var tri := Geometry2D.triangulate_polygon(p)   # sem triangulação a decomposição também falha (e reclama)
	if tri.is_empty(): return [Geometry2D.convex_hull(p).slice(0, -1)]
	var a := 0.0
	for q: PackedVector2Array in Geometry2D.decompose_polygon_in_convex(p):
		if q.size() < 3 or Geo.area(q) < .01: continue
		if Geo.area_assinada(q) < 0.0: q.reverse()
		out.append(q)
		a += Geo.area(q)
	if a > Geo.area(p) * .97: return out
	out.clear()
	for i in range(0, tri.size(), 3):
		var q := PackedVector2Array([p[tri[i]], p[tri[i + 1]], p[tri[i + 2]]])
		if Geo.area_assinada(q) < 0.0: q.reverse()
		out.append(q)
	return out

## A espessura média da planta: 2A/P (a largura, numa tira comprida; meio lado, num quadrado).
static func espessura(p: PackedVector2Array) -> float:
	var per := 0.0
	for i in p.size(): per += p[i].distance_to(p[(i + 1) % p.size()])
	return 2.0 * Geo.area(p) / maxf(per, .01)

## A caixa do polígono nos eixos (u, v): x ao longo de u, y ao longo de v.
static func extensao(p: PackedVector2Array, u: Vector2, v: Vector2) -> Rect2:
	var r := Rect2(Vector2(p[0].dot(u), p[0].dot(v)), Vector2.ZERO)
	for q in p: r = r.expand(Vector2(q.dot(u), q.dot(v)))
	return r

## O intervalo mais comprido da reta u = uk dentro do polígono, em v.
static func _melhor(p: PackedVector2Array, u: Vector2, v: Vector2, uk: float, vmin: float, vmax: float) -> Vector2:
	var best := Vector2.ZERO
	for seg: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([u * uk + v * (vmin - 1.0), u * uk + v * (vmax + 1.0)]), p):
		var a := seg[0].dot(v)
		var b := seg[seg.size() - 1].dot(v)
		if absf(b - a) > best.y - best.x: best = Vector2(minf(a, b), maxf(a, b))
	return best

## O maior retângulo com lados em (u, v) dentro de p (R* = argmax área, R ⊆ p): colunas a cada `passo` m, cada uma
## com o intervalo livre mais comprido, e a melhor sequência de colunas. {} ou {u0, u1, v0, v1, area}.
static func inscrito(p: PackedVector2Array, u: Vector2, passo := 1.0) -> Dictionary:
	if p.size() < 3: return {}
	var v := normal(u)
	var ext := extensao(p, u, v)
	var n := clampi(ceili(ext.size.x / passo), 4, 40)
	var cols := PackedVector3Array()
	for i in n + 1:
		var k := ext.position.x + .02 + (ext.size.x - .04) * i / n
		var iv := _melhor(p, u, v, k, ext.position.y, ext.end.y)
		cols.append(Vector3(k, iv.x, iv.y))
	var best := {}
	var area := 0.0
	for i in cols.size():
		var lo := -INF
		var hi := INF
		for j in range(i, cols.size()):
			lo = maxf(lo, cols[j].y)
			hi = minf(hi, cols[j].z)
			if hi <= lo: break
			var a := (cols[j].x - cols[i].x) * (hi - lo)
			if a > area:
				area = a
				best = {"u0": cols[i].x, "u1": cols[j].x, "v0": lo + .01, "v1": hi - .01, "area": a, "ax": u, "az": v}
	return best

## O inscrito na direção da rua ou girado (terreno irregular): o de maior área, com preferência pela rua.
static func melhor_inscrito(p: PackedVector2Array, u: Vector2, passo := 1.0, giros := [0.0]) -> Dictionary:
	var best := {}
	var area := 0.0
	for g: float in giros:
		var r := inscrito(p, u.rotated(deg_to_rad(g)), passo)
		if r.is_empty(): continue
		var a: float = float(r.area) * (1.12 if g == 0.0 else 1.0)
		if a > area:
			area = a
			best = r
	return best

static func ret_de(r: Dictionary) -> PackedVector2Array:
	var u: Vector2 = r.ax
	var v: Vector2 = r.az
	return PackedVector2Array([u * float(r.u0) + v * float(r.v0), u * float(r.u1) + v * float(r.v0), u * float(r.u1) + v * float(r.v1), u * float(r.u0) + v * float(r.v1)])

## O pedaço do polígono com (q - o)·n >= 0 (o maior, se o corte o divide).
static func meio_plano(p: PackedVector2Array, o: Vector2, n: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var m := p.size()
	if m < 3: return out
	if not convexo(p):
		var t := normal(n) * 900.0
		return maior(Geometry2D.intersect_polygons(p, PackedVector2Array([o + t, o - t, o - t + n * 900.0, o + t + n * 900.0])))
	for i in m:
		var a := p[i]
		var b := p[(i + 1) % m]
		var da := (a - o).dot(n)
		var db := (b - o).dot(n)
		if da >= 0.0: out.append(a)
		if (da >= 0.0) != (db >= 0.0): out.append(a.lerp(b, da / (da - db)))
	return out

## Distância de o ao polígono na direção n (INF se não bate).
static func raio(p: PackedVector2Array, o: Vector2, n: Vector2, alcance := 300.0) -> float:
	var best := INF
	var b := o + n * alcance
	var m := p.size()
	for i in m:
		var x: Variant = Geometry2D.segment_intersects_segment(o, b, p[i], p[(i + 1) % m])
		if x != null: best = minf(best, o.distance_to(x))
	return best

static func dist_borda(p: PackedVector2Array, q: Vector2) -> float:
	var best := INF
	var m := p.size()
	for i in m: best = minf(best, q.distance_squared_to(Geometry2D.get_closest_point_to_segment(q, p[i], p[(i + 1) % m])))
	return sqrt(best)

static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Semente determinística de um lugar (quadra, lote...): a mesma entrada dá a mesma cidade.
static func semente(a: int, b: int, c := 0) -> int:
	var h := 1469598103
	for x in [a, b, c]:
		h = (h ^ (x + 0x9e37)) * 16777619
		h = (h ^ (h >> 13)) & 0x7fffffff
	return h
