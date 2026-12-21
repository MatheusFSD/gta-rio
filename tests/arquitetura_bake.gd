extends SceneTree
## Refaz só a arquitetura (scripts/city/arquitetura) sobre a volumetria pronta, e imprime a validação: aberturas, alturas,
## proporções, estilos por bairro e determinismo (também em .qa/validacao_arq.txt).
##   godot --headless --path . --script res://tests/arquitetura_bake.gd
const MapaV3 = preload("res://scripts/city/mapa3d/mapa_v3.gd")
const Volumetria = preload("res://scripts/city/volumetria/volumetria.gd")
const Arquitetura = preload("res://scripts/city/arquitetura/arquitetura.gd")

func _initialize() -> void:
	var vol := Volumetria.dados(MapaV3.VERSAO)
	var t := Time.get_ticks_msec()
	var r := Arquitetura.assar(vol)
	print("arquitetura gerada em %.1f s %s" % [(Time.get_ticks_msec() - t) / 1000.0, r.tempos])
	print("\n".join(r.relatorio.linhas))
	quit(1 if r.relatorio.falhas > 0 else 0)
