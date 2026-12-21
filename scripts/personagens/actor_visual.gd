class_name ActorVisual
extends Node3D
## Uma pessoa na tela: o protagonista, um bandido ou um pedestre. Veio do "Fall Guys Round 6": o mesmo modelo no
## esqueleto Mixamo, as mesmas animações com transições (AnimationTree), as armas na mão, o corpo mole (Ragdoll), a
## reação às pancadas (ReacaoImpacto) e as olhadelas (OlharMira). Quem ela é vem de Pessoa (Aparencia + Cabelo).
##
## Só lê o dicionário do ator na simulação (sync). Além das chaves de sempre: z (altura do chão), down/rising (no chão
## e levantando), push (empurrão), guard (punhos erguidos). As de pulo e escalada (air, climb...) já são entendidas aqui,
## mas nenhuma regra da cidade as usa ainda.
const BodyParts = preload("res://scripts/personagens/body_parts.gd")
const MODEL := "res://assets/personagens/hero.glb"
const ANIM_DIR := "res://assets/personagens/animacoes/"
const ARMAS_DIR := "res://assets/personagens/armas/"
const RISE_TIME := 1.1     # s para levantar do chão (o mesmo de CitySim.LEVANTA_T)
const CLIMB_TIME := .95
const FONT := preload("res://assets/fonts/Bungee-Regular.ttf")
const HALVED_HOLD := .35
const HIPS_BONE := "mixamorig_Hips"
const HAND_BONE := "mixamorig_RightHand"
## Encaixe no espaço local de mixamorig_RightHand calibrado contra as poses nativas do Mixamo:
##   - armas longas (Rifle_Aiming_Idle / Firing_Rifle / Rifle_Reload): R_palm no cabo e L_palm a 24,2 cm no guarda-mão;
##   - pistola (Pistol_Idle / Pistol_Shoot): duas mãos envolvendo a empunhadura à frente do peito;
##   - katana (Great_Sword_Idle / Great_Sword_Slash_A/B): duas mãos no tsuka (18,4 cm entre elas) e fio (-Z) para a frente.
const FRAME_RIFLE := Transform3D(
	Basis(
		Vector3(0.185932, -0.006587, -0.982541),
		Vector3(0.977402, 0.103591, 0.184265),
		Vector3(0.100568, -0.994598, 0.025699)
	),
	Vector3(0.0148, 0.0674, 0.0049)
)
const FRAME_PISTOL := Transform3D(
	Basis(
		Vector3(0.074415, 0.212855, -0.974246),
		Vector3(0.993365, 0.070079, 0.091187),
		Vector3(0.087683, -0.974567, -0.206228)
	),
	Vector3(0.0063, 0.0562, 0.0158)
)
const FRAME_KATANA := Transform3D(
	Basis(
		Vector3(0.206344, -0.495034, -0.844016),
		Vector3(0.766497, 0.617935, -0.175040),
		Vector3(0.608198, -0.610817, 0.506950)
	),
	Vector3(0.0076, 0.0707, 0.0026)
)
const GUN_FRAME := FRAME_RIFLE
## As armas são modeladas em tamanho real (no projeto de origem, tools/blender/armas), com a origem no meio do
## cabo: `offset` (m) põe o cabo no vão entre a palma e os dedos da mão direita. Fuzil 90 cm, escopeta
## 1,01 m, submetralhadora 60 cm com a coronha aberta, pistola 22 cm, katana 98 cm.
const CABO_LONGA := Vector3(-.029, 0.0, -.019)
const WEAPON_AJUSTE := {
	"pistol": {"frame": FRAME_PISTOL, "offset": Vector3(-.002, 0.0, -.012)},
	# A submetralhadora vai no ombro como o fuzil (na pose da pistola a coronha batia no rosto).
	"smg": {"frame": FRAME_RIFLE, "offset": CABO_LONGA},
	"shotgun": {"frame": FRAME_RIFLE, "offset": CABO_LONGA},
	"rifle": {"frame": FRAME_RIFLE, "offset": CABO_LONGA},
	"katana": {"frame": FRAME_KATANA, "offset": Vector3(0.0, .012, 0.0)}
}
## Uma textura e um material só para as cinco, em todas as mãos e no chão.
static var material_arma: StandardMaterial3D
## A pistola não tem clipe de tiro (o Pistol_Shoot do Mixamo sacudia o corpo todo, desengonçado): o
## tiro é só o coice de `_coice`, por cima da pose parada.
const PISTOL_CLIPS := ["mixamo/Pistol_Idle", "", "mixamo/Rifle_Reload"]
const GUARD_CLIP := "mixamo/Boxing_Idle"   # guarda de soco (segurando botão direito de mãos vazias)
const GUN_CLIPS := {
	"pistol": PISTOL_CLIPS,
	"smg": ["mixamo/Rifle_Aiming_Idle", "mixamo/Firing_Rifle", "mixamo/Rifle_Reload"],
	"shotgun": ["mixamo/Rifle_Aiming_Idle", "mixamo/Firing_Rifle", "mixamo/Rifle_Reload"],
	"rifle": ["mixamo/Rifle_Aiming_Idle", "mixamo/Firing_Rifle", "mixamo/Rifle_Reload"],
	# Mãos vazias parado usa Breathing_Idle (ereto, sem pose de boxe); guarda entra com data.guard.
	"fists": ["mixamo/Breathing_Idle", "", ""],
	"katana": ["mixamo/Great_Sword_Idle", "", ""]
}
## Golpes em sequência: jab, direto e gancho, os mesmos do "Street of Rage"; cortes de duas mãos da
## katana (ambas as mãos permanecem presas no tsuka durante todo o arco, batendo o pico em 0,20 s).
const SWINGS := {
	"fists": ["mixamo/Boxing_Jab", "mixamo/Boxing_Cross", "mixamo/Boxing_Hook"],
	"katana": ["mixamo/Great_Sword_Slash_A", "mixamo/Great_Sword_Slash_B"]
}
## Estes clipes trazem um passo à frente no quadril (0,5 a 0,7 m), e quem soca não sai do lugar: o corpo
## deslizava e voltava. Como lá, o quadril fica numa margem de QUADRIL_MAX (m): o peso vai no golpe, o
## corpo não anda e o tronco continua reto (os da UAL, Punch_Jab e Punch_Cross, o jogavam para trás).
const QUADRIL_MAX := .10
const PERNAS := .15       # quanto do movimento do quadril e das pernas sobra (1: dá o passo; 0: estátua da cintura para baixo)
const SWING_SPEED := {"fists": 2.6, "katana": 1.8, "mixamo/Boxing_Jab": 2.3, "mixamo/Boxing_Hook": 1.8}   # o do clipe vale sobre o da arma
## De onde o clipe começa, para a mão chegar ao auge (jab 0,42 s, direto 0,67, gancho 0,48) no instante
## em que a simulação acerta (CitySim.SOCO.strikes).
const SWING_FROM := {"mixamo/Great_Sword_Slash_A": 0.27, "mixamo/Great_Sword_Slash_B": 0.56,
	"mixamo/Boxing_Cross": 0.02, "mixamo/Boxing_Hook": 0.15}
## Onde o golpe acaba, antes do que sobra no clipe: daí volta para a guarda.
const SWING_TO := {"mixamo/Boxing_Jab": 1.06, "mixamo/Boxing_Cross": 1.3, "mixamo/Boxing_Hook": 1.12}
const SHOOT_SPEC := {"mixamo/Pistol_Shoot": {"from": 0.26, "speed": 2.4}, "mixamo/Firing_Rifle": {"from": 0.0, "speed": 1.2}}
const RISE_CLIP := "mixamo/Getting_Up"
const RISE_FROM := 2.9     # pula a pausa deitado do início do clipe do Mixamo
const RISE_SPAN := 3.7     # trecho útil de 2,9 s a 6,6 s (encaixado em RISE_TIME)
const CLIMB_CLIP := "melee/ClimbUp_1m"
const TRANCO_CLIP := "mixamo/Hit_Body"     # esbarrou em alguém: tranco no tronco
const TRANCO_VEL := 1.5
const DEATH_CLIP := "mixamo/Dying_Backwards"
const DEATH_FROM := 0.6
## Pulo: usa os clipes nativos do Mixamo (Jump da saída do chão até o fim do arco, Falling_Idle em
## quedas longas e o trecho de pouso de Jump ao tocar o chão parado). De mãos vazias sem guarda, o
## pulo anima o corpo inteiro (braços e tronco acompanham); armado ou em guarda, entra só no quadril e
## nas pernas para manter a mira no ar.
const JUMP_CLIP := "mixamo/Jump"
const FALL_CLIP := "mixamo/Falling_Idle"
const JUMP_START_FROM := .66
const JUMP_START_FOR := .62
const JUMP_LAND_FROM := 1.32
const LAND_TIME := .42
const LAND_SPEED := 1.35
static var base_library: AnimationLibrary
static var gun_library: AnimationLibrary
static var ual2_library: AnimationLibrary
static var melee_library: AnimationLibrary
static var mixamo_library: AnimationLibrary
## Compartilhada por todos os personagens (mesmo modelo, mesmo esqueleto): montada uma vez, na
## primeira pessoa criada. Sem isso cada pessoa recarregava as locomoções.
static var loco_library: AnimationLibrary
## Transições (AnimationTree): quanto tempo (s) cada troca de clipe mistura o anterior com o novo,
## pelo tipo do clipe que entra. Tiro e golpe são curtos para não perder o impacto.
const FADE := {"idle": .2, "shoot": .04, "swing": .08, "knock": .08, "death": .12, "rise": .15, "climb": .12, "reload": .15, "tranco": .06, "jump": .1}
const LEG_FADE := .15     # as pernas do andar entrando e saindo por cima da ação
const LEG_SWAP := .2      # andar <-> correr <-> de costas (na mesma fase da passada)
const AIR_FADE_IN := .07
const AIR_FADE_OUT := .18
const AIR_SWAP := .08     # impulso -> no ar -> aterrissagem
## Nível de detalhe (sync): 2 tudo a cada quadro; 1 anima em quadros alternados (longe da câmera);
## 0 não anima (fora da tela; o tempo acumula e é recuperado quando ele volta a aparecer).
const DEBT_MAX := .5
const KNOCK_CLIP := "mixamo/Knocked_Out"
const KNOCK_FROM := 1.2
const KNOCK_SLIDE := .35
## Andar em ângulo com a mira: o quadril (e as pernas) viram para onde o corpo vai, a coluna volta o
## mesmo tanto, e peito, braços e arma continuam na mira.
const LEG_TWIST_MAX := 1.6
const LEG_TWIST_RATE := 14.0
const SPINE_SHARE := {"mixamorig_Spine": .3, "mixamorig_Spine1": .35, "mixamorig_Spine2": .35}
const ALERT_TIME := .65
## Mãos: a luva do Character_01 tem uma só cadeia de dedos (HandIndex1..3, os quatro dedos num bloco)
## e o polegar preso à palma. As animações do Mixamo são de mãos de cinco dedos (e o importador modera
## a curvatura pela metade), então a mão nunca fechava: a curvatura vem daqui, por situação.
const MAO_POSES := {
	"solta": [.2, .35, .25],     # rad em HandIndex1, 2, 3: parado, caído
	"corrida": [1.1, 1.3, 1.0],  # correndo e no ar de mãos vazias: meio aberta, a luva comprida parecia uma pá
	"cabo": [.9, 1.45, 1.1],     # envolvendo o cabo da arma, o tsuka da katana, a borda da escalada
	"apoio": [1.25, 1.2, .8],     # mão de baixo das armas longas: a palma sob a madeira e os dedos subindo pelo lado
	"punho": [1.4, 1.6, 1.3],    # guarda e soco
}
const MAO_RAPIDEZ := 14.0       # 1/s: quanto do caminho até a pose nova a mão anda por segundo
## O pulso não tem osso de torção: a mira do fuzil gira a mão esquerda ~120° só no pulso, e ele afinava
## como papel de bala. Esta fração do giro passa para o antebraço (como no braço de verdade).
const PULSO_TORCAO := .6
## Coice da pistola (sem clipe): os dois braços sobem juntos em volta da linha dos ombros (as mãos
## continuam unidas na arma) e o peito recua um pouco. Sobe em COICE_SOBE e volta até COICE_DURA.
const COICE_BRACO := .16    # rad
const COICE_PEITO := .05    # rad
const COICE_SOBE := .035    # s
const COICE_DURA := .2      # s
## Arma longa (fuzil, escopeta, submetralhadora): a mão esquerda vai por IK ao ponto `support` da arma
## (weapons.json), com o pulso deslocado como no fuzil, onde a palma fica por baixo do guarda-mão. A
## animação é uma só para as três, e na escopeta a mão atravessava os canos.
const APOIO_ARMAS := ["rifle", "shotgun", "smg"]
const APOIO_PULSO := Vector3(-.048, -.014, .045)   # pulso menos support, no espaço do modelo da arma
const APOIO_ENTRA := .15    # s para a mão chegar ao apoio (e para soltar, na recarga)
## Andando ou pulando armado (ou em guarda), as pernas e o quadril vêm da corrida e o tronco ficava
## balançando e inclinado com o quadril dela. O peito fica na pose da ação, pronto para atirar, como
## em pé: a coluna desfaz o giro que o quadril da corrida tem a mais que o da ação.

## Pancada (levar_golpe): onde ela pega, pela altura do punho, e quanto o contato fica à frente do osso.
const ALVOS_GOLPE := ["mixamorig_Head", "mixamorig_Spine2", "mixamorig_Spine", HIPS_BONE]
const CONTATO_FRENTE := .12
const CONTATO_LADO := .06

## Todos os que estão na cena (o olhar e a mira procuram aqui quem está perto).
static var todos: Array[ActorVisual] = []

var vivo := true
var caido := false               # no chão ou levantando
var reacao: ReacaoImpacto
var olhar_mira: OlharMira
var mao_antes := [Vector3.INF, Vector3.INF]   # as mãos (esquerda, direita) no quadro anterior do soco
var mao_vel := [Vector3.ZERO, Vector3.ZERO]
var leg_twist := 0.0
var twist_applied: Dictionary = {}
var maos: Array = []             # por lado: {mao, antebraco, ossos: [[osso, repouso, eixo]], ang: [3]}
var pulso_aplicado: Array = []   # [antebraço, mão, giro] do último quadro, desfeito antes do próximo
var coice_t := 99.0              # s desde o último tiro da pistola
var apoio_peso := 0.0            # 0..1: quanto a mão esquerda está presa ao apoio da arma
var acao_clip := ""              # o clipe que entrou por último na camada "acao"
static var quadril_de: Dictionary = {}   # clipe -> giro do quadril no começo (para o tronco firme)
var osso: Dictionary = {}        # nome curto -> índice dos ossos que o código mexe
var model: Node3D
var animator: AnimationPlayer   # o do modelo: só guarda os clipes; quem toca é `tree`
var tree: AnimationTree
var slots: Dictionary = {}         # camada -> os dois AnimationNodeAnimation que se revezam
var fades: Dictionary = {}         # camada -> AnimationNodeTransition
var active_slot: Dictionary = {}   # camada -> 0 ou 1
var leg_weight := 0.0
var air_weight := 0.0
var air_key := ""
var skeleton: Skeleton3D
var current := ""
var clips: Dictionary = {}
var gun: Node3D
var locomotion_name := ""
var locomotion_rate := 1.0
var muzzle: Marker3D
var ejecao := Vector3.ZERO       # a janela de ejeção (por onde a cápsula salta), no espaço de `gun`
var flash_mesh: Node3D
var flash_light: OmniLight3D
var flash_time := 0.0
var alert_mark: Label3D
var alert_time := -1.0
var body_parts
static var weapon_manifest: Dictionary = {}
var weapon := ""
var weapon_model: Node3D
var last_recoil := 0.0
var last_swings := 0
var last_trancos := 0
var last_lands := 0
var land_time := 99.0
var halved_hold := 0.0
var knock_dir := Vector2.ZERO
var knock_reach := 0.0
var knock_time := -1.0
var skin_material: ShaderMaterial
var pessoa: Pessoa
var anim_debt := 0.0
## O corpo mole depois da morte (Ragdoll). Enquanto existe, a simulação não manda mais neste visual.
var ragdoll: Ragdoll
var last_down := 0.0   # o down do quadro anterior: subir é uma derrubada nova
var lod_tick := 0


func setup(who: Pessoa) -> void:
	model = (load(MODEL) as PackedScene).instantiate()
	add_child(model)
	for node in model.find_children("*", "", true, false):
		if node is AnimationPlayer:
			animator = node
		if node is Skeleton3D:
			skeleton = node
	if not skeleton:
		push_error("Modelo sem esqueleto: " + MODEL)
		return
	# O hero.glb no esqueleto Mixamo vem sem clipes embutidos (todos ficam nas bibliotecas
	# convertidas), então o Godot não cria AnimationPlayer; criamos um inativo só como referência.
	if not animator:
		animator = AnimationPlayer.new()
		model.add_child(animator)
		animator.root_node = NodePath("..")
	# A pele recolorível ANTES de dividir o corpo: os pedaços arrancados levam o mesmo material.
	skin_material = Aparencia.criar_material()
	Aparencia.aplicar(model, skin_material)
	animator.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	animator.active = false
	_load_libraries()
	for clip in base_library.get_animation_list():
		for short in ["Pistol_Idle_Loop", "Walk_Loop", "Jog_Fwd_Loop", "Pistol_Shoot", "Pistol_Reload", "Death01"]:
			if String(clip).ends_with(short) or String(clip) == short.trim_suffix("_Loop"):
				clips[short] = "base/" + String(clip)
	for clip in gun_library.get_animation_list():
		clips[String(clip)] = "guns/" + String(clip)
	_build_tree()
	_play("acao", PISTOL_CLIPS[0], 0.0)
	current = PISTOL_CLIPS[0]
	_play("pernas", "loco/walk", 0.0)
	_play("pulo", FALL_CLIP, 0.0)
	locomotion_name = "walk"
	tree.advance(0)
	skeleton.force_update_all_bone_transforms()
	_add_pistol()
	_preparar_maos()
	for par in [["quadril", HIPS_BONE], ["coluna", "mixamorig_Spine"], ["peito", "mixamorig_Spine2"],
			["braco_d", "mixamorig_RightArm"], ["mao_d", HAND_BONE], ["braco_e", "mixamorig_LeftArm"],
			["antebraco_e", "mixamorig_LeftForeArm"], ["mao_e", "mixamorig_LeftHand"],
			["antebraco_d", "mixamorig_RightForeArm"], ["meio", "mixamorig_Spine1"],
			["pescoco", "mixamorig_Neck"], ["cabeca", "mixamorig_Head"]]:
		osso[par[0]] = skeleton.find_bone(par[1])
	reacao = ReacaoImpacto.new()
	reacao.preparar(skeleton)
	olhar_mira = OlharMira.new()
	olhar_mira.montar(self)
	body_parts = BodyParts.new()
	body_parts.setup(model, skeleton, who.corte)
	vestir(who)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func vestir(who: Pessoa) -> void:
	## Vira outra pessoa: cores, roupa e corte, sem refazer o modelo.
	var outro_corte := pessoa != null and pessoa.corte != who.corte
	pessoa = who
	Aparencia.pintar(skin_material, who.aparencia)
	Cabelo.pintar(skin_material, who.corte, who.aparencia)
	if outro_corte:
		body_parts.trocar_cabelo(who.corte)


func renascer() -> void:
	## De pé e inteiro outra vez (a cidade reinicia, ou um pedestre volta à rua): sem corpo mole, sem ferida, sem pose velha.
	if ragdoll:
		ragdoll.descartar()
		ragdoll = null
	body_parts.reset()
	clear_effects()
	reacao.parar()
	twist_applied.clear()
	pulso_aplicado.clear()
	skeleton.reset_bone_poses()
	knock_time = -1.0
	halved_hold = 0.0
	leg_twist = 0.0
	last_down = 0.0
	last_recoil = 0.0
	last_swings = 0
	last_trancos = 0
	coice_t = 99.0
	anim_debt = 0.0
	caido = false
	vivo = true
	current = ""


func _enter_tree() -> void:
	todos.append(self)


func _exit_tree() -> void:
	todos.erase(self)


# --- Armas ----------------------------------------------------------------------------------------

static func _plantar(a: Animation) -> void:
	## Tira o passo de um clipe de soco: o quadril e as pernas só fazem a parte PERNAS do que fariam a
	## partir da guarda (a 1ª chave), com o quadril a no máximo QUADRIL_MAX m. O tronco e os braços ficam
	## como vieram: o giro do quadril continua inteiro, e as coxas o desfazem para o pé não sair do chão.
	if a == null or a.has_meta("plantado"):
		return
	a.set_meta("plantado", true)
	var giro := {}   # osso -> trilha de rotação
	var lugar := -1
	for t in a.get_track_count():
		var osso_t := String(a.track_get_path(t)).get_slice(":", 1)
		if a.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			giro[osso_t] = t
		elif a.track_get_type(t) == Animation.TYPE_POSITION_3D and osso_t == HIPS_BONE:
			lugar = t
	if lugar < 0 or not giro.has(HIPS_BONE):
		return
	var v0: Vector3 = a.track_get_key_value(lugar, 0)
	var maior := 0.001
	for k in a.track_get_key_count(lugar):
		var v: Vector3 = a.track_get_key_value(lugar, k)
		maior = maxf(maior, Vector2(v.x - v0.x, v.z - v0.z).length())
	var f := minf(PERNAS, QUADRIL_MAX / maior)
	for k in a.track_get_key_count(lugar):
		a.track_set_key_value(lugar, k, v0 + ((a.track_get_key_value(lugar, k) as Vector3) - v0) * f)
	var quadril: int = giro[HIPS_BONE]
	var q0 := a.rotation_track_interpolate(quadril, 0.0)
	for lado in ["Left", "Right"]:
		for parte in ["UpLeg", "Leg", "Foot", "ToeBase"]:
			var t: int = giro.get("mixamorig_" + lado + parte, -1)
			if t < 0:
				continue
			var p0 := a.rotation_track_interpolate(t, 0.0)
			for k in a.track_get_key_count(t):
				var p: Quaternion = a.track_get_key_value(t, k)
				if parte == "UpLeg":
					var q := a.rotation_track_interpolate(quadril, a.track_get_key_time(t, k))
					a.track_set_key_value(t, k, (q.inverse() * (q0 * p0).slerp(q * p, PERNAS)).normalized())
				else:
					a.track_set_key_value(t, k, p0.slerp(p, PERNAS))


static func _load_libraries() -> void:
	## Bibliotecas compartilhadas (todas convertidas para o esqueleto Mixamo).
	if not base_library:
		base_library = load(ANIM_DIR + "base_clips.res")
		for clip in ["Pistol_Idle", "Walk", "Jog_Fwd"]:
			if base_library.has_animation(clip):
				base_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if not mixamo_library and ResourceLoader.exists(ANIM_DIR + "extras.res"):
		mixamo_library = load(ANIM_DIR + "extras.res")
		for clip in ["Breathing_Idle", "Boxing_Idle", "Sword_Idle", "Great_Sword_Idle", "Pistol_Idle", "Rifle_Aiming_Idle", "Rifle_Idle", "Standard_Walk", "Standard_Run", "Walk_Backward", "Run_Backward", "Falling_Idle"]:
			if mixamo_library.has_animation(clip):
				mixamo_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		for soco in SWINGS.fists:
			_plantar(mixamo_library.get_animation(String(soco).get_file()))
	if not loco_library:
		loco_library = load(ANIM_DIR + "loco_clips.res")
		if mixamo_library:
			for par in [["walk", "Standard_Walk"], ["run", "Standard_Run"], ["walk_back", "Walk_Backward"], ["run_back", "Run_Backward"]]:
				if mixamo_library.has_animation(par[1]):
					if loco_library.has_animation(par[0]):
						loco_library.remove_animation(par[0])
					loco_library.add_animation(par[0], mixamo_library.get_animation(par[1]))
		for clip in loco_library.get_animation_list():
			loco_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if not gun_library:
		gun_library = load(ANIM_DIR + "weapon_clips.res")
		for clip in ["SMG_Idle", "Shotgun_Idle", "Rifle_Idle"]:
			if gun_library.has_animation(clip):
				gun_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if not ual2_library:
		ual2_library = load(ANIM_DIR + "ual2_clips.res")
		for clip in ["Sword_Guard", "Idle_FoldArms_Loop", "Idle_TalkingPhone_Loop", "Drink_Loop"]:
			if ual2_library.has_animation(clip):
				ual2_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if not melee_library:
		melee_library = load(ANIM_DIR + "melee_clips.res")
		for clip in ["Jump_Loop", "Fist_Guard"]:
			if melee_library.has_animation(clip):
				melee_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR


func _add_pistol() -> void:
	var socket := BoneAttachment3D.new()
	socket.bone_name = HAND_BONE
	skeleton.add_child(socket)
	socket.on_skeleton_update()
	gun = Node3D.new()
	socket.add_child(gun)
	gun.transform = GUN_FRAME
	muzzle = Marker3D.new()
	gun.add_child(muzzle)
	flash_mesh = Node3D.new()
	muzzle.add_child(flash_mesh)
	for pass_index in 2:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.albedo_color = Color("fff0a3") if pass_index else Color("ff9e32")
		var mesh := ImmediateMesh.new()
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, material)
		var points := [Vector3(-.012, 0, 0), Vector3(.012, 0, 0), Vector3(.065, 0, -.18), Vector3(.17, 0, -.28), Vector3(.035, 0, -.22), Vector3(0, 0, -.55), Vector3(-.045, 0, -.23), Vector3(-.15, 0, -.31), Vector3(-.06, 0, -.15)]
		for i in points.size():
			mesh.surface_add_vertex(Vector3(0, 0, -.13))
			mesh.surface_add_vertex(points[i])
			mesh.surface_add_vertex(points[(i + 1) % points.size()])
		mesh.surface_end()
		for angle in [0.0, PI / 2]:
			var plane := MeshInstance3D.new()
			plane.mesh = mesh
			plane.rotation.z = angle
			plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if pass_index:
				plane.scale = Vector3.ONE * .55
			flash_mesh.add_child(plane)
	flash_light = OmniLight3D.new()
	flash_light.light_color = Color("ffc274")
	flash_light.light_energy = 1.6
	flash_light.omni_range = 2.2
	flash_light.shadow_enabled = false
	muzzle.add_child(flash_light)
	set_weapon("pistol")
	clear_effects()


func set_weapon(name: String) -> void:
	if name == weapon:
		return
	if weapon_model:
		weapon_model.free()
		weapon_model = null
	weapon = name
	if name == "fists":
		return   # mão vazia
	var spec: Dictionary = WEAPON_AJUSTE.get(name, {})
	gun.transform = spec.get("frame", GUN_FRAME)
	var desloc: Vector3 = spec.get("offset", Vector3.ZERO)
	weapon_model = modelo_arma(name)
	weapon_model.position = desloc
	gun.add_child(weapon_model)
	if weapon_manifest.is_empty():
		weapon_manifest = JSON.parse_string(FileAccess.get_file_as_string(ARMAS_DIR + "weapons.json"))
	var tip: Array = weapon_manifest[name].muzzle
	muzzle.position = desloc + Vector3(tip[0], tip[1], tip[2])
	var janela: Array = weapon_manifest[name].get("eject", tip)
	ejecao = desloc + Vector3(janela[0], janela[1], janela[2])
	weapon = name


static func modelo_arma(name: String) -> Node3D:
	## A malha da arma, para a mão, com o material que todas dividem.
	if material_arma == null:
		material_arma = StandardMaterial3D.new()
		material_arma.albedo_texture = load(ARMAS_DIR + "armas.png")
		material_arma.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		material_arma.roughness = .55
	var modelo: Node3D = (load(ARMAS_DIR + "%s.glb" % name) as PackedScene).instantiate()
	for node in modelo.find_children("*", "MeshInstance3D", true, false):
		node.material_override = material_arma
	return modelo


# --- Dano -----------------------------------------------------------------------------------------

func knock_back(direction: Vector2, reach: float) -> void:
	## Arremessado por um tiro pesado: a queda para trás no lugar da Death01, deslizando `reach` m.
	knock_dir = direction.normalized()
	knock_reach = reach
	knock_time = 0.0


func soltar_ragdoll(velocidade: Vector3, impulso: Vector3, temporario := false) -> void:
	## A física assume o corpo, a partir da pose deste quadro: na morte (permanente) ou derrubado e
	## vivo (temporário, volta à animação ao levantar). Morrer já mole só o deixa mole de vez.
	if not skeleton:
		return
	if ragdoll and ragdoll.vivo:
		if not temporario and ragdoll.temporario:
			ragdoll.tornar_permanente(impulso)
		return
	if ragdoll and not ragdoll.acabou:
		return   # estátua: já morreu
	ragdoll = null
	if not temporario:
		knock_time = -1.0
	if gun:
		gun.visible = false
	flash_mesh.visible = false
	flash_light.visible = false
	for bone in twist_applied:
		skeleton.set_bone_pose_rotation(bone, twist_applied[bone].inverse() * skeleton.get_bone_pose_rotation(bone))
	twist_applied.clear()
	ragdoll = Ragdoll.soltar(skeleton, velocidade, impulso, temporario)


func _ragdoll_vivo(data: Dictionary) -> void:
	## Derrubado e vivo (soco, esbarrão de carro): mole até começar a levantar. Embaixo, a animação continua (a
	## derrubada, depois o levantar), para a volta da física misturar com ela.
	var down := float(data.get("down", 0.0))
	var nova := down > last_down + .001
	last_down = down
	if not data.alive:
		# Morto sem ragdoll de morte (cortado ao meio): o temporário devolve o corpo à animação.
		if ragdoll and ragdoll.temporario:
			ragdoll.levantar()
		return
	if ragdoll and ragdoll.acabou:
		ragdoll = null
	var push: Vector2 = data.get("push", Vector2.ZERO)
	var vz := float(data.get("vz", 0.0)) if data.get("air", false) else 0.0
	if nova and ragdoll == null:
		soltar_ragdoll(Vector3(push.x, vz, push.y), Vector3.ZERO, true)
	elif ragdoll and ragdoll.temporario and (down <= 0.0 or float(data.get("rising", 0.0)) > 0.0):
		ragdoll.levantar()


func rosto() -> Vector3:
	return centro() if caido else position + Vector3(0, OlharMira.OLHOS, 0)


func _osso_no_mundo(nome: String) -> Vector3:
	## Com o corpo mole, a posição é a da física (get_bone_global_pose devolveria a da animação).
	if ragdoll and ragdoll.vivo:
		for pb in ragdoll.corpos:
			if String(pb.bone_name) == nome:
				return pb.global_position
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(nome)).origin


func levar_soco(de: ActorVisual, direcao: Vector2, forca: float) -> void:
	## O soco pegou: o contato sai da mão de quem bateu. A altura dela diz onde foi (rosto, peito,
	## barriga), o lado e a velocidade dizem se veio reto ou de gancho.
	if not skeleton or not de.skeleton:
		return
	var d := Vector3(direcao.x, 0, direcao.y)
	var peito := _osso_no_mundo(ReacaoImpacto.CADEIA[2])
	var punho := Vector3.INF
	var vel := Vector3.ZERO
	for i in 2:
		var p: Vector3 = de.mao_antes[i]
		if p != Vector3.INF and (punho == Vector3.INF or p.distance_squared_to(peito) < punho.distance_squared_to(peito)):
			punho = p
			vel = de.mao_vel[i]
	if punho == Vector3.INF:
		levar_golpe(position + Vector3(0, 1.5, 0) - d * CONTATO_FRENTE, d, forca)   # bateu fora da tela: no rosto
		return
	if vel.length() > 1.0:
		d = (d * .5 + vel.normalized() * .5).normalized()
	var onde := Vector3.ZERO
	var menor := INF
	for nome in ALVOS_GOLPE:
		var o := _osso_no_mundo(nome) + (Vector3(0, .06, 0) if nome == "mixamorig_Head" else Vector3.ZERO)
		var longe := absf(o.y - punho.y) if not caido or not ragdoll else o.distance_to(punho)
		if longe < menor:
			menor = longe
			onde = o
	var lado := d.cross(Vector3.UP).normalized()
	levar_golpe(onde - d * CONTATO_FRENTE + lado * clampf((punho - onde).dot(lado), -CONTATO_LADO, CONTATO_LADO), d, forca)


func levar_golpe(contato: Vector3, direcao: Vector3, forca: float) -> void:
	## Pancada num ponto do corpo: mole, entra na física; de pé, nas molas da coluna.
	if not skeleton:
		return
	if ragdoll:
		ragdoll.golpe(contato, direcao, forca)
	elif vivo:
		reacao.golpe(skeleton, contato, direcao, forca)


func centro() -> Vector3:
	## Onde o corpo está: o quadril do ragdoll, ou a posição de sempre.
	return ragdoll.centro() if ragdoll else global_position


func detach_part(region: String) -> Array[MeshInstance3D]:
	return body_parts.detach(region)


func cut_in_half() -> Dictionary:
	## {upper, stump}; as pernas ficam de pé um instante antes de dobrar.
	var result: Dictionary = body_parts.cut_in_half()
	if result.is_empty():
		return result
	halved_hold = HALVED_HOLD
	return result


func fire_flash() -> void:
	flash_time = .065
	flash_mesh.visible = true
	flash_light.visible = true


func clear_effects() -> void:
	flash_time = 0
	if flash_mesh:
		flash_mesh.hide()
	if flash_light:
		flash_light.hide()
	alert_time = -1.0
	if alert_mark:
		alert_mark.visible = false


func alert_flash() -> void:
	if not alert_mark:
		alert_mark = Label3D.new()
		alert_mark.text = "!"
		alert_mark.font = FONT
		alert_mark.font_size = 96
		alert_mark.pixel_size = .012
		alert_mark.outline_size = 26
		alert_mark.modulate = Color("ffd23f")
		alert_mark.outline_modulate = Color("3a1450")
		alert_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		alert_mark.no_depth_test = true
		alert_mark.position = Vector3(0, 2.45, 0)
		add_child(alert_mark)
	alert_time = 0.0
	alert_mark.visible = true


func _update_alert(dt: float, alive: bool, paused: bool) -> void:
	if alert_time < 0:
		return
	if not paused:
		alert_time += dt
	if alert_time >= ALERT_TIME or not alive:
		alert_time = -1.0
		alert_mark.visible = false
		return
	var pop := lerpf(0.0, 1.35, alert_time / .08) if alert_time < .08 else lerpf(1.35, 1.0, clampf((alert_time - .08) / .1, 0, 1))
	alert_mark.scale = Vector3.ONE * pop
	var fade := clampf((ALERT_TIME - alert_time) / .18, 0, 1)
	alert_mark.modulate.a = fade
	alert_mark.outline_modulate.a = fade


# --- Locomoção ------------------------------------------------------------------------------------

func _build_tree() -> void:
	## A AnimationTree de cada personagem: três camadas, e cada camada é um par de encaixes que se
	## revezam numa AnimationNodeTransition. O clipe novo entra no encaixe livre e a transição
	## mistura do antigo para ele em xfade_time, até quando é o mesmo clipe de novo (um soco
	## repetido, um tiro atrás do outro: recomeça do início, mas misturando). Cada encaixe tem um
	## TimeSeek (de onde começar) e um TimeScale (velocidade só daquele clipe).
	##   acao   o corpo todo: guarda, tiro, recarga, golpes, derrubado, levantando, escalada, morte
	##   pernas andar / correr / de costas, por cima da ação (Blend2 "andar", só quadril e pernas)
	##   pulo   impulso, no ar, aterrissagem, por cima de tudo (Blend2 "no_ar", só quadril e pernas)
	## A árvore é de cada um (os encaixes trocam de clipe); as bibliotecas de clipes são as mesmas.
	tree = AnimationTree.new()
	tree.name = "Transicoes"
	animator.get_parent().add_child(tree)
	tree.root_node = animator.root_node
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.add_animation_library("base", base_library)
	tree.add_animation_library("guns", gun_library)
	tree.add_animation_library("ual2", ual2_library)
	tree.add_animation_library("melee", melee_library)
	if mixamo_library:
		tree.add_animation_library("mixamo", mixamo_library)
	tree.add_animation_library("loco", loco_library)
	var root := AnimationNodeBlendTree.new()
	for layer in ["acao", "pernas", "pulo"]:
		var fade := AnimationNodeTransition.new()
		fade.input_count = 2
		var pair: Array[AnimationNodeAnimation] = []
		for i in 2:
			var tag := "%s_%%s%d" % [layer, i]
			fade.set("input_%d/name" % i, "s%d" % i)
			fade.set("input_%d/reset" % i, true)
			var anim := AnimationNodeAnimation.new()
			pair.append(anim)
			root.add_node(tag % "a", anim)
			root.add_node(tag % "s", AnimationNodeTimeSeek.new())
			root.add_node(tag % "v", AnimationNodeTimeScale.new())
			root.connect_node(tag % "s", 0, tag % "a")
			root.connect_node(tag % "v", 0, tag % "s")
		root.add_node(layer, fade)
		for i in 2:
			root.connect_node(layer, i, "%s_v%d" % [layer, i])
		slots[layer] = pair
		fades[layer] = fade
		active_slot[layer] = 1
	var bones := String(model.get_path_to(skeleton)) + ":"
	for blend_name in ["andar", "no_ar"]:
		var blend := AnimationNodeBlend2.new()
		blend.filter_enabled = true
		for b in skeleton.get_bone_count():
			if _is_lower_body(skeleton.get_bone_name(b)):
				blend.set_filter_path(NodePath(bones + skeleton.get_bone_name(b)), true)
		root.add_node(blend_name, blend)
	root.connect_node("andar", 0, "acao")
	root.connect_node("andar", 1, "pernas")
	root.connect_node("no_ar", 0, "andar")
	root.connect_node("no_ar", 1, "pulo")
	root.connect_node("output", 0, "no_ar")
	tree.tree_root = root
	tree.active = true


func _play(layer: String, clip: String, xfade: float, from := 0.0, speed := 1.0) -> void:
	## Toca `clip` na camada, entrando por cima do que estava em `xfade` segundos.
	var slot: int = 1 - int(active_slot[layer])
	active_slot[layer] = slot
	if layer == "acao":
		acao_clip = clip
	(slots[layer][slot] as AnimationNodeAnimation).animation = clip
	tree.set("parameters/%s_s%d/seek_request" % [layer, slot], from)
	tree.set("parameters/%s_v%d/scale" % [layer, slot], speed)
	(fades[layer] as AnimationNodeTransition).xfade_time = xfade
	tree.set("parameters/%s/transition_request" % layer, "s%d" % slot)


func _set_speed(layer: String, speed: float) -> void:
	tree.set("parameters/%s_v%d/scale" % [layer, active_slot[layer]], speed)


func _is_lower_body(bone: String) -> bool:
	return bone == HIPS_BONE or "Leg" in bone or "Foot" in bone or "Toe" in bone


func _select_locomotion(data: Dictionary) -> void:
	var speed := (data.get("velocity", Vector2.ZERO) as Vector2).length()
	var selected := "walk" if speed < 1.6 else "run"
	if speed > .05:
		var facing := Vector2.from_angle(data.angle)
		var alignment := (data.velocity as Vector2).normalized().dot(facing)
		var threshold := -.15 if locomotion_name.ends_with("_back") else -.35
		if alignment < threshold:
			selected += "_back"
	locomotion_rate = clampf(speed / (1.25 if selected.begins_with("walk") else 4.2), .35, 1.55)
	if selected != locomotion_name:
		# Troca de passada na mesma fase (pé esquerdo continua no esquerdo), misturando.
		var now := "parameters/pernas_a%d/" % active_slot.pernas
		var progress := float(tree.get(now + "current_position")) / maxf(float(tree.get(now + "current_length")), .001)
		locomotion_name = selected
		var length := loco_library.get_animation(selected).length
		_play("pernas", "loco/" + selected, LEG_SWAP if leg_weight > .01 else 0.0, fposmod(progress, 1.0) * length, locomotion_rate)
	else:
		_set_speed("pernas", locomotion_rate)


func _twist_legs(data: Dictionary, dt: float) -> void:
	var target := 0.0
	var velocity: Vector2 = data.get("velocity", Vector2.ZERO)
	if data.alive and data.moving and velocity.length_squared() > .0025:
		var travel := velocity.angle() + (PI if locomotion_name.ends_with("_back") else 0.0)
		target = clampf(-angle_difference(data.angle, travel), -LEG_TWIST_MAX, LEG_TWIST_MAX)
	leg_twist = lerpf(leg_twist, target, 1.0 - exp(-LEG_TWIST_RATE * dt)) if data.alive else 0.0
	if absf(leg_twist) < .001:
		return
	var up := (skeleton.global_basis.inverse() * Vector3.UP).normalized()
	_turn_bone(HIPS_BONE, up, leg_twist)
	for bone in SPINE_SHARE:
		_turn_bone(bone, up, -leg_twist * SPINE_SHARE[bone])


func _turn_bone(name: String, up: Vector3, angle: float) -> void:
	var bone := skeleton.find_bone(name)
	if bone < 0:
		return
	var parent := skeleton.get_bone_parent(bone)
	var axis := up if parent < 0 else (skeleton.get_bone_global_pose(parent).basis.inverse() * up).normalized()
	var turn := Quaternion(axis, angle)
	skeleton.set_bone_pose_rotation(bone, turn * skeleton.get_bone_pose_rotation(bone))
	twist_applied[bone] = turn * twist_applied.get(bone, Quaternion.IDENTITY)


func _girar_osso(bone: int, eixo: Vector3, angle: float) -> void:
	## Gira um osso em volta de um eixo do esqueleto, anotando para desfazer antes do próximo quadro.
	if absf(angle) < .0005:
		return
	var parent := skeleton.get_bone_parent(bone)
	if parent >= 0:
		eixo = skeleton.get_bone_global_pose(parent).basis.inverse() * eixo
	var turn := Quaternion(eixo.normalized(), angle)
	skeleton.set_bone_pose_rotation(bone, turn * skeleton.get_bone_pose_rotation(bone))
	twist_applied[bone] = turn * twist_applied.get(bone, Quaternion.IDENTITY)


func _reagir(dt: float) -> void:
	reacao.passo(dt)
	if not reacao.ativa:
		return
	for i in reacao.ossos.size():
		var ang := reacao.giro[i].length()
		if ang > .0005:
			_girar_osso(reacao.ossos[i], reacao.giro[i] / ang, ang)


func _medir_maos(socando: bool, dt: float) -> void:
	## Onde estão as mãos e a que velocidade vão, só durante o soco (levar_soco de quem apanha usa).
	for i in 2:
		if not socando:
			mao_antes[i] = Vector3.INF
			continue
		var p := skeleton.global_transform * skeleton.get_bone_global_pose(osso.mao_e if i == 0 else osso.mao_d).origin
		mao_vel[i] = (p - mao_antes[i]) / dt if mao_antes[i] != Vector3.INF and dt > 0.0 else Vector3.ZERO
		mao_antes[i] = p


# --- Quadro a quadro ------------------------------------------------------------------------------

func sync(data: Dictionary, dt: float, paused: bool, gun_name: String, detail := 2) -> void:
	vivo = data.alive
	caido = float(data.get("down", 0.0)) > 0.0 or float(data.get("rising", 0.0)) > 0.0
	_ragdoll_vivo(data)
	if ragdoll and not ragdoll.temporario:
		return   # morto e mole: a física manda (e, depois, a pose fica parada)
	position = Vector3(data.p.x, float(data.get("z", 0.0)), data.p.y)
	_update_alert(dt, data.alive, paused)
	rotation.y = -data.angle + PI / 2
	if knock_time >= 0:
		if not paused:
			knock_time += dt
		var travel := 1.0 - pow(1.0 - minf(knock_time / KNOCK_SLIDE, 1.0), 2)
		position += Vector3(knock_dir.x, 0, knock_dir.y) * knock_reach * travel
		rotation.y = -(-knock_dir).angle() + PI / 2
	if not animator:
		return
	if data.alive:
		set_weapon(gun_name)
	_select_locomotion(data)
	var stance: Array = GUN_CLIPS.get(weapon, PISTOL_CLIPS)
	var in_guard := weapon == "fists" and bool(data.get("guard", false))
	var key: String = GUARD_CLIP if in_guard else stance[0]
	var swinging := false
	if not data.alive:
		# Morto já no chão (soco e depois o golpe final): continua deitado, sem refazer a queda.
		key = KNOCK_CLIP if knock_time >= 0 or data.get("floored", false) else DEATH_CLIP
	elif float(data.get("down", 0.0)) > 0:
		key = KNOCK_CLIP
	elif float(data.get("rising", 0.0)) > 0:
		key = RISE_CLIP
	elif float(data.get("climb", -1.0)) >= 0:
		key = CLIMB_CLIP
	elif data.get("reload", 0.0) > 0:
		key = stance[2]
	elif data.recoil > 0 and stance[1] != "":
		key = stance[1]
	elif SWINGS.has(weapon) and float(data.get("swing", -1.0)) >= 0:
		var cuts: Array = SWINGS[weapon]
		var cut: String = cuts[(int(data.swings) - 1) % cuts.size()]
		var cut_from := float(SWING_FROM.get(cut, 0.0))
		if float(data.swing) * _swing_speed(cut) + cut_from < float(SWING_TO.get(cut, tree.get_animation(cut).length)):
			key = cut
			swinging = true
	# De mãos vazias sem guarda: correndo usa locomoção no corpo inteiro, e pulando/aterrissando usa o
	# pulo do Mixamo no corpo inteiro (braços e tronco acompanham em vez de ficarem no Breathing_Idle).
	if int(data.get("lands", 0)) != last_lands:
		last_lands = int(data.get("lands", 0))
		land_time = 0.0
	var air_info := _air_spec(data)
	var air_tag := String(air_info.get("tag", ""))
	var full_air: bool = air_tag != "" and weapon == "fists" and not in_guard and not swinging and key == stance[0] and bool(data.alive)
	var full_loco: bool = not full_air and weapon == "fists" and not in_guard and not swinging and key == stance[0] and bool(data.alive) and bool(data.moving) and not bool(data.get("air", false))
	if full_air:
		key = air_tag
	elif full_loco:
		key = "loco/" + locomotion_name
	# Esbarrou em alguém: o tranco por cima da guarda; as pernas continuam andando/pulando.
	var tranco := float(data.get("tranco", -1.0))
	if not swinging and (key == stance[0] or key == GUARD_CLIP or full_loco or full_air) and tranco >= 0 and tranco * TRANCO_VEL < tree.get_animation(TRANCO_CLIP).length:
		key = TRANCO_CLIP
		full_loco = false
		full_air = false
	if int(data.get("trancos", 0)) != last_trancos:
		last_trancos = int(data.get("trancos", 0))
		if key == TRANCO_CLIP:
			current = ""   # outro esbarrão no meio do tranco: recomeça
	if int(data.get("swings", 0)) != last_swings:
		last_swings = int(data.get("swings", 0))
		if swinging:
			current = ""   # cada clique começa o golpe do início, mesmo repetindo o clipe
	var clip: String = String(air_info.get("clip", JUMP_CLIP)) if full_air else (key if "/" in key else clips.get(key, clips.get("Pistol_Idle_Loop", "base/Pistol_Idle")))
	var fired: bool = data.recoil > last_recoil
	last_recoil = data.recoil
	if fired and stance[1] == "":
		coice_t = 0.0
	if current != key:
		current = key
		var length := tree.get_animation(clip).length
		var speed := 1.0
		var from := 0.0
		if full_air:
			from = float(air_info.get("from", 0.0))
			speed = float(air_info.get("speed", 1.0))
		elif key == stance[2]:
			speed = length / maxf(data.reload, .05)
		elif key == stance[1] and SHOOT_SPEC.has(key):
			from = float(SHOOT_SPEC[key].from)
			speed = float(SHOOT_SPEC[key].speed)
		elif swinging:
			speed = _swing_speed(key)
			from = float(SWING_FROM.get(key, 0.0))
		elif key == RISE_CLIP:
			from = RISE_FROM
			speed = RISE_SPAN / RISE_TIME
		elif key == CLIMB_CLIP:
			speed = length / CLIMB_TIME
		elif key == TRANCO_CLIP:
			speed = TRANCO_VEL
		elif key == KNOCK_CLIP:
			from = KNOCK_FROM
		elif key == DEATH_CLIP:
			from = DEATH_FROM
		elif full_loco:
			speed = locomotion_rate
		_play("acao", clip, FADE.jump if full_air else _fade_for(key, stance, swinging, data.alive), from, speed)
	elif full_loco:
		_set_speed("acao", locomotion_rate)
	elif fired and key == stance[1]:
		var s_from := float(SHOOT_SPEC[key].from) if SHOOT_SPEC.has(key) else 0.0
		var s_spd := float(SHOOT_SPEC[key].speed) if SHOOT_SPEC.has(key) else 1.0
		_play("acao", clip, FADE.shoot, s_from, s_spd)   # tiro atrás de tiro: o coice recomeça, misturando
	# Longe ou fora da tela: guarda o tempo e anima depois (ou em quadros alternados).
	var animate := not paused
	if animate:
		lod_tick += 1
		anim_debt = minf(anim_debt + dt, DEBT_MAX)
		if detail == 0 or (detail == 1 and lod_tick % 2 == 1):
			animate = false
		else:
			dt = anim_debt
			anim_debt = 0.0
	if animate:
		for bone in twist_applied:
			skeleton.set_bone_pose_rotation(bone, twist_applied[bone].inverse() * skeleton.get_bone_pose_rotation(bone))
		twist_applied.clear()
		for p in pulso_aplicado:
			skeleton.set_bone_pose_rotation(p[0], skeleton.get_bone_pose_rotation(p[0]) * (p[2] as Quaternion).inverse())
			skeleton.set_bone_pose_rotation(p[1], p[2] * skeleton.get_bone_pose_rotation(p[1]))
		pulso_aplicado.clear()
		var step := dt
		if halved_hold > 0:
			step = maxf(0, dt - halved_hold)
			halved_hold = maxf(0, halved_hold - dt)
		# As pernas do andar (por baixo do tiro, da recarga e dos golpes) e as do pulo entram e saem
		# aos poucos; derrubado, levantando, escalando ou morto, a ação manda no corpo todo.
		var free: bool = data.alive and not key in [KNOCK_CLIP, RISE_CLIP, CLIMB_CLIP]
		leg_weight = move_toward(leg_weight, 1.0 if free and data.moving and not full_loco and not full_air else 0.0, dt / (AIR_FADE_IN if full_air else LEG_FADE))
		_update_air(air_info, free and not full_air, dt)
		tree.set("parameters/andar/blend_amount", leg_weight)
		tree.set("parameters/no_ar/blend_amount", air_weight)
		tree.advance(step)
		flash_time = maxf(0, flash_time - dt)
		flash_mesh.visible = flash_time > 0 and data.alive
		flash_light.visible = flash_mesh.visible
		_tronco_firme()
		_twist_legs(data, dt)
		_coice(dt)
		var socando := swinging and weapon == "fists" and free
		olhar_mira.olhar(data, free, in_guard, dt)
		olhar_mira.curvar(socando, dt)
		_reagir(dt)
		olhar_mira.mirar(socando, dt)
		_medir_maos(socando, dt)
		_apoio(key == stance[0] or key == stance[1], dt)
		_pulso()
		_maos(_pose_maos(key, in_guard, swinging, data), dt)
	if ragdoll and ragdoll.temporario:
		# Mole e vivo: o corpo físico vai atrás do quadril da animação (que está onde a simulação o
		# pôs), para levantar onde caiu.
		ragdoll.seguir(skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(HIPS_BONE)).origin)
	if gun:
		# Para escalar ele precisa das duas mãos: a arma some enquanto sobe.
		gun.visible = data.alive and key != CLIMB_CLIP


# --- Mãos e pulso ---------------------------------------------------------------------------------

func _preparar_maos() -> void:
	## O eixo de fechar é o X da mão em repouso (para a esquerda, o oposto), levado ao espaço de cada
	## falange: HandIndex2 e 3 têm repouso inclinado e o X próprio delas torceria o dedo.
	for lado in [["Right", 1.0], ["Left", -1.0]]:
		var mao := skeleton.find_bone("mixamorig_%sHand" % lado[0])
		var eixo := skeleton.get_bone_global_rest(mao).basis.x.normalized() * float(lado[1])
		var ossos := []
		for i in range(1, 4):
			var b := skeleton.find_bone("mixamorig_%sHandIndex%d" % [lado[0], i])
			ossos.append([b, skeleton.get_bone_rest(b).basis.get_rotation_quaternion(), (skeleton.get_bone_global_rest(b).basis.inverse() * eixo).normalized()])
		maos.append({"mao": mao, "antebraco": skeleton.find_bone("mixamorig_%sForeArm" % lado[0]), "ossos": ossos, "ang": (MAO_POSES.solta as Array).duplicate()})


func _pose_maos(key: String, in_guard: bool, swinging: bool, data: Dictionary) -> Array:
	## [mão direita, mão esquerda]
	if not data.alive or key in [KNOCK_CLIP, RISE_CLIP, DEATH_CLIP]:
		return ["solta", "solta"]
	if key == CLIMB_CLIP:
		return ["cabo", "cabo"]
	if weapon in ["rifle", "shotgun"]:
		return ["cabo", "apoio"]
	if weapon != "fists":
		return ["cabo", "cabo"]
	if in_guard or swinging:
		return ["punho", "punho"]
	return ["corrida", "corrida"] if data.moving or data.get("air", false) else ["solta", "solta"]


func _maos(poses: Array, dt: float) -> void:
	var passo := 1.0 - exp(-MAO_RAPIDEZ * dt)
	for m in maos.size():
		var lado: Dictionary = maos[m]
		var alvo: Array = MAO_POSES[poses[m]]
		var ang: Array = lado.ang
		for i in 3:
			ang[i] = lerpf(ang[i], alvo[i], passo)
			var o: Array = lado.ossos[i]
			skeleton.set_bone_pose_rotation(o[0], o[1] * Quaternion(o[2], ang[i]))


func _pulso() -> void:
	## Tira do pulso parte do giro da mão em volta do antebraço e passa para o antebraço inteiro: a mão
	## fica onde a animação pôs, e a pele do pulso não se cruza. O giro é o da mão no espaço do antebraço,
	## em volta do Y dele (o eixo do osso, onde a mão está presa: a mão não sai do lugar).
	for lado in maos:
		var qh := skeleton.get_bone_pose_rotation(lado.mao)
		var d := qh * skeleton.get_bone_rest(lado.mao).basis.get_rotation_quaternion().inverse()
		var giro := wrapf(2.0 * atan2(d.y, d.w), -PI, PI) * PULSO_TORCAO
		if absf(giro) < .01:
			continue
		var t := Quaternion(Vector3.UP, giro)
		skeleton.set_bone_pose_rotation(lado.antebraco, skeleton.get_bone_pose_rotation(lado.antebraco) * t)
		skeleton.set_bone_pose_rotation(lado.mao, t.inverse() * qh)
		pulso_aplicado.append([lado.antebraco, lado.mao, t])


# --- Arma: tronco firme, coice e mão de apoio -----------------------------------------------------

func _quadril_do_clipe(clip: String) -> Quaternion:
	## O giro do quadril no começo do clipe (as poses paradas de arma quase não mexem o quadril).
	if not quadril_de.has(clip):
		var q := skeleton.get_bone_rest(osso.quadril).basis.get_rotation_quaternion()
		var a := tree.get_animation(clip)
		if a:
			for t in a.get_track_count():
				if a.track_get_type(t) == Animation.TYPE_ROTATION_3D and String(a.track_get_path(t)).ends_with(":" + HIPS_BONE):
					q = a.rotation_track_interpolate(t, 0.0)
					break
		quadril_de[clip] = q
	return quadril_de[clip]


func _tronco_firme() -> void:
	var w := maxf(leg_weight, air_weight)
	if w <= .001 or acao_clip == "":
		return
	var q := skeleton.get_bone_pose_rotation(osso.quadril)
	var c := q.inverse() * q.slerp(_quadril_do_clipe(acao_clip), w)
	var b: int = osso.coluna
	skeleton.set_bone_pose_rotation(b, c * skeleton.get_bone_pose_rotation(b))
	twist_applied[b] = c * twist_applied.get(b, Quaternion.IDENTITY)


func _direita() -> Vector3:
	## A direita do personagem no espaço do esqueleto (do ombro esquerdo para o direito).
	return (skeleton.get_bone_global_pose(osso.braco_d).origin - skeleton.get_bone_global_pose(osso.braco_e).origin).normalized()


func _girar_global(b: int, eixo: Vector3, ang: float) -> void:
	var g := skeleton.get_bone_global_pose(b)
	g.basis = (Basis(eixo, ang) * g.basis).orthonormalized()
	skeleton.set_bone_global_pose(b, g)


func _coice(dt: float) -> void:
	if coice_t >= COICE_DURA:
		return
	coice_t += dt
	var f := coice_t / COICE_SOBE if coice_t < COICE_SOBE else pow(1.0 - (coice_t - COICE_SOBE) / (COICE_DURA - COICE_SOBE), 2)
	f = clampf(f, 0.0, 1.0)
	# Girar em volta da direita leva a frente para cima: o peito recua e os braços levantam a arma.
	var eixo := _direita()
	_girar_global(osso.peito, eixo, COICE_PEITO * f)
	_girar_global(osso.braco_d, eixo, COICE_BRACO * f)
	_girar_global(osso.braco_e, eixo, COICE_BRACO * f)


func _apoio(pode: bool, dt: float) -> void:
	var sup: Array = weapon_manifest.get(weapon, {}).get("support", []) if weapon_model else []
	var quer := pode and weapon in APOIO_ARMAS and not sup.is_empty()
	apoio_peso = move_toward(apoio_peso, 1.0 if quer else 0.0, dt / APOIO_ENTRA)
	if apoio_peso <= 0.0 or sup.is_empty():
		return
	# A arma no espaço do esqueleto: o encaixe (BoneAttachment3D) é a pose global da mão direita.
	var arma := skeleton.get_bone_global_pose(osso.mao_d) * gun.transform * weapon_model.transform
	var mao := skeleton.get_bone_global_pose(osso.mao_e)
	var alvo := mao.origin.lerp(arma * (Vector3(sup[0], sup[1], sup[2]) + APOIO_PULSO), apoio_peso)
	_alcancar(osso.braco_e, osso.antebraco_e, osso.mao_e, alvo, mao.basis)


func _alcancar(sup: int, meio: int, fim: int, alvo: Vector3, base_mao: Basis) -> void:
	## IK de dois ossos no espaço do esqueleto: o cotovelo dobra para o lado em que
	## a animação já o tinha, e a mão mantém o giro que tinha.
	var ombro := skeleton.get_bone_global_pose(sup)
	var cotovelo := skeleton.get_bone_global_pose(meio).origin
	var pulso := skeleton.get_bone_global_pose(fim).origin
	var a := ombro.origin.distance_to(cotovelo)
	var b := cotovelo.distance_to(pulso)
	var alcance := alvo - ombro.origin
	var d := clampf(alcance.length(), absf(a - b) + .001, a + b - .001)
	var dir := alcance.normalized()
	var polo := cotovelo - (ombro.origin + pulso) * .5
	var dobra := polo - dir * polo.dot(dir)
	if dobra.length_squared() < 1e-8:
		dobra = Vector3.DOWN - dir * dir.y
	dobra = dobra.normalized()
	var cos_a := (a * a + d * d - b * b) / (2 * a * d)
	var novo := ombro.origin + dir * a * cos_a + dobra * a * sqrt(maxf(0, 1 - cos_a * cos_a))
	ombro.basis = (Basis(Quaternion((cotovelo - ombro.origin).normalized(), (novo - ombro.origin).normalized())) * ombro.basis).orthonormalized()
	skeleton.set_bone_global_pose(sup, ombro)
	var ante := skeleton.get_bone_global_pose(meio)
	pulso = skeleton.get_bone_global_pose(fim).origin
	ante.basis = (Basis(Quaternion((pulso - ante.origin).normalized(), (ombro.origin + dir * d - ante.origin).normalized())) * ante.basis).orthonormalized()
	skeleton.set_bone_global_pose(meio, ante)
	var m := skeleton.get_bone_global_pose(fim)
	m.basis = base_mao.orthonormalized()
	skeleton.set_bone_global_pose(fim, m)


func _swing_speed(clip: String) -> float:
	return float(SWING_SPEED.get(clip, SWING_SPEED[weapon]))


func _fade_for(key: String, stance: Array, swinging: bool, alive: bool) -> float:
	if key == KNOCK_CLIP:
		return FADE.knock
	if not alive:
		return FADE.death
	if key == RISE_CLIP:
		return FADE.rise
	if key == CLIMB_CLIP:
		return FADE.climb
	if key == TRANCO_CLIP:
		return FADE.tranco
	if swinging:
		return FADE.swing
	if key == stance[1]:
		return FADE.shoot
	if key == stance[2]:
		return FADE.reload
	return FADE.idle


func _air_spec(data: Dictionary) -> Dictionary:
	if bool(data.get("air", false)):
		var air_t := float(data.get("air_t", 0.0))
		if air_t < JUMP_START_FOR and bool(data.get("jumped", false)):
			return {"tag": "air_jump", "clip": JUMP_CLIP, "from": JUMP_START_FROM + air_t, "speed": 1.0}
		return {"tag": "air_fall", "clip": FALL_CLIP, "from": 0.0, "speed": 1.0}
	if land_time < LAND_TIME and not bool(data.moving):
		return {"tag": "air_land", "clip": JUMP_CLIP, "from": JUMP_LAND_FROM + land_time * LAND_SPEED, "speed": LAND_SPEED}
	return {}


func _update_air(air_info: Dictionary, usar_camada: bool, dt: float) -> void:
	## Pulo e aterrissagem na camada "pulo" (quando armado ou em guarda; de mãos vazias já foi na "acao").
	land_time += dt
	var tag := String(air_info.get("tag", "")) if usar_camada else ""
	if tag != "" and tag != air_key:
		air_key = tag
		_play("pulo", String(air_info.get("clip", FALL_CLIP)), AIR_SWAP if air_weight > .01 else 0.0, float(air_info.get("from", 0.0)), float(air_info.get("speed", 1.0)))
	if tag != "":
		air_weight = move_toward(air_weight, 1.0, dt / AIR_FADE_IN)
	else:
		air_weight = move_toward(air_weight, 0.0, dt / AIR_FADE_OUT)
		if air_weight == 0.0:
			air_key = ""
