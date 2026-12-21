extends RefCounted
## Partition the original skinned triangles. Hiding a region never changes the
## skeleton, animation tracks, their timing, or the surviving body's death pose.
const REGIONS := ["torso","hips","head","arm_l","arm_r","leg_l","leg_r"]
# Everything above the waist cut: the hips (pelvis, spine_01) stay on the legs.
# CUSTOM0 leva a posição de cada vértice na pose de repouso: o shader do personagem corta com ela a gola, a
# manga e a barra da calça (a pele animada e os pedaços arrancados não mudam esse valor).
const REST_FORMAT := Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
const UPPER := ["torso","head","arm_l","arm_r"]
static var mesh_cache: Dictionary = {}
var source: MeshInstance3D
var skeleton: Skeleton3D
var parts: Dictionary = {}
var triangles: Array[Dictionary] = []
var bone_map: Array[int] = []
var removed: Dictionary = {}
var wounds: Array[Node3D] = []

static var hair_cache: Dictionary = {}

func setup(model: Node3D,rig: Skeleton3D,corte := "") -> void:
	## corte: o cabelo somado à malha da cabeça (Cabelo). Vazio ou sem malha: só a cabeça.
	skeleton = rig
	for node in model.find_children("*","MeshInstance3D",true,false):
		if node.skin != null:
			source = node
			break
	if not source: return
	for slot in source.skin.get_bind_count():
		var bone := skeleton.find_bone(source.skin.get_bind_name(slot))
		if bone < 0: bone = source.skin.get_bind_bone(slot)
		bone_map.append(bone)
	var cache_key := source.mesh.get_instance_id()
	if not mesh_cache.has(cache_key): mesh_cache[cache_key] = _partition()
	var cached: Dictionary = mesh_cache[cache_key]
	triangles.assign(cached.triangles)
	var hair := _hair(cached,cache_key,corte)
	if not hair.is_empty(): triangles.append(hair.group)
	for name in REGIONS:
		if not cached.meshes.has(name): continue
		var node := MeshInstance3D.new()
		node.name = "Body_"+name
		node.mesh = hair.mesh if name == "head" and not hair.is_empty() else cached.meshes[name]
		node.skin = source.skin
		node.skeleton = source.skeleton
		node.transform = source.transform
		node.cast_shadow = source.cast_shadow
		source.get_parent().add_child(node)
		for surface in node.mesh.get_surface_count(): node.set_surface_override_material(surface,source.get_active_material(surface))
		parts[name] = node
	source.hide()

func trocar_cabelo(corte: String) -> void:
	## A mesma pessoa de corpo, outro corte (um pedestre que volta à rua como outra pessoa).
	if not source or not parts.has("head"): return
	var cache_key := source.mesh.get_instance_id()
	var cached: Dictionary = mesh_cache[cache_key]
	var hair := _hair(cached,cache_key,corte)
	triangles.assign(cached.triangles)
	if not hair.is_empty(): triangles.append(hair.group)
	var node: MeshInstance3D = parts.head
	var material := node.get_surface_override_material(0)
	node.mesh = hair.mesh if not hair.is_empty() else cached.meshes.head
	for surface in node.mesh.get_surface_count(): node.set_surface_override_material(surface,material)

func _hair(cached: Dictionary,body_key: int,corte: String) -> Dictionary:
	## Uma cabeça por corte, dividida por todos os que o usam: {mesh, group}. O grupo entra em triangles
	## para o cabelo ir junto com a cabeça arrancada e com o corte ao meio (_bake).
	var key := "%d/%s" % [body_key,corte]
	if not hair_cache.has(key):
		var made := {}
		var slot := -1
		for i in bone_map.size():
			if skeleton.get_bone_name(bone_map[i]) == "mixamorig_Head": slot = i
		var body: Dictionary = cached.triangles[0]
		if slot >= 0 and cached.triangles.size() == 1:
			var joined := Cabelo.somar(body.arrays,body.unique.head,body.groups.head,corte,slot)
			if not joined.is_empty():
				var groups := {}
				var unique := {}
				for name in REGIONS:
					groups[name] = joined.indices if name == "head" else PackedInt32Array()
					unique[name] = PackedInt32Array(range(joined.arrays[Mesh.ARRAY_VERTEX].size())) if name == "head" else PackedInt32Array()
				made = {"mesh":joined.mesh,"group":{"arrays":joined.arrays,"groups":groups,"unique":unique}}
		hair_cache[key] = made
	return hair_cache[key]

func _region(bone: String) -> String:
	bone = bone.to_lower()
	if "head" in bone: return "head"
	if bone == "mixamorig_hips" or bone == "mixamorig_spine": return "hips"
	var side := "l" if "left" in bone else "r"
	if "arm" in bone or "hand" in bone: return "arm_" + side
	if "leg" in bone or "foot" in bone or "toe" in bone: return "leg_" + side
	return "torso"

func _cut_overrides(slots: Array,bones: PackedInt32Array,weights: PackedFloat32Array,extra: PackedFloat32Array,rest: PackedFloat32Array,influences: int) -> Dictionary:
	# O peso que deforma o sovaco (o vinco de tools/blender/heroi_mixamo.py) deixa parte da manga com
	# pouco braço, e o corte largaria um pedaço dela no tronco. O modelo guarda no 3º UV (1 + peso)
	# quanto cada vértice conta como braço na hora de dividir. Aqui saem só os vértices em que isso
	# difere dos ossos: {vértice: {região: peso}}. Modelo sem o valor gravado: nenhum.
	var out := {}
	for vertex in int(rest.size()/3):
		var stored := extra[vertex*2+1]
		if stored < .999: continue
		var arm := clampf(stored-1.0,0.0,1.0)
		var mine := {}
		var now := 0.0
		var others := 0.0
		for influence in influences:
			var offset := vertex*influences+influence
			if weights[offset] <= .001: continue
			var region: String = slots[bones[offset]]
			mine[region] = mine.get(region,0.0)+weights[offset]
			if region.begins_with("arm"): now += weights[offset]
			else: others += weights[offset]
		if absf(arm-now) < .01: continue
		var cut := {"arm_l" if rest[vertex*3] > 0.0 else "arm_r": arm}
		for region in mine:
			if not region.begins_with("arm"): cut[region] = mine[region]*(1.0-arm)/others
		if others <= 0.0: cut["torso"] = 1.0-arm
		out[vertex] = cut
	return out

func _partition() -> Dictionary:
	var meshes: Dictionary = {}
	var groups: Array[Dictionary] = []
	for name in REGIONS: meshes[name] = ArrayMesh.new()
	# a região de cada osso da pele, uma vez só (o nome seria consultado a cada peso de cada canto)
	var slots := bone_map.map(func(bone): return _region(skeleton.get_bone_name(bone)))
	var to_skeleton := skeleton.global_transform.affine_inverse() * source.global_transform
	for surface in source.mesh.get_surface_count():
		var arrays := source.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var rest := PackedFloat32Array()
		rest.resize(vertices.size()*3)
		# O hero.glb no esqueleto Mixamo (tools/blender/heroi_mixamo.py) traz a posição de repouso
		# ANTIGA no UV2 (x, y) e no 3º UV, que o Godot põe no CUSTOM0 (z): as medidas da gola e do
		# número no shader são desse espaço. Sem esses canais, vale a posição da própria malha.
		var uv2 = arrays[Mesh.ARRAY_TEX_UV2]
		var extra = arrays[Mesh.ARRAY_CUSTOM0]
		var gravado := uv2 is PackedVector2Array and extra is PackedFloat32Array and (extra as PackedFloat32Array).size() == vertices.size()*2
		for i in vertices.size():
			var at := Vector3((uv2 as PackedVector2Array)[i].x,(uv2 as PackedVector2Array)[i].y,(extra as PackedFloat32Array)[i*2]) if gravado else to_skeleton*vertices[i]
			rest[i*3] = at.x
			rest[i*3+1] = at.y
			rest[i*3+2] = at.z
		if gravado:
			arrays[Mesh.ARRAY_TEX_UV2] = null
		arrays[Mesh.ARRAY_CUSTOM0] = rest
		if indices.is_empty():
			for i in vertices.size(): indices.append(i)
		var influences := int(bones.size()/vertices.size())
		var grouped: Dictionary = {}
		for name in REGIONS: grouped[name] = PackedInt32Array()
		var cuts := _cut_overrides(slots,bones,weights,extra,rest,influences) if gravado else {}
		for i in range(0,indices.size(),3):
			var scores := {"torso":0.0,"hips":0.0,"head":0.0,"arm_l":0.0,"arm_r":0.0,"leg_l":0.0,"leg_r":0.0}
			for corner in 3:
				var vertex := indices[i+corner]
				if cuts.has(vertex):
					for name in cuts[vertex]: scores[name] += cuts[vertex][name]
					continue
				for influence in influences:
					var offset := vertex*influences+influence
					if weights[offset] <= .001: continue
					scores[slots[bones[offset]]] += weights[offset]
			var region := "torso"
			for name in REGIONS:
				if scores[name] > scores[region]: region = name
			for corner in 3: grouped[region].append(indices[i+corner])
		var unique := {}
		for region in REGIONS:
			var seen := {}
			var ids := PackedInt32Array()
			for vertex in grouped[region]:
				if not seen.has(vertex):
					seen[vertex] = true
					ids.append(vertex)
			unique[region] = ids
		groups.append({"arrays":arrays,"groups":grouped,"unique":unique})
		for name in REGIONS:
			# Keep one surface per original surface so material slots stay identical.
			var data: Array = arrays.duplicate()
			data[Mesh.ARRAY_INDEX] = grouped[name]
			if not grouped[name].is_empty():
				meshes[name].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data,[],{},REST_FORMAT)
	var nonempty := {}
	for name in REGIONS:
		if meshes[name].get_surface_count() > 0: nonempty[name] = meshes[name]
	return {"meshes":nonempty,"triangles":groups}

func reset() -> void:
	removed.clear()
	for node in parts.values(): node.show()
	for node in wounds: node.queue_free()
	wounds.clear()

func _bake(regions: Array) -> Dictionary:
	# World-space triangles of the given regions in the skeleton's current pose.
	skeleton.force_update_all_bone_transforms()
	var matrices: Array[Transform3D] = []
	for slot in bone_map.size():
		matrices.append(skeleton.global_transform*skeleton.get_bone_global_pose(bone_map[slot])*source.skin.get_bind_pose(slot))
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var rests := PackedFloat32Array()
	for group in triangles:
		var arrays: Array = group.arrays
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var original_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var original_uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var original_rests: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var influences := bones.size()/vertices.size()
		# Each vertex is skinned once, however many triangle corners share it (about six do): this
		# runs in the frame of the kill.
		var skinned := PackedVector3Array()
		skinned.resize(vertices.size())
		var turned := PackedVector3Array()
		turned.resize(vertices.size())
		for region in regions:
			# Regions partition triangles; shared boundary vertices are cheap compared with repeated corners.
			for id in group.unique[region]:
				var position := Vector3.ZERO
				var normal := Vector3.ZERO
				for influence in influences:
					var offset: int = id*influences+influence
					var weight := weights[offset]
					if weight <= 0: continue
					var matrix := matrices[bones[offset]]
					position += (matrix*vertices[id])*weight
					normal += (matrix.basis*original_normals[id])*weight
				skinned[id] = position
				turned[id] = normal.normalized()
			for id in group.groups[region]:
				positions.append(skinned[id])
				normals.append(turned[id])
				uvs.append(original_uvs[id])
				for axis in 3: rests.append(original_rests[id*3+axis])
	return {"positions":positions,"normals":normals,"uvs":uvs,"rests":rests}

func detach(region: String) -> Array[MeshInstance3D]:
	var fragments: Array[MeshInstance3D] = []
	if not parts.has(region) or removed.has(region): return fragments
	var baked := _bake([region])
	var positions: PackedVector3Array = baked.positions
	var center := Vector3.ZERO
	for p in positions: center += p
	center /= maxi(1,positions.size())
	var chunks: Array[Array] = []
	for i in (4 if region == "head" else 1): chunks.append([])
	for triangle in range(0,positions.size(),3):
		var midpoint := (positions[triangle]+positions[triangle+1]+positions[triangle+2])/3
		var group := int(midpoint.x >= center.x)*2+int(midpoint.z >= center.z) if region == "head" else 0
		for corner in 3: chunks[group].append(triangle+corner)
	for chunk in chunks:
		if not chunk.is_empty(): fragments.append(_rigid(baked,chunk,"Detached_"+region))
	parts[region].hide()
	removed[region] = true
	_wound(region)
	return fragments

func cut_in_half() -> Dictionary:
	## Waist cut: what is left above the hips becomes one rigid, textured piece (with a cap over
	## the cut), the hips and legs stay skinned and keep animating. Returns {upper, stump}: the
	## piece and the wound socket that follows the legs.
	var regions := UPPER.filter(func(name): return parts.has(name) and not removed.has(name))
	if regions.is_empty() or removed.has("half"): return {}
	var baked := _bake(regions)
	var all := range(baked.positions.size())
	var upper := _rigid(baked,all,"Detached_upper")
	var waist := skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Spine1")).origin
	var cap := _cap(.16)
	cap.position = waist-upper.position
	cap.name = "Cut"
	upper.add_child(cap)
	for name in regions:
		parts[name].hide()
		removed[name] = true
	removed["half"] = true
	_wound("half")
	return {"upper":upper,"stump":wounds[-1]}

func _rigid(baked: Dictionary,ids: Array,name: String) -> MeshInstance3D:
	## A frozen copy of some baked triangles, centred on its own pivot so it can tumble.
	var positions: PackedVector3Array = baked.positions
	var pivot := Vector3.ZERO
	for id in ids: pivot += positions[id]
	pivot /= maxi(1,ids.size())
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var rest := PackedFloat32Array()
	for id in ids:
		v.append(positions[id]-pivot); n.append(baked.normals[id]); uv.append(baked.uvs[id])
		for axis in 3: rest.append(baked.rests[id*3+axis])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_CUSTOM0] = rest
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},REST_FORMAT)
	mesh.surface_set_material(0,source.get_active_material(0))
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = pivot
	node.name = name
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

func _wound(region: String) -> void:
	var bone := {"head":"mixamorig_Head","arm_l":"mixamorig_LeftArm","arm_r":"mixamorig_RightArm","leg_l":"mixamorig_LeftUpLeg","leg_r":"mixamorig_RightUpLeg","half":"mixamorig_Spine1"}.get(region,"") as String
	if bone.is_empty(): return
	var socket := BoneAttachment3D.new()
	socket.bone_name = bone
	skeleton.add_child(socket)
	socket.add_child(_cap(.16 if region == "half" else (.085 if region.begins_with("arm") else .11)))
	wounds.append(socket)

func _cap(radius: float) -> MeshInstance3D:
	## Low-poly red cap over a cut; the waist one is a flattened disc.
	var mesh := SphereMesh.new()
	mesh.radial_segments = 8
	mesh.rings = 4
	mesh.radius = radius
	mesh.height = radius*(.7 if radius > .15 else 1.3)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("7b2031")
	var cap := MeshInstance3D.new()
	cap.mesh = mesh
	cap.material_override = material
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return cap
