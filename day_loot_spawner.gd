extends Node

@export var resource_pickup_scene: PackedScene
@export var medkit_scene: PackedScene
@export var full_heal_kit_scene: PackedScene
@export var ammo_pack_scene: PackedScene
@export var loot_count_per_day: int = 14
@export var min_spawn_radius: float = 280.0
@export var max_spawn_radius: float = 1150.0
@export var min_loot_spacing: float = 72.0
@export var scrap_weight: int = 5
@export var wood_weight: int = 4
@export var medkit_weight: int = 2
@export var full_heal_weight: int = 1
@export var ammo_pack_weight: int = 2
@export var scrap_amount: int = 10
@export var wood_amount: int = 8
@export var world_origin: Vector2 = Vector2.ZERO

var _rng := RandomNumberGenerator.new()
var _phase_manager: Node = null
var _initial_spawn_done: bool = false

func _ready() -> void:
	_rng.randomize()
	_phase_manager = get_tree().get_first_node_in_group("phase_manager")
	if _phase_manager != null and _phase_manager.has_signal("day_started"):
		_phase_manager.connect("day_started", Callable(self, "_on_day_started"))
	call_deferred("_spawn_initial_day_loot")

func _spawn_initial_day_loot() -> void:
	if _initial_spawn_done or not is_instance_valid(_phase_manager):
		return
	if int(_phase_manager.get("current_phase")) == 0:
		_spawn_day_loot()
		_initial_spawn_done = true

func _on_day_started() -> void:
	_spawn_day_loot()
	_initial_spawn_done = true

func _spawn_day_loot() -> void:
	var world: Node = _get_world_container()
	if world == null:
		return
	for old_pickup: Node in get_tree().get_nodes_in_group("day_loot"):
		if is_instance_valid(old_pickup):
			old_pickup.queue_free()

	var placed_positions: Array[Vector2] = []
	var spawn_count: int = maxi(loot_count_per_day, 0)
	for _i: int in range(spawn_count):
		var loot_kind: String = _pick_loot_kind()
		var scene: PackedScene = _scene_for_kind(loot_kind)
		if scene == null:
			continue
		var position: Vector2 = _find_spawn_position(placed_positions)
		var pickup: Node2D = scene.instantiate() as Node2D
		if pickup == null:
			continue
		_configure_pickup(pickup, loot_kind)
		pickup.add_to_group("day_loot")
		world.add_child(pickup)
		pickup.global_position = position
		placed_positions.append(position)
	print("Daytime scavenging spawned %d loot pickups." % placed_positions.size())

func _pick_loot_kind() -> String:
	var scrap_roll: int = maxi(scrap_weight, 0)
	var wood_roll: int = maxi(wood_weight, 0)
	var medkit_roll: int = maxi(medkit_weight, 0)
	var full_heal_roll: int = maxi(full_heal_weight, 0)
	var ammo_roll: int = maxi(ammo_pack_weight, 0)
	var total_weight: int = scrap_roll + wood_roll + medkit_roll + ammo_roll + full_heal_roll
	if total_weight <= 0:
		return ""
	var roll: int = _rng.randi_range(1, total_weight)
	if roll <= scrap_roll:
		return "scrap_metal"
	roll -= scrap_roll
	if roll <= wood_roll:
		return "wood"
	roll -= wood_roll
	if roll <= medkit_roll:
		return "medkit"
	roll -= medkit_roll
	if roll <= ammo_roll:
		return "ammo_pack"
	return "full_heal_kit"

func _scene_for_kind(loot_kind: String) -> PackedScene:
	if loot_kind in ["scrap_metal", "wood"]:
		return resource_pickup_scene
	if loot_kind == "medkit":
		return medkit_scene
	if loot_kind == "full_heal_kit":
		return full_heal_kit_scene
	if loot_kind == "ammo_pack":
		return ammo_pack_scene
	return null

func _configure_pickup(pickup: Node2D, loot_kind: String) -> void:
	if loot_kind == "scrap_metal":
		pickup.set("material_id", "scrap_metal")
		pickup.set("item_name", "Scrap Metal")
		pickup.set("amount", scrap_amount)
	elif loot_kind == "wood":
		pickup.set("material_id", "wood")
		pickup.set("item_name", "Wood")
		pickup.set("amount", wood_amount)

func _find_spawn_position(placed_positions: Array[Vector2]) -> Vector2:
	for _attempt: int in range(32):
		var angle: float = _rng.randf_range(0.0, TAU)
		var min_radius_sq: float = min_spawn_radius * min_spawn_radius
		var max_radius_sq: float = max_spawn_radius * max_spawn_radius
		var radius: float = sqrt(_rng.randf_range(min_radius_sq, max_radius_sq))
		var candidate: Vector2 = world_origin + Vector2.from_angle(angle) * radius
		var spaced_out: bool = true
		for existing: Vector2 in placed_positions:
			if candidate.distance_to(existing) < min_loot_spacing:
				spaced_out = false
				break
		if spaced_out:
			return candidate
	return world_origin + Vector2.from_angle(_rng.randf_range(0.0, TAU)) * max_spawn_radius

func _get_world_container() -> Node:
	for node: Node in get_tree().get_nodes_in_group("world"):
		if is_instance_valid(node):
			return node
	var scene: Node = get_tree().current_scene
	if scene == null:
		return get_tree().root
	var world: Node = scene.get_node_or_null("World")
	return world if world != null else scene
