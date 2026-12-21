extends RefCounted
## Topografia preliminar da ilha (Etapa 1 da planta V3): a altura natural H(x,z) numa grade de CEL m (vértices em
## x = i·CEL, z = j·CEL), consultável em qualquer ponto por interpolação bilinear.
##
##   H(x,z) = Hplanície(x,z) + Σ_k M_k(x,z) · [B_k + Σ_i G_i(x,z) + A_k · F(x,z)]
##
##  - G_i: gaussianas 2D orientadas  A·exp(-[x'²/(2σx²) + z'²/(2σz²)])  (x', z' no referencial girado da formação);
##  - F: fBm  Σ aⁱ·Noise(fⁱ·p) / Σ aⁱ  (oitavas, persistência a, lacunaridade f ajustáveis);
##  - M_k: máscara da formação = Smoothstep(0, b, d) sobre o campo de distância assinada (SDF, positivo dentro) do
##    polígono do relevo na planta: o relevo nasce no pé desenhado e não vaza para a cidade;
##  - Hplanície: sobe devagar a partir da costa (SDF da costa), com sopé junto à serra e colinas na zona rural; nas
##    áreas urbanas o ruído é amortecido (terreno quase plano, sem ondulação incompatível com rua e prédio).
## A água (mar, baía, lagoa) é terreno abaixo do nível: profundidade = Dmax·Smoothstep(0, L, -D) pelo SDF da costa.
## Os SDF são exatos (transformada de distância euclidiana de Felzenszwalb sobre a grade).
const Geo = preload("geo.gd")

const CEL := 4.0
const NIVEL_LAGOA := .8        # m: espelho d'água da lagoa (o mar fica em 0)

## Formações: [cx, cz, A, σx, σz, giro (graus)]. Picos arredondados, vales entre eles (a estrada da serra passa no
## colo entre os blocos norte e sul; o mirante fica num patamar do colo).
const SERRA_BASE := 24.0
const SERRA_RUIDO := 22.0
const GAUSS_SERRA := [
	[820, 1210, 95, 120, 85, 30], [975, 1085, 80, 85, 70, -10], [1150, 1000, 120, 120, 65, 8], [1545, 975, 140, 115, 75, -5],
	[1720, 1105, 160, 125, 95, -22], [1905, 1060, 135, 100, 70, 15], [2085, 1150, 110, 75, 95, 0], [1520, 1370, 130, 105, 120, 25],
	[1375, 1560, 105, 85, 80, 0], [1120, 1365, 105, 95, 85, -15], [960, 1460, 60, 70, 55, 0], [1840, 1270, 90, 110, 60, -10],
	[1290, 1130, -14, 70, 60, 0]]   # o último é o colo da estrada (gaussiana negativa: vale)
## O vale da Estrada da Serra: o corredor desenhado na V2 (pé norte → mirante → pé sul), com fundo largo e plano e
## piso subindo em rampa constante até o colo do mirante. H = (1-V)·H + V·(piso(s) + k·(d/σ)²), com
## V = exp(-(d/σ)⁴/2) (super-gaussiana: fundo plano de ~±0,7σ, paredes de serra dos lados). A rampa do piso passa
## de ~8% (norte) e ~10% (sul): a estrada ajusta o traçado no fundo do vale para ficar no greide da classe.
const VALE_SERRA := {"pts": [[1405, 840], [1385, 960], [1330, 1180], [1320, 1260], [1240, 1400], [1180, 1480], [1095, 1545]],
	"h": [15.0, 24.9, 43.4, 50.0, 34.2, 24.5, 14.0], "sigma": 100.0, "parede": 8.0}
const MORRO_BASE := 16.0
const GAUSS_MORRO := [[2440, 1225, 62, 85, 38, 5], [2550, 1250, 40, 45, 30, 0]]
const PAO_BASE := 22.0
const GAUSS_PAO := [[2711, 1312, 96, 25, 33, 22]]
const CONT_BASE := 26.0

const FBM_OITAVAS := 5
const FBM_PERSISTENCIA := .5
const FBM_LACUNARIDADE := 2.0
const FBM_FREQ := 1.0 / 230.0

var size := Vector2.ZERO
var nx := 0
var nz := 0
var h := PackedFloat32Array()          # altura natural (m)
var sdf_costa := PackedFloat32Array()  # + em terra (ilha e continente), - na água
var sdf_serra := PackedFloat32Array()
var sdf_morro := PackedFloat32Array()
var sdf_pao := PackedFloat32Array()
var sdf_lagoa := PackedFloat32Array()  # + dentro da lagoa
var praia := PackedFloat32Array()      # 0..1: faixa de areia
var relevo := PackedFloat32Array()     # 0..1: máscara de relevo (serra, morro, pão) para cor e vegetação
var semente := 1970
var _ruido := FastNoiseLite.new()
var _ruido_baixo := FastNoiseLite.new()

func _init(sz: Vector2, seed_global: int) -> void:
	size = sz
	semente = seed_global
	nx = int(sz.x / CEL) + 1
	nz = int(sz.y / CEL) + 1
	for n in [_ruido, _ruido_baixo]:
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 1.0
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	_ruido.seed = seed_global * 31 + 7
	_ruido_baixo.seed = seed_global * 31 + 11

## fBm explícito: F(p) = Σ aⁱ·N(fⁱ·p) / Σ aⁱ, em [-1, 1].
func fbm(p: Vector2, oitavas := FBM_OITAVAS, freq := FBM_FREQ) -> float:
	var soma := 0.0
	var norma := 0.0
	var a := 1.0
	var f := freq
	for i in oitavas:
		soma += a * _ruido.get_noise_2d(p.x * f + 17.3 * i, p.y * f - 9.1 * i)
		norma += a
		a *= FBM_PERSISTENCIA
		f *= FBM_LACUNARIDADE
	return soma / norma

static func gauss(p: Vector2, g: Array) -> float:
	var d := p - Vector2(g[0], g[1])
	var r := deg_to_rad(float(g[5]))
	var x := d.x * cos(r) + d.y * sin(r)
	var z := -d.x * sin(r) + d.y * cos(r)
	return float(g[2]) * exp(-(x * x / (2.0 * g[3] * g[3]) + z * z / (2.0 * g[4] * g[4])))

## geo: {ilha, continentes: [polys], serra, morro, pao, lagoa, praias: [polilinhas], planos: [{poly, h, borda}]}
func construir(geo: Dictionary) -> void:
	var terra := _rasterizar([geo.ilha] + geo.continentes)
	sdf_costa = _sdf(terra)
	sdf_serra = _sdf(_rasterizar([geo.serra]))
	sdf_morro = _sdf(_rasterizar([geo.morro]))
	sdf_pao = _sdf(_rasterizar([geo.pao]))
	sdf_lagoa = _sdf(_rasterizar([geo.lagoa]))
	var cont := _sdf(_rasterizar(geo.continentes))
	var rural := _sdf(_rasterizar([geo.rural]))
	var favela := _sdf(_rasterizar([geo.favela]))
	# Praias: distância às linhas de praia (faixa de areia de ~45 m dentro da terra).
	var dist_praia := _distancia_linhas(geo.praias)
	var n := nx * nz
	h.resize(n)
	praia.resize(n)
	relevo.resize(n)
	var planos: Array = geo.get("planos", [])
	for j in nz:
		for i in nx:
			var k := j * nx + i
			var p := Vector2(i * CEL, j * CEL)
			var dc := sdf_costa[k]
			var pr := 1.0 - smoothstep(18.0, 30.0, dist_praia[k])
			praia[k] = pr if dc > -2.0 else 0.0
			# Planície: sobe a partir da costa; sopé junto à serra e ao morro; colinas na zona rural.
			var hp := .9 + 5.2 * smoothstep(0.0, 380.0, dc)
			# (contínuo através do pé: dentro do polígono o sopé fica no máximo e o relevo soma por cima)
			hp += 9.0 * (1.0 - smoothstep(0.0, 190.0, maxf(-sdf_serra[k], 0.0)))
			hp += 5.0 * (1.0 - smoothstep(0.0, 80.0, maxf(-sdf_morro[k], 0.0)))
			var wr := smoothstep(0.0, 160.0, rural[k]) * (1.0 - smoothstep(-60.0, 0.0, sdf_serra[k]))
			var baixo := _ruido_baixo.get_noise_2d(p.x / 380.0, p.y / 380.0)
			hp += wr * 7.5 * (.5 + .5 * baixo) + (1.0 - wr) * 1.0 * baixo
			# Zonas aplanadas (aeroporto, porto): altura fixa com borda suave.
			for pl in planos:
				var dentro: float = 1.0 - smoothstep(0.0, float(pl.borda), Geo.perto(p, pl.anel)[0]) if not Geometry2D.is_point_in_polygon(p, pl.poly) else 1.0
				if dentro > 0.0: hp = lerpf(hp, float(pl.h), dentro)
			# Costa: praia de rampa longa, cais e costão de rampa curta.
			var larg_costa := lerpf(10.0, 46.0, pr)
			var hl := .35 + (hp - .35) * smoothstep(0.0, larg_costa, dc)
			var hv := hl
			if dc < 0.0:
				var raso := lerpf(5.0, 24.0, pr)
				hv = .35 - 1.2 * smoothstep(0.0, raso, -dc) - 11.0 * smoothstep(0.0, lerpf(70.0, 150.0, pr), -dc)
			# Relevo.
			var m_serra := smoothstep(0.0, 135.0, sdf_serra[k])
			var vale := _vale(p)
			var m_morro := smoothstep(0.0, 55.0, sdf_morro[k])
			var m_pao := smoothstep(0.0, 11.0, sdf_pao[k])
			var m_cont := smoothstep(0.0, 70.0, cont[k])
			var add := 0.0
			if m_serra > 0.0:
				var s := SERRA_BASE + SERRA_RUIDO * fbm(p)
				for g in GAUSS_SERRA: s += gauss(p, g)
				add += m_serra * maxf(s, 4.0)
			# O vale vale dentro da serra e numa faixa de 60 m fora do pé (onde encontra a planície sem degrau).
			var v_ef := vale.x * smoothstep(-60.0, 0.0, sdf_serra[k])
			if v_ef > .001:
				var fundo := vale.y - hv
				add = lerpf(add, maxf(fundo, 0.0) + VALE_SERRA.parede * pow(vale.z, 2) * m_serra, v_ef)
			if m_morro > 0.0:
				var s2 := MORRO_BASE + 7.0 * fbm(p, 4)
				for g in GAUSS_MORRO: s2 += gauss(p, g)
				add += m_morro * maxf(s2, 3.0)
			if m_pao > 0.0:
				var s3 := PAO_BASE + 2.0 * fbm(p, 3)
				for g in GAUSS_PAO: s3 += gauss(p, g)
				add += m_pao * s3
			if m_cont > 0.0: add += m_cont * (CONT_BASE + 14.0 * fbm(p, 4))
			var hh := hv + add
			# Lagoa: espelho a NIVEL_LAGOA, fundo de ~3 m, margem própria.
			var dl := sdf_lagoa[k]
			if dl > -30.0:
				var fundo := NIVEL_LAGOA - .5 - 3.0 * smoothstep(0.0, 50.0, dl)
				var margem := NIVEL_LAGOA + .35 + (hh - NIVEL_LAGOA - .35) * smoothstep(0.0, 30.0, -dl)
				hh = fundo if dl > 0.0 else margem
			# Favela do morro: patamares suaves (não uma escadaria): metade do caminho até a altura quantizada.
			if favela[k] > -10.0 and m_morro + smoothstep(-40.0, 0.0, sdf_morro[k]) > 0.0:
				var w := .55 * smoothstep(-10.0, 12.0, favela[k])
				var passo := 2.6
				var q := floorf(hh / passo)
				var t := hh / passo - q
				var deg := passo * (q + smoothstep(.62, 1.0, t))
				hh = lerpf(hh, deg, w)
			h[k] = hh
			relevo[k] = maxf(maxf(m_serra, m_morro), maxf(m_pao, m_cont))

## [V, fundo(s), d/σ] do vale da serra no ponto.
func _vale(p: Vector2) -> Vector3:
	var pts: Array = VALE_SERRA.pts
	var sig: float = VALE_SERRA.sigma
	var best := INF
	var hf := 0.0
	for i in pts.size() - 1:
		var a := Vector2(pts[i][0], pts[i][1])
		var b := Vector2(pts[i + 1][0], pts[i + 1][1])
		var c := Geometry2D.get_closest_point_to_segment(p, a, b)
		var dd := p.distance_to(c)
		if dd < best:
			best = dd
			var t := a.distance_to(c) / maxf(a.distance_to(b), .01)
			hf = lerpf(VALE_SERRA.h[i], VALE_SERRA.h[i + 1], t)
	if best > 2.5 * sig: return Vector3.ZERO
	return Vector3(exp(-.5 * pow(best / sig, 4.0)), hf, best / sig)

# ------------------------------------------------------------------------------------ consultas
func _bil(campo: PackedFloat32Array, p: Vector2) -> float:
	var fx := clampf(p.x / CEL, 0.0, nx - 1.001)
	var fz := clampf(p.y / CEL, 0.0, nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * nx + i
	return lerpf(lerpf(campo[k], campo[k + 1], tx), lerpf(campo[k + nx], campo[k + nx + 1], tx), tz)

func altura(p: Vector2) -> float:
	return _bil(h, p)

## Altura suavizada (média de 9 amostras num raio r): o alvo dos perfis viários e dos cruzamentos.
func altura_suave(p: Vector2, r := 10.0) -> float:
	var s := 0.0
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]: s += altura(p + Vector2(dx, dz) * r)
	return s / 9.0

func gradiente(p: Vector2, e := 4.0) -> Vector2:
	return Vector2(altura(p + Vector2(e, 0)) - altura(p - Vector2(e, 0)), altura(p + Vector2(0, e)) - altura(p - Vector2(0, e))) / (2.0 * e)

func costa(p: Vector2) -> float:
	return _bil(sdf_costa, p)

func serra(p: Vector2) -> float:
	return _bil(sdf_serra, p)

func lagoa(p: Vector2) -> float:
	return _bil(sdf_lagoa, p)

func morro(p: Vector2) -> float:
	return maxf(_bil(sdf_morro, p), _bil(sdf_pao, p))

func em_relevo(p: Vector2) -> float:
	return _bil(relevo, p)

func areia(p: Vector2) -> float:
	return _bil(praia, p)

# ------------------------------------------------------------------------------------ rasterização e SDF
## Máscara dos polígonos sobre os vértices da grade (par-ímpar por linha de varredura).
func _rasterizar(polys: Array) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(nx * nz)
	var xs := PackedFloat32Array()
	for poly: PackedVector2Array in polys:
		var n := poly.size()
		if n < 3: continue
		var box := Geo.caixa(poly)
		for j in range(maxi(0, floori(box.position.y / CEL)), mini(nz - 1, ceili(box.end.y / CEL)) + 1):
			var y := j * CEL
			xs.clear()
			for a in n:
				var p := poly[a]
				var q := poly[(a + 1) % n]
				if (p.y <= y) != (q.y <= y): xs.append(p.x + (y - p.y) / (q.y - p.y) * (q.x - p.x))
			xs.sort()
			var k := 0
			while k + 1 < xs.size():
				for i in range(maxi(0, ceili(xs[k] / CEL)), mini(nx - 1, floori(xs[k + 1] / CEL)) + 1): m[j * nx + i] = 1
				k += 2
	return m

## SDF em metros: + dentro (distância ao vértice de fora mais próximo), - fora.
func _sdf(mask: PackedByteArray) -> PackedFloat32Array:
	var fora := PackedFloat32Array()
	var dentro := PackedFloat32Array()
	var n := nx * nz
	fora.resize(n)
	dentro.resize(n)
	var tem := false
	for k in n:
		var v := mask[k] != 0
		tem = tem or v
		fora[k] = 0.0 if not v else 1e20    # distância até um vértice fora
		dentro[k] = 0.0 if v else 1e20      # distância até um vértice dentro
	var out := PackedFloat32Array()
	out.resize(n)
	if not tem:
		out.fill(-1e4)
		return out
	var df := _edt(fora)
	var dd := _edt(dentro)
	for k in n: out[k] = (sqrt(df[k]) - .5) * CEL if mask[k] != 0 else -(sqrt(dd[k]) - .5) * CEL
	return out

## Transformada de distância euclidiana exata (Felzenszwalb-Huttenlocher), em células ao quadrado.
func _edt(f: PackedFloat32Array) -> PackedFloat32Array:
	var d := f.duplicate()
	var m := maxi(nx, nz)
	var lin := PackedFloat32Array()
	lin.resize(m)
	var res := PackedFloat32Array()
	res.resize(m)
	var v := PackedInt32Array()
	v.resize(m)
	var z := PackedFloat32Array()
	z.resize(m + 1)
	for i in nx:
		for j in nz: lin[j] = d[j * nx + i]
		_edt1(lin, nz, res, v, z)
		for j in nz: d[j * nx + i] = res[j]
	for j in nz:
		for i in nx: lin[i] = d[j * nx + i]
		_edt1(lin, nx, res, v, z)
		for i in nx: d[j * nx + i] = res[i]
	return d

static func _edt1(f: PackedFloat32Array, n: int, d: PackedFloat32Array, v: PackedInt32Array, z: PackedFloat32Array) -> void:
	var k := 0
	v[0] = 0
	z[0] = -1e30
	z[1] = 1e30
	for q in range(1, n):
		var s := ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k])
		while s <= z[k]:
			k -= 1
			s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k])
		k += 1
		v[k] = q
		z[k] = s
		z[k + 1] = 1e30
	k = 0
	for q in n:
		while z[k + 1] < q: k += 1
		d[q] = (q - v[k]) * (q - v[k]) + f[v[k]]

## Distância (m) de cada vértice às polilinhas (só até ~60 m; além disso, 1e4).
func _distancia_linhas(linhas: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(nx * nz)
	out.fill(1e4)
	for pts: PackedVector2Array in linhas:
		for s in pts.size() - 1:
			var a := pts[s]
			var b := pts[s + 1]
			var r := 60.0
			for j in range(maxi(0, floori((minf(a.y, b.y) - r) / CEL)), mini(nz - 1, ceili((maxf(a.y, b.y) + r) / CEL)) + 1):
				for i in range(maxi(0, floori((minf(a.x, b.x) - r) / CEL)), mini(nx - 1, ceili((maxf(a.x, b.x) + r) / CEL)) + 1):
					var p := Vector2(i * CEL, j * CEL)
					var dd := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					var k := j * nx + i
					if dd < out[k]: out[k] = dd
	return out
