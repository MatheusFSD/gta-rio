extends Node3D
## Fitted overcoat. Only the twelve appended flap bones receive spring motion; the UAL rig
## and firearm poses stay authoritative. Explicit scaled time keeps pause/slow motion intact.
const ASSET := preload("res://assets/characters/detective_coat.glb")
const SPEC := "res://assets/characters/detective_coat.json"
var visual
var meshes: Array[MeshInstance3D] = []
var chains := {}
var rests := {}
var angles := {}
var angular_velocity := {}
var bindings := {}
var previous_velocity := Vector3.ZERO
var previous_yaw := 0.0
var clock := 0.0
var hidden_regions := {}

func setup(actor) -> void:
	visual = actor
	name = "DetectiveCoat"
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SPEC))
	var skeleton: Skeleton3D = visual.skeleton
	for bone in spec.bones:
		if skeleton.find_bone(bone.name)<0: skeleton.add_bone(bone.name)
	for bone in spec.bones:
		var index := skeleton.find_bone(bone.name)
		var m: Array = bone.matrix
		var rest := Transform3D(Basis(Vector3(m[0],m[1],m[2]),Vector3(m[4],m[5],m[6]),Vector3(m[8],m[9],m[10])),Vector3(m[12],m[13],m[14]))
		skeleton.set_bone_parent(index,skeleton.find_bone(bone.parent))
		skeleton.set_bone_rest(index,rest)
		skeleton.reset_bone_pose(index)
		rests[index] = rest
	for key in spec.chains:
		var ids: Array[int] = []
		for bone in spec.chains[key]: ids.append(skeleton.find_bone(bone))
		chains[key] = ids
		angles[key] = Vector2.ZERO
		angular_velocity[key] = Vector2.ZERO
	var asset: Node3D = ASSET.instantiate()
	add_child(asset)
	var source: Skeleton3D = asset.find_children("*","Skeleton3D",true,false)[0]
	for node in asset.find_children("*","MeshInstance3D",true,false):
		var mesh := node as MeshInstance3D
		if not mesh.skin: continue
		var transform: Transform3D = source.global_transform.affine_inverse()*mesh.global_transform
		mesh.reparent(skeleton,false)
		mesh.transform = transform
		mesh.skeleton = mesh.get_path_to(skeleton)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var map: Array[int] = []
		for i in mesh.skin.get_bind_count(): map.append(skeleton.find_bone(mesh.skin.get_bind_name(i)))
		bindings[mesh.get_instance_id()] = map
		for surface in mesh.mesh.get_surface_count():
			var original := mesh.get_active_material(surface) as BaseMaterial3D
			if original:
				var mat := original.duplicate() as BaseMaterial3D
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				mat.roughness = .95
				if visual.look: mat.next_pass = visual.look.rim
				mesh.set_surface_override_material(surface,mat)
		meshes.append(mesh)
	asset.free()
	if visual.look: visual.look.refresh()
	reset()

func reset() -> void:
	clock = 0.0
	previous_velocity = Vector3.ZERO
	previous_yaw = visual.rotation.y
	hidden_regions.clear()
	for key in chains:
		angles[key] = Vector2.ZERO
		angular_velocity[key] = Vector2.ZERO
	for index in rests: visual.skeleton.reset_bone_pose(index)
	for mesh in meshes: mesh.show()

func update(data: Dictionary,dt: float,paused: bool) -> void:
	if paused or dt<=0: return
	var velocity := Vector3(data.velocity.x,0,data.velocity.y) if data.alive else Vector3.ZERO
	var acceleration := ((velocity-previous_velocity)/maxf(dt,.0001)).limit_length(18.0)
	var yaw_rate := clampf(angle_difference(previous_yaw,visual.rotation.y)/maxf(dt,.0001),-6,6)
	previous_velocity = velocity
	previous_yaw = visual.rotation.y
	var local_velocity := velocity.rotated(Vector3.UP,-visual.rotation.y)
	var local_acceleration := acceleration.rotated(Vector3.UP,-visual.rotation.y)
	var speed := velocity.length()
	clock += dt*(2.8+speed*.8)
	for key in chains:
		var side := 1.0 if String(key).ends_with("_l") else -1.0
		var front := String(key).begins_with("front")
		var target := Vector2(.025+local_velocity.z*.035+local_acceleration.z*.003,
			side*(.02+minf(speed,5.2)*.018)-local_velocity.x*.018-yaw_rate*.032)
		target.x += sin(clock*TAU+side*.8)*minf(speed*.008,.045)
		if front:
			target.x -= .075
			var knee_name := "calf_l" if side>0 else "calf_r"
			var knee: Vector3 = visual.skeleton.get_bone_global_pose(visual.skeleton.find_bone(knee_name)).origin
			# The front flaps are pushed outward when a knee advances, rather than following a thigh.
			target.x = minf(target.x,.035-maxf(0,knee.z-.055)*1.1)
		target.x = clampf(target.x,-.27,.30)
		target.y = clampf(target.y,-.28,.28)
		if not data.alive: target = Vector2.ZERO
		var position: Vector2 = angles[key]
		var rate: Vector2 = angular_velocity[key]
		var count := maxi(1,ceili(dt*120))
		var step := dt/count
		for i in count:
			rate += ((target-position)*42.0-rate*9.0)*step
			position += rate*step
		position = position.clamp(Vector2(-.35,-.35),Vector2(.4,.35))
		angles[key] = position
		angular_velocity[key] = rate
		for i in chains[key].size():
			var index: int = chains[key][i]
			var rest: Transform3D = rests[index]
			var global_rest: Basis = visual.skeleton.get_bone_global_rest(index).basis
			var x_axis := (global_rest.inverse()*Vector3.RIGHT).normalized()
			var z_axis := (global_rest.inverse()*Vector3.BACK).normalized()
			var gain := 1.0 if i==0 else .40
			var rotation := rest.basis.get_rotation_quaternion()*Quaternion(x_axis,position.x*gain)*Quaternion(z_axis,position.y*gain)
			visual.skeleton.set_bone_pose_rotation(index,rotation)

func _selected(mesh: MeshInstance3D,region: String) -> bool:
	if region=="arm_l": return String(mesh.name).begins_with("Coat_Sleeve_L")
	if region=="arm_r": return String(mesh.name).begins_with("Coat_Sleeve_R")
	return region=="" or region=="half"

func snapshot(region := "") -> ArrayMesh:
	var result := ArrayMesh.new()
	visual.skeleton.force_update_all_bone_transforms()
	for mesh in meshes:
		if not mesh.visible or not _selected(mesh,region): continue
		var matrices: Array[Transform3D] = []
		var map: Array = bindings[mesh.get_instance_id()]
		for slot in map.size():
			matrices.append(visual.skeleton.global_transform*visual.skeleton.get_bone_global_pose(map[slot])*mesh.skin.get_bind_pose(slot))
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
			var bones: PackedInt32Array = source[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = source[Mesh.ARRAY_WEIGHTS]
			var indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
			var positions := PackedVector3Array()
			var turned := PackedVector3Array()
			var influences := bones.size()/vertices.size()
			for id in vertices.size():
				var p := Vector3.ZERO
				var n := Vector3.ZERO
				for k in influences:
					var offset := id*influences+k
					if weights[offset]<=0: continue
					var transform: Transform3D = matrices[bones[offset]]
					p += transform*vertices[id]*weights[offset]
					n += transform.basis*normals[id]*weights[offset]
				positions.append(p)
				turned.append(n.normalized())
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = positions
			arrays[Mesh.ARRAY_NORMAL] = turned
			arrays[Mesh.ARRAY_INDEX] = indices
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			result.surface_set_material(result.get_surface_count()-1,mesh.get_active_material(surface))
	return result

func detach(region: String) -> Array[MeshInstance3D]:
	var pieces: Array[MeshInstance3D] = []
	if region not in ["arm_l","arm_r","half"]: return pieces
	var baked := snapshot(region)
	if baked.get_surface_count()>0:
		var center := baked.get_aabb().get_center()
		var centered := ArrayMesh.new()
		for surface in baked.get_surface_count():
			var arrays := baked.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in vertices.size(): vertices[i]-=center
			arrays[Mesh.ARRAY_VERTEX] = vertices
			centered.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			centered.surface_set_material(surface,baked.surface_get_material(surface))
		var node := MeshInstance3D.new()
		node.name = "Detached_coat"
		node.mesh = centered
		node.position = center
		pieces.append(node)
	for mesh in meshes:
		if _selected(mesh,region): mesh.hide()
	hidden_regions[region] = true
	return pieces
