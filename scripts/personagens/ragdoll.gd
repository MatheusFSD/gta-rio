class_name Ragdoll
extends RefCounted
## O corpo mole na morte. Quando alguém morre (e não foi cortado ao meio), o visual dele deixa de
## seguir a simulação e a física assume: onze corpos (quadril, peito, cabeça, braços, antebraços,
## coxas, canelas) presos por pinos, com limites de abertura e torção (_limitar), criados por código sobre o esqueleto Mixamo, com a
## velocidade que ele tinha (arremesso, queda) e o impulso do golpe que o matou.
##
## Também derrubado e vivo (soco, esbarrão de carro), como **temporário**: a física só
## manda no visual; a simulação continua dona da posição. Quando ele começa a levantar, levantar()
## devolve o corpo à animação aos poucos (influence de 1 a 0 em LEVANTA) e o ragdoll some. Se ele
## morrer antes, tornar_permanente() o mantém mole.
##
## O corpo cai em cima da colisão do mapa, das edificações e dos carros (MASCARA_CENARIO); um carro em movimento o
## empurra, mas ele não segura o carro. Os corpos não colidem entre si nem com outros ragdolls.
##
## Custo: no máximo MAX_ATIVOS ao mesmo tempo; cada morto vira estátua (pose fixa, sem física) depois
## de VIDA segundos ou quando outro mais novo precisa da vaga (os mortos saem antes dos vivos).
##
## Tempo: o jogo desacelera o mundo pelo próprio relógio (câmera lenta, parada no impacto), mas a
## física roda no relógio real. Na câmera lenta, passo() multiplica as velocidades por s_novo / s_velho e a
## gravidade por s²: a mesma trajetória, na velocidade do mundo. Na parada no impacto e na pausa ele guarda as
## velocidades, segura o corpo e as devolve depois (encolher para 0,02 e multiplicar por 50 na volta estourava as juntas).
const MASCARA_CENARIO := 1 | (1 << 9)   # mapa (camada 10), edificações e carros (camada 1)
const CAMADA_CORPO := 4          # camada dos ossos do ragdoll
const MAX_ATIVOS := 8
const VIDA := 5.0                # s de física antes de virar estátua
const LEVANTA := .45             # s para o vivo voltar da física à animação de levantar
## O vivo mole segue, no plano do chão, o quadril da animação (que está onde a simulação o pôs):
## assim levanta onde caiu. SEGUE corrige a distância (1/s); SEGUE_FRACAO é quanto da diferença de
## velocidade entra por quadro (o mesmo para todos os ossos: não entorta o corpo, só o leva).
## Derrubado e vivo: o golpe pega no alto do corpo. A velocidade na horizontal de cada osso vai de
## TOMBA_PES (no chão) a TOMBA_CABECA (a ALTURA_CORPO), e o corpo já sai girando para trás, caindo
## enquanto voa (com a mesma velocidade em todos, ele deslizava em pé e só depois tombava). E, por
## mais fraco que seja o golpe, um giro mínimo (m/s, na direção do golpe): GIRO_PES < 0 tira os pés
## do chão para a frente, GIRO_CABECA joga a cabeça para trás.
const TOMBA_PES := .6
const TOMBA_CABECA := 1.25
const GIRO_PES := -.9
const GIRO_CABECA := 2.3
## E o meio do corpo sai um pouco mais rápido que as pontas (m/s no quadril): ele se dobra para a frente
## sobre o golpe. Sem isso a cabeça puxava as costas para trás e a barriga ficava na frente, arqueado.
const DOBRA := .9
const ALTURA_CORPO := 1.6        # m
const SEGUE := 6.0
## Pancada num ponto (golpe): m/s no osso atingido, giro (rad/s) em volta da junta dele e quanto chega
## aos vizinhos do tronco. O resto do corpo fica para trás na mesma medida (a soma é zero): a pancada
## dobra o corpo sem mudar para onde ele vai, que é da simulação.
const GOLPE_VEL := 1.6
## Teto por osso (m/s e rad/s, no tempo do mundo): o motor de física daqui não é o Jolt do jogo de origem, e uma junta
## forçada (carro, parede) devolvia o corpo como um estilingue.
const VEL_MAX := 15.0
const GIRO_MAX := 14.0
const VOLTA := 10.0              # 1/s: rapidez com que uma junta aberta demais volta ao limite
const VOLTA_MAX := 7.0           # rad/s
const PARADO := .05              # escala do tempo abaixo da qual o mundo está parado (impacto, pausa)
const GOLPE_GIRO := 5.0
const GOLPE_QUEDA := [1.0, .35, .05]
const GOLPE_BRACOS := .5         # fração do peito
const GOLPE_PERNAS := .4         # fração do quadril
const SEGUE_FRACAO := .25
## Ossos com corpo: nome, raio (m), comprimento (m, ao longo do eixo Y do osso), massa (kg),
## abertura da junta (graus) e torção (graus). O quadril é a raiz (sem junta).
const HIPS_BONE := "mixamorig_Hips"
const HEAD_BONE := "mixamorig_Head"
const CHEST_BONE := "mixamorig_Spine1"
const OSSOS := [
	["mixamorig_Hips", .14, .20, 12.0, 0.0, 0.0],
	["mixamorig_Spine1", .15, .34, 14.0, 24.0, 15.0],
	["mixamorig_Head", .11, .21, 5.0, 40.0, 30.0],
	["mixamorig_LeftArm", .055, .24, 2.5, 80.0, 30.0],
	["mixamorig_LeftForeArm", .045, .34, 1.8, 70.0, 10.0],
	["mixamorig_RightArm", .055, .24, 2.5, 80.0, 30.0],
	["mixamorig_RightForeArm", .045, .34, 1.8, 70.0, 10.0],
	["mixamorig_LeftUpLeg", .075, .44, 8.0, 55.0, 15.0],
	["mixamorig_LeftLeg", .06, .45, 4.5, 60.0, 5.0],
	["mixamorig_RightUpLeg", .075, .44, 8.0, 55.0, 15.0],
	["mixamorig_RightLeg", .06, .45, 4.5, 60.0, 5.0]]

static var ativos: Array[Ragdoll] = []
static var escala_atual := 1.0

var skeleton: Skeleton3D
var simulador: PhysicalBoneSimulator3D
var corpos: Array[PhysicalBone3D] = []
var juntas: Array = []   # [corpo, corpo do pai, repouso entre eles, abertura, torção]
var idade := 0.0
var guardado: Array = []   # [velocidade, giro] de cada corpo enquanto o mundo está parado
var vivo := false   # ainda com física (não virou estátua)
var temporario := false   # derrubado e vivo: volta à animação ao levantar
var saindo := -1.0        # s desde que começou a voltar à animação (-1: não está voltando)
var acabou := false       # temporário que já devolveu o corpo à animação (o visual esquece dele)
var alvo := Vector3.INF         # onde o quadril devia estar (seguir)
var alvo_antes := Vector3.INF   # o alvo do quadril no quadro anterior (velocidade do alvo)


static func soltar(sk: Skeleton3D, velocidade: Vector3, impulso: Vector3, temporario := false) -> Ragdoll:
	## Cria os corpos na pose atual do esqueleto e solta: todos com a velocidade de quem morreu, e o
	## impulso do golpe no peito e na cabeça (o tronco gira, os membros vão atrás).
	var r := Ragdoll.new()
	r.skeleton = sk
	r.temporario = temporario
	r.simulador = PhysicalBoneSimulator3D.new()
	r.simulador.name = "Ragdoll"
	sk.add_child(r.simulador)
	var indice := {}   # osso -> corpo
	for o in OSSOS:
		var osso := sk.find_bone(String(o[0]))
		if osso < 0:
			continue
		var raio: float = o[1]
		var comprimento: float = o[2]
		var pb := PhysicalBone3D.new()
		pb.name = "Corpo_" + String(o[0])
		pb.bone_name = String(o[0])
		# O corpo no meio do osso; a junta na ponta de onde o osso sai.
		pb.body_offset = Transform3D(Basis.IDENTITY, Vector3(0, comprimento / 2.0, 0))
		pb.joint_offset = Transform3D(Basis.IDENTITY, Vector3(0, -comprimento / 2.0, 0))
		pb.mass = o[3]
		pb.friction = .9
		pb.bounce = .05
		pb.linear_damp = .15
		pb.angular_damp = 1.5
		pb.can_sleep = true
		pb.collision_layer = 1 << (CAMADA_CORPO - 1)
		pb.collision_mask = MASCARA_CENARIO
		if float(o[4]) > 0.0:
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_PIN
		var forma := CollisionShape3D.new()
		if String(o[0]) == HEAD_BONE:
			var esfera := SphereShape3D.new()
			esfera.radius = raio
			forma.shape = esfera
		else:
			var capsula := CapsuleShape3D.new()
			capsula.radius = raio
			capsula.height = maxf(comprimento, raio * 2.0 + .01)
			forma.shape = capsula
		pb.add_child(forma)
		r.simulador.add_child(pb)
		pb.global_transform = sk.global_transform * sk.get_bone_global_pose(osso) * pb.body_offset
		r.corpos.append(pb)
		if float(o[4]) > 0.0:
			# O pai é o osso com corpo mais próximo acima dele; o repouso entre os dois é o zero dos limites.
			var acima := sk.get_bone_parent(osso)
			while acima >= 0 and not indice.has(acima):
				acima = sk.get_bone_parent(acima)
			if acima >= 0:
				var repouso := (sk.get_bone_global_rest(acima).basis.inverse() * sk.get_bone_global_rest(osso).basis).get_rotation_quaternion()
				r.juntas.append([r.corpos.size() - 1, indice[acima], repouso, deg_to_rad(float(o[4])), deg_to_rad(float(o[5]))])
		indice[osso] = r.corpos.size() - 1
	r.simulador.physical_bones_start_simulation()
	var pes := sk.global_position.y
	var golpe := Vector3(velocidade.x, 0, velocidade.z).normalized()
	for pb in r.corpos:
		var forte: bool = String(pb.bone_name) in [CHEST_BONE, HEAD_BONE]
		var v := velocidade + impulso * (1.0 if forte else .45)
		if temporario:
			var alto := clampf((pb.global_position.y - pes) / ALTURA_CORPO, 0.0, 1.0)
			var tomba := lerpf(TOMBA_PES, TOMBA_CABECA, alto)
			v = Vector3(v.x * tomba, v.y, v.z * tomba) + golpe * (lerpf(GIRO_PES, GIRO_CABECA, alto) + DOBRA * 4.0 * alto * (1.0 - alto))
		pb.linear_velocity = v * escala_atual
		pb.gravity_scale = escala_atual * escala_atual
	r.vivo = true
	ativos.append(r)
	while ativos.size() > MAX_ATIVOS:
		# Sai o morto mais antigo (vira estátua); só sem morto nenhum sai um vivo (volta à animação).
		var i := 0
		while i < ativos.size() - 1 and ativos[i].temporario:
			i += 1
		var velho: Ragdoll = ativos[i]
		ativos.remove_at(i)
		if velho.temporario:
			velho.encerrar()
		else:
			velho.congelar()
	return r


func tornar_permanente(impulso: Vector3) -> void:
	## O derrubado morreu (ou vai morrer na queda): não levanta mais nem segue a animação. O relógio
	## da VIDA recomeça.
	temporario = false
	saindo = -1.0
	idade = 0.0
	if is_instance_valid(simulador):
		simulador.influence = 1.0
	for pb in corpos:
		var forte: bool = String(pb.bone_name) in [CHEST_BONE, HEAD_BONE]
		pb.linear_velocity += impulso * (1.0 if forte else .45) * escala_atual


func golpe(contato: Vector3, direcao: Vector3, forca: float) -> void:
	## O contato decide a reação: no rosto, a cabeça vai para trás e o corpo tomba atrás dela; de lado,
	## ela gira; na barriga, o tronco recua e a cabeça e as pernas ficam (o corpo dobra).
	if acabou or not vivo or corpos.size() < 3 or direcao.length_squared() < .0001:
		return
	var d := direcao.normalized()
	# O tronco está nos três primeiros de OSSOS: quadril, peito, cabeça.
	var perto := 0
	for i in 3:
		if corpos[i].global_position.distance_squared_to(contato) < corpos[perto].global_position.distance_squared_to(contato):
			perto = i
	var pesos: Array[float] = []
	var soma := 0.0
	var massa := 0.0
	for i in corpos.size():
		var w: float
		if i < 3:
			w = GOLPE_QUEDA[absi(i - perto)]
		elif "Arm" in String(corpos[i].bone_name):
			w = float(GOLPE_QUEDA[absi(1 - perto)]) * GOLPE_BRACOS
		else:
			w = float(GOLPE_QUEDA[perto]) * GOLPE_PERNAS
		pesos.append(w)
		soma += w * corpos[i].mass
		massa += corpos[i].mass
	var media := soma / massa
	for i in corpos.size():
		var pb := corpos[i]
		pb.linear_velocity += d * GOLPE_VEL * forca * (pesos[i] - media) * escala_atual
		if i < 3:
			var junta := (pb.global_transform * pb.body_offset.affine_inverse()).origin
			var r := contato - junta
			pb.angular_velocity += (r.cross(d) / maxf(r.length(), .05)) * GOLPE_GIRO * forca * pesos[i] * escala_atual


func levantar() -> void:
	## O vivo começou a levantar: a animação retoma o corpo aos poucos (passo).
	if temporario and vivo and saindo < 0:
		saindo = 0.0


func encerrar() -> void:
	## Fim do temporário: desliga a física e a animação volta a mandar sozinha.
	vivo = false
	acabou = true
	if is_instance_valid(simulador):
		simulador.physical_bones_stop_simulation()
		simulador.queue_free()
	corpos.clear()


func congelar() -> void:
	## Vira estátua: a pose em que a física deixou o corpo fica no esqueleto e a física desliga
	## (ninguém mais anima o morto). A pose vem dos corpos físicos: get_bone_global_pose devolve a
	## pose da animação, sem a física, e a estátua ficava de pé.
	if not vivo:
		return
	vivo = false
	if not is_instance_valid(skeleton) or not is_instance_valid(simulador):
		return
	var sk := skeleton
	var para_esqueleto := sk.global_transform.affine_inverse()
	var fisica := {}
	for pb in corpos:
		var osso := sk.find_bone(String(pb.bone_name))
		var t: Transform3D = para_esqueleto * pb.global_transform * pb.body_offset.affine_inverse()
		# O corpo físico não tem escala; a do osso (a do modelo, ou zero num membro arrancado) volta.
		t.basis = t.basis.orthonormalized() * Basis.from_scale(sk.get_bone_global_pose(osso).basis.get_scale())
		fisica[osso] = t
	var globais: Array[Transform3D] = []
	globais.resize(sk.get_bone_count())
	var locais: Array[Transform3D] = []
	locais.resize(sk.get_bone_count())
	for i in _ordem(sk):
		var pai := sk.get_bone_parent(i)
		if fisica.has(i):
			globais[i] = fisica[i]
		else:
			globais[i] = sk.get_bone_pose(i) if pai < 0 else globais[pai] * sk.get_bone_pose(i)
		locais[i] = globais[i] if pai < 0 else globais[pai].affine_inverse() * globais[i]
	simulador.physical_bones_stop_simulation()
	simulador.queue_free()
	for i in sk.get_bone_count():
		sk.set_bone_pose(i, locais[i])
	corpos.clear()


static func _ordem(sk: Skeleton3D) -> Array[int]:
	## Os ossos com cada pai antes dos filhos.
	var ordem: Array[int] = []
	var fila: Array[int] = []
	for i in sk.get_bone_count():
		if sk.get_bone_parent(i) < 0:
			fila.append(i)
	while not fila.is_empty():
		var i: int = fila.pop_front()
		ordem.append(i)
		for filho in sk.get_bone_children(i):
			fila.append(filho)
	return ordem


func seguir(onde: Vector3) -> void:
	## O vivo mole vai para onde a animação (e a simulação) diz que ele está, só no plano do chão; a altura fica com a
	## física. O visual chama a cada quadro; quem puxa é o passo da física (_puxao): mexer na velocidade fora dele
	## apagava a gravidade daquele passo, e o corpo descia flutuando.
	alvo = onde


func _puxao() -> Vector3:
	if not temporario or not alvo.is_finite():
		return Vector3.ZERO
	var vel_alvo := Vector3.ZERO
	if alvo_antes.is_finite():
		vel_alvo = ((alvo - alvo_antes) * Engine.physics_ticks_per_second).limit_length(15.0)
	alvo_antes = alvo
	var quadril := corpos[0]
	var erro := Vector3(alvo.x - quadril.global_position.x, 0, alvo.z - quadril.global_position.z)
	var quer := Vector3(vel_alvo.x, 0, vel_alvo.z) + erro * SEGUE * escala_atual
	return (quer - Vector3(quadril.linear_velocity.x, 0, quadril.linear_velocity.z)) * SEGUE_FRACAO


func centro() -> Vector3:
	## Onde o corpo está (o quadril), para a câmera seguir o morto.
	if vivo and not corpos.is_empty() and is_instance_valid(corpos[0]):
		return corpos[0].global_position
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(HIPS_BONE)).origin if is_instance_valid(skeleton) else Vector3.ZERO


static func passo(dt: float, escala: float) -> void:
	## A cada passo da física (city.gd): o relógio de cada um (real) e o tempo do mundo (câmera lenta).
	var parado := escala < PARADO
	var fator := 1.0 if parado else escala / escala_atual
	for i in range(ativos.size() - 1, -1, -1):
		var r := ativos[i]
		if not r.vivo or not is_instance_valid(r.skeleton) or not is_instance_valid(r.simulador):
			ativos.remove_at(i)
			continue
		if not r.corpos[0].global_position.is_finite():
			# A física se perdeu: o corpo sai de cena (nunca visto desde o teto de velocidade; é só garantia).
			r.descartar()
			r.skeleton.visible = false
			continue
		if parado:
			if r.guardado.is_empty():
				for pb in r.corpos: r.guardado.append([pb.linear_velocity, pb.angular_velocity])
			for pb in r.corpos:
				pb.linear_velocity = Vector3.ZERO
				pb.angular_velocity = Vector3.ZERO
				pb.gravity_scale = 0.0
			continue
		r.idade += dt * escala
		if r.temporario:
			if r.idade > VIDA:
				r.levantar()   # nunca fica mole mais que isso vivo
			if r.saindo >= 0:
				r.saindo += dt * escala
				r.simulador.influence = clampf(1.0 - r.saindo / LEVANTA, 0.0, 1.0)
				if r.saindo >= LEVANTA:
					r.encerrar()
					ativos.remove_at(i)
					continue
		elif r.idade > VIDA:
			r.congelar()
			ativos.remove_at(i)
			continue
		var volta := not r.guardado.is_empty()
		var puxao := r._puxao()
		for i_pb in r.corpos.size():
			var pb := r.corpos[i_pb]
			var v0 := pb.linear_velocity
			var w0 := pb.angular_velocity
			var v := ((r.guardado[i_pb][0] if volta else v0) as Vector3 * fator + puxao).limit_length(VEL_MAX * escala)
			var w := ((r.guardado[i_pb][1] if volta else w0) as Vector3 * fator).limit_length(GIRO_MAX * escala)
			pb.gravity_scale = escala * escala
			if v != v0: pb.linear_velocity = v
			if w != w0: pb.angular_velocity = w
		r.guardado.clear()
		r._limitar(escala)
	if not parado: escala_atual = escala


func _limitar(escala: float) -> void:
	## Os limites das juntas: cada osso abre até `abertura` do repouso e torce até `torção`; passando, o giro entre ele e
	## o pai é trocado pelo que o traz de volta. A junta cônica do motor fazia isto, mas de vez em quando o corpo se desfazia.
	for j in juntas:
		var filho := corpos[j[0]]
		var pai := corpos[j[1]]
		var base := pai.global_basis.get_rotation_quaternion() * (j[2] as Quaternion)
		var desvio := base.inverse() * filho.global_basis.get_rotation_quaternion()
		var eixo_osso := desvio * Vector3.UP
		var abre := Vector3.UP.angle_to(eixo_osso)
		var lado := Vector3.UP.cross(eixo_osso)
		var dobra := Quaternion.IDENTITY
		if lado.length_squared() > .000001:
			lado = lado.normalized()
			dobra = Quaternion(lado, abre)
			if abre > j[3]:
				_devolver(filho, pai, base * lado, abre - float(j[3]), escala)
		var resto := dobra.inverse() * desvio
		var torce := wrapf(2.0 * atan2(resto.y, resto.w), -PI, PI)
		if absf(torce) > j[4]:
			_devolver(filho, pai, filho.global_basis.y.normalized() * signf(torce), absf(torce) - float(j[4]), escala)


static func _devolver(filho: PhysicalBone3D, pai: PhysicalBone3D, eixo: Vector3, sobra: float, escala: float) -> void:
	var tem := (filho.angular_velocity - pai.angular_velocity).dot(eixo)
	var quer := -minf(sobra * VOLTA, VOLTA_MAX) * escala
	if tem <= quer:
		return
	var parte := pai.mass / (pai.mass + filho.mass)   # o mais leve cede mais
	filho.angular_velocity += eixo * (quer - tem) * parte
	pai.angular_velocity -= eixo * (quer - tem) * (1.0 - parte)


func descartar() -> void:
	## O personagem volta à vida (renascer): a física some e o esqueleto fica livre para a animação.
	if vivo and is_instance_valid(simulador):
		simulador.physical_bones_stop_simulation()
		simulador.queue_free()
	vivo = false
	acabou = true
	corpos.clear()
	ativos.erase(self)
