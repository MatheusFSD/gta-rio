extends SceneTree
## godot --headless --path . --script res://tests/plan_favela.gd  -> .qa/plano_favela.png
## A planta da cidade vista de cima (4 px por metro): ruas, canal, becos, sólidos, carros e moradores.
## Serve para conferir o traçado da favela sem abrir o jogo.
const Layout = preload("res://scripts/city/city_layout.gd")
const PX := 4.0
var img: Image
var origin: Vector2

func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var layout := Layout.build()
	print("layout em %d ms" % (Time.get_ticks_msec() - t0))
	var b: Array = layout.bounds
	origin = Vector2(b[0], b[1])
	img = Image.create(int(b[2] * PX), int(b[3] * PX), false, Image.FORMAT_RGB8)
	img.fill(Color("3b3e42"))
	var f: Dictionary = layout.favela
	for z: Rect2 in f.zone: _rect(z, Color("7d6549"))
	_rect(f.campinho, Color("a8875e"))
	for r in f.ruas: _line(r.pts, r.w * .5, Color("55534f") if r.kind == "asfalto" else Color("9a7a55"))
	_line(f.calcada.pts, f.calcada.w * .5, Color("8f8b82"))
	_line(f.canal.pts, f.canal.r, Color("2f3a30"))
	_line(f.valao.pts, f.valao.r, Color("2f3a30"))
	for beco in f.becos: _line(beco.pts, beco.w * .5, Color("6a5440"))
	var colors := {"house": Color("c9714e"), "barraco": Color("d9b98a"), "vala": Color("4a7a8c"), "lamp": Color("ffff66"), "building": Color("8d9aa3"), "muro": Color("777777")}
	for s in layout.solids:
		_rect(Rect2(s.r[0], s.r[1], s.r[2], s.r[3]), colors.get(String(s.type), Color("bbbbbb")))
	for c in layout.cars:
		var p := Vector2(c.p[0], c.p[1])
		var d := Vector2.from_angle(float(c.angle))
		_line(PackedVector2Array([p - d * 2.2, p + d * 2.2]), .9, Color("41d1ff"))
	for c in layout.civilians:
		for q in c.route: _dot(Vector2(q[0], q[1]), .35, Color("ffffff"))
	print("favela: %d casas, %d becos, %d moradores no total, %d carros no total, %d sólidos" % [f.lots, f.becos.size(), layout.civilians.size(), layout.cars.size(), layout.solids.size()])
	# Sobras: chão sem caminho nem casa a menos de 0,4 m (em magenta), para ver onde o encaixe falhou.
	var spare := 0
	var total := 0
	var bodies: Array = layout.solids.filter(func(s): return s.type in ["house", "barraco", "muro", "bica", "poste"]).map(func(s): return Rect2(s.r[0], s.r[1], s.r[2], s.r[3]).grow(.4))
	var paths: Array = f.ruas + f.becos + [f.canal, f.calcada, f.valao, f.borda]
	for z: Rect2 in f.zone:
		var y := z.position.y + .25
		while y < z.end.y:
			var x := z.position.x + .25
			while x < z.end.x:
				var p := Vector2(x, y)
				total += 1
				if not f.campinho.has_point(p) and not bodies.any(func(r: Rect2): return r.has_point(p)) and not _on_path(p, paths):
					spare += 1
					_dot(p, .2, Color("ff00ff"))
				x += .5
			y += .5
	print("sobra livre: %.0f%% da zona" % (100.0 * spare / total))
	var crop := Rect2i(0, 0, img.get_width(), int((f.zone[0] as Rect2).size.y * PX) + 60)
	img.get_region(crop).save_png("res://.qa/plano_favela.png")
	quit()

func _px(p: Vector2) -> Vector2:
	return (p - origin) * PX

func _rect(r: Rect2, c: Color) -> void:
	var a := _px(r.position)
	var b := _px(r.end)
	var box := Rect2i(Vector2i(a.floor()), Vector2i((b - a).ceil()).max(Vector2i.ONE)).intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	if box.size.x > 0 and box.size.y > 0: img.fill_rect(box, c)

func _dot(p: Vector2, r: float, c: Color) -> void:
	_rect(Rect2(p - Vector2.ONE * r, Vector2.ONE * r * 2), c)

func _line(pts: PackedVector2Array, half: float, c: Color) -> void:
	for i in pts.size() - 1:
		var n := ceili(pts[i].distance_to(pts[i + 1]) / .25)
		for k in n + 1: _dot(pts[i].lerp(pts[i + 1], float(k) / n), half * .8, c)

func _on_path(p: Vector2, paths: Array) -> bool:
	for f in paths:
		var pts: PackedVector2Array = f.pts
		for i in pts.size() - 1:
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])) < float(f.r) + .4: return true
	return false
