extends Node

@export var house_anchor_scene: PackedScene
@export var wall_scene: PackedScene
@export var door_scene: PackedScene
@export var spawn_on_ready: bool = true

const SEGMENT_SIZE: float = 64.0

func _ready() -> void:
	if spawn_on_ready:
		var world: Node = get_tree().get_first_node_in_group("world")
		if world != null:
			spawn_old_houses(world)

func spawn_old_houses(world: Node) -> void:
	if house_anchor_scene == null or wall_scene == null or door_scene == null:
		push_warning("OldHouseGenerator: assign house, wall, and door scenes.")
		return
	if not get_tree().get_nodes_in_group("generated_old_houses").is_empty():
		return
	_spawn_preset(world, "ruin_small_north", Vector2(-720.0, -520.0), Vector2i(3, 3))
	_spawn_preset(world, "ruin_medium_east", Vector2(760.0, -440.0), Vector2i(4, 4))
	_spawn_preset(world, "ruin_large_south", Vector2(720.0, 680.0), Vector2i(6, 5))

func _spawn_preset(world: Node, identifier: String, center: Vector2, dimensions: Vector2i) -> void:
	var house: Node2D = house_anchor_scene.instantiate() as Node2D
	if house == null:
		return
	house.set("house_id", identifier)
	house.set("is_battery_stash", false)
	house.set("starting_battery_count", 0)
	house.set("construction_enabled", true)
	house.set("room_size", dimensions)
	house.set("has_roof", false)
	house.set("claimed", false)
	house.add_to_group("generated_old_houses")
	house.position = center
	world.add_child(house)
	var slots: Array[Dictionary] = []
	var half_w: float = float(dimensions.x) * SEGMENT_SIZE * 0.5
	var half_h: float = float(dimensions.y) * SEGMENT_SIZE * 0.5
	for i: int in range(dimensions.x):
		var x: float = -half_w + SEGMENT_SIZE * (float(i) + 0.5)
		slots.append({"position": center + Vector2(x, -half_h), "rotation": 0.0})
		slots.append({"position": center + Vector2(x, half_h), "rotation": 0.0})
	for j: int in range(dimensions.y):
		var y: float = -half_h + SEGMENT_SIZE * (float(j) + 0.5)
		slots.append({"position": center + Vector2(-half_w, y), "rotation": 90.0})
		slots.append({"position": center + Vector2(half_w, y), "rotation": 90.0})
	var doorway_index: int = dimensions.x / 2
	for index: int in range(slots.size()):
		var slot: Dictionary = slots[index]
		var is_door: bool = index == doorway_index * 2 + 1
		var piece: Node2D = (door_scene if is_door else wall_scene).instantiate() as Node2D
		if piece == null:
			continue
		piece.set("house_id", identifier)
		piece.position = slot["position"]
		piece.rotation = deg_to_rad(float(slot["rotation"]))
		world.add_child(piece)
