extends RefCounted
## O terreno final (Etapas 7 e 10): a altura natural H_nat(x,z) da topografia ajustada às vias.
##  - Platô: cada vértice da grade (4 m) perto de uma fita ou de um cruzamento recebe a altura da via no ponto
##    mais próximo (abaixo do asfalto: -0,45 m; sob a calçada: -0,25; além dela, até 4,5 m: -0,15 do topo da
##    calçada), com prioridade para quem está mais "dentro" (d - largura externa menor).
##  - Talude: transformada de distância (dead-reckoning, 8 vizinhos, dois passes) a partir dos vértices de platô:
##       H = H_nat + (H_platô(fonte) - H_nat)·(1 - smoothstep(0, Lt, d)),  Lt = clamp(|ΔH|/0,6, 3, 45)
##    (corte e aterro com rampa máxima ~1:1,7). Estruturas (tabuleiros, túneis) não mexem no terreno.
##  - Cores por vértice: fundo d'água, areia, mata (máscara de relevo), rocha (encosta > 45°), pasto, lote urbano
##    (dentro das quadras, pela cor do bairro), terra exposta nos taludes.
##  - Túneis: furo do terreno na boca (o portal cobre) e a "tampa" (o relevo sobre o tubo) numa camada própria,
##    escondida quando o carro está dentro.
const Geo = preload("res://scripts/city/planning/geo.gd")
const CEL := 4.0
const CHUNK_CEL := 32
const ALEM := 4.5

const COR_LOTE := {"centro": "7a7770", "porto": "69665f", "industrial": "68655e", "zona_norte": "827764", "suburbio": "857c66",
	"periferia": "7c715c", "vila": "7e7153", "favela_morro": "745038", "mare": "745038", "copacabana": "8a867a", "ipanema": "878476",
	"botafogo": "868073", "urca": "868475", "barra": "908869", "aeroporto": "6a6d67", "rural": "8fa865"}

var topo
var rede
var d: Dictionary
var nx := 0
var nz := 0
var hn := PackedFloat32Array()
var hp := PackedFloat32Array()
var pri := PackedFloat32Array()
var hf := PackedFloat32Array()
var fonte := PackedInt32Array()
var dist := PackedFloat32Array()
var bairro := PackedByteArray()
var lote := PackedByteArray()
var marca := PackedInt32Array()   # por célula: 0 terreno, -1 furo, k+1 tampa do túnel k
var bairros_ids: Array = []
var tuneis: Array = []
var estat := {}

func _init(plano: Dictionary, r) -> void:
	d = plano
	topo = plano.topo
	rede = r
	nx = topo.nx
	nz = topo.nz
	hn = topo.h

func construir() -> void:
	var t := Time.get_ticks_msec()
	hp.resize(nx * nz)
	pri.resize(nx * nz)
	pri.fill(INF)
	_platos_trechos()
	_platos_juncoes()
	_platos_trem()
	_marcar_tuneis()
	estat["t_platos"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	_propagar()
	_final()
	estat["t_taludes"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	_rasterizar_bairros()
	_rasterizar_quadras()
	estat["t_classes"] = Time.get_ticks_msec() - t

func altura(p: Vector2) -> float:
	var fx := clampf(p.x / CEL, 0.0, nx - 1.001)
	var fz := clampf(p.y / CEL, 0.0, nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * nx + i
	return lerpf(lerpf(hf[k], hf[k + 1], tx), lerpf(hf[k + nx], hf[k + nx + 1], tx), tz)

func _cand(k: int, h: float, p: float) -> void:
	if p < pri[k]:
		pri[k] = p
		hp[k] = h

## Uma fita de via, em segmentos de ~3 m (fora das estruturas): platô dos vértices até a largura externa + ALEM.
func _platos_trechos() -> void:
	for T in rede.trechos:
		var eixo = T.eixo
		var s0: float = T.ra
		var s1: float = float(T.L) - float(T.rb)
		if s1 - s0 < .2: continue
		var w: float = T.sec.meia
		var sw: float = T.sec.calcada
		var hc: float = T.sec.meio_fio
		var q: float = T.sec.q
		var ext := w + sw
		var R := ext + ALEM
		var n := maxi(1, ceili((s1 - s0) / 3.0))
		var pa: Vector2 = eixo.pos(s0)
		var ya: float = rede.y_em(T, s0)
		for k in range(1, n + 1):
			var s := s0 + (s1 - s0) * k / n
			var pb: Vector2 = eixo.pos(s)
			var yb: float = rede.y_em(T, s)
			var meio := (s + s0 + (s1 - s0) * (k - 1) / n) * .5
			if rede.estrutura_em(T, meio) == "":
				var hcs: float = rede.meio_fio_em(T, meio)
				_segmento(pa, pb, ya, yb, w, ext, R, q, hcs if sw > 0.0 else 0.0, sw > 0.0)
			pa = pb
			ya = yb

func _segmento(pa: Vector2, pb: Vector2, ya: float, yb: float, w: float, ext: float, R: float, q: float, hc: float, calcada: bool) -> void:
	var lo := Vector2(minf(pa.x, pb.x), minf(pa.y, pb.y)) - Vector2(R, R)
	var hi := Vector2(maxf(pa.x, pb.x), maxf(pa.y, pb.y)) + Vector2(R, R)
	var ab := pb - pa
	var L2 := maxf(ab.length_squared(), 1e-6)
	for j in range(maxi(0, ceili(lo.y / CEL)), mini(nz - 1, floori(hi.y / CEL)) + 1):
		for i in range(maxi(0, ceili(lo.x / CEL)), mini(nx - 1, floori(hi.x / CEL)) + 1):
			var v := Vector2(i * CEL, j * CEL)
			var t := clampf((v - pa).dot(ab) / L2, 0.0, 1.0)
			var dd := v.distance_to(pa + ab * t)
			if dd > R: continue
			var y := lerpf(ya, yb, t)
			var borda := y - q * w
			var h: float
			if dd <= w: h = y - q * dd - .45
			elif dd <= ext: h = borda + hc - .25
			else: h = borda + hc - (.15 if calcada else .08)
			_cand(j * nx + i, h, dd - ext)

func _platos_juncoes() -> void:
	for J in rede.juncoes:
		var poly: PackedVector2Array = J.poly
		if poly.size() < 3: continue
		var swm := 0.0
		var hcm := 0.0
		for b in J.bracos:
			swm = maxf(swm, float(b.sw))
			hcm = maxf(hcm, float(b.hc))
		var R := swm + ALEM
		var box := Geo.caixa(poly).grow(R)
		for j in range(maxi(0, ceili(box.position.y / CEL)), mini(nz - 1, floori(box.end.y / CEL)) + 1):
			for i in range(maxi(0, ceili(box.position.x / CEL)), mini(nx - 1, floori(box.end.x / CEL)) + 1):
				var v := Vector2(i * CEL, j * CEL)
				var y: float = rede.plano(J, v)
				if Geometry2D.is_point_in_polygon(v, poly):
					_cand(j * nx + i, y - .45, -6.0)
					continue
				var db := INF
				for k in poly.size():
					db = minf(db, v.distance_to(Geometry2D.get_closest_point_to_segment(v, poly[k], poly[(k + 1) % poly.size()])))
				if db > R: continue
				var h := y + hcm - (.25 if db <= swm else .15)
				if swm <= 0.0: h = y - .08
				_cand(j * nx + i, h, db - swm)

## O trilho no chão (sem aterro): platô sob o lastro.
func _platos_trem() -> void:
	if rede.ferrovia.is_empty(): return
	var eixo = rede.ferrovia.eixo
	var L: float = rede.ferrovia.L
	var s := 0.0
	var pa: Vector2 = eixo.pos(0.0)
	var ya: float = rede.y_trem(0.0)
	while s < L:
		var s2 := minf(s + 3.0, L)
		var pb: Vector2 = eixo.pos(s2)
		var yb: float = rede.y_trem(s2)
		var hm: float = topo.altura((pa + pb) * .5)
		if (ya + yb) * .5 - hm < .6:
			_segmento(pa, pb, ya - .55, yb - .55, 4.4, 4.4, 4.4 + ALEM, 0.0, 0.0, false)
		pa = pb
		ya = yb
		s = s2

## Dead-reckoning: cada vértice guarda o vértice de platô mais próximo (fonte) e a distância euclidiana a ele.
func _propagar() -> void:
	var n := nx * nz
	fonte.resize(n)
	fonte.fill(-1)
	dist.resize(n)
	dist.fill(INF)
	for k in n:
		if pri[k] < INF:
			fonte[k] = k
			dist[k] = 0.0
	var viz1 := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0)]
	var viz2 := [Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]
	for j in nz:
		for i in nx:
			var k := j * nx + i
			for o: Vector2i in viz1:
				var ii := i + o.x
				var jj := j + o.y
				if ii < 0 or jj < 0 or ii >= nx or jj >= nz: continue
				var f := fonte[jj * nx + ii]
				if f < 0: continue
				var dd := Vector2(i - f % nx, j - f / nx).length() * CEL
				if dd < dist[k]:
					dist[k] = dd
					fonte[k] = f
	for j in range(nz - 1, -1, -1):
		for i in range(nx - 1, -1, -1):
			var k := j * nx + i
			for o: Vector2i in viz2:
				var ii := i + o.x
				var jj := j + o.y
				if ii < 0 or jj < 0 or ii >= nx or jj >= nz: continue
				var f := fonte[jj * nx + ii]
				if f < 0: continue
				var dd := Vector2(i - f % nx, j - f / nx).length() * CEL
				if dd < dist[k]:
					dist[k] = dd
					fonte[k] = f

func _final() -> void:
	var n := nx * nz
	hf.resize(n)
	var corte := 0
	var aterro := 0
	for k in n:
		if pri[k] < INF:
			hf[k] = hp[k]
			if hp[k] - hn[k] < -.5: corte += 1
			elif hp[k] - hn[k] > .5: aterro += 1
			continue
		var f := fonte[k]
		var h := hn[k]
		if f >= 0:
			var delta := hp[f] - h
			var Lt := clampf(absf(delta) / .6, 3.0, 45.0)
			var w := 1.0 - smoothstep(0.0, Lt, dist[k])
			if h < 0.0: w *= smoothstep(-4.0, 0.0, h)   # não aterra o mar além do raso
			h += delta * w
			if delta * w < -.5: corte += 1
			elif delta * w > .5: aterro += 1
		hf[k] = h
	# Cobertura mínima sobre o tubo dos túneis (crista com taludes 1:1 para os lados).
	for k in teto:
		hf[k] = maxf(hf[k], float(teto[k]))
	estat["vertices_corte"] = corte
	estat["vertices_aterro"] = aterro

# ------------------------------------------------------------------------------------ classes do solo
func _scan(poly: PackedVector2Array, valor: int, alvo: PackedByteArray) -> void:
	var box := Geo.caixa(poly)
	for j in range(maxi(0, ceili(box.position.y / CEL)), mini(nz - 1, floori(box.end.y / CEL)) + 1):
		var z := j * CEL
		var xs: Array = []
		for k in poly.size():
			var a := poly[k]
			var b := poly[(k + 1) % poly.size()]
			if (a.y <= z and b.y > z) or (b.y <= z and a.y > z):
				xs.append(a.x + (z - a.y) / (b.y - a.y) * (b.x - a.x))
		xs.sort()
		for m in range(0, xs.size() - 1, 2):
			for i in range(maxi(0, ceili(float(xs[m]) / CEL)), mini(nx - 1, floori(float(xs[m + 1]) / CEL)) + 1):
				alvo[j * nx + i] = valor

func _rasterizar_bairros() -> void:
	bairro.resize(nx * nz)
	bairro.fill(0)
	var terr: Array = d.territorios
	for idx in range(terr.size() - 1, -1, -1):   # o primeiro da lista é o dono da sobreposição: vem por último
		var tb: Dictionary = terr[idx]
		for poly: PackedVector2Array in tb.polys: _scan(poly, idx + 1, bairro)
	bairros_ids = terr.map(func(x): return String(x.id))

func _rasterizar_quadras() -> void:
	lote.resize(nx * nz)
	lote.fill(0)
	for q in d.quadras: _scan(Geometry2D.offset_polygon(q.pts, -1.0)[0] if not Geometry2D.offset_polygon(q.pts, -1.0).is_empty() else q.pts, 1, lote)

func id_bairro(k: int) -> String:
	var b := bairro[k]
	return "" if b == 0 else String(bairros_ids[b - 1])

## Por túnel, cada vértice perto do tubo é projetado no eixo (s, u):
##  - teto: dentro (a < s < b) o terreno fica ao menos 1,2 m acima do teto do tubo, caindo 1:1 além de W+4;
##  - célula com cantos dos dois lados de uma boca (s = a ou s = b) e perto do eixo: furo (o bloco do portal
##    cobre); célula com algum canto dentro e |u| ≤ W+6: tampa (camada própria, some com o carro dentro).
const TUBO_TOPO := 7.2
var teto := {}   # vértice -> altura mínima

func _marcar_tuneis() -> void:
	marca.resize(nx * nz)
	marca.fill(0)
	for T in rede.trechos:
		for f in T.estruturas:
			if f.tipo != "tunel": continue
			var id := tuneis.size()
			var W: float = float(T.sec.meia) + float(T.sec.calcada) + .3
			tuneis.append({"t": T.id, "a": f.a, "b": f.b, "W": W, "camada": "tampa_%d" % id})
			var eixo = T.eixo
			var a: float = f.a
			var b: float = f.b
			var pts := PackedVector2Array()
			var s := a - 8.0
			while s <= b + 8.0:
				pts.append(eixo.pos(s))
				s += 4.0
			var box := Geo.caixa(pts).grow(W + 14.0)
			var i0 := maxi(0, floori(box.position.x / CEL))
			var j0 := maxi(0, floori(box.position.y / CEL))
			var i1 := mini(nx - 1, ceili(box.end.x / CEL))
			var j1 := mini(nz - 1, ceili(box.end.y / CEL))
			var bw := i1 - i0 + 1
			var su := {}   # vértice local -> Vector2(s, u)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var v := Vector2(i * CEL, j * CEL)
					var p: Vector2 = eixo.projetar(v, a - 12.0, b + 12.0)
					su[(j - j0) * bw + (i - i0)] = p
					if p.x > a and p.x < b:
						var h: float = rede.y_em(T, p.x) + TUBO_TOPO - maxf(0.0, absf(p.y) - (W + 4.0))
						var k := j * nx + i
						if h > hn[k] - 50.0: teto[k] = maxf(float(teto.get(k, -INF)), h)
			for j in range(j0, j1):
				for i in range(i0, i1):
					var smin := INF
					var smax := -INF
					var umin := INF
					for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
						var q: Vector2 = su[(j - j0 + o.y) * bw + (i - i0 + o.x)]
						smin = minf(smin, q.x)
						smax = maxf(smax, q.x)
						umin = minf(umin, absf(q.y))
					var k := j * nx + i
					var cruza := (smin < a + .3 and smax > a - .3) or (smin < b + .3 and smax > b - .3)
					if cruza and umin <= W + 1.5: marca[k] = -1
					elif smax > a and smin < b and umin <= W + 6.0 and marca[k] == 0: marca[k] = id + 1
	estat["tuneis"] = tuneis.size()

# ------------------------------------------------------------------------------------ cor e malha
func _cor(k: int, i: int, j: int, inclin: float) -> Color:
	var h := hf[k]
	var p := Vector2(i * CEL, j * CEL)
	var ru := fposmod(sin(float(i) * 12.9898 + float(j) * 78.233) * 43758.5453, 1.0)
	var var_ := .94 + .12 * ru
	if h < -.15:
		return Color("c2b48c").lerp(Color("2f4a4e"), smoothstep(-.15, -9.0, h)) * var_
	var r: float = topo.relevo[k]
	var pr: float = topo.praia[k]
	var b := id_bairro(k)
	var c := Color("6b8a46")   # grama
	if b == "rural": c = Color("7b9455").lerp(Color("6a8546"), ru)
	elif b in ["favela_morro", "mare"]: c = Color("7f6a4b")
	if lote[k] == 1 and b != "rural": c = Color(String(COR_LOTE.get(b, "837b69")))
	if r > .05: c = c.lerp(Color("3f6633").lerp(Color("4a7339"), ru), smoothstep(.05, .6, r))
	if pr > .2 and h < 4.0: c = c.lerp(Color("b09a6a"), smoothstep(.2, .7, pr))
	# A areia vai até a água (antes sobrava uma tira de grama entre as duas) e escurece, molhada, na linha da maré.
	var beira := _areia_beira(k, i, j)
	if beira > 0.0 and h < 3.0: c = c.lerp(Color("b09a6a"), beira)
	if maxf(pr, beira) > .3 and h < .75: c = c.lerp(Color("8d7c58"), (1.0 - smoothstep(.3, .75, h)) * .7)
	var dg := absf(hf[k] - hn[k])
	if dg > .6 and pri[k] == INF: c = c.lerp(Color("8a6a4a"), smoothstep(.6, 3.0, dg) * .7)
	if inclin > .9: c = c.lerp(Color("7c766b"), smoothstep(.9, 1.6, inclin))
	if topo.sdf_costa[k] > -1.0 and topo.sdf_costa[k] < 2.0 and pr < .2 and h < 2.0: c = c.lerp(Color("6f6a5f"), .5)   # costão/cais
	return c * var_

## Quanto o vértice é a beira de uma praia: perto da água e a menos de ~24 m (6 células) de areia.
func _areia_beira(k: int, i: int, j: int) -> float:
	var dc: float = topo.sdf_costa[k]
	if dc > 26.0 or dc < -6.0: return 0.0
	var melhor := 0.0
	for r in [2, 4, 6, 9]:
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var q: Vector2i = Vector2i(i, j) + (o as Vector2i) * int(r)
			if q.x >= 0 and q.y >= 0 and q.x < nx and q.y < nz: melhor = maxf(melhor, float(topo.praia[q.y * nx + q.x]) * (1.0 - float(r) / 13.0))
	return smoothstep(.2, .45, melhor) * (1.0 - smoothstep(18.0, 26.0, dc))

func montar(malha) -> void:
	var cx_n := ceili(float(nx - 1) / CHUNK_CEL)
	var cz_n := ceili(float(nz - 1) / CHUNK_CEL)
	for cz in cz_n:
		for cx in cx_n:
			var i0 := cx * CHUNK_CEL
			var j0 := cz * CHUNK_CEL
			var i1 := mini(i0 + CHUNK_CEL, nx - 1)
			var j1 := mini(j0 + CHUNK_CEL, nz - 1)
			var linhas: Array = []
			var cores: Array = []
			var normais: Array = []
			var fundo := true
			for j in range(j0, j1 + 1):
				var L := PackedVector3Array()
				var C := PackedColorArray()
				var N := PackedVector3Array()
				for i in range(i0, i1 + 1):
					var k := j * nx + i
					var h := hf[k]
					if h > -2.5: fundo = false
					L.append(Vector3(i * CEL, h, j * CEL))
					var gx := (hf[j * nx + mini(i + 1, nx - 1)] - hf[j * nx + maxi(i - 1, 0)]) / (2.0 * CEL)
					var gz := (hf[mini(j + 1, nz - 1) * nx + i] - hf[maxi(j - 1, 0) * nx + i]) / (2.0 * CEL)
					N.append(Vector3(-gx, 1.0, -gz).normalized())
					C.append(_cor(k, i, j, Vector2(gx, gz).length()))
				linhas.append(L)
				cores.append(C)
				normais.append(N)
			var camada_quad := func(ii: int, jj: int) -> String:
				var m := marca[(j0 + jj) * nx + i0 + ii]
				if m < 0: return ""
				if m > 0: return "tampa_%d" % (m - 1)
				return "terreno"
			var colide := func(ii: int, jj: int) -> bool:
				var k := (j0 + jj) * nx + i0 + ii
				if marca[k] < 0: return false
				return maxf(maxf(hf[k], hf[k + 1]), maxf(hf[k + nx], hf[k + nx + 1])) > -2.5
			malha.grade("terreno", Vector2i(cx, cz), linhas, cores, normais, camada_quad, colide)
			if fundo: estat["chunks_fundo"] = int(estat.get("chunks_fundo", 0)) + 1

## A borda do mapa: o terreno acaba num paredão de terra até abaixo do fundo do mar (o continente nas bordas).
func saia_borda(malha) -> void:
	var cor := Color("6e5a44")
	var lados := [[Vector2i(0, 0), Vector2i(1, 0), nx - 1, Vector3.FORWARD], [Vector2i(0, nz - 1), Vector2i(1, 0), nx - 1, Vector3.BACK],
		[Vector2i(0, 0), Vector2i(0, 1), nz - 1, Vector3.LEFT], [Vector2i(nx - 1, 0), Vector2i(0, 1), nz - 1, Vector3.RIGHT]]
	for l in lados:
		var o: Vector2i = l[0]
		var dd: Vector2i = l[1]
		for k in int(l[2]):
			var a := o + dd * k
			var b := a + dd
			var ha := hf[a.y * nx + a.x]
			var hb := hf[b.y * nx + b.x]
			if maxf(ha, hb) < -1.0: continue
			var A := Vector3(a.x * CEL, ha, a.y * CEL)
			var B := Vector3(b.x * CEL, hb, b.y * CEL)
			malha.quad("terreno", A, B, Vector3(B.x, -25.0, B.z), Vector3(A.x, -25.0, A.z), cor, l[3], false)
