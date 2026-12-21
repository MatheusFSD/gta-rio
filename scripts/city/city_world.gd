extends Node3D
## O que se vê da cidade: a cena do mapa V3 (terreno, vias, obras, água e a colisão por pedaço, montada por
## scripts/city/mapa3d/mapa_v3.gd e guardada em assets/mapa_v3) e a física que não vem nela: os limites do mapa
## (paredes altas, o relevo passa de 40 m) e um chão de segurança bem abaixo do fundo do mar.
## A altura do chão de quem anda a pé sai de um raio para baixo contra a colisão do mapa (camada própria, sem carros).
var camada_mapa := 0
var tampas: Array = []    # {node, poly, amostras: [[x, z, y da via]], oculta}: o relevo sobre um túnel
var alturas := {}         # quem -> última altura do chão (o raio parte dela + RAIO_ACIMA)
const RAIO_ACIMA := 2.5

func build(layout: Dictionary) -> void:
	camada_mapa = int(layout.get("camada_mapa", 1))
	var cena := load(String(layout.cena_v3)) as PackedScene
	var mapa := cena.instantiate()
	add_child(mapa)
	for t in layout.get("tampas", []):
		var no := mapa.get_node_or_null(String(t.no))
		if no: tampas.append({"node": no, "poly": t.poly, "amostras": t.amostras, "oculta": false})
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	var plane := CollisionShape3D.new()
	var fundo := WorldBoundaryShape3D.new()
	fundo.plane = Plane(Vector3.UP, -30.0)
	plane.shape = fundo
	ground.add_child(plane)
	add_child(ground)
	var statics := StaticBody3D.new()
	statics.name = "Solids"
	add_child(statics)
	var b := Rect2(float(layout.bounds[0]), float(layout.bounds[1]), float(layout.bounds[2]), float(layout.bounds[3]))
	for edge in [Rect2(b.position.x - 2, b.position.y - 2, b.size.x + 4, 2), Rect2(b.position.x - 2, b.end.y, b.size.x + 4, 2),
			Rect2(b.position.x - 2, b.position.y, 2, b.size.y), Rect2(b.end.x, b.position.y, 2, b.size.y)]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(edge.size.x, 300.0, edge.size.y)
		shape.shape = box
		shape.position = Vector3(edge.get_center().x, 110.0, edge.get_center().y)
		statics.add_child(shape)

## Altura do chão em p para quem (key) anda a pé (o herói é 0, os pedestres 10000 + i).
func lift(key: int, p: Vector2) -> float:
	return chao(key, p)

## Altura do chão em p para quem (key) anda a pé: um raio de cima (da última altura + RAIO_ACIMA, para não subir
## num tabuleiro que passa por cima) até bem abaixo, só contra a colisão do mapa.
func chao(key: int, p: Vector2) -> float:
	var y0: float = alturas.get(key, NAN)
	var de := 400.0 if is_nan(y0) else y0 + RAIO_ACIMA
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, de, p.y), Vector3(p.x, -40.0, p.y), camada_mapa)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var y := float(hit.position.y) if not hit.is_empty() else (0.0 if is_nan(y0) else y0)
	alturas[key] = y
	return y

## Quem entra num carro ou volta ao começo leva a altura junto (o raio do próximo quadro parte dela).
func definir_altura(key: int, y: float) -> void:
	alturas[key] = y

## O que tapa o herói some: o relevo sobre o túnel (e o teto do tubo, e o topo dos portais) quando ele está lá
## dentro. As edificações, quando vierem, entram aqui também.
func see_through(_camera_at: Vector3, target: Vector3) -> void:
	_tampas(target)

## Dentro do polígono da tampa e abaixo da via mais próxima + 4 m: a tampa some.
func _tampas(alvo: Vector3) -> void:
	var p := Vector2(alvo.x, alvo.z)
	for t in tampas:
		var dentro := false
		if Geometry2D.is_point_in_polygon(p, t.poly):
			var best := INF
			var yv := 0.0
			for a in t.amostras:
				var dd := p.distance_squared_to(Vector2(a[0], a[1]))
				if dd < best:
					best = dd
					yv = float(a[2])
			dentro = alvo.y < yv + 4.0
		if dentro == t.oculta: continue
		t.oculta = dentro
		(t.node as Node3D).visible = not dentro
