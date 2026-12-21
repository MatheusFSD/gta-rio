extends SceneTree
## godot --headless --fixed-fps 60 --path . --script res://tests/mapa_v3_drive.gd
## Volta de carro pelo mapa V3 com a física real do jogo: o herói entra no carro do começo (Barra) e um piloto
## automático (pure pursuit na faixa da direita + perfil de velocidade por curvatura e frenagem) segue uma rota
## pela rede de vias: Barra → serra → Zona Norte → Subúrbio → Centro → Zona Sul. Mede a chegada a cada parada,
## travamentos, capotagens, quedas (vão na colisão) e saídas da rota.
const PlanV3 = preload("res://scripts/city/city_plan_v3.gd")
const Rede = preload("res://scripts/city/mapa3d/rede3d.gd")
const DT := 1.0 / 60.0
const PASSO := 2.0          # m entre pontos da rota
const A_LAT := 4.0          # m/s² de aceleração lateral admitida pelo piloto
const DESACEL := 4.0        # m/s² de frenagem planejada
const PROIBIDAS := ["viela", "beco"]
const PARADAS := [["serra", "serra"], ["zona_norte", "Zona Norte"], ["suburbio", "Subúrbio"], ["centro", "Centro"],
	["copacabana", "Zona Sul (Copacabana)"]]

var city: Node3D
var rede
var d: Dictionary
var car
var rota := PackedVector2Array()
var ry := PackedFloat32Array()      # cota da pista em cada ponto
var rlim := PackedFloat32Array()    # velocidade da classe da via
var vprof := PackedFloat32Array()
var acum := PackedFloat32Array()
var marcos: Array = []
var prox := 0
var idx := 0
var frames := 0
var fase := "assentar"
var t := 0.0
var ev := {"presos": 0, "resgates": 0, "capotou": 0, "caiu": 0, "fora": 0}
var preso_t := 0.0
var re_t := 0.0
var capot_t := 0.0
var fora_t := 0.0
var ultimo_preso := Vector2.INF
var presos_aqui := 0
var log_t := 0.0
var vmax := 0.0
var andou := 0.0
var ultimo_p := Vector2.ZERO
var checks := 0
var falhas := 0
var adj := {}

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond: falhas += 1
	print(("ok: " if cond else "FALHOU: ") + what)

func _initialize() -> void:
	d = PlanV3.gerar()
	rede = Rede.new(d)
	rede.construir()
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _step(throttle: float, steer: float) -> void:
	city.cars.update(DT, throttle, steer, false, false)
	city.sim.update(DT, {})

func _physics_process(_dt: float) -> bool:
	frames += 1
	if frames == 2: city.set_physics_process(false)
	if frames < 2: return false
	match fase:
		"assentar":
			_step(0, 0)
			if frames < 90: return false
			var sim = city.sim
			# O carro do começo é o mais perto do herói (na calçada, a uns 4 m): ele anda até a porta.
			for c in city.cars.cars:
				if car == null or Vector2(c.global_position.x, c.global_position.z).distance_to(sim.player.p) < _pos().distance_to(sim.player.p): car = c
			ok(car != null and _pos().distance_to(sim.player.p) < 8.0, "carro ao lado do herói no começo (%.1f m)" % _pos().distance_to(sim.player.p))
			if car == null: return _fim()
			sim.player.p = _pos() - Vector2.from_angle(car.heading()).orthogonal() * 1.9
			city.cars.refresh()
			city.cars.toggle(sim.player.p)
			ok(city.cars.driving == car and sim.player.in_car, "o herói entrou no carro")
			_planejar()
			if fase == "fim": return _fim()
			ultimo_p = _pos()
			fase = "dirigir"
		"dirigir":
			_dirigir()
			if fase == "fim": return _fim()
	return false

func _pos() -> Vector2:
	return Vector2(car.global_position.x, car.global_position.z)

# ------------------------------------------------------------------------------------------- rota
func _cat_ok(T: Dictionary) -> bool:
	if T.cat in PROIBIDAS or T.ja == T.jb: return false
	return rede.juncoes[T.ja].tipo != "barreira" and rede.juncoes[T.jb].tipo != "barreira"

func _planejar() -> void:
	for T in rede.trechos:
		if not _cat_ok(T): continue
		for par in [[T.ja, T.jb, true], [T.jb, T.ja, false]]:
			if not adj.has(par[0]): adj[par[0]] = []
			adj[par[0]].append([T.id, par[1], par[2]])
	# O trecho do carro e a ponta à frente.
	var p := _pos()
	var tc := -1
	var bd := INF
	var hdg := Vector2.from_angle(car.heading())
	for T in rede.trechos:
		if not _cat_ok(T): continue
		var q: Vector2 = T.eixo.projetar(p)
		if q.x <= float(T.ra) or q.x >= float(T.L) - float(T.rb) or absf(q.y) > float(T.sec.meia) + 1.5: continue
		if absf(rede.y_em(T, q.x) - car.global_position.y) > 2.5 or absf(hdg.dot(T.eixo.tang(q.x))) < .7: continue
		if absf(q.y) < bd:
			bd = absf(q.y)
			tc = T.id
	ok(tc >= 0, "carro sobre um trecho de via no começo")
	if tc < 0:
		for T in rede.trechos:
			var q: Vector2 = T.eixo.projetar(p)
			if q.x > 0.0 and q.x < T.L and absf(q.y) < 15.0:
				print("   candidato T%d %s s=%.1f u=%.1f ra=%.1f rb=%.1f meia=%.1f y=%.2f carro y=%.2f dot=%.2f cat_ok=%s" % [T.id, T.cat, q.x, q.y, T.ra, T.rb,
					T.sec.meia, rede.y_em(T, q.x), car.global_position.y, hdg.dot(T.eixo.tang(q.x)), _cat_ok(T)])
		fase = "fim"
		return
	var Tc: Dictionary = rede.trechos[tc]
	print("começo: T%d %s %s, y pista %.2f, carro %.2f" % [tc, Tc.cat, Tc.nome, rede.y_em(Tc, Tc.eixo.projetar(p).x), car.global_position.y])
	var sc: float = Tc.eixo.projetar(p).x
	var fwd: bool = Vector2.from_angle(car.heading()).dot(Tc.eixo.tang(sc)) > 0.0
	_anexar(Tc, fwd, sc + (4.0 if fwd else -4.0))
	var j: int = Tc.jb if fwd else Tc.ja
	var ultimo_t: int = tc
	# Paradas: o trecho mais longo da serra (percorrido de ponta a ponta) e uma junção central de cada bairro.
	var alvos: Array = []
	var serra := {}
	for T in rede.trechos:
		if String(T.via) == "serra" and _cat_ok(T) and (serra.is_empty() or T.L > serra.L): serra = T
	for par in PARADAS:
		if par[0] == "serra":
			var a: int = serra.ja
			var b: int = serra.jb
			if rede.juncoes[a].p.distance_to(p) > rede.juncoes[b].p.distance_to(p):
				var tmp := a
				a = b
				b = tmp
			alvos.append([a, ""])
			alvos.append([b, par[1]])
		else:
			alvos.append([_centro_bairro(par[0]), par[1]])
	for al in alvos:
		if al[0] < 0:
			ok(false, "parada sem junção: %s" % al[1])
			continue
		var cam := _dijkstra(j, al[0], ultimo_t)
		if cam.is_empty() and j != al[0]:
			ok(false, "sem caminho até %s" % al[1])
			continue
		for passo in cam:
			_anexar(rede.trechos[passo[0]], passo[1])
			ultimo_t = passo[0]
		j = al[0]
		if al[1] != "": marcos.append({"i": rota.size() - 1, "nome": al[1], "p": rede.juncoes[j].p})
	_reamostrar()
	print("rota: %.1f km, %d pontos, paradas %s" % [acum[acum.size() - 1] / 1000.0, rota.size(), marcos.map(func(m): return m.nome)])

func _centro_bairro(nome: String) -> int:
	var js: Array = []
	var cen := Vector2.ZERO
	for J in rede.juncoes:
		if J.tipo != "cruzamento" or not adj.has(J.id): continue
		if String(d.campo.bairro(J.p)) != nome: continue
		var bom := false
		for b in J.bracos:
			if String(b.cat) in ["arterial", "coletora", "expressa"]: bom = true
		if not bom: continue
		js.append(J)
		cen += J.p
	if js.is_empty(): return -1
	cen /= js.size()
	var best: Dictionary = js[0]
	for J in js:
		if J.p.distance_to(cen) < best.p.distance_to(cen): best = J
	return best.id

## Caminho mais rápido (tempo na velocidade da classe + 3 s por junção); a saída de `a` não volta pelo trecho
## `proibido` (o da chegada), para não haver retorno em U dentro do cruzamento.
func _dijkstra(a: int, b: int, proibido := -1) -> Array:
	var dist := {a: 0.0}
	var de := {}
	var aberto := [a]
	var fechado := {}
	while not aberto.is_empty():
		var bi := 0
		for k in aberto.size():
			if dist[aberto[k]] < dist[aberto[bi]]: bi = k
		var u: int = aberto[bi]
		aberto.remove_at(bi)
		if u == b: break
		if fechado.has(u): continue
		fechado[u] = true
		for e in adj.get(u, []):
			if u == a and e[0] == proibido: continue
			var T: Dictionary = rede.trechos[e[0]]
			var custo: float = float(dist[u]) + T.L / float(T.sec.v) + 3.0
			if custo < float(dist.get(e[1], INF)):
				dist[e[1]] = custo
				de[e[1]] = [u, e[0], e[2]]
				aberto.append(e[1])
	if not de.has(b): return []
	var cam: Array = []
	var v := b
	while v != a:
		cam.push_front([de[v][1], de[v][2]])
		v = de[v][0]
	return cam

## A faixa de rolamento da direita: na interna das vias de várias faixas, no meio da única nas outras.
func _anexar(T: Dictionary, fwd: bool, s_ini := -1.0) -> void:
	var sec: Dictionary = T.sec
	var u: float = float(sec.canteiro) * .5 + float(sec.lane) * (.5 if int(sec.faixas) == 1 else 1.0)
	var s0: float = T.ra
	var s1: float = float(T.L) - float(T.rb)
	if s_ini >= 0.0:
		if fwd: s0 = clampf(s_ini, s0, s1)
		else: s1 = clampf(s_ini, s0, s1)
	var n := maxi(2, ceili((s1 - s0) / 2.0))
	# Dentro do cruzamento a rota faz a curva pela pista (Bézier com o controle no encontro das duas faixas); em linha
	# reta ela cortaria a esquina por cima da calçada, onde agora há edificações.
	if rota.size() > 1:
		var a := s0 if fwd else s1
		var sg := 1.0 if fwd else -1.0
		var p0 := rota[rota.size() - 1]
		var d0 := (p0 - rota[rota.size() - 2]).normalized()
		var p1: Vector2 = T.eixo.pos(a) + T.eixo.nrm(a) * (u * sg)
		var d1: Vector2 = T.eixo.tang(a) * sg
		var x: Variant = Geometry2D.line_intersects_line(p0, d0, p1, d1)
		if x is Vector2 and ((x as Vector2) - p0).dot(d0) > .5 and (p1 - (x as Vector2)).dot(d1) > .5 and p0.distance_to(x) < 40.0 and p1.distance_to(x) < 40.0:
			var y0 := ry[ry.size() - 1]
			var y1: float = rede.y_em(T, a)
			var l0 := rlim[rlim.size() - 1]
			for k in range(1, 10):
				var f := k / 10.0
				rota.append(p0.lerp(x, f).lerp((x as Vector2).lerp(p1, f), f))
				ry.append(lerpf(y0, y1, f))
				rlim.append(minf(l0, float(sec.v)))
	for k in n + 1:
		var s := lerpf(s0, s1, float(k) / n) if fwd else lerpf(s1, s0, float(k) / n)
		rota.append(T.eixo.pos(s) + T.eixo.nrm(s) * (u if fwd else -u))
		ry.append(rede.y_em(T, s))
		rlim.append(float(sec.v))

func _reamostrar() -> void:
	var ac := PackedFloat32Array([0.0])
	for i in range(1, rota.size()): ac.append(ac[i - 1] + rota[i - 1].distance_to(rota[i]))
	var total: float = ac[ac.size() - 1]
	var n := ceili(total / PASSO)
	var r2 := PackedVector2Array()
	var y2 := PackedFloat32Array()
	var l2 := PackedFloat32Array()
	var j := 1
	for k in n + 1:
		var s := total * k / n
		while j < rota.size() - 1 and ac[j] < s: j += 1
		var f := clampf((s - ac[j - 1]) / maxf(ac[j] - ac[j - 1], 1e-6), 0.0, 1.0)
		r2.append(rota[j - 1].lerp(rota[j], f))
		y2.append(lerpf(ry[j - 1], ry[j], f))
		l2.append(minf(rlim[j - 1], rlim[j]))
	for mc in marcos: mc.i = roundi(ac[mc.i] / total * n)
	rota = r2
	ry = y2
	rlim = l2
	acum = PackedFloat32Array()
	for k in rota.size(): acum.append(k * total / n)
	# Velocidade: classe da via, curva (√(a/κ), κ medido em ±6 m) e frenagem antes (passe de trás para a frente).
	vprof.resize(rota.size())
	var mm := 3
	for k in rota.size():
		var a := rota[maxi(k - mm, 0)]
		var b := rota[k]
		var c := rota[mini(k + mm, rota.size() - 1)]
		var th := absf(angle_difference((b - a).angle(), (c - b).angle())) if a != b and b != c else 0.0
		var kap := th / (mm * PASSO)
		vprof[k] = minf(rlim[k] * .9, sqrt(A_LAT / maxf(kap, 1e-4)))
	for k in range(rota.size() - 2, -1, -1):
		vprof[k] = minf(vprof[k], sqrt(vprof[k + 1] * vprof[k + 1] + 2.0 * DESACEL * PASSO))
	vprof[vprof.size() - 1] = 0.0

# ----------------------------------------------------------------------------------------- piloto
func _dirigir() -> void:
	t += DT
	var p := _pos()
	var n := rota.size()
	var bi := idx
	var bd := INF
	for i in range(idx, mini(idx + 40, n)):
		var dd := rota[i].distance_squared_to(p)
		if dd < bd:
			bd = dd
			bi = i
	idx = bi
	var lat := sqrt(bd)
	var v: float = car.forward_speed()
	vmax = maxf(vmax, v)
	andou += p.distance_to(ultimo_p)
	ultimo_p = p
	var ld := clampf(5.0 + .45 * absf(v), 6.0, 20.0)
	var j := idx
	while j < n - 1 and acum[j] - acum[idx] < ld: j += 1
	var erro := angle_difference(car.heading(), (rota[j] - p).angle())
	var steer := clampf(-2.2 * erro, -1.0, 1.0)
	var v_alvo := vprof[mini(idx + 2, n - 1)]
	var thr := clampf((v_alvo - v) * .35, -1.0, 1.0)
	if v < .5 and thr < 0.0: thr = 0.0
	# Travou (parede, meio-fio, outro carro): ré curta com a direção invertida.
	if re_t > 0.0:
		re_t -= DT
		_step(-1.0, -steer)
	else:
		_step(thr, steer)
		if absf(v) < .8 and v_alvo > 3.0: preso_t += DT
		else: preso_t = 0.0
		if preso_t > 2.5:
			preso_t = 0.0
			ev.presos += 1
			print("   preso em %s (%s), t=%.0f s: %s" % [p.round(), d.campo.bairro(p), t, _contato()])
			presos_aqui = presos_aqui + 1 if p.distance_to(ultimo_preso) < 30.0 else 1
			ultimo_preso = p
			re_t = 1.5
			if presos_aqui >= 4: _resgatar("travado no mesmo lugar")
	# Capotou, caiu por um vão da colisão, saiu da rota.
	if car.global_basis.y.y < .4: capot_t += DT
	else: capot_t = 0.0
	if capot_t > 1.5:
		ev.capotou += 1
		_resgatar("capotou")
	if car.global_position.y < ry[idx] - 4.0:
		ev.caiu += 1
		_resgatar("caiu abaixo da pista (y %.1f, pista %.1f)" % [car.global_position.y, ry[idx]])
	if lat > 10.0: fora_t += DT
	else: fora_t = 0.0
	if fora_t > 2.0:
		ev.fora += 1
		_resgatar("saiu da rota (%.0f m)" % lat)
	# Paradas e registro.
	while prox < marcos.size() and idx >= marcos[prox].i - 3:
		var m: Dictionary = marcos[prox]
		print("chegou: %s em t=%.0f s, %.1f km rodados, em %s (bairro %s)" % [m.nome, t, andou / 1000.0, p.round(), d.campo.bairro(p)])
		prox += 1
	if t - log_t >= 30.0:
		log_t = t
		print("   t=%.0f s  %s  %s  %.0f km/h  (%d/%d)" % [t, p.round(), d.campo.bairro(p), v * 3.6, idx, n])
	if idx >= n - 4 or t > acum[n - 1] / 4.0 + 120.0: fase = "fim"

## O que está na frente do carro (raios a .3 m e 1 m do chão) e a curva da rota à frente, para o registro.
func _contato() -> String:
	var esp := (car as Node3D).get_world_3d().direct_space_state
	var txt := "carro y %.2f (pista %.2f), inclinação %.2f;" % [car.global_position.y, ry[idx], car.global_basis.z.y]
	for sentido in [1.0, -1.0]:
		for h in [.25, .8]:
			var o: Vector3 = car.global_position + Vector3.UP * h
			var q := PhysicsRayQueryParameters3D.create(o, o + car.global_basis.z * sentido * 4.0)
			q.exclude = [car.get_rid()]
			var hit := esp.intersect_ray(q)
			if not hit.is_empty():
				txt += " %s h%.1f: %s n=%s em %s;" % ["frente" if sentido > 0 else "trás", h, (hit.collider as Node).name, (hit.normal as Vector3).snappedf(.01),
					(hit.position as Vector3).snappedf(.1)]
	var k := mini(idx + 10, rota.size() - 1)
	txt += " curva à frente %.0f°" % rad_to_deg(angle_difference((rota[mini(idx + 1, rota.size() - 1)] - rota[idx]).angle(), (rota[k] - rota[k - 1]).angle()))
	return txt

func _resgatar(motivo: String) -> void:
	ev.resgates += 1
	var k := mini(idx + 12, rota.size() - 2)
	var dirv := rota[k + 1] - rota[k]
	print("   RESGATE (%s) em %s, t=%.0f s: %s" % [motivo, _pos().round(), t, _contato()])
	city.cars.teleport(car, Transform3D(Basis(Vector3.UP, PI / 2 - dirv.angle()), Vector3(rota[k].x, ry[k] + .6, rota[k].y)))
	idx = k
	presos_aqui = 0
	capot_t = 0.0
	fora_t = 0.0
	re_t = 0.0

func _fim() -> bool:
	if car != null and not rota.is_empty():
		print("\nvolta: %.1f km em %.0f s (média %.0f km/h, máxima %.0f km/h); eventos %s" % [andou / 1000.0, t, andou / maxf(t, 1.0) * 3.6, vmax * 3.6, ev])
		ok(prox == marcos.size(), "chegou às %d paradas (%d)" % [marcos.size(), prox])
		ok(idx >= rota.size() - 4, "terminou a rota (%d/%d)" % [idx, rota.size()])
		ok(ev.capotou == 0, "nenhuma capotagem")
		ok(ev.caiu == 0, "nenhuma queda por vão da colisão")
		ok(ev.fora == 0, "não saiu da rota")
		ok(ev.resgates == 0, "nenhum resgate")
		ok(ev.presos <= 3, "no máximo 3 travadas (%d)" % ev.presos)
	print("\n%d verificações, %d falhas" % [checks, falhas])
	quit(1 if falhas else 0)
	return true
