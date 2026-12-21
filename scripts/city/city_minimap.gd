extends Control
## Radar no canto: o mapa em volta do protagonista (terra, água, serra, lagoa, vias principais), norte para cima,
## ele no meio. O desenho vem de layout.minimap (mapa_v3.gd) numa malha feita uma vez só, com cores por vértice e
## desenhada com a transformação do próprio canvas: nada de ponto a ponto por quadro. No modo deus ele segue a câmera
## solta (foco_livre) e abre junto com a altura (alcance_livre).
const RANGE := 45.0   # metros do centro à borda, se o layout não disser outro (layout.minimap.range)
var sim
var outline := Color(0, 0, 0, .75)
var range_m := RANGE
var mapa_mesh: ArrayMesh
var foco_livre := Vector2.INF
var alcance_livre := 0.0

func _process(_dt: float) -> void:
	queue_redraw()

func _to_map(p: Vector2, centre: Vector2) -> Vector2:
	return size * .5 + (p - centre) / range_m * size.x * .5

func _draw() -> void:
	if sim == null: return
	var centre: Vector2 = foco_livre if foco_livre.is_finite() else sim.player.p
	draw_rect(Rect2(Vector2.ZERO, size), Color("2b2f33e6"))
	draw_set_transform(Vector2.ZERO)
	var clip := Rect2(Vector2.ZERO, size)
	if sim.layout.has("minimap"): _draw_mapa(centre)
	# Os carros viram pontos (na escala do mapa o retângulo some).
	for car in sim.cars:
		var q := _to_map(car.c, centre)
		if clip.has_point(q): draw_circle(q, 3.0, Color("41d1ff") if car.driven else Color("e9e4d6"))
	for c in sim.civilians:
		if not c.alive: continue
		var q := _to_map(c.p, centre)
		if clip.has_point(q): draw_circle(q, 2.0, Color("e9e4d6") if c.state == "calm" else Color("f1c40f"))
	for e in sim.enemies:
		if not e.alive: continue
		var q := _to_map(e.p, centre)
		if clip.has_point(q): draw_circle(q, 3.2, Color("ff3b3b") if e.alerted else Color("c0392b"))
	# Ele: uma seta na direção para onde olha.
	var mid := _to_map(sim.player.p, centre)
	var f := Vector2.from_angle(sim.player.angle)
	var s := f.orthogonal()
	draw_colored_polygon(PackedVector2Array([mid + f * 8, mid - f * 5 + s * 5, mid - f * 5 - s * 5]), Color("41d1ff"))
	draw_rect(Rect2(Vector2.ZERO, size), outline, false, 2.0)

func _draw_mapa(centre: Vector2) -> void:
	var mini: Dictionary = sim.layout.minimap
	range_m = maxf(float(mini.range), alcance_livre)
	if not clip_contents: clip_contents = true
	if mapa_mesh == null: mapa_mesh = _mesh_mapa(mini)
	var scale := size.x * .5 / range_m
	draw_rect(Rect2(Vector2.ZERO, size), Color(String(mini.agua)))
	draw_set_transform(size * .5 - centre * scale, 0.0, Vector2(scale, scale))
	draw_mesh(mapa_mesh, null)
	draw_set_transform(Vector2.ZERO)

func _mesh_mapa(mini: Dictionary) -> ArrayMesh:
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
