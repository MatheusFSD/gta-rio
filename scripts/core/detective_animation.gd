extends Node
## Only the protagonist uses this native graph. Simulation owns aim, shots and stamina;
## this controller owns visual blending and manually advances with the world's scaled time.
const TREE_SCENE := preload("res://scenes/detective_animation_tree.tscn")
const MOTION_RESPONSE := 12.0
const WALK_CLIP_SPEED := .98
const WALK_BLEND := 2.0   # blend-space positions of the walk and run clips
const RUN_BLEND := 5.2
const WALK_HOLD := 2.6   # speeds that still play the pure walk / the pure run
const RUN_HOLD := 4.4
const WALK_PACE_MAX := 2.2
var actor
var tree: AnimationTree
var playback: AnimationNodeStateMachinePlayback
var blade: AnimationNodeStateMachinePlayback
var state := ""
var weapon := ""
var speed := 0.0
var signed_speed := 0.0
var legs_weight := 0.0
var armed_weight := 0.0
var last_recoil := 0.0
var last_swings := 0
var swing_time := 0.0
var shot_count := 0
var reload_rate := 1.0

# Walk and jog are different gaits: any mix of the two between them stalls and lurches, so the hotel's
# 2.5 m/s walk and 4.8 m/s run must sit on pure clips. Between the holds the blend runs 2.0 -> 5.2.
func _gait(value: float) -> float:
	if value <= WALK_BLEND: return value
	if value <= WALK_HOLD: return WALK_BLEND
	return lerpf(WALK_BLEND,RUN_BLEND,clampf((value-WALK_HOLD)/(RUN_HOLD-WALK_HOLD),0,1))

func _pace(value: float) -> float:
	# Cycle speed stays continuous across the walk/run boundary. UAL1 Walk_Loop covers ~0.98 m/s (measured
	# on the planted foot); the walk hold speeds it up only as far as a brisk step allows.
	if value <= WALK_BLEND: return lerpf(1.0,WALK_BLEND/WALK_CLIP_SPEED,clampf(value/.5,0,1))
	if value <= WALK_HOLD: return lerpf(WALK_BLEND/WALK_CLIP_SPEED,WALK_PACE_MAX,(value-WALK_BLEND)/(WALK_HOLD-WALK_BLEND))
	var nominal := lerpf(WALK_CLIP_SPEED,3.2,clampf((_gait(value)-WALK_BLEND)/(RUN_BLEND-WALK_BLEND),0,1))
	return clampf(minf(value/nominal,WALK_PACE_MAX),.35,2.1)

func setup(visual) -> void:
	actor = visual
	name = "DetectiveAnimation"
	tree = TREE_SCENE.instantiate()
	add_child(tree)
	tree.tree_root = tree.tree_root.duplicate(true)
	tree.anim_player = tree.get_path_to(actor.animator)
	tree.root_node = tree.get_path_to(actor.animator.get_node(actor.animator.root_node))
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	actor.animator.stop()
	tree.active = true
	playback = tree.get("parameters/playback")
	blade = tree.get("parameters/Melee/Upper/playback")
	reset()

func reset() -> void:
	state = ""
	weapon = ""
	speed = 0.0
	signed_speed = 0.0
	legs_weight = 0.0
	armed_weight = 0.0
	last_recoil = 0.0
	last_swings = 0
	swing_time = 0.0
	shot_count = 0
	tree.set("parameters/Aim/Upper/Recoil/request",AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	playback.start("Explore",true)
	blade.start("Guard",true)

func _select_weapon(name: String) -> void:
	if weapon == name: return
	weapon = name
	if name == "katana": return
	for path in ["Aim/Upper/Pose","Aim/Upper/Shot","Reload/Upper/Clip"]:
		tree.set("parameters/"+path+"/Select/transition_request",name)

func update(data: Dictionary,dt: float,paused: bool) -> void:
	if paused: return
	_select_weapon(actor.weapon)
	var velocity: Vector2 = data.get("velocity",Vector2.ZERO)
	var response := 1.0-exp(-MOTION_RESPONSE*dt)
	speed = lerpf(speed,velocity.length() if data.alive else 0.0,response)
	var sign_value := -1.0 if actor.locomotion_name.ends_with("_back") else 1.0
	signed_speed = lerpf(signed_speed,velocity.length()*sign_value,response)
	legs_weight = lerpf(legs_weight,1.0 if data.moving and data.alive else 0.0,response)
	var armed: bool = data.alive and (data.get("aiming",false) or data.get("melee",false) or data.get("reload",0.0) > 0)
	armed_weight = move_toward(armed_weight,1.0 if armed else 0.0,dt/(.18 if armed else .22))
	tree.set("parameters/Explore/Locomotion/blend_position",_gait(speed))
	tree.set("parameters/Explore/Pace/scale",_pace(speed))
	for layer in ["Aim","Reload","Melee"]:
		tree.set("parameters/"+layer+"/Locomotion/blend_position",signed_speed)
		tree.set("parameters/"+layer+"/Pace/scale",_pace(absf(signed_speed)))
		tree.set("parameters/"+layer+"/Legs/blend_amount",legs_weight)
	var target := "Explore"
	if not data.alive: target = "Death"
	elif data.get("reload",0.0) > 0: target = "Reload"
	elif data.get("melee",false): target = "Melee"
	elif data.get("aiming",false): target = "Aim"
	if target != state:
		if target == "Reload":
			var stance: Array = actor.GUN_CLIPS.get(actor.weapon,actor.PISTOL_CLIPS)
			reload_rate = actor.animator.get_animation(actor.clips[stance[2]]).length/maxf(data.reload,.05)
			tree.set("parameters/Reload/Upper/Rate/scale",reload_rate)
		if target == "Death":
			tree.set("parameters/Death/Clip/transition_request","knockback" if actor.knock_time >= 0 else "fall")
		if state == "" or state == "Death": playback.start(target,true)
		else: playback.travel(target)
		state = target
	var fired: bool = data.recoil > last_recoil
	last_recoil = data.recoil
	if fired and target == "Aim" and actor.weapon != "minigun":
		tree.set("parameters/Aim/Upper/Recoil/request",AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		shot_count += 1
	if target == "Melee":
		var slash := "SlashA" if (int(data.get("swings",0))+1)%2 == 0 else "SlashB"
		var clip := "ual2/Slash_A" if slash == "SlashA" else "ual2/Slash_B"
		var swinging: bool = data.get("swing",-1.0) >= 0 and data.swing < actor.animator.get_animation(clip).length
		if int(data.get("swings",0)) != last_swings and swinging:
			blade.start(slash,true)
			swing_time = 0.0
		elif not swinging and blade.get_current_node() != "Guard": blade.travel("Guard")
		if swinging: swing_time += dt
	last_swings = int(data.get("swings",0))
	tree.advance(dt)
	# Keep the public clip label useful for effects/debugging; the tree owns all playback.
	if target == "Explore":
		actor.current = "explore/"+("Jog_Fwd_Loop" if data.get("sprinting",false) else "Walk_Loop") if data.moving else "explore/Idle_Loop"
	elif target == "Melee":
		actor.current = {"Guard":"ual2/Sword_Guard","SlashA":"ual2/Slash_A","SlashB":"ual2/Slash_B"}.get(blade.get_current_node(),"ual2/Sword_Guard")
	elif target == "Death": actor.current = actor.KNOCK_CLIP if actor.knock_time >= 0 else "Death01"
	else:
		var stance: Array = actor.GUN_CLIPS.get(actor.weapon,actor.PISTOL_CLIPS)
		actor.current = stance[2] if target == "Reload" else (stance[1] if data.recoil > 0 and stance[1] != "" else stance[0])
