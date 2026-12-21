class_name ReacaoImpacto
extends RefCounted
## Reação de quem leva uma pancada e continua de pé, guiada pelo contato. Trazida do "Street of Rage"
## (scripts/reacao_impacto.gd).
##
## Cada osso da coluna até a cabeça é uma mola de rotação. Na pancada, recebe um impulso angular
## r × d: r vai do osso até o ponto de contato e d é a direção de onde ela veio. Assim o próprio
## contato decide a reação: no rosto, a cabeça vai para trás; de lado, gira e tomba para o outro lado;
## na barriga, o corpo dobra. O impulso concentra no osso mais perto do contato (QUEDA).
##
## Aqui o soco já derruba, então isto serve para o tiro que fere sem matar (o protagonista) e para quem
## apanha enquanto levanta. No corpo mole, quem faz o mesmo papel é Ragdoll.golpe.
##
## Lá era um SkeletonModifier3D; aqui é só a conta, e o ActorVisual a soma à pose depois da animação,
## como a torção das pernas: com 16 pessoas, quem está fora da tela não custa nada.
const CADEIA := ["mixamorig_Hips", "mixamorig_Spine", "mixamorig_Spine1", "mixamorig_Spine2",
	"mixamorig_Neck", "mixamorig_Head"]
## Quanto cada osso da cadeia aceita (o quadril é pesado, a cabeça é leve).
const PESO := [0.12, 0.25, 0.4, 0.55, 0.8, 1.0]
## Quanto do impulso chega a cada osso, pela distância na cadeia até o osso do contato.
const QUEDA := [1.0, 0.55, 0.3, 0.16, 0.08, 0.04]
const GANHO := 11.0         # rad/s de impulso na cabeça para uma pancada de força 1 (gente comum: não segura o golpe)
const FREQUENCIA := 15.0    # rad/s: quão rápido volta (mais alto = mais seco)
const AMORTECIMENTO := 0.42 # < 1 passa um pouco do ponto na volta (balança antes de firmar)
const ANGULO_MAX := 0.8     # rad por osso
const PASSO_MAX := 1.0 / 60.0   # s: a mola estoura com passo grande (quem volta à tela traz até 0,5 s)

var ossos: Array[int] = []
var giro: Array[Vector3] = []      # vetor de rotação de cada osso (eixo * ângulo), no espaço do esqueleto
var velocidade: Array[Vector3] = []
var ativa := false


func preparar(sk: Skeleton3D) -> void:
	ossos.clear()
	for nome in CADEIA:
		ossos.append(sk.find_bone(nome))
	giro.resize(ossos.size())
	velocidade.resize(ossos.size())
	parar()


func parar() -> void:
	giro.fill(Vector3.ZERO)
	velocidade.fill(Vector3.ZERO)
	ativa = false


func golpe(sk: Skeleton3D, contato: Vector3, direcao: Vector3, forca: float) -> void:
	## contato e direcao no espaço do mundo.
	if direcao.length_squared() < .0001:
		return
	var para_esq := sk.global_transform.affine_inverse()
	var c := para_esq * contato
	var d := (para_esq.basis * direcao).normalized()
	var origens: Array[Vector3] = []
	var mais_perto := 0
	for i in ossos.size():
		origens.append(sk.get_bone_global_pose(ossos[i]).origin)
		if origens[i].distance_squared_to(c) < origens[mais_perto].distance_squared_to(c):
			mais_perto = i
	for i in ossos.size():
		var r := c - origens[i]
		var torque := r.cross(d)
		if torque.length_squared() < 1e-8:
			continue
		# Só a direção do torque importa (a força vem de GANHO); mas pancada quase alinhada com o braço
		# de alavanca quase não gira: alavanca = seno do ângulo entre r e d.
		var alavanca := clampf(torque.length() / maxf(r.length(), .001) * 2.0, 0.0, 1.0)
		velocidade[i] += torque.normalized() * GANHO * forca * float(PESO[i]) * float(QUEDA[absi(i - mais_perto)]) * alavanca
	ativa = true


func passo(dt: float) -> void:
	if not ativa or dt <= 0.0:
		return
	var k := FREQUENCIA * FREQUENCIA
	var c := 2.0 * AMORTECIMENTO * FREQUENCIA
	var n := mini(ceili(dt / PASSO_MAX), 30)
	var h := dt / n
	var resto := 0.0
	for i in giro.size():
		for j in n:
			velocidade[i] += (-k * giro[i] - c * velocidade[i]) * h
			giro[i] = (giro[i] + velocidade[i] * h).limit_length(ANGULO_MAX)
		resto += giro[i].length_squared() + velocidade[i].length_squared() * .01
	if resto < 1e-5:
		parar()
