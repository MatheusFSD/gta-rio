extends SceneTree
## godot --headless --path . --script res://tests/city_test.gd
## Carrega a cena real da cidade (mapa V3) e confere o básico do jogo: início, mapa montado, chão sob o herói,
## dano, morte, renascer e troca de armas. As gangues e os pedestres voltam junto com as edificações.
var city: Node3D
var frames := 0
var failures := 0
var checks := 0
var phase := "boot"

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("FALHOU: ", what)
	else: print("ok: ", what)

func _initialize() -> void:
	city = (load("res://scenes/city.tscn") as PackedScene).instantiate()
	root.add_child(city)

func _process(_dt: float) -> bool:
	frames += 1
	var sim = city.sim
	match phase:
		"boot":
			if frames < 30: return false
			ok(sim.state == "playing", "simulação começa jogando")
			ok(not sim.blocked(sim.player.p), "início do protagonista livre")
			ok(city.find_child("MapaV3", true, false) != null, "cena do mapa V3 montada")
			ok(sim.layout.get("versao_v3", 0) > 0 and sim.layout.cars.size() >= 10, "layout do V3 com %d carros" % sim.layout.cars.size())
			ok(city.actors.size() == sim.enemies.size() + 1, "um visual por ator (%d)" % city.actors.size())
			var y: float = city.world.chao(-1, sim.player.p)
			ok(is_finite(y) and absf(city.chao_y - y) < 1.0, "chão sob o herói (%.2f m)" % y)
			phase = "dano"
			frames = 0
		"dano":
			city.set_physics_process(false)   # o teste conduz a simulação
			var hp: int = sim.player.hp
			sim.die(Vector2.RIGHT, "pistol")
			ok(sim.player.alive and int(sim.player.hp) == hp - 1, "um tiro tira 1 de vida e não mata (%d -> %d)" % [hp, sim.player.hp])
			sim.player.hp = 1
			sim.die(Vector2.RIGHT, "pistol")
			ok(sim.state == "dead", "o último ponto de vida mata")
			phase = "respawn"
			frames = 0
		"respawn":
			if frames < 10: return false
			city.set_physics_process(true)
			city.respawn()
			ok(sim.state == "playing" and int(sim.player.hp) == sim.HP_MAX, "renascer restaura a vida")
			for i in 4: city.select_firearm(i)
			ok(sim.weapon == "rifle" and city.actors[0].weapon == "rifle", "troca de armas 1-4")
			print("\n%d verificações, %d falhas" % [checks, failures])
			quit(1 if failures else 0)
	return false
