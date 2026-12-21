extends RefCounted
## Campo tensorial da planta v2: uma única orientação de malha, contínua, sobre a ilha inteira.
##
## Cada célula (20 m) guarda a orientação como vetor de simetria quádrupla T = (cos 4θ, sin 4θ): uma malha
## ortogonal girada de 90° é a mesma malha, então somar esses vetores com pesos nunca "inverte" a grade.
## Contribuem para a soma:
##  - os bairros: cada um com sua orientação, pesando S(t) = 3t² - 2t³ numa faixa de transição de 60 a
##    120 m em volta da fronteira (máscara do bairro borrada por caixa e passada pelo smoothstep);
##  - as guias: vias principais, trem, costa, pé do relevo e margem da lagoa, com peso gaussiano pela
##    distância e afinidade de cada bairro (Copacabana segue a praia; o Centro quase não liga para ela);
##  - um Simplex (FastNoiseLite) em duas escalas girando θ, com amplitude por bairro.
## Os mesmos pesos de bairro interpolam os parâmetros da malha (comprimento e fundo de quadra, largura,
## ruído, desencontro das transversais...). Um segundo vetor, (cos 2α, sin 2α), diz qual das duas famílias
## de ruas é a "comprida" (a que corre ao longo da quadra e por isso fica mais junta da vizinha).
const Geo = preload("geo.gd")

const CANAIS := ["comp", "fundo", "larg", "ruido", "desenc", "col", "dens", "maxlen", "jitter", "beco",
	"wander", "alinha_via", "alinha_costa", "alinha_relevo", "largos", "vazios", "ramo"]

var cel := 20.0
var w := 0
var h := 0
var c4 := PackedFloat32Array()
var s4 := PackedFloat32Array()
var c2 := PackedFloat32Array()
var s2 := PackedFloat32Array()
var ch := {}
var dom := PackedInt32Array()
var ids: Array = []
var _nz_esp := FastNoiseLite.new()

## bairros: [{id, polys: [PackedVector2Array], perfil}] em ordem de prioridade (o primeiro que contém a
## célula fica com ela); fundo: perfil de onde não há bairro (mar, mata); guias: [{pts, raio, tipo, forca}].
func construir(size: Vector2, bairros: Array, fundo: Dictionary, guias: Array, semente: int) -> void:
	w = ceili(size.x / cel) + 1
	h = ceili(size.y / cel) + 1
	var n := w * h
	ids = bairros.map(func(b): return b.id) + ["_fundo"]
	var perfis: Array = bairros.map(func(b): return b.perfil) + [fundo]
	var kf := perfis.size() - 1
	dom.resize(n)
	dom.fill(kf)
	for y in h:
		for x in w:
			var p := Vector2(x * cel, y * cel)
			for k in bairros.size():
				var hit := false
				for pl: PackedVector2Array in bairros[k].polys:
					if Geometry2D.is_point_in_polygon(p, pl):
						hit = true
						break
				if hit:
					dom[y * w + x] = k
					break
	# Pesos: a máscara de cada bairro borrada por uma caixa da largura da faixa de transição (rampa linear
	# de 0 a 1 atravessando a fronteira) e passada pelo smoothstep.
	var soma := PackedFloat32Array()
	soma.resize(n)
	var pesos: Array = []
	for k in perfis.size():
		var m := PackedFloat32Array()
		m.resize(n)
		var algum := false
		for i in n:
			if dom[i] == k:
				m[i] = 1.0
				algum = true
		if algum:
			var r := maxi(1, roundi((float(perfis[k].banda) / cel - 1.0) * .5))
			m = _caixa(m, r)
			for i in n:
				var t := m[i]
				m[i] = t * t * (3.0 - 2.0 * t)
				soma[i] += m[i]
		pesos.append(m)
	for c in CANAIS:
		var arr := PackedFloat32Array()
		arr.resize(n)
		ch[c] = arr
	c4.resize(n)
	s4.resize(n)
	c2.resize(n)
	s2.resize(n)
	for k in perfis.size():
		var m: PackedFloat32Array = pesos[k]
		var pf: Dictionary = perfis[k]
		for c in CANAIS:
			var arr: PackedFloat32Array = ch[c]
			var val := float(pf[c])
			for i in n:
				if m[i] > 0.0: arr[i] += m[i] * val
			ch[c] = arr
		var a := deg_to_rad(float(pf.ang))
		var ca := cos(4.0 * a)
		var sa := sin(4.0 * a)
		var cb := cos(2.0 * a)
		var sb := sin(2.0 * a)
		for i in n:
			var wi := m[i]
			if wi > 0.0:
				c4[i] += wi * ca
				s4[i] += wi * sa
				c2[i] += wi * cb
				s2[i] += wi * sb
	for c in CANAIS:
		var arr: PackedFloat32Array = ch[c]
		for i in n:
			if soma[i] > 1e-6: arr[i] /= soma[i]
		ch[c] = arr
	for i in n:
		if soma[i] > 1e-6:
			c2[i] /= soma[i]
			s2[i] /= soma[i]
	# Vazios (restinga da Barra): a densidade cai a zero onde o ruído de baixa frequência é baixo.
	var nzv := FastNoiseLite.new()
	nzv.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nzv.frequency = 1.0 / 380.0
	nzv.seed = semente + 41
	var dens: PackedFloat32Array = ch.dens
	var vaz: PackedFloat32Array = ch.vazios
	for y in h:
		for x in w:
			var i := y * w + x
			if vaz[i] > .01:
				var q := nzv.get_noise_2d(x * cel, y * cel)
				dens[i] *= 1.0 - vaz[i] * (1.0 - smoothstep(-.12, .1, q))
	ch.dens = dens
	_guias(guias)
	_ruido(semente)
	_nz_esp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_nz_esp.frequency = 1.0 / 260.0
	_nz_esp.seed = semente + 3

## Borra por caixa separável de raio r (bordas presas).
func _caixa(src: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * h)
	var out := PackedFloat32Array()
	out.resize(w * h)
	var inv := 1.0 / (2 * r + 1)
	for y in h:
		var b := y * w
		var acc := 0.0
		for k in range(-r, r + 1): acc += src[b + clampi(k, 0, w - 1)]
		for x in w:
			tmp[b + x] = acc * inv
			acc += src[b + mini(x + r + 1, w - 1)] - src[b + maxi(x - r, 0)]
	for x in w:
		var acc := 0.0
		for k in range(-r, r + 1): acc += tmp[clampi(k, 0, h - 1) * w + x]
		for y in h:
			out[y * w + x] = acc * inv
			acc += tmp[mini(y + r + 1, h - 1) * w + x] - tmp[maxi(y - r, 0) * w + x]
	return out

## As guias puxam a orientação para a tangente delas (e o eixo comprido da quadra para o longo delas).
func _guias(guias: Array) -> void:
	var n := w * h
	var g4c := PackedFloat32Array()
	var g4s := PackedFloat32Array()
	var g2c := PackedFloat32Array()
	var g2s := PackedFloat32Array()
	var gsum := PackedFloat32Array()
	g4c.resize(n)
	g4s.resize(n)
	g2c.resize(n)
	g2s.resize(n)
	gsum.resize(n)
	for g in guias:
		var raio: float = g.raio
		var alcance := raio * 2.2
		var af: PackedFloat32Array = ch["alinha_" + String(g.tipo)]
		var forca: float = g.get("forca", 1.0)
		var fl: float = g.get("forca_eixo", 1.0)   # quanto a guia decide qual lado da quadra é o comprido
		var pts: PackedVector2Array = Geo.reamostrar(Geo.rdp(g.pts, 1.0), 20.0)
		var dist := {}
		var tang := {}
		for s in pts.size() - 1:
			var a := pts[s]
			var b := pts[s + 1]
			if a.distance_squared_to(b) < 1e-4: continue
			var t := (b - a).normalized()
			var x0 := maxi(0, floori((minf(a.x, b.x) - alcance) / cel))
			var x1 := mini(w - 1, ceili((maxf(a.x, b.x) + alcance) / cel))
			var y0 := maxi(0, floori((minf(a.y, b.y) - alcance) / cel))
			var y1 := mini(h - 1, ceili((maxf(a.y, b.y) + alcance) / cel))
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					var p := Vector2(x * cel, y * cel)
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					if d > alcance: continue
					var i := y * w + x
					if d < dist.get(i, INF):
						dist[i] = d
						tang[i] = t
		for i in dist:
			var d: float = dist[i]
			var wgt := exp(-(d / raio) * (d / raio)) * af[i] * forca
			if wgt < 1e-3: continue
			var t: Vector2 = tang[i]
			var a2 := atan2(t.y, t.x)
			g4c[i] += wgt * cos(4.0 * a2)
			g4s[i] += wgt * sin(4.0 * a2)
			g2c[i] += wgt * fl * cos(2.0 * a2)
			g2s[i] += wgt * fl * sin(2.0 * a2)
			gsum[i] += wgt
	for i in n:
		var bx := c4[i]
		var by := s4[i]
		var bl := sqrt(bx * bx + by * by)
		if bl > 1e-5:
			bx /= bl
			by /= bl
		else:
			bx = 1.0
			by = 0.0
		var gl := sqrt(g4c[i] * g4c[i] + g4s[i] * g4s[i])
		var lam := minf(1.0 - exp(-gsum[i] * 1.3), .9)
		var vx := bx
		var vy := by
		var lx := c2[i]
		var ly := s2[i]
		if gl > 1e-5 and lam > .01:
			vx = (1.0 - lam) * bx + lam * g4c[i] / gl
			vy = (1.0 - lam) * by + lam * g4s[i] / gl
			if sqrt(vx * vx + vy * vy) < .25:   # base e guia a 45°: fica com a mais forte, sem singularidade
				vx = g4c[i] / gl if lam > .5 else bx
				vy = g4s[i] / gl if lam > .5 else by
			var g2l := sqrt(g2c[i] * g2c[i] + g2s[i] * g2s[i])
			var lam2 := minf(1.0 - exp(-g2l * 1.3), .9)
			if g2l > 1e-5:
				lx = (1.0 - lam2) * lx + lam2 * g2c[i] / g2l
				ly = (1.0 - lam2) * ly + lam2 * g2s[i] / g2l
		var vl := sqrt(vx * vx + vy * vy)
		c4[i] = vx / vl
		s4[i] = vy / vl
		c2[i] = lx
		s2[i] = ly

## Simplex em duas escalas girando θ (e o eixo comprido junto), depois uma passada de suavização.
func _ruido(semente: int) -> void:
	var n1 := FastNoiseLite.new()
	var n2 := FastNoiseLite.new()
	for nz in [n1, n2]: nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n1.frequency = 1.0 / 520.0
	n2.frequency = 1.0 / 170.0
	n1.seed = semente + 17
	n2.seed = semente + 29
	var ru: PackedFloat32Array = ch.ruido
	for y in h:
		for x in w:
			var i := y * w + x
			var p := Vector2(x * cel, y * cel)
			var delta := deg_to_rad(ru[i]) * (n1.get_noise_2d(p.x, p.y) + .45 * n2.get_noise_2d(p.x, p.y))
			var th := atan2(s4[i], c4[i]) * .25 + delta
			c4[i] = cos(4.0 * th)
			s4[i] = sin(4.0 * th)
			var l := Vector2(c2[i], s2[i]).rotated(2.0 * delta)
			c2[i] = l.x
			s2[i] = l.y
	c4 = _caixa(c4, 1)
	s4 = _caixa(s4, 1)
	for i in w * h:
		var l := sqrt(c4[i] * c4[i] + s4[i] * s4[i])
		if l > 1e-6:
			c4[i] /= l
			s4[i] /= l
		else:
			c4[i] = 1.0

# ------------------------------------------------------------------------------------ consulta
func _bil(arr: PackedFloat32Array, p: Vector2) -> float:
	var fx := clampf(p.x / cel, 0.0, w - 1.001)
	var fy := clampf(p.y / cel, 0.0, h - 1.001)
	var x0 := int(fx)
	var y0 := int(fy)
	var tx := fx - x0
	var ty := fy - y0
	var i := y0 * w + x0
	return lerpf(lerpf(arr[i], arr[i + 1], tx), lerpf(arr[i + w], arr[i + w + 1], tx), ty)

## θ local (radianos, módulo 90°).
func angulo(p: Vector2) -> float:
	return atan2(_bil(s4, p), _bil(c4, p)) * .25

## Das quatro direções da cruz local, a mais próxima de prev (assim a rua nunca "pula" de família).
func direcao(p: Vector2, prev: Vector2) -> Vector2:
	var d := Vector2.from_angle(angulo(p))
	var best := d
	var bd := d.dot(prev)
	for c in [-d, Vector2(-d.y, d.x), Vector2(d.y, -d.x)]:
		var k: float = c.dot(prev)
		if k > bd:
			bd = k
			best = c
	return best

## -1 (rua perpendicular ao eixo comprido da quadra: transversal) a 1 (rua ao longo da quadra).
func longitude(p: Vector2, d: Vector2) -> float:
	var lx := _bil(c2, p)
	var ly := _bil(s2, p)
	return clampf(lx * (d.x * d.x - d.y * d.y) + ly * (2.0 * d.x * d.y), -1.0, 1.0)

func longa(p: Vector2, d: Vector2) -> bool:
	return longitude(p, d) > 0.0

## Espaçamento entre ruas paralelas a d: o fundo da quadra se d corre ao longo dela, o comprimento se é
## transversal, a média onde o eixo comprido se dissolve (transição). Ruído suave no espaçamento.
func espaco(p: Vector2, d: Vector2) -> float:
	var t := (longitude(p, d) + 1.0) * .5
	var s := lerpf(_bil(ch.comp, p), _bil(ch.fundo, p), t)
	return s * (1.0 + _bil(ch.jitter, p) * _nz_esp.get_noise_2d(p.x, p.y))

func val(nome: String, p: Vector2) -> float:
	return _bil(ch[nome], p)

func bairro(p: Vector2) -> String:
	var x := clampi(roundi(p.x / cel), 0, w - 1)
	var y := clampi(roundi(p.y / cel), 0, h - 1)
	return ids[dom[y * w + x]]
