extends SceneTree
## godot --path . --script res://tests/capture.gd  (com janela) -> .qa/city_*.png
## Um passeio pelos distritos: para cada lugar conhecido (CityLayout.spot), uma captura de perto e uma de longe.
const Layout = preload("res://scripts/city/city_layout.gd")
const TOUR := ["centro", "central", "rodoviaria", "porto", "ponte", "praca15", "barcas", "botafogo", "aterro", "praca", "transicao", "suburbio", "pobre", "favela", "avenida", "estacao", "passarela",
	"viaduto", "tunel", "nobre", "orla"]
const SETTLE := 70
var city
var frames := 0
var step := -1
var far := false

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _process(_dt: float) -> bool:
	frames += 1
	if frames < 60 or frames % SETTLE != 0: return false
	if step >= 0: _shot("city_%s%s" % [TOUR[step], "_far" if far else ""])
	if not far and step >= 0:
		far = true
		city.zoom_target = city.ZOOM_MAX
		return false
	far = false
	step += 1
	if step >= TOUR.size():
		quit()
		return false
	city.sim.player.p = city.sim.nearest_free(Layout.spot(TOUR[step]))
	city.zoom_target = 1.0
	return false

func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
