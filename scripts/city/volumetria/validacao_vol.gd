extends RefCounted
## Validação geométrica da volumetria, por contas diferentes das que a geraram (distância ao eixo em vez de recorte,
## amostras densas do terreno): se o gerador errar uma restrição, aqui aparece. Relatório em .qa/validacao_vol.txt.
const Geo = preload("res://scripts/city/planning/geo.gd")
const G = preload("res://scripts/city/volumetria/geom.gd")
const Perfis = preload("res://scripts/city/volumetria/perfis.gd")
const ARQUIVO := "res://.qa/validacao_vol.txt"
const FAIXA_H := {"centro": Vector2(6, 64), "copacabana": Vector2(7, 50), "ipanema": Vector2(7, 50), "botafogo": Vector2(4, 48), "urca": Vector2(4, 30),
	"zona_norte": Vector2(2.4, 26), "suburbio": Vector2(2.4, 26), "periferia": Vector2(2.4, 22), "porto": Vector2(1.8, 18), "industrial": Vector2(1.8, 27), "barra": Vector2(2.9, 48),
	"rural": Vector2(2.4, 11), "vila": Vector2(2.4, 18), "favela": Vector2(2.3, 13.5)}

static func _dist_seg(p: PackedVector2Array, a: Vector2, b: Vector2) -> float:
	var best := INF
	var m := p.size()
	for i in m:
		var q := Geometry2D.get_closest_points_between_segments(p[i], p[(i + 1) % m], a, b)
		best = minf(best, q[0].distance_to(q[1]))
	return 0.0 if Geometry2D.is_point_in_polygon((a + b) * .5, p) else best

## As vielas: enchente a partir dos becos e ruas no chão livre das favelas (células de 0,5 m, corpo de 0,3 m de raio). Uma
## casa está presa se nenhum ponto a 0,45 m da parede dela é alcançado.
static func _vielas(g) -> Dictionary:
	const C := .5
	var presas := 0
	var casas := 0
	var livres := 0
	var ligados := 0
	for t in g.ctx.territorios:
		if Perfis.de(t.id) != "favela": continue
		for poly: PackedVector2Array in t.polys:
			var box := Geo.caixa(poly).grow(12.0)
			var w := ceili(box.size.x / C)
			var h := ceili(box.size.y / C)
			var img := Image.create(w, h, false, Image.FORMAT_R8)   # 0 livre, 1 casa, 2 rua
			var Solo = load("res://scripts/city/volumetria/solo.gd")
			var esc := func(p: PackedVector2Array) -> PackedVector2Array:
				var o := PackedVector2Array()
				for q in p: o.append((q - box.position) / C)
				return o
			Solo._poligono(img, esc.call(poly), Color(3 / 255.0, 0, 0))
			for v in g.ctx.vias:
				if not v.tunel.is_empty() or not Geo.caixa(v.pts).grow(10.0).intersects(box): continue
				for q in Geometry2D.offset_polyline(v.pts, float(v.ext)): Solo._poligono(img, esc.call(q), Color(2 / 255.0, 0, 0))
			var ids: Array = []
			for e in g.edifs:
				if not box.has_point(Vector2(e.pos.x, e.pos.z)): continue
				if Perfis.de(e.bairro) == "favela": ids.append(e)
				for q in Geometry2D.offset_polygon(e.pegada, .3): Solo._poligono(img, esc.call(q), Color(1 / 255.0, 0, 0))
			var D := img.get_data()
			var visto := PackedByteArray()
			visto.resize(D.size())
			var fila := PackedInt32Array()
			for k in D.size():
				if D[k] == 2:
					visto[k] = 1
					fila.append(k)
				elif D[k] == 3: livres += 1
			var i := 0
			while i < fila.size():
				var k := fila[i]
				i += 1
				for dd in [1, -1, w, -w]:
					var q: int = k + dd
					if q < 0 or q >= D.size() or visto[q] or D[q] == 1 or D[q] == 0: continue
					visto[q] = 1
					fila.append(q)
			for k in D.size(): ligados += int(D[k] == 3 and visto[k] == 1)
			for e in ids:
				casas += 1
				var ok := false
				for q in Geometry2D.offset_polygon(e.pegada, .8):
					for p in esc.call(Geo.reamostrar(q + PackedVector2Array([q[0]]), .4)):
						var x := int(p.x)
						var y := int(p.y)
						if x >= 0 and y >= 0 and x < w and y < h and visto[y * w + x]: ok = true
				presas += int(not ok)
	return {"presas": presas, "casas": casas, "ligado": float(ligados) / maxf(livres, 1.0)}

static func conferir(g, malha) -> Dictionary:
	var ctx: Dictionary = g.ctx
	var linhas := PackedStringArray()
	var falhas := 0
	var ruins := {}
	var pior := {}
	var marca := func(nome: String, e: Dictionary, valor: float) -> void:
		if not ruins.has(nome): ruins[nome] = []
		ruins[nome].append("%d (%s, %s) em (%.0f, %.0f): %.2f" % [e.id, e.tip, e.bairro, e.pos.x, e.pos.z, valor])
	# Segmentos das vias (fora de túnel) numa grade de 32 m.
	var grade := {}
	for vi in ctx.vias.size():
		var v: Dictionary = ctx.vias[vi]
		var s := 0.0
		for i in (v.pts as PackedVector2Array).size() - 1:
			var a: Vector2 = v.pts[i]
			var b: Vector2 = v.pts[i + 1]
			var n := maxi(1, ceili(a.distance_to(b) / 20.0))
			for k in n:
				var p := a.lerp(b, float(k) / n)
				var q := a.lerp(b, float(k + 1) / n)
				var sm := s + a.distance_to(b) * (k + .5) / n
				var tunel := false
				for t: Vector2 in v.tunel: tunel = tunel or (sm > t.x and sm < t.y)
				if tunel: continue
				var c := Rect2(p, Vector2.ZERO).expand(q).grow(float(v.ext) + 1.0)
				for y in range(floori(c.position.y / 32), floori(c.end.y / 32) + 1):
					for x in range(floori(c.position.x / 32), floori(c.end.x / 32) + 1):
						if not grade.has(Vector2i(x, y)): grade[Vector2i(x, y)] = []
						grade[Vector2i(x, y)].append([p, q, float(v.ext)])
			s += a.distance_to(b)
	var min_via := INF
	var bairros := {}
	for e in g.edifs:
		var p: PackedVector2Array = e.pegada
		var box := Geo.caixa(p)
		var vis := {}
		for y in range(floori(box.position.y / 32), floori(box.end.y / 32) + 1):
			for x in range(floori(box.position.x / 32), floori(box.end.x / 32) + 1):
				for sg in grade.get(Vector2i(x, y), []):
					var ck: Vector2 = sg[0]
					if vis.has(ck): continue
					vis[ck] = true
					var f := _dist_seg(p, sg[0], sg[1]) - float(sg[2])
					min_via = minf(min_via, f)
					if f < -.02: marca.call("rua ou calçada invadida", e, f)
		for J in ctx.juncoes:
			if (J.p as Vector2).distance_to(box.get_center()) < 60.0 + box.size.length() and G.area_comum(p, J.poly) > .05: marca.call("cruzamento invadido", e, G.area_comum(p, J.poly))
		var dt := INF
		for i in (ctx.trem as PackedVector2Array).size() - 1:
			if (ctx.trem[i] as Vector2).distance_to(box.get_center()) < 90.0 + box.size.length(): dt = minf(dt, _dist_seg(p, ctx.trem[i], ctx.trem[i + 1]))
		if dt < 5.4 and not e.especial: marca.call("trilho invadido", e, dt)
		for j in g.vizinhas(box):
			if j < int(e.id) and G.area_comum(p, g.edifs[j].pegada) > .06: marca.call("sobreposição", e, G.area_comum(p, g.edifs[j].pegada))
		if G.fora(p, g.lotes[e.lote].poly) > .15: marca.call("fora do lote", e, G.fora(p, g.lotes[e.lote].poly))
		for v in e.vols:
			if G.fora(v.p, p) > .4: marca.call("volume fora da pegada", e, G.fora(v.p, p))
		if G.area_comum(p, ctx.lagoa) > .05: marca.call("lagoa invadida", e, G.area_comum(p, ctx.lagoa))
		if G.fora(p, ctx.ilha) > .05: marca.call("mar invadido", e, G.fora(p, ctx.ilha))
		if G.area_comum(p, ctx.serra) > .05: marca.call("serra invadida", e, G.area_comum(p, ctx.serra))
		for pr in ctx.praias:
			if G.area_comum(p, pr) > .05: marca.call("praia invadida", e, G.area_comum(p, pr))
		# Terreno a cada 1 m sob a pegada: nada flutua (a base fica abaixo do mais baixo) nem afunda (a soleira, acima do mais alto).
		var lo := INF
		var hi := -INF
		for y in range(floori(box.position.y), ceili(box.end.y) + 1):
			for x in range(floori(box.position.x), ceili(box.end.x) + 1):
				var q := Vector2(x, y)
				if not Geometry2D.is_point_in_polygon(q, p): continue
				var h: float = g.altura(q)
				lo = minf(lo, h)
				hi = maxf(hi, h)
		if lo < INF:
			if float(e.base) > lo: marca.call("flutuando", e, float(e.base) - lo)
			if e.pos.y < hi - .12: marca.call("enterrada", e, hi - e.pos.y)
		var pf := Perfis.de(e.bairro)
		var fx: Vector2 = FAIXA_H.get(pf, Vector2(2, 70))
		if e.tip in ["casa", "casa_l", "edicula", "sobrado", "geminada", "vila", "comercio"]: fx.x = 2.3   # a borda com o bairro baixo vizinho
		if e.tip == "pilha": fx.x = 1.2   # carga no pátio, não é edificação
		if not e.especial and (float(e.h) < fx.x or float(e.h) > fx.y): marca.call("altura fora do perfil", e, e.h)
		for v in e.vols:
			if G.quina_minima(v.p) < 25.0: marca.call("agulha", e, G.quina_minima(v.p))
		if not e.especial and float(e.h) > 9.0 and not (e.tip in ["barraco", "casebre"]) and float(e.h) / G.espessura(p) > 11.0: marca.call("esbelta demais", e, float(e.h) / G.espessura(p))
		if Geo.area(p) < 5.0: marca.call("área pequena demais", e, Geo.area(p))
		if not e.especial and minf(e.larg, e.prof) < 1.9 or not e.especial and maxf(e.larg, e.prof) / minf(e.larg, e.prof) > 12.0: marca.call("proporção", e, minf(e.larg, e.prof))
		if not bairros.has(e.bairro): bairros[e.bairro] = {"n": 0, "area": 0.0, "h": 0.0, "hmax": 0.0, "hs": [], "tip": {}}
		var B: Dictionary = bairros[e.bairro]
		B.n += 1
		B.area += Geo.area(p)
		B.hmax = maxf(B.hmax, e.h)
		B.hs.append(e.h)
		B.tip[e.tip] = int(B.tip.get(e.tip, 0)) + 1
	# Acesso (a calçada, ou o chanfro da esquina, até 4,5 m): todo lote toca uma rua (ou está numa favela, onde a viela resolve, ou é um lugar especial).
	var sem_acesso := 0
	var area_lotes := {}
	for l in g.lotes:
		var b: String = l.bairro
		if not area_lotes.has(b): area_lotes[b] = {"n": 0, "a": 0.0, "vagos": 0}
		area_lotes[b].n += 1
		area_lotes[b].a += l.area
		area_lotes[b].vagos += int(l.vago)
		if Perfis.de(b) == "favela" or int(l.via) < 0: continue
		var v: Dictionary = ctx.vias[l.via]
		var d := INF
		for i in (v.pts as PackedVector2Array).size() - 1: d = minf(d, _dist_seg(l.poly, v.pts[i], v.pts[i + 1]))
		if d - float(v.ext) > 4.5 and not (l.quadra < 0 or g.quadras[l.quadra].uso != "lotes"): sem_acesso += 1
	var vl := _vielas(g)
	var vl_mal: bool = vl.presas > vl.casas * .01   # casa de fundo, com acesso só por dentro da vizinha do grupo: até 1%
	falhas += int(vl_mal)
	var NOMES := ["rua ou calçada invadida", "cruzamento invadido", "trilho invadido", "sobreposição", "fora do lote", "volume fora da pegada", "lagoa invadida", "mar invadido",
		"serra invadida", "praia invadida", "flutuando", "enterrada", "altura fora do perfil", "área pequena demais", "proporção", "agulha", "esbelta demais"]
	for n in NOMES:
		var r: Array = ruins.get(n, [])
		if not r.is_empty(): falhas += 1
		linhas.append("%s  %-26s %d de %d%s" % ["FALHA" if not r.is_empty() else "ok   ", n, r.size(), g.edifs.size(), "" if r.is_empty() else "   ex.: " + "; ".join(PackedStringArray(r.slice(0, 5)))])
	if sem_acesso > 0: falhas += 1
	linhas.append("%s  %-26s %d de %d lotes" % ["FALHA" if sem_acesso > 0 else "ok   ", "lote sem rua", sem_acesso, g.lotes.size()])
	linhas.append("%s  %-26s %d de %d casas sem saída a pé até um beco ou rua; %.0f%% do chão livre é ligado" % ["FALHA" if vl_mal else "ok   ", "vielas da favela", vl.presas, vl.casas, 100.0 * vl.ligado])
	var vazios := PackedStringArray()
	for t in ctx.territorios:
		if not bairros.has(t.id) and Perfis.de(t.id) != "": vazios.append(t.id)
	if not vazios.is_empty(): falhas += 1
	linhas.append("%s  %-26s %s" % ["FALHA" if not vazios.is_empty() else "ok   ", "bairro sem volumetria", ", ".join(vazios)])
	linhas.append("menor folga até a calçada: %.3f m" % min_via)
	linhas.append("")
	linhas.append("%-13s %7s %6s %6s %7s %8s %6s %6s %6s  tipologias" % ["bairro", "quadras", "lotes", "vagos", "edific.", "pegada", "TO", "h méd", "h máx"])
	var quad := {}
	for q in g.quadras: quad[q.bairro] = int(quad.get(q.bairro, 0)) + 1
	var tn := 0
	for b in bairros:
		var B: Dictionary = bairros[b]
		B.hs.sort()
		var al: Dictionary = area_lotes.get(b, {"n": 0, "a": 1.0, "vagos": 0})
		var tp: Array = B.tip.keys()
		tp.sort_custom(func(x, y): return B.tip[x] > B.tip[y])
		var h := 0.0
		for x in B.hs: h += x
		tn += B.n
		linhas.append("%-13s %7d %6d %6d %7d %6.1f k %5.0f%% %6.1f %6.1f  %s" % [b, quad.get(b, 0), al.n, al.vagos, B.n, B.area / 1000.0, 100.0 * B.area / al.a, h / B.n, B.hmax, ", ".join(PackedStringArray(tp.map(func(x): return "%s %d" % [x, B.tip[x]])))])
		B["quadras"] = quad.get(b, 0)
		B["lotes"] = al.n
	linhas.append("total: %d quadras, %d lotes, %d edificações, %d triângulos (%d de colisão), %d pedaços, %d partes convexas" % [g.quadras.size(), g.lotes.size(), tn, malha.tris, malha.tris_col, malha.pedacos.size(), malha.partes.size()])
	linhas.append("descartes por motivo: %s" % [g.motivos])
	linhas.insert(0, "VALIDAÇÃO DA VOLUMETRIA (%s): %d verificações, %d falhas" % [Time.get_datetime_string_from_system(), NOMES.size() + 3, falhas])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.qa"))
	var f := FileAccess.open(ARQUIVO, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(linhas) + "\n")
		f.close()
	return {"falhas": falhas, "linhas": linhas, "bairros": bairros}
