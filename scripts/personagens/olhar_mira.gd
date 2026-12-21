class_name OlharMira
extends RefCounted
## Para onde a pessoa olha e onde a mão dela chega no soco. Trazido do "Street of Rage"
## (scripts/olhar_mira.gd) e mudado para gente comum, que não é lutadora:
##
## OLHAR: lá o inimigo encarava quem ia atacar. Aqui isso entregaria o golpe, então a cabeça não sabe
## nada da decisão da IA: todos dão olhadelas nervosas, de duração sorteada, para quem estiver mais
## perto à frente, vá bater ou não. Só em guarda o olhar fica preso (aí a intenção já está à vista).
##
## MIRA: o soco vai reto, para a frente, na altura do peito de quem bate (também na rampa): o braço
## só estica e o tronco só inclina o que falta para encostar. Ninguém se curva para socar quem está no
## chão. É só a pose, quando o braço já está esticando: quem acerta quem continua sendo da simulação
## (CitySim._soco_acerta), e nada se mexe antes do golpe.
##
## É conta sobre a pose, depois da animação (sem SkeletonModifier3D): fora da tela não custa nada.
const ALCANCE_OLHAR := 6.0         # m
const ANGULO_OLHAR := 100.0        # graus da frente do corpo: além disso está às costas
const LIMITE_LADO := deg_to_rad(70.0)
const LIMITE_ALTO := deg_to_rad(30.0)
const PARTE_PESCOCO := .4          # o pescoço faz esta parte do giro, a cabeça termina
const RAPIDEZ_OLHAR := 7.0         # 1/s
const PROCURA := .3                # s entre uma procura e outra de quem está perto
const OLHA := [.7, 2.2]            # s de cada olhadela
const DESVIA := [.8, 2.6]          # s olhando para a frente entre elas
const OLHOS := 1.55                # m acima dos pés
## Quanto a cabeça vira com cada coisa na mão: com arma de ombro, o rosto fica na mira.
const PESO_ARMA := {"fists": 1.0, "katana": .7, "pistol": .4}
const CORRENDO := 4.5              # m/s: acima disso olha mais para o caminho
const PESO_CORRENDO := .6

const ALCANCE_MIRA := 2.2          # m
const ANGULO_MIRA := 60.0          # graus
const ALTURA_SOCO := 1.38          # m acima dos próprios pés: por onde o punho passa
const MIRA_MAX := .5               # m de correção na altura da mão
const ESTICADO := [.5, .8]         # ombro-mão / comprimento do braço: a correção entra entre os dois
const RAPIDEZ_MIRA := 14.0         # 1/s
const CORPO_ALVO := .16             # m do meio do corpo dele até onde o punho encosta
const ESTICA_MAX := .3             # m que o braço estica a mais para encostar em quem está de pé
const INCLINA := .08               # rad do tronco à frente para alcançar quem está na ponta do alcance
const INCLINA_DE := [.72, 1.05]    # m até o alvo: daí para cima começa a inclinar / inclina tudo
const RAPIDEZ_CURVA := 9.0         # 1/s

var v: ActorVisual
var alvo: ActorVisual
var procura_t := 0.0
var olhadela_t := 0.0
var olhando := false
var lado := 0.0      # rad, em volta da vertical
var alto := 0.0      # rad, para cima
var curva := 0.0     # rad do tronco à frente
var peso_mao := [0.0, 0.0]
var braco_comp := 0.0
var alvo_soco: ActorVisual
var socando_antes := false


func montar(visual: ActorVisual) -> void:
	v = visual
	procura_t = randf() * PROCURA
	olhadela_t = randf_range(DESVIA[0], DESVIA[1])
	var sk := v.skeleton
	braco_comp = sk.get_bone_global_rest(v.osso.braco_e).origin.distance_to(sk.get_bone_global_rest(v.osso.antebraco_e).origin) \
		+ sk.get_bone_global_rest(v.osso.antebraco_e).origin.distance_to(sk.get_bone_global_rest(v.osso.mao_e).origin)


func _perto(alcance: float, angulo: float, caidos: bool) -> ActorVisual:
	## Quem está mais perto e mais à frente (o ângulo pesa). Mortos não contam.
	var melhor: ActorVisual = null
	var nota_melhor := INF
	var frente := Vector2(v.global_basis.z.x, v.global_basis.z.z)
	for o in ActorVisual.todos:
		if o == v or not o.vivo or not o.visible or (o.caido and not caidos):
			continue
		var para := Vector2(o.position.x - v.position.x, o.position.z - v.position.z)
		var d := para.length()
		if d > alcance or d < .05 or absf(o.position.y - v.position.y) > 2.5:
			continue
		var ang := rad_to_deg(absf(frente.angle_to(para)))
		if ang > angulo:
			continue
		var nota := d * (1.0 + ang / 60.0)
		if nota < nota_melhor:
			nota_melhor = nota
			melhor = o
	return melhor


func olhar(data: Dictionary, livre: bool, em_guarda: bool, dt: float) -> void:
	procura_t -= dt
	olhadela_t -= dt
	if olhadela_t <= 0.0:
		olhando = not olhando
		olhadela_t = randf_range(OLHA[0], OLHA[1]) if olhando else randf_range(DESVIA[0], DESVIA[1])
	if procura_t <= 0.0:
		procura_t = PROCURA
		alvo = _perto(ALCANCE_OLHAR, ANGULO_OLHAR, true) if livre else null
	var quer_lado := 0.0
	var quer_alto := 0.0
	if livre and (olhando or em_guarda) and is_instance_valid(alvo) and alvo.vivo:
		var peso := float(PESO_ARMA.get(v.weapon, 0.0))
		if (data.velocity as Vector2).length() > CORRENDO:
			peso *= PESO_CORRENDO
		var para := alvo.rosto() - (v.position + Vector3(0, OLHOS, 0))
		var chao := Vector2(para.x, para.z)
		quer_lado = clampf(-angle_difference(data.angle, chao.angle()), -LIMITE_LADO, LIMITE_LADO) * peso
		quer_alto = clampf(atan2(para.y, maxf(chao.length(), .3)), -LIMITE_ALTO, LIMITE_ALTO) * peso
	var k := 1.0 - exp(-RAPIDEZ_OLHAR * dt)
	lado = lerpf(lado, quer_lado, k)
	alto = lerpf(alto, quer_alto, k)
	if absf(lado) + absf(alto) < .004:
		return
	var direita := v._direita()
	for par in [[v.osso.pescoco, PARTE_PESCOCO], [v.osso.cabeca, 1.0 - PARTE_PESCOCO]]:
		v._girar_osso(par[0], Vector3.UP, lado * par[1])
		v._girar_osso(par[0], direita.rotated(Vector3.UP, lado), alto * par[1])


func curvar(socando: bool, dt: float) -> void:
	## Antes da mão: os pés não saem do lugar, então é o tronco que leva o punho até ele.
	if socando and not socando_antes:
		alvo_soco = _perto(ALCANCE_MIRA, ANGULO_MIRA, false)   # escolhido no começo do golpe
	elif not socando:
		alvo_soco = null
	socando_antes = socando
	var quer := 0.0
	if socando and is_instance_valid(alvo_soco):
		quer = smoothstep(INCLINA_DE[0], INCLINA_DE[1], _ate(alvo_soco)) * INCLINA
	curva = lerpf(curva, quer, 1.0 - exp(-RAPIDEZ_CURVA * dt))
	if curva < .01:
		return
	var direita := v._direita()
	for b in [v.osso.coluna, v.osso.meio, v.osso.peito]:
		v._girar_osso(b, direita, -curva / 3.0)
	v._girar_osso(v.osso.cabeca, direita, curva * .25)


func _ate(o: ActorVisual) -> float:
	return Vector2(o.position.x - v.position.x, o.position.z - v.position.z).length()


func mirar(socando: bool, dt: float) -> void:
	var sk := v.skeleton
	var valido := socando and is_instance_valid(alvo_soco)
	for i in 2:
		if not valido and peso_mao[i] <= 0.0:
			continue
		var sup: int = v.osso.braco_e if i == 0 else v.osso.braco_d
		var meio: int = v.osso.antebraco_e if i == 0 else v.osso.antebraco_d
		var fim: int = v.osso.mao_e if i == 0 else v.osso.mao_d
		var mao := sk.get_bone_global_pose(fim)
		var quer := 0.0
		if valido:
			quer = smoothstep(ESTICADO[0], ESTICADO[1], sk.get_bone_global_pose(sup).origin.distance_to(mao.origin) / maxf(braco_comp, .01))
		peso_mao[i] = move_toward(peso_mao[i], quer, dt * RAPIDEZ_MIRA)
		if peso_mao[i] <= 0.0 or not is_instance_valid(alvo_soco):
			continue
		var no_mundo := sk.global_transform * mao.origin
		var ajuste := Vector3(0, clampf(v.position.y + ALTURA_SOCO - no_mundo.y, -MIRA_MAX, MIRA_MAX), 0)
		# Quanto falta, no chão, do punho até o corpo dele.
		var ate_ele := Vector3(alvo_soco.position.x - v.position.x, 0, alvo_soco.position.z - v.position.z)
		var rumo := ate_ele.normalized()
		ajuste += rumo * clampf(ate_ele.length() - CORPO_ALVO - (no_mundo - v.position).dot(rumo), 0.0, ESTICA_MAX)
		if ajuste.length() < .01:
			continue
		v._alcancar(sup, meio, fim, mao.origin + sk.global_transform.basis.inverse() * ajuste * peso_mao[i], mao.basis)
