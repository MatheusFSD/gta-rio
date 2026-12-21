extends RefCounted
## O chão dos lotes: uma imagem de 1 m por texel com a classe do solo (0 = o terreno como está), pintada por linhas
## (varredura) e lida pelo shader do terreno (shaders/superficie_v3.gdshader). Não muda o relevo nem cria malha.
const Geo = preload("res://scripts/city/planning/geo.gd")

static func pintar(ctx: Dictionary, camadas: Array) -> Image:
	var img := Image.create(int(ctx.size.x), int(ctx.size.y), false, Image.FORMAT_R8)
	for c in camadas: _poligono(img, c[0], Color(float(c[1]) / 255.0, 0, 0))
	return img

static func _poligono(img: Image, p: PackedVector2Array, cor: Color) -> void:
	if p.size() < 3: return
	var box := Geo.caixa(p)
	var m := p.size()
	for y in range(maxi(0, floori(box.position.y)), mini(img.get_height(), ceili(box.end.y))):
		var yc := y + .5
		var xs := PackedFloat32Array()
		for i in m:
			var a := p[i]
			var b := p[(i + 1) % m]
			if (a.y <= yc) != (b.y <= yc): xs.append(a.x + (yc - a.y) / (b.y - a.y) * (b.x - a.x))
		xs.sort()
		for i in range(0, xs.size() - 1, 2):
			var x0 := maxi(0, ceili(xs[i] - .5))
			var x1 := mini(img.get_width() - 1, floori(xs[i + 1] - .5))
			if x1 >= x0: img.fill_rect(Rect2i(x0, y, x1 - x0 + 1, 1), cor)
