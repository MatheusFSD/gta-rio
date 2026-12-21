extends RefCounted
## Confere a arquitetura pronta: aberturas onde não podia (coladas noutra parede, fora da face), proporção de aberturas por
## tipologia, altura da casca contra a do volume, variedade por bairro e determinismo (as mesmas edificações, projetadas
## de novo e em outra ordem, dão as mesmas células).
const G = preload("res://scripts/city/volumetria/geom.gd")
const Mundo = preload("res://scripts/city/city_world.gd")
## Ra = área de aberturas / área da fachada de rua: a faixa-alvo por tipologia. Fora dela por mais de FOLGA é falha.
const RA := {"embasamento_torre": [.40, .70], "lamina": [.30, .60], "torre": [.30, .60], "alinhado": [.30, .55], "predio": [.30, .55], "escalonado": [.30, .55], "patio": [.30, .55], "predinho": [.20, .45], "comercio": [.25, .60],
	"sobrado": [.18, .35], "geminada": [.15, .35], "casa": [.13, .32], "casa_l": [.13, .32], "casarao": [.15, .35], "vila": [.13, .35], "barraco": [.08, .25], "casebre": [.08, .25], "galpao": [.05, .15], "armazem": [.05, .15]}
const FOLGA := .06

static func conferir(C: Dictionary) -> Dictionary:
	var linhas: Array = []
	var falhas := 0
	var diz := func(nome: String, ruins: int, total: int, ex := "") -> void:
		linhas.append("%s  %-34s %d de %d%s" % ["ok    " if ruins == 0 else "FALHA ", nome, ruins, total, "   ex.: " + ex if ex != "" and ruins > 0 else ""])
	# --- aberturas: à frente de cada uma (0,45 m) não há parede; atrás dela (5 cm) está a própria edificação.
	var fach = C.fach
	var v: PackedFloat32Array = fach.vaos
	var n := v.size() / 7
	var tapadas := 0
	var soltas := 0
	var ex1 := ""
	var ex2 := ""
	var testadas := 0
	for i in range(0, n, 3):
		testadas += 1
		var id := int(v[i * 7])
		var c := Vector2(v[i * 7 + 1], v[i * 7 + 2])
		var y: float = v[i * 7 + 3] + float(C.edifs[id].pos.y)
		var nr := Vector2(v[i * 7 + 4], v[i * 7 + 5])
		var u := Vector2(-nr.y, nr.x) * v[i * 7 + 6] * .7
		for lado in [-1.0, 0.0, 1.0]:
			if _cheio(fach, c + u * lado + nr * .45, y, -1):
				tapadas += 1
				ex1 = "%d (%s) em (%d, %d)" % [id, C.edifs[id].tip, c.x, c.y]
				break
		for lado in [-1.0, 1.0]:
			if not _cheio(fach, c + u * lado - nr * .06, y, id):
				soltas += 1
				ex2 = "%d (%s) em (%d, %d) y %.1f" % [id, C.edifs[id].tip, c.x, c.y, v[i * 7 + 3]]
				break
	diz.call("abertura contra parede", tapadas, testadas, ex1)
	diz.call("abertura fora da face", soltas, testadas, ex2)
	falhas += int(tapadas > 0) + int(soltas > 0)
	# --- altura
	var altas := 0
	var ex3 := ""
	for id in C.alcance:
		var e: Dictionary = C.edifs[id]
		if float(C.alcance[id][2]) > float(e.h) + .35:
			altas += 1
			ex3 = "%d (%s): %.2f em vez de %.2f" % [id, e.tip, C.alcance[id][2], e.h]
	diz.call("casca acima do volume", altas, C.alcance.size(), ex3)
	falhas += int(altas > 0)
	# --- proporção de aberturas
	var fora := 0
	var texto := PackedStringArray()
	for tip in RA:
		if not fach.aberturas.has(tip): continue
		var a: Array = fach.aberturas[tip]
		var ra: float = a[0] / maxf(a[1], 1.0)
		var f: Array = RA[tip]
		var ruim: bool = ra < f[0] - FOLGA or ra > f[1] + FOLGA
		fora += int(ruim)
		texto.append("%s%s %.2f" % ["!" if ruim else "", tip, ra])
	diz.call("proporção de aberturas (Ra)", fora, RA.size(), ", ".join(texto))
	falhas += int(fora > 0)
	linhas.append("        Ra médio: " + ", ".join(texto))
	# --- variedade: receitas e estilos por bairro
	var por := {}
	for id in C.projetos:
		var b: String = C.edifs[id].bairro
		if not por.has(b): por[b] = {"n": 0, "est": {}, "rec": {}}
		por[b].n += 1
		por[b].est[C.projetos[id].estilo] = int(por[b].est.get(C.projetos[id].estilo, 0)) + 1
		por[b].rec[C.projetos[id].receita] = int(por[b].rec.get(C.projetos[id].receita, 0)) + 1
	var pobres := 0
	for b in por:
		if por[b].n >= 40 and por[b].rec.size() < 4: pobres += 1
	diz.call("bairro sem variedade", pobres, por.size())
	falhas += int(pobres > 0)
	for b in por:
		var est := PackedStringArray()
		for k in por[b].est: est.append("%s %d%%" % [k, roundi(100.0 * por[b].est[k] / por[b].n)])
		var rec: Array = por[b].rec.keys()
		rec.sort_custom(func(x, z): return por[b].rec[x] > por[b].rec[z])
		linhas.append("        %-13s %4d edif.  %-64s %s" % [b, por[b].n, ", ".join(est), ", ".join(rec.slice(0, 7).map(func(k): return "%s %d" % [k, por[b].rec[k]]))])
	# --- determinismo
	var lista: Array = []
	for i in range(C.edifs.size() - 1, -1, -23): lista.append(i)
	var D: Dictionary = load("res://scripts/city/arquitetura/arquitetura.gd").construir(C.edifs, C.partes, C.ctx, lista)
	var outras := 0
	var ex4 := ""
	for i in lista:
		var id: int = C.edifs[i].id
		var a: PackedByteArray = C.casca.grade.slice(C.alcance[id][0], C.alcance[id][1])
		var b: PackedByteArray = D.casca.grade.slice(D.alcance[id][0], D.alcance[id][1])
		if a != b or str(C.projetos[id]) != str(D.projetos[id]):
			outras += 1
			ex4 = "%d (%s, %s) células %s" % [id, C.edifs[i].tip, C.projetos[id].receita, a != b]
	diz.call("projeto que muda ao refazer", outras, lista.size(), ex4)
	falhas += int(outras > 0)
	linhas.append("        faces: %d de frente, %d de esquina, %d laterais, %d de fundos; %d células com módulo; %d componentes 3D em %d nós" % [fach.n_faces[0], fach.n_faces[1], fach.n_faces[2], fach.n_faces[3], fach.n_celulas, C.casca.n_inst, C.get("nos", 0)])
	linhas.append("        triângulos: casca %d, longe %d; grade %d células; %d marcos; no telhado %s" % [C.casca.tris, C.casca.tris_longe, C.casca.grade.size() / 2, C.esp.marcos.size(), C.cob.pecas])
	linhas.append("%d falhas" % falhas)
	var f := FileAccess.open("res://.qa/validacao_arq.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(linhas))
		f.close()
	return {"linhas": linhas, "falhas": falhas}

## O ponto (planta p, altura y absoluta) está dentro de alguma edificação (id < 0) ou da edificação id.
static func _cheio(fach, p: Vector2, y: float, id: int) -> bool:
	for i in fach.grade.get(Vector2i(floori(p.x / fach.CEL), floori(p.y / fach.CEL)), []):
		var P: Dictionary = fach.partes[i]
		if id >= 0 and int(P.id) != id: continue
		if y < float(P.y0) or y > float(P.y1): continue
		var t: Vector2 = Mundo.recorte(P, p, Vector2(.001, 0), .02 if id >= 0 else -.02)
		if t.x <= t.y: return true
	return false
