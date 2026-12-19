extends Control
## Radar in the corner: the blocks and buildings around the protagonist, north up, him in the middle.
const RANGE := 45.0   # metres from the centre to the edge
var sim
var outline := Color(0, 0, 0, .75)
const CELL := 32.0
var range_m := RANGE   # a ilha pede um raio maior (layout.minimap.range)
var ilha_mesh: ArrayMesh
var cells := {}   # pedaço de 32 m -> [[Rect2, Color]]: o minimapa só olha os pedaços em volta

func _process(_dt: float) -> void:
	queue_redraw()

func _to_map(p: Vector2, centre: Vector2) -> Vector2:
	return size * .5 + (p - centre) / range_m * size.x * .5

func _draw() -> void:
	if sim == null: return
	var centre: Vector2 = sim.player.p
	draw_rect(Rect2(Vector2.ZERO, size), Color("2b2f33e6"))
	draw_set_transform(Vector2.ZERO)
	var clip := Rect2(Vector2.ZERO, size)
	if sim.layout.has("minimap"): _draw_ilha(centre)
	else: _draw_quarteirao(centre, clip)
	for car in sim.cars:
		var h: Vector2 = car.half
		var corners := PackedVector2Array()
		for k in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			corners.append(_to_map(car.c + car.right * h.x * k.x + car.fwd * h.y * k.y, centre))
		if not clip.has_point(corners[0]): continue
		if sim.layout.has("minimap"): draw_circle(_to_map(car.c, centre), 3.0, Color("41d1ff") if car.driven else Color("e9e4d6"))   # na escala da ilha o carro some: vira ponto
		else: draw_colored_polygon(corners, Color("41d1ff") if car.driven else Color("6f7a82"))
	for c in sim.civilians:
		if not c.alive: continue
		var q := _to_map(c.p, centre)
		if clip.has_point(q): draw_circle(q, 2.0, Color("e9e4d6") if c.state == "calm" else Color("f1c40f"))
	for e in sim.enemies:
		if not e.alive: continue
		var q := _to_map(e.p, centre)
		if clip.has_point(q): draw_circle(q, 3.2, Color("ff3b3b") if e.alerted else Color("c0392b"))
	# Him: an arrow along his facing.
	var mid := size * .5
	var f := Vector2.from_angle(sim.player.angle)
	var s := f.orthogonal()
	draw_colored_polygon(PackedVector2Array([mid + f * 8, mid - f * 5 + s * 5, mid - f * 5 - s * 5]), Color("41d1ff"))
	draw_rect(Rect2(Vector2.ZERO, size), outline, false, 2.0)

## O mapa antigo: distritos em retângulos, a favela e os sólidos por pedaço.
func _draw_quarteirao(centre: Vector2, clip: Rect2) -> void:
	# Os distritos: quadras na cor de cada um, avenidas, a linha do trem, o maciço, a areia.
	for m in sim.layout.get("map", []):
		var a := _to_map(Vector2(m[0], m[1]), centre)
		var b := _to_map(Vector2(float(m[0]) + float(m[2]), float(m[1]) + float(m[3])), centre)
		var box := Rect2(a, b - a).intersection(clip)
		if box.size.x > 0 and box.size.y > 0: draw_rect(box, Color(String(m[4])))
	# A favela: as ruas tortas (asfalto e barro) e o canal.
	var favela: Dictionary = sim.layout.get("favela", {})
	if not favela.is_empty():
		var scale := size.x * .5 / RANGE
		for line in favela.ruas + [favela.canal, favela.valao] + sim.layout.get("lines", []):
			var pts := PackedVector2Array()
			for q: Vector2 in line.pts: pts.append(_to_map(q, centre))
			var tint := Color("5a5a5c") if line.kind == "asfalto" else (Color("8a6c4c") if line.kind == "barro" else Color("3f6f7f"))
			draw_polyline(pts, tint, maxf(float(line.w) * scale, 1.0))
	if cells.is_empty(): _bucket_solids()
	var c0 := Vector2i(((centre - Vector2.ONE * RANGE) / CELL).floor())
	var c1 := Vector2i(((centre + Vector2.ONE * RANGE) / CELL).floor())
	for cx in range(c0.x - 1, c1.x + 2):
		for cy in range(c0.y - 1, c1.y + 2):
			for item in cells.get(Vector2i(cx, cy), []):
				var r: Rect2 = item[0]
				var a := _to_map(r.position, centre)
				var b := _to_map(r.end, centre)
				var box := Rect2(a, b - a).intersection(clip)
				if box.size.x > 0 and box.size.y > 0: draw_rect(box, item[1])

## A ilha: o mínimo para se orientar (terra, água, serra, lagoa, vias principais), numa malha feita uma vez só
## com cores por vértice e desenhada com a transformação do próprio canvas: nada de ponto a ponto por quadro.
func _draw_ilha(centre: Vector2) -> void:
	var mini: Dictionary = sim.layout.minimap
	range_m = float(mini.range)
	if not clip_contents: clip_contents = true
	if ilha_mesh == null: ilha_mesh = _mesh_ilha(mini)
	var scale := size.x * .5 / range_m
	draw_rect(Rect2(Vector2.ZERO, size), Color(String(mini.agua)))
	draw_set_transform(size * .5 - centre * scale, 0.0, Vector2(scale, scale))
	draw_mesh(ilha_mesh, null)
	draw_set_transform(Vector2.ZERO)

func _mesh_ilha(mini: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for item in mini.polys:
		var pts: PackedVector2Array = item[0]
		var idx := Geometry2D.triangulate_polygon(pts)
		st.set_color(Color(String(item[1])))
		for i in idx: st.add_vertex(Vector3(pts[i].x, pts[i].y, 0))
	for item in mini.linhas:
		var pts: PackedVector2Array = item[0]
		var half := float(item[1]) * .5
		st.set_color(Color(String(item[2])))
		for i in pts.size() - 1:
			var t := (pts[i + 1] - pts[i]).normalized()
			var n := Vector2(-t.y, t.x) * half
			for q in [pts[i] - n, pts[i + 1] - n, pts[i + 1] + n, pts[i] - n, pts[i + 1] + n, pts[i] + n]: st.add_vertex(Vector3(q.x, q.y, 0))
	return st.commit()

## Os sólidos que aparecem no minimapa, separados por pedaço (pelo centro de cada um), uma vez só.
func _bucket_solids() -> void:
	var tints := {"building": Color("8d9aa3"), "house": Color("b0603f"), "barraco": Color("8a6e52"), "kiosk": Color("5c656c"), "wreck": Color("5c656c"),
		"trem": Color("cfd2d5"), "morro": Color("2f5a2b")}
	for entry in sim.layout.solids:
		var t := String(entry.type)
		if not tints.has(t): continue
		var r := Rect2(float(entry.r[0]), float(entry.r[1]), float(entry.r[2]), float(entry.r[3]))
		var key := Vector2i((r.get_center() / CELL).floor())
		if not cells.has(key): cells[key] = []
		cells[key].append([r, tints[t]])
