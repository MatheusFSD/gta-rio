extends SceneTree
## godot --path . --script res://tests/plan_mestre_v2.gd  (com janela; ~1 min)
## Desenha a planta v2 (scripts/city/city_plan_v2.gd) vista de cima, 1 px = 1 m:
##   .qa/plano_mestre_v2.png      planta urbanística completa (bairros, vias por hierarquia, quadras, legenda)
##   .qa/plano_malha_v2.png       só a malha (figura-fundo, sem nomes, legenda nem cor de bairro)
##   .qa/plano_diagnostico_v2.png problemas da validação em vermelho
##   .qa/comparativo_plantas.png  v1 x v2, inteira e em dois recortes
## A v1 (.qa/plano_mestre.png) não é regenerada nem alterada.
const Plan = preload("res://scripts/city/city_plan_v2.gd")
const Geo = preload("res://scripts/city/planning/geo.gd")
const Validador = preload("res://scripts/city/planning/plan_validator.gd")

var dados: Dictionary
var relatorio: Dictionary
var vistas: Array = []
var frames := 0

const COR_VIA := {"expressa": "e8613a", "ponte": "e8613a", "arterial": "f2c94c", "estrada": "e0a070", "tunel": "f2c94c", "coletora": "ffffff",
	"acesso": "f5d9a0", "local": "ffffff", "terra": "b08a5a", "beco": "efe6d6", "viela": "e6dccb"}
const ORDEM := ["viela", "beco", "terra", "local", "acesso", "coletora", "estrada", "arterial", "expressa", "ponte"]

class Planta extends Node2D:
	var modo := "mestre"   # mestre, malha, diagnostico
	var d: Dictionary
	var rel: Dictionary
	var font: Font

	func _draw() -> void:
		font = ThemeDB.fallback_font
		var mestre := modo == "mestre"
		var malha := modo == "malha"
		var diag := modo == "diagnostico"
		var agua := Color("cfdde3") if malha else Color("8fb8cc")
		if diag: draw_rect(Rect2(0, 2000, 3000, 360), Color("1e2326"))
		draw_rect(Rect2(Vector2.ZERO, Plan.SIZE), agua)
		var ilha: PackedVector2Array = d.ilha
		for c in Plan.CONTINENTE: _fill(Geo.suave(c, true, 12.0), Color("dfe5d6") if malha else Color("5f8a56"))
		var chao := Color("e9e6dc") if malha else Color("b7cc8f")
		if diag: chao = Color("d8d8d0")
		_fill(ilha, chao)
		if mestre:
			for t in d.territorios:
				for p in t.polys: _fill(p, Color(String(t.cor)).lerp(Color("f4efe2"), .35))
		var areia := Color("eadfb8") if not malha else Color("f2eee2")
		for pr in d.praias: _fill(pr, areia)
		# Quadras.
		var cor_b := {}
		for t in d.territorios: cor_b[t.id] = Color(String(t.cor))
		for q in d.quadras:
			var c := Color("3a3a3a")
			if mestre: c = (cor_b.get(q.bairro, Color("d8d0c0")) as Color).lerp(Color("fbf7ee"), .25)
			elif diag: c = Color("bdbdb5")
			_fill(q.pts, c)
		for lg in d.largos: _fill(Geo.circulo(lg[0], lg[1]), Color("cfe0a8") if not malha else Color("f2f2f2"))
		# Relevo, lagoa, pista.
		var mata := Color("4f7a43") if mestre else (Color("e1e8dc") if malha else Color("b9c2b4"))
		_fill(d.serra, mata)
		for m in d.morros: _fill(m, mata.lightened(.08))
		if mestre: _fill(d.favela, Color("b5825a").lerp(Color("4f7a43"), .25))
		_fill(d.lagoa, agua.lightened(.08))
		for pp in d.pista: _fill(pp, Color("55585c") if not malha else Color("bbbbbb"))
		if mestre or diag:
			for t in d.territorios:
				for p in t.polys: _tracejado(p + PackedVector2Array([p[0]]), Color(0.25, 0.2, 0.15, .55), 3.0, 14.0)
		draw_polyline(ilha, Color("2a4a5a") if not malha else Color("9aa8ae"), 3.0, true)
		_vias(malha, diag)
		_trem(malha)
		if mestre: _rotulos()
		if mestre: _legenda()
		if diag: _diagnostico()
		if mestre or diag: _escala_norte(Vector2(60, 1880))
		if malha and OS.get_environment("GTA_DEBUG") != "":
			var cores := {"chao": Color.BLUE, "paralela": Color.RED, "local_curta": Color.ORANGE, "coletora_curta": Color.MAGENTA}
			for s in d.debug:
				var k: String = s[1]
				if k.contains("_fim_"): continue
				draw_circle(s[0], 3.0, cores.get(k, Color.GREEN))

	func _vias(malha: bool, diag: bool) -> void:
		var g = d.grafo
		var por_cat := {}
		for e in g.arestas:
			var c: String = e.cat
			if not por_cat.has(c): por_cat[c] = []
			por_cat[c].append(e)
		for passo in 2:
			for cat in ORDEM:
				for e in por_cat.get(cat, []):
					var w: float = e.larg
					var pts: PackedVector2Array = e.pts
					if e.nivel == -1: continue
					if malha:
						if passo == 1: draw_polyline(pts, Color("ffffff"), w + 1.0, true)
						continue
					var cor := Color(String(COR_VIA.get(cat, "ffffff")))
					if diag: cor = Color("ffffff")
					if passo == 0: draw_polyline(pts, Color("3b3b3b") if w > 5.0 else Color("8a7c68"), w + (3.0 if w > 5.0 else 1.5), true)
					else: draw_polyline(pts, cor, w, true)
			if passo == 1:
				for e in por_cat.get("tunel", []):
					_tracejado(e.pts, Color("3b3b3b") if not malha else Color("888888"), e.larg + 2.0, 20.0)
					_tracejado(e.pts, Color("f2c94c") if not malha else Color("ffffff"), e.larg * .6, 20.0)
		# Viadutos e passagens de nível.
		if not malha:
			for t in d.travessias:
				var cor := Color("5b3fd0") if t.tipo == "viaduto" else Color("e67e22")
				draw_circle(t.p, 11.0, Color("111111"))
				draw_circle(t.p, 8.0, cor)

	func _trem(malha: bool) -> void:
		var trem: PackedVector2Array = d.trem
		draw_polyline(trem, Color("1c1c1c") if not malha else Color("777777"), 9.0, true)
		_tracejado(trem, Color("eeeeee"), 4.0, 16.0)
		if malha: return
		for e in Plan.ESTACOES: draw_rect(Rect2(Geo.v(e.p) - Vector2(24, 9), Vector2(48, 18)), Color("c0392b"))

	func _rotulos() -> void:
		for m in Plan.MARCOS:
			var p := Geo.v(m.p)
			draw_circle(p, 12.0, Color("111111"))
			draw_circle(p, 7.0, Color("ffffff"))
			_text(p + Vector2(16, 8), String(m.nome), 22, Color("ffffff"))
		for t in d.territorios: _text(t.label, String(t.nome), 34, Color("fff6c8"), true)
		_text(Vector2(1330, 1120), "SERRA / MATA FECHADA", 34, Color("d6f0c0"), true)
		_text(Vector2(1855, 1485), "LAGOA", 26, Color("ffffff"), true)
		_text(Vector2(2712, 1318), "PAO DE ACUCAR", 18, Color("ffffff"), true)
		_text(Vector2(2440, 545), "CENTRAL", 22, Color("ffffff"), true)
		_text(Vector2(2962, 250), "NITEROI", 24, Color("d6f0c0"), true)
		_text(Vector2(1500, 80), "BAIA", 44, Color("e8f4fa"), true)
		_text(Vector2(1500, 1950), "OCEANO", 44, Color("e8f4fa"), true)
		for via in Plan.VIAS:
			if String(via.nome) == "": continue
			var pts: PackedVector2Array = d.vias_pts[via.id]
			var k := pts.size() / 2
			var p := pts[k]
			var tan := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			if tan.x < 0.0: tan = -tan
			draw_set_transform(p, tan.angle(), Vector2.ONE)
			_text(Vector2(0, -16), String(via.nome), 20, Color("ffffff"), true)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _legenda() -> void:
		var o := Vector2(2160, 1760)
		draw_rect(Rect2(o, Vector2(820, 225)), Color(0, 0, 0, .62))
		var itens := [["e8613a", 16.0, "VIA EXPRESSA / PONTE"], ["f2c94c", 11.0, "ARTERIAL (TRACEJADO: TUNEL)"], ["e0a070", 8.0, "ESTRADA (SERRA, COSTAO)"],
			["ffffff", 8.0, "RUA COLETORA"], ["ffffff", 4.5, "RUA LOCAL"], ["efe6d6", 2.5, "BECO / VIELA"], ["b08a5a", 4.0, "ESTRADA DE TERRA"],
			["1c1c1c", 6.0, "TREM (VERMELHO: ESTACAO)"], ["5b3fd0", 0.0, "VIADUTO"], ["e67e22", 0.0, "PASSAGEM DE NIVEL"], ["cfe0a8", -1.0, "LARGO / CAMPINHO"]]
		for i in itens.size():
			var p := o + Vector2(22 + (i % 2) * 410, 32 + (i / 2) * 32)
			var w: float = itens[i][1]
			var c := Color(String(itens[i][0]))
			if w > 0.0:
				draw_line(p + Vector2(0, -7), p + Vector2(40, -7), Color("3b3b3b"), w + 3.0)
				draw_line(p + Vector2(0, -7), p + Vector2(40, -7), c, w)
			elif w == 0.0: draw_circle(p + Vector2(20, -7), 8.0, c)
			else: draw_rect(Rect2(p + Vector2(4, -16), Vector2(32, 18)), c)
			_text(p + Vector2(52, 0), String(itens[i][2]), 19, Color("ffffff"))
		_text(o + Vector2(22, 214), "PLANTA V2 - REDE UNICA (CAMPO TENSORIAL)   SEMENTE %d" % d.semente, 17, Color("dddddd"))

	func _escala_norte(o: Vector2) -> void:
		draw_rect(Rect2(o + Vector2(-10, -42), Vector2(340, 70)), Color(0, 0, 0, .45))
		for i in 6:
			draw_rect(Rect2(o + Vector2(i * 50, 0), Vector2(50, 10)), Color("ffffff") if i % 2 == 0 else Color("222222"))
		draw_rect(Rect2(o, Vector2(300, 10)), Color("ffffff"), false, 1.5)
		_text(o + Vector2(0, -10), "0", 18, Color("ffffff"))
		_text(o + Vector2(140, -10), "150", 18, Color("ffffff"))
		_text(o + Vector2(270, -10), "300 M", 18, Color("ffffff"))
		var n := Vector2(80, 120)
		draw_colored_polygon(PackedVector2Array([n + Vector2(0, -60), n + Vector2(22, 20), n + Vector2(0, 6), n + Vector2(-22, 20)]), Color("ffffff"))
		draw_polyline(PackedVector2Array([n + Vector2(0, -60), n + Vector2(22, 20), n + Vector2(0, 6), n + Vector2(-22, 20), n + Vector2(0, -60)]), Color("222222"), 2.0)
		_text(n + Vector2(0, 58), "N", 40, Color("ffffff"), true)

	func _diagnostico() -> void:
		var vermelho := Color("e0201b")
		for pb in rel.problemas:
			if pb.has("pts"):
				draw_polyline(pb.pts, vermelho, 7.0, true)
			if pb.has("p"):
				draw_arc(pb.p, 16.0, 0.0, TAU, 20, vermelho, 4.0)
		var o := Vector2(60, 2020)
		var linhas: Array = rel.checks
		draw_rect(Rect2(o - Vector2(20, 0), Vector2(2900, 40 + linhas.size() * 26)), Color(0, 0, 0, .7))
		_text(o + Vector2(16, 30), "VALIDACAO AUTOMATICA - EM VERMELHO: PROBLEMAS", 20, Color("ffffff"))
		for i in linhas.size():
			var c: Dictionary = linhas[i]
			var cor := Color("7ee07e") if c.ok else (Color("ffb347") if c.get("aviso", false) else Color("ff6b6b"))
			_text(o + Vector2(16, 58 + i * 26), ("OK   " if c.ok else ("AVISO " if c.get("aviso", false) else "FALHA ")) + String(c.nome) + ": " + String(c.detalhe), 19, cor)

	func _fill(pts: PackedVector2Array, color: Color) -> void:
		if pts.size() >= 3 and not Geometry2D.triangulate_polygon(pts).is_empty(): draw_colored_polygon(pts, color)

	func _tracejado(pts: PackedVector2Array, color: Color, w: float, dash: float) -> void:
		var r := Geo.reamostrar(pts, dash)
		for i in r.size() - 1:
			if i % 2 == 0: draw_line(r[i], r[i + 1], color, w, true)

	func _text(at: Vector2, text: String, size: int, color: Color, centred := false) -> void:
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var p := at - Vector2(w * .5, 0) if centred else at
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 7, Color(0, 0, 0, .85))
		draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

## v1 x v2: as duas inteiras em cima; embaixo, dois recortes iguais de cada uma.
class Comparativo extends Node2D:
	var velha: Texture2D
	var nova: Texture2D
	var font: Font
	const RECORTES := [Rect2(1500, 300, 900, 600), Rect2(2050, 880, 750, 500)]
	const NOMES := ["ZONA NORTE / SUBURBIO / CENTRO", "BOTAFOGO / URCA / COPACABANA"]

	func _draw() -> void:
		font = ThemeDB.fallback_font
		draw_rect(Rect2(0, 0, 3000, 1660), Color("1e2326"))
		draw_texture_rect(velha, Rect2(0, 60, 1500, 1000), false)
		draw_texture_rect(nova, Rect2(1500, 60, 1500, 1000), false)
		_text(Vector2(750, 44), "V1 (ATUAL): UMA GRADE POR BAIRRO, RECORTADA", 30)
		_text(Vector2(2250, 44), "V2 (NOVA): REDE UNICA, CAMPO TENSORIAL + HIERARQUIA", 30)
		for i in RECORTES.size():
			var r: Rect2 = RECORTES[i]
			var x0 := i * 1500.0
			var alvo_v := Rect2(x0, 1100, 750, 500)
			var alvo_n := Rect2(x0 + 750, 1100, 750, 500)
			draw_texture_rect_region(velha, alvo_v, Rect2(r.position * .5, r.size * .5))
			draw_texture_rect_region(nova, alvo_n, Rect2(r.position * (nova.get_width() / 3000.0), r.size * (nova.get_width() / 3000.0)))
			draw_rect(alvo_v, Color("ffffff"), false, 2.0)
			draw_rect(alvo_n, Color("ffffff"), false, 2.0)
			_text(Vector2(x0 + 750, 1090), "RECORTE: " + NOMES[i] + "  (ESQ. V1 / DIR. V2)", 22)
			for k in 2:
				var off := Vector2(k * 1500, 60)
				draw_rect(Rect2(off + r.position * .5, r.size * .5), Color("ff3b30"), false, 3.0)
		_text(Vector2(1500, 1645), "Fronteiras de bairro: na V1 a rua morre no limite; na V2 as coletoras e locais atravessam e a orientacao muda suave (smoothstep).", 22)

	func _text(at: Vector2, text: String, size: int) -> void:
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string_outline(font, at - Vector2(w * .5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0))
		draw_string(font, at - Vector2(w * .5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color("ffffff"))

func _nova_vista(no: Node2D, tamanho: Vector2i) -> SubViewport:
	var v := SubViewport.new()
	v.size = tamanho
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	v.add_child(no)
	root.add_child(v)
	return v

func _initialize() -> void:
	var t := Time.get_ticks_msec()
	dados = Plan.gerar()
	print("planta gerada em %d ms: %s" % [Time.get_ticks_msec() - t, dados.tempos])
	relatorio = Validador.validar(dados)
	Validador.imprimir(relatorio)
	for modo in ["mestre", "malha", "diagnostico"]:
		var p := Planta.new()
		p.modo = modo
		p.d = dados
		p.rel = relatorio
		vistas.append(_nova_vista(p, Vector2i(3000, 2360 if modo == "diagnostico" else 2000)))

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 4:
		var nomes := ["plano_mestre_v2", "plano_malha_v2", "plano_diagnostico_v2"]
		for i in 3:
			vistas[i].get_texture().get_image().save_png("res://.qa/%s.png" % nomes[i])
			print("salvo .qa/%s.png" % nomes[i])
		var c := Comparativo.new()
		c.velha = ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://.qa/plano_mestre.png")))
		c.nova = ImageTexture.create_from_image(vistas[0].get_texture().get_image())
		vistas.append(_nova_vista(c, Vector2i(3000, 1660)))
	if frames == 8:
		vistas[3].get_texture().get_image().save_png("res://.qa/comparativo_plantas.png")
		print("salvo .qa/comparativo_plantas.png")
		return true
	return false
