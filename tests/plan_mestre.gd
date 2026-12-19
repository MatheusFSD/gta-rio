extends SceneTree
## godot --path . --script res://tests/plan_mestre.gd  (com janela) -> .qa/plano_mestre.png
## A planta-mestra da ilha (scripts/city/city_plan.gd) vista de cima, 1 px = 2 m, com nomes e legenda.
const Plan = preload("res://scripts/city/city_plan.gd")
const S := .5
var view: SubViewport
var frames := 0

class Canvas extends Node2D:
	var font: Font

	func _draw() -> void:
		font = ThemeDB.fallback_font
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(S, S))
		draw_rect(Rect2(Vector2.ZERO, Plan.SIZE), Color("3e6f86"))
		var ilha := Plan.smooth(Plan.ILHA, true)
		for c in Plan.CONTINENTE: _fill(Plan.smooth(c, true, 12.0), Color("2f5a2c"))
		for praia in Plan.PRAIAS: draw_polyline(Plan.smooth(praia), Color("ead9a0"), 46.0, true)
		_fill(ilha, Color("8fae62"))
		for b in Plan.BAIRROS:
			for part in Plan.bairro_na_ilha(b, ilha): _fill(part, Color(String(b.cor)))
		# A malha de verdade (a mesma que vira rua e quadra no 3D): asfalto escuro por baixo dos pedaços de
		# bairro (a rua de contorno sai meia largura para fora do pedaço) e as quadras na cor do bairro por cima.
		var cor_bairro := {}
		for b in Plan.BAIRROS: cor_bairro[b.id] = Color(String(b.cor))
		var t0 := Time.get_ticks_msec()
		var malha := Plan.malha(ilha)
		print("malha: %d ms, %d ruas, %d quadras" % [Time.get_ticks_msec() - t0, malha.ruas.size(), malha.quadras.size()])
		for q in Plan.quadras_base(ilha):
			for dark in Geometry2D.offset_polygon(q.pts, float(q.rua) * .5): _fill(dark, Color("3b3e42"))
		for q in malha.quadras: _fill(q.pts, (cor_bairro[q.id] as Color).lightened(.1))
		draw_line(Vector2(Plan.PISTA[0][0], Plan.PISTA[0][1]), Vector2(Plan.PISTA[1][0], Plan.PISTA[1][1]), Color("3b3e42"), 30.0)
		_fill(Plan.smooth(Plan.SERRA, true), Color("35622f"))
		for m in Plan.MORROS: _fill(Plan.smooth(m.pts, true), Color("4a7a3c"))
		var fav: Dictionary = Plan.BAIRROS.filter(func(b): return b.id == "favela_morro")[0]
		_fill(Plan.poly(fav.pts), Color(String(fav.cor)))
		_fill(Plan.smooth(Plan.LAGOA, true), Color("4d86a0"))
		draw_polyline(ilha + PackedVector2Array([ilha[0]]), Color("2a4a5a"), 4.0, true)
		# Vias: contorno escuro e miolo da cor do tipo.
		var cores := {"expressa": "f2c94c", "arterial": "f4f1e8", "estrada": "e0a070", "terra": "9a7a55", "tunel": "f4f1e8", "ponte": "f2c94c"}
		for pass_n in 2:
			for v in Plan.VIAS:
				var pts := Plan.smooth(v.pts)
				var w: float = Plan.LARGURA[v.tipo]
				if v.tipo == "tunel":
					if pass_n == 1: _dashed(pts, Color("f4f1e8"), w, 26.0)
				elif pass_n == 0: draw_polyline(pts, Color("2b2b2b"), w + 8.0, true)
				else: draw_polyline(pts, Color(String(cores[v.tipo])), w, true)
		var trem := Plan.smooth(Plan.TREM)
		draw_polyline(trem, Color("1c1c1c"), 14.0, true)
		_dashed(trem, Color("e8e8e8"), 6.0, 18.0)
		for e in Plan.ESTACOES: draw_rect(Rect2(Vector2(e.p[0], e.p[1]) - Vector2(22, 12), Vector2(44, 24)), Color("c0392b"))
		for p in Plan.VIADUTOS: draw_circle(Vector2(p[0], p[1]), 15.0, Color("5b3fd0"))
		for p in Plan.CANCELAS: draw_circle(Vector2(p[0], p[1]), 15.0, Color("e67e22"))
		for m in Plan.MARCOS:
			var p := Vector2(m.p[0], m.p[1])
			draw_circle(p, 13.0, Color("111111"))
			draw_circle(p, 8.0, Color("ffffff"))
			_text(p + Vector2(18, 10), String(m.nome), 22, Color("ffffff"))
		for b in Plan.BAIRROS: _text(Vector2(b.label[0], b.label[1]), String(b.nome), 34, Color("fff6c8"), true)
		_text(Vector2(1330, 1120), "SERRA / MATA FECHADA", 34, Color("d6f0c0"), true)
		_text(Vector2(1855, 1480), "LAGOA", 24, Color("ffffff"), true)
		_text(Vector2(2710, 1300), "PAO DE ACUCAR", 20, Color("ffffff"), true)
		_text(Vector2(2440, 545), "CENTRAL", 22, Color("ffffff"), true)
		_text(Vector2(2962, 250), "NITEROI", 22, Color("d6f0c0"), true)
		_text(Vector2(1500, 80), "BAIA", 40, Color("a8d0e0"), true)
		_text(Vector2(1500, 1930), "OCEANO", 40, Color("a8d0e0"), true)
		for v in Plan.VIAS:
			if String(v.nome) == "": continue
			var pts := Plan.smooth(v.pts)
			_text(pts[pts.size() / 2] + Vector2(0, -22), String(v.nome), 20, Color("ffffff"), true)
		_legenda()

	func _fill(pts: PackedVector2Array, color: Color) -> void:
		if pts.size() >= 3 and not Geometry2D.triangulate_polygon(pts).is_empty(): draw_colored_polygon(pts, color)

	func _dashed(pts: PackedVector2Array, color: Color, w: float, dash: float) -> void:
		var acc := 0.0
		for i in pts.size() - 1:
			if int(acc / dash) % 2 == 0: draw_line(pts[i], pts[i + 1], color, w, true)
			acc += pts[i].distance_to(pts[i + 1])

	## Linhas da malha do bairro: ângulo em graus, quadra de (comprimento, fundo) metros.
	func _grade(part: PackedVector2Array, g: Array) -> void:
		var box := Rect2(part[0], Vector2.ZERO)
		for p in part: box = box.expand(p)
		var c := box.get_center()
		var r := box.size.length() * .5
		var ang := deg_to_rad(float(g[0]))
		for axis in 2:
			var dir := Vector2.from_angle(ang + axis * PI * .5)
			var nor := Vector2(-dir.y, dir.x)
			var pitch := float(g[2]) if axis == 0 else float(g[1])
			var k := -ceili(r / pitch)
			while k * pitch < r:
				var a := c + nor * k * pitch - dir * r
				for seg in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a, a + dir * r * 2.0]), part):
					draw_polyline(seg, Color(1, 1, 1, .5), 3.0)
				k += 1

	func _text(at: Vector2, text: String, size: int, color: Color, centred := false) -> void:
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var p := at - Vector2(w * .5, 0) if centred else at
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 8, Color(0, 0, 0, .85))
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

	func _legenda() -> void:
		var o := Vector2(2180, 1790)
		draw_rect(Rect2(o, Vector2(790, 190)), Color(0, 0, 0, .55))
		var itens := [["f2c94c", "VIA EXPRESSA / PONTE"], ["f4f1e8", "ARTERIAL (TRACEJADA: TUNEL)"], ["e0a070", "ESTRADA DE SERRA / COSTAO"], ["9a7a55", "ESTRADA DE TERRA"],
			["1c1c1c", "TREM (VERMELHO: ESTACAO)"], ["5b3fd0", "VIADUTO SOBRE O TREM"], ["e67e22", "PASSAGEM DE NIVEL"]]
		for i in itens.size():
			var p := o + Vector2(20 + (i % 2) * 400, 34 + (i / 2) * 36)
			draw_rect(Rect2(p + Vector2(0, -16), Vector2(34, 16)), Color(String(itens[i][0])))
			_text(p + Vector2(44, 0), String(itens[i][1]), 20, Color("ffffff"))
		var bar := o + Vector2(420, 150)
		draw_rect(Rect2(bar, Vector2(300, 8)), Color("ffffff"))
		_text(bar + Vector2(0, 30), "300 M", 20, Color("ffffff"))
		_text(Vector2(60, 110), "N", 44, Color("ffffff"))
		draw_line(Vector2(74, 190), Vector2(74, 120), Color("ffffff"), 6.0)

func _initialize() -> void:
	view = SubViewport.new()
	view.size = Vector2i(Plan.SIZE * S)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.add_child(Canvas.new())
	root.add_child(view)

func _process(_dt: float) -> bool:
	frames += 1
	if frames < 5: return false
	view.get_texture().get_image().save_png("res://.qa/plano_mestre.png")
	print("planta salva em .qa/plano_mestre.png")
	return true
