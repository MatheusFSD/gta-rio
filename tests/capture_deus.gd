extends SceneTree
## godot --path . --script res://tests/capture_deus.gd  (com janela) -> .qa/deus_*.png
## O modo deus do jogo: liga a câmera solta no começo e salva a vista a várias distâncias, até o máximo, mais uma
## de lado; no fim desliga e confere que a câmera voltou ao herói.
var city
var frames := 0
const PASSOS := [[60.0, 63.0, 0.0], [400.0, 63.0, 0.0], [1500.0, 70.0, 0.0], [4500.0, 89.0, 0.0], [700.0, 35.0, 2.4]]

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _process(_dt: float) -> bool:
	frames += 1
	if frames == 90:
		city.alternar_deus()
		print("modo deus: ", city.deus)
	var k := frames - 90
	if k >= 0 and k % 45 == 0:
		var i := k / 45
		if i > 0: _shot("deus_%d" % (i - 1))
		if i < PASSOS.size():
			city.deus_alvo_dist = PASSOS[i][0]
			city.deus_dist = PASSOS[i][0]
			city.deus_incl = PASSOS[i][1]
			city.deus_yaw = PASSOS[i][2]
		else:
			city.alternar_deus()
			var heroi := Vector2(city.sim.player.p.x, city.sim.player.p.y)
			var cam := Vector2(city.camera.position.x, city.camera.position.z)
			print("saiu: deus=%s, câmera a %.1f m do herói (far %.0f)" % [city.deus, cam.distance_to(heroi), city.camera.far])
			quit()
	return false

func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("res://.qa/%s.png" % name)
	print("salvo .qa/%s.png  dist %.0f  far %.0f  near %.1f" % [name, city.deus_dist, city.camera.far, city.camera.near])
