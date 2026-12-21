extends SceneTree
## Gera o mapa V3 (planta -> rede -> terreno -> obras -> cena) e imprime os números de cada etapa.
##   godot --headless --path . --script res://tests/mapa_v3_bake.gd
const MapaV3 = preload("res://scripts/city/mapa3d/mapa_v3.gd")
const Validacao = preload("res://scripts/city/mapa3d/validacao3d.gd")

func _initialize() -> void:
	var t := Time.get_ticks_msec()
	var r := MapaV3.assar()
	print("mapa V3 gerado em %.1f s" % ((Time.get_ticks_msec() - t) / 1000.0))
	print("tempos (ms): ", r.tempos)
	print("rede: ", r.rede.estat)
	print("terreno: ", r.terreno.estat)
	print("obras: ", r.construtor.estat)
	var L: Dictionary = r.layout
	print("malha: %d triângulos visuais, %d de colisão, %d pedaços, %d muros da costa" % [L.tris, L.tris_colisao, r.malha.partes.size(), L.muros_costa])
	print("layout: %d sólidos de água, %d carros, %d tampas, início %s (y %.2f)" % [L.solids.size(), L.cars.size(), L.tampas.size(), L.start, L.inicio_y])
	for c in L.cars: print("  carro ", c.kind, " ", Vector2(c.p[0], c.p[1]).round(), " y=%.2f" % c.y)
	var t2 := Time.get_ticks_msec()
	var v := Validacao.validar(r)
	print(v.texto)
	print("validação em %d ms" % (Time.get_ticks_msec() - t2))
	quit(0)
