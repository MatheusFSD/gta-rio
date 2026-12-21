extends SceneTree
## Refaz só a volumetria urbana (scripts/city/volumetria) a partir do contexto gravado pelo bake do mapa, e imprime a
## validação geométrica e as quantidades por bairro (também em .qa/validacao_vol.txt).
##   godot --headless --path . --script res://tests/volumetria_bake.gd
const MapaV3 = preload("res://scripts/city/mapa3d/mapa_v3.gd")
const Volumetria = preload("res://scripts/city/volumetria/volumetria.gd")

func _initialize() -> void:
	if not FileAccess.file_exists(Volumetria.CONTEXTO):
		print("sem contexto: rode antes tests/mapa_v3_bake.gd")
		quit(1)
		return
	var t := Time.get_ticks_msec()
	var r := Volumetria.assar(MapaV3.VERSAO)
	print("volumetria gerada em %.1f s %s, gerador %s" % [(Time.get_ticks_msec() - t) / 1000.0, r.tempos, r.gerador.tempos])
	print("\n".join(r.relatorio.linhas))
	quit(1 if r.relatorio.falhas > 0 else 0)
