extends RefCounted
## O eixo de uma via (Etapa 4): Catmull-Rom centrípeta pelos pontos de controle, parametrizado por comprimento
## de arco.
##  - Nós: t(i+1) = t(i) + |P(i+1) - P(i)|^α, α = 0,5 (centrípeta: sem laços nem cúspides com espaçamento
##    desigual). Ponto pela pirâmide de Barry-Goldman:
##      A1 = (t1-t)/(t1-t0)·P0 + (t-t0)/(t1-t0)·P1   A2 = ...P1,P2   A3 = ...P2,P3
##      B1 = (t2-t)/(t2-t0)·A1 + (t-t0)/(t2-t0)·A2   B2 = (t3-t)/(t3-t1)·A2 + (t-t1)/(t3-t1)·A3
##      C  = (t2-t)/(t2-t1)·B1 + (t-t1)/(t2-t1)·B2
##    nas pontas o ponto fantasma é o reflexo (P-1 = 2·P0 - P1): a tangente da ponta é a do primeiro trecho.
##  - Curva densa (≤ 0,5 m), comprimento acumulado s; posição, tangente T, normal N (T girada +90°) e
##    curvatura κ = Δθ/Δs em qualquer s por busca binária.
##  - Amostragem adaptativa: Δs ≤ √(8ε/κ) (erro de corda ε), entre dmin e dmax.
const Geo = preload("res://scripts/city/planning/geo.gd")
const ALFA := .5
const DENSO := .5
const PASSO_CONTROLE := 1.5   # m entre pontos de controle depois da concordância (CR sem picos de curvatura)
const DESVIO_MAX := 1.0    # afastamento máximo da concordância ao vértice da planta (m), quando o raio mínimo já cabe

var ctrl := PackedVector2Array()
var pd := PackedVector2Array()
var sd := PackedFloat32Array()
var kd := PackedFloat32Array()   # curvatura com sinal nos pontos densos (+ = gira para +N)
var L := 0.0

func _init(pontos: PackedVector2Array, tol := .25, raio := 0.0) -> void:
	ctrl = Geo.rdp(pontos, tol) if pontos.size() > 2 else pontos.duplicate()
	if raio > 0.0 and ctrl.size() > 2: ctrl = reamostrar(concordar(ctrl, raio), PASSO_CONTROLE)
	var n := ctrl.size()
	if n < 2:
		ctrl = PackedVector2Array([pontos[0], pontos[0] + Vector2(.1, 0)])
		n = 2
	pd.append(ctrl[0])
	for i in n - 1:
		var p0: Vector2 = ctrl[i - 1] if i > 0 else ctrl[0] * 2.0 - ctrl[1]
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[i + 1]
		var p3: Vector2 = ctrl[i + 2] if i + 2 < n else ctrl[n - 1] * 2.0 - ctrl[n - 2]
		var t0 := 0.0
		var t1 := t0 + maxf(pow(p0.distance_to(p1), ALFA), 1e-3)
		var t2 := t1 + maxf(pow(p1.distance_to(p2), ALFA), 1e-3)
		var t3 := t2 + maxf(pow(p2.distance_to(p3), ALFA), 1e-3)
		var k_max := maxi(1, ceili(p1.distance_to(p2) / DENSO))
		for k in range(1, k_max + 1):
			var t := lerpf(t1, t2, float(k) / k_max)
			var a1 := p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
			var a2 := p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
			var a3 := p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
			var b1 := a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
			var b2 := a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
			pd.append(b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1)))
	pd[pd.size() - 1] = ctrl[n - 1]
	sd.resize(pd.size())
	sd[0] = 0.0
	for i in range(1, pd.size()): sd[i] = sd[i - 1] + pd[i - 1].distance_to(pd[i])
	L = sd[sd.size() - 1]
	kd.resize(pd.size())
	kd.fill(0.0)
	for i in range(1, pd.size() - 1):
		var a := pd[i] - pd[i - 1]
		var b := pd[i + 1] - pd[i]
		var ds := (a.length() + b.length()) * .5
		if ds > 1e-4: kd[i] = a.angle_to(b) / ds
	if pd.size() > 2:
		kd[0] = kd[1]
		kd[pd.size() - 1] = kd[pd.size() - 2]

func _idx(s: float) -> int:
	var lo := 0
	var hi := sd.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if sd[m] <= s: lo = m
		else: hi = m
	return lo

func pos(s: float) -> Vector2:
	s = clampf(s, 0.0, L)
	var i := _idx(s)
	var seg := sd[i + 1] - sd[i] if i + 1 < sd.size() else 0.0
	if seg < 1e-6: return pd[i]
	return pd[i].lerp(pd[i + 1], (s - sd[i]) / seg)

## Tangente unitária (interpolada entre os trechos densos vizinhos: contínua).
func tang(s: float) -> Vector2:
	s = clampf(s, 0.0, L)
	var i := mini(_idx(s), pd.size() - 2)
	var t1 := (pd[i + 1] - pd[i]).normalized()
	var seg := sd[i + 1] - sd[i]
	var f := (s - sd[i]) / maxf(seg, 1e-6)
	if f < .5 and i > 0:
		var t0 := (pd[i] - pd[i - 1]).normalized()
		return t0.slerp(t1, .5 + f).normalized()
	if f >= .5 and i + 2 < pd.size():
		var t2 := (pd[i + 2] - pd[i + 1]).normalized()
		return t1.slerp(t2, f - .5).normalized()
	return t1

## Normal: a tangente girada +90° (para a esquerda de quem anda no sentido de s, na planta com z para o sul).
static func normal_de(t: Vector2) -> Vector2:
	return Vector2(-t.y, t.x)

func nrm(s: float) -> Vector2:
	return normal_de(tang(s))

func curv(s: float) -> float:
	s = clampf(s, 0.0, L)
	var i := _idx(s)
	return kd[i] if i + 1 >= kd.size() else lerpf(kd[i], kd[i + 1], (s - sd[i]) / maxf(sd[i + 1] - sd[i], 1e-6))

## Maior |κ| no intervalo [a, b].
func kmax(a: float, b: float) -> float:
	var i0 := _idx(clampf(a, 0.0, L))
	var i1 := mini(_idx(clampf(b, 0.0, L)) + 1, kd.size() - 1)
	var m := 0.0
	for i in range(i0, i1 + 1): m = maxf(m, absf(kd[i]))
	return m

## Estações s em [a, b] pela regra Δs ≤ √(8ε/κ), com Δs em [dmin, dmax], e as estações obrigatórias em `fixas`.
func amostras(a: float, b: float, eps := .03, dmax := 8.0, dmin := .75, fixas: Array = []) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if b <= a + 1e-3:
		out.append(a)
		out.append(maxf(b, a + 1e-3))
		return out
	var s := a
	out.append(a)
	while s < b - 1e-3:
		var k := kmax(s, minf(s + dmax, b))
		var ds := dmax if k < 1e-5 else clampf(sqrt(8.0 * eps / k), dmin, dmax)
		s = minf(s + ds, b)
		if b - s < dmin * .5: s = b
		out.append(s)
	if out[out.size() - 1] < b: out.append(b)
	var lista: Array = Array(out)
	for f in fixas:
		var fs := float(f)
		if fs <= a + .05 or fs >= b - .05: continue
		var tem := false
		for q in lista:
			if absf(float(q) - fs) < .05: tem = true
		if not tem: lista.append(fs)
	lista.sort()
	return PackedFloat32Array(lista)

## O ponto mais próximo do eixo: [s, distância com sinal (+ do lado de N)].
func projetar(p: Vector2, a := -INF, b := INF) -> Vector2:
	var best := INF
	var bs := 0.0
	var i0 := 0 if a == -INF else _idx(clampf(a, 0.0, L))
	var i1 := pd.size() - 1 if b == INF else mini(_idx(clampf(b, 0.0, L)) + 1, pd.size() - 1)
	for i in range(i0, i1):
		var c := Geometry2D.get_closest_point_to_segment(p, pd[i], pd[i + 1])
		var dd := c.distance_squared_to(p)
		if dd < best:
			best = dd
			bs = sd[i] + pd[i].distance_to(c)
	var u := (p - pos(bs)).dot(nrm(bs))
	return Vector2(bs, u)

## Concordância horizontal: cada vértice interno do polígono de controle vira um arco circular de raio `raio`
## (o mínimo da classe, R = v²/a) tangente aos dois lados, T = R·tan(θ/2) de cada lado do vértice; se os lados
## são curtos, o raio cai para o que cabe (ver _tangentes). A Catmull-Rom passa depois pelos pontos do arco.
static func concordar(c: PackedVector2Array, raio: float) -> PackedVector2Array:
	var out := PackedVector2Array([c[0]])
	var n := c.size()
	var tg := _tangentes(c, raio)
	for i in range(1, n - 1):
		var P := c[i]
		var din := P - c[i - 1]
		var dout := c[i + 1] - P
		var li := din.length()
		var lo := dout.length()
		if li < 1e-3 or lo < 1e-3:
			continue
		din /= li
		dout /= lo
		var th := absf(din.angle_to(dout))
		if th < .002:
			if P.distance_to(out[out.size() - 1]) > .2: out.append(P)
			continue
		var T: float = tg[i]
		if T < .05:
			if P.distance_to(out[out.size() - 1]) > .2: out.append(P)
			continue
		var R := T / tan(th * .5)
		var A := P - din * T
		var sgn := signf(din.cross(dout))
		var C := A + Vector2(-din.y, din.x) * sgn * R
		var a0 := (A - C).angle()
		var da := wrapf((P + dout * T - C).angle() - a0, -PI, PI)
		var nseg := maxi(2, ceili(absf(da) * R / .4))
		for k in nseg + 1:
			var q := C + Vector2.from_angle(a0 + da * k / nseg) * R
			if q.distance_to(out[out.size() - 1]) > .05: out.append(q)
	if c[n - 1].distance_to(out[out.size() - 1]) > .2: out.append(c[n - 1])
	else: out[out.size() - 1] = c[n - 1]
	return out

## A tangente T de cada vértice interno (a mesma dos dois lados: o arco é circular), dividindo cada lado entre os
## dois vértices dele (T(i) + T(i+1) ≤ lado):
##  1. o necessário: a tangente do raio mínimo da classe, R·tan(θ/2). Se o lado não comporta os dois, ele é dividido
##     na proporção do necessário de cada um: a quina de 90° fica com quase todo o lado, o vértice quase reto vizinho
##     (que precisa de pouco) com o resto. Antes era meio lado para cada um, e a quina com lados curtos virava bico;
##  2. a sobra: até a tangente que desvia DESVIO_MAX do vértice (e = T·tan(θ/4)), que nas curvas já desenhadas espalha
##     a curvatura pelo maior raio que cabe, com metade da folga de cada lado.
## As pontas do trecho (os nós dos cruzamentos) guardam até 8 m (no máximo 40% do lado) para o portal.
static func _tangentes(c: PackedVector2Array, raio: float) -> PackedFloat32Array:
	var n := c.size()
	var lado := PackedFloat32Array()
	lado.resize(n - 1)
	for i in n - 1: lado[i] = c[i].distance_to(c[i + 1])
	var nec := PackedFloat32Array()
	var quer := PackedFloat32Array()
	nec.resize(n)
	quer.resize(n)
	for i in range(1, n - 1):
		if lado[i - 1] < 1e-3 or lado[i] < 1e-3: continue
		var th := absf((c[i] - c[i - 1]).angle_to(c[i + 1] - c[i]))
		if th < .002: continue
		nec[i] = raio * tan(th * .5)
		quer[i] = maxf(nec[i], DESVIO_MAX / tan(th * .25))
	nec[0] = minf(8.0, .4 * lado[0])
	nec[n - 1] = minf(8.0, .4 * lado[n - 2])
	var T := PackedFloat32Array()
	T.resize(n)
	for i in range(1, n - 1):
		if quer[i] <= 0.0: continue
		var t := nec[i]
		for j in [i - 1, i]:   # o lado de trás (i-1, i) e o da frente (i, i+1)
			var outro: float = nec[j] if j == i - 1 else nec[i + 1]
			if nec[i] + outro > lado[j]: t = minf(t, lado[j] * nec[i] / (nec[i] + outro))
		T[i] = t
	var T1 := T.duplicate()   # a folga sai da etapa 1 para todos: numa curva de vértices iguais, tangentes iguais
	for i in range(1, n - 1):
		if quer[i] <= T1[i]: continue
		var folga_a: float = lado[i - 1] - T1[i] - (nec[0] if i == 1 else T1[i - 1])
		var folga_b: float = lado[i] - T1[i] - (nec[n - 1] if i == n - 2 else T1[i + 1])
		T[i] += maxf(0.0, minf(quer[i] - T1[i], .5 * minf(folga_a, folga_b)))
	return T

## A polilinha (retas e arcos densos) reamostrada por comprimento de arco em passos iguais (≤ `passo`) do começo ao
## fim: com os pontos de controle igualmente espaçados em todo o eixo, a Catmull-Rom centrípeta não cria picos de
## curvatura nas emendas entre arco e reta.
static func reamostrar(c: PackedVector2Array, passo: float) -> PackedVector2Array:
	var acc := PackedFloat32Array([0.0])
	for i in range(1, c.size()): acc.append(acc[i - 1] + c[i - 1].distance_to(c[i]))
	var total: float = acc[acc.size() - 1]
	var n := maxi(1, ceili(total / passo))
	var out := PackedVector2Array([c[0]])
	var j := 1
	for k in range(1, n):
		var s := total * k / n
		while j < c.size() - 1 and acc[j] < s: j += 1
		var f := (s - acc[j - 1]) / maxf(acc[j] - acc[j - 1], 1e-6)
		out.append(c[j - 1].lerp(c[j], f))
	out.append(c[c.size() - 1])
	return out
