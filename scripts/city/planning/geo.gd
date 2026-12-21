extends RefCounted
## Utilidades geométricas da planta v2 (só funções estáticas, sem estado).
## Metros; x cresce para leste, y (o z do jogo) para o sul. Polígono "sólido" = não horário para o Godot.

## Hierarquia viária: quanto maior, mais importante (decide quem fica quando duas vias brigam pelo lugar).
const RANK := {"expressa": 7, "ponte": 7, "tunel": 6, "arterial": 6, "estrada": 5, "coletora": 4, "acesso": 4,
	"local": 3, "terra": 3, "ligacao": 3, "beco": 2, "viela": 1, "limite": 0}

static func v(q) -> Vector2:
	return Vector2(q[0], q[1])

static func poly(raw: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in raw: out.append(Vector2(q[0], q[1]))
	return out

## Catmull-Rom centrípeta (não faz laço nem passa do ponto quando os pontos de controle têm espaçamento
## desigual) passando por todos os pontos de controle; fechada: dá a volta.
static func suave(src, fechada := false, passo := 8.0) -> PackedVector2Array:
	var p: PackedVector2Array = src if src is PackedVector2Array else poly(src)
	var n := p.size()
	if n < 2: return p.duplicate()
	var out := PackedVector2Array()
	for i in (n if fechada else n - 1):
		var p0: Vector2 = p[(i - 1 + n) % n] if fechada else p[maxi(i - 1, 0)]
		var p1: Vector2 = p[i]
		var p2: Vector2 = p[(i + 1) % n]
		var p3: Vector2 = p[(i + 2) % n] if fechada else p[mini(i + 2, n - 1)]
		var d01 := maxf(sqrt(p0.distance_to(p1)), .01)
		var d12 := maxf(sqrt(p1.distance_to(p2)), .01)
		var d23 := maxf(sqrt(p2.distance_to(p3)), .01)
		var k_max := maxi(1, ceili(p1.distance_to(p2) / passo))
		for k in k_max: out.append(p1.cubic_interpolate_in_time(p2, p0, p3, float(k) / k_max, d12, -d01, d12 + d23))
	if fechada: out.append(p[0])
	else: out.append(p[n - 1])
	return out

## Ramer-Douglas-Peucker: tira os vértices que se afastam menos de tol da corda.
static func rdp(pts: PackedVector2Array, tol: float) -> PackedVector2Array:
	var n := pts.size()
	if n < 3: return pts.duplicate()
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var pilha: Array = [Vector2i(0, n - 1)]
	while not pilha.is_empty():
		var s: Vector2i = pilha.pop_back()
		var dmax := 0.0
		var imax := -1
		for i in range(s.x + 1, s.y):
			var d := pts[i].distance_to(Geometry2D.get_closest_point_to_segment(pts[i], pts[s.x], pts[s.y]))
			if d > dmax:
				dmax = d
				imax = i
		if imax > 0 and dmax > tol:
			keep[imax] = 1
			pilha.append(Vector2i(s.x, imax))
			pilha.append(Vector2i(imax, s.y))
	var out := PackedVector2Array()
	for i in n:
		if keep[i]: out.append(pts[i])
	return out

## A polilinha com um ponto a cada passo metros (no máximo), passando pelos vértices originais.
static func reamostrar(pts: PackedVector2Array, passo: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.size() < 2: return pts.duplicate()
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var k := maxi(1, ceili(a.distance_to(b) / passo))
		for j in k: out.append(a.lerp(b, float(j) / k))
	out.append(pts[pts.size() - 1])
	return out

static func comprimento(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size() - 1: s += pts[i].distance_to(pts[i + 1])
	return s

static func caixa(pts: PackedVector2Array) -> Rect2:
	var box := Rect2(pts[0], Vector2.ZERO)
	for q in pts: box = box.expand(q)
	return box.grow(.01)

static func solidos(polys: Array) -> Array:
	return polys.filter(func(p: PackedVector2Array): return p.size() >= 3 and not Geometry2D.is_polygon_clockwise(p))

static func furos(polys: Array) -> Array:
	return polys.filter(func(p: PackedVector2Array): return p.size() >= 3 and Geometry2D.is_polygon_clockwise(p))

static func area_assinada(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size(): a += p[i].cross(p[(i + 1) % p.size()])
	return a * .5

static func area(p: PackedVector2Array) -> float:
	return absf(area_assinada(p))

static func maior(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	for p: PackedVector2Array in polys:
		if area(p) > area(best): best = p
	return best

## [distância, ponto mais próximo, índice do segmento] de p até a polilinha.
static func perto(p: Vector2, pts: PackedVector2Array) -> Array:
	var bd := INF
	var bp := pts[0]
	var bi := 0
	for i in pts.size() - 1:
		var c := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
		var d := p.distance_squared_to(c)
		if d < bd:
			bd = d
			bp = c
			bi = i
	return [sqrt(bd), bp, bi]

## Um ponto garantidamente dentro do polígono: o centro do maior triângulo da triangulação.
static func ponto_interno(p: PackedVector2Array) -> Vector2:
	var tri := Geometry2D.triangulate_polygon(p)
	if tri.is_empty():
		var c := Vector2.ZERO
		for q in p: c += q
		return c / maxf(1.0, p.size())
	var best := 0.0
	var bc := p[tri[0]]
	for i in range(0, tri.size(), 3):
		var a := p[tri[i]]
		var b := p[tri[i + 1]]
		var c := p[tri[i + 2]]
		var ar := absf((b - a).cross(c - a))
		if ar > best:
			best = ar
			bc = (a + b + c) / 3.0
	return bc

static func circulo(c: Vector2, r: float, n := 14) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n: out.append(c + Vector2.from_angle(TAU * i / n) * r)
	return out

## A faixa (polígonos sólidos) de meia largura r em volta da polilinha.
static func faixa(pts: PackedVector2Array, r: float, ponta_redonda := false) -> Array:
	return solidos(Geometry2D.offset_polyline(pts, r, Geometry2D.JOIN_ROUND,
		Geometry2D.END_ROUND if ponta_redonda else Geometry2D.END_BUTT))

## Paralela a uma distância (positivo: à esquerda de quem anda na polilinha, em coordenadas de tela).
static func paralela(pts: PackedVector2Array, off: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var t := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		out.append(pts[i] + Vector2(t.y, -t.x) * off)
	return out

## Ângulo (graus, 0..180) entre duas direções.
static func angulo(a: Vector2, b: Vector2) -> float:
	return rad_to_deg(absf(a.angle_to(b)))
