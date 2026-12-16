extends Node2D

## Scatters scavenging loot across the map every day so the player has a reason
## to leave the base. Loot gets richer the farther it is from the base, and
## anything left uncollected disappears when night falls.

const LOOT_GROUP: StringName = &"day_loot"

# kind: "scrap", "wood", "medkit" or "full_heal_kit".
# min/max only apply to scrap and wood (stack size of the pickup).
const TIER_NEAR: Array = [
	{"kind": "scrap", "weight": 50, "min": 3, "max": 6},
	{"kind": "wood", "weight": 40, "min": 2, "max": 5},
	{"kind": "medkit", "weight": 10, "min": 1, "max": 1},
]
const TIER_MID: Array = [
	{"kind": "scrap", "weight": 40, "min": 8, "max": 14},
	{"kind": "wood", "weight": 30, "min": 6, "max": 10},
	{"kind": "medkit", "weight": 30, "min": 1, "max": 1},
]
const TIER_FAR: Array = [
	{"kind": "scrap", "weight": 35, "min": 15, "max": 25},
	{"kind": "wood", "weight": 25, "min": 12, "max": 20},
	{"kind": "medkit", "weight": 25, "min": 1, "max": 1},
	{"kind": "full_heal_kit", "weight": 15, "min": 1, "max": 1},
]

@export var resource_pickup_scene: PackedScene = preload("res://resource_pickup.tscn")
@export var medkit_scene: PackedScene = preload("res://medkit.tscn")
@export var full_heal_kit_scene: PackedScene = preload("res://full_heal_kit.tscn")

@export_group("Placement")
## Loot is scattered in a ring around the base, between these two distances.
@export var min_radius: float = 220.0
@export var max_radius: float = 900.0
## Never place loot closer than this to the player (so it isn't free).
@export var min_player_distance: float = 160.0
## Minimum gap between two loot items.
@export var min_spacing: float = 90.0
## If true, the base is wherever the player starts. Otherwise this node's position.
@export var use_player_start_as_base: bool = true

@export_group("Amount")
@export var base_loot_count: int = 10
## Extra loot spawned for each day that has passed.
@export var loot_per_day: int = 2
@export var max_loot_count: int = 30
## Distance thresholds (0 = min_radius, 1 = max_radius) for the richer tiers.
@export_range(0.0, 1.0) var mid_tier_start: float = 0.35
@export_range(0.0, 1.0) var far_tier_start: float = 0.7

@export_group("Night")
@export var clear_loot_at_night: bool = true

var _phase_manager: Node = null
var _base_origin: Vector2 = Vector2.ZERO
var _day_number: int = 0
var _day_active: bool = false

func _ready() -> void:
	add_to_group("loot_spawner")
	_resolve_base_origin()
	_phase_manager = get_tree().get_first_node_in_group("phase_manager")
	if _phase_manager == null:
		push_warning("LootSpawner: no node in group 'phase_manager' found; no loot will spawn.")
		return
	if _phase_manager.has_signal("day_started"):
		_phase_manager.connect("day_started", _on_day_started)
	if _phase_manager.has_signal("night_started"):
		_phase_manager.connect("night_started", _on_night_started)
	# The phase manager may have started day 1 before we connected.
	# current_phase 0 == Phase.DAY. The _day_active flag prevents a double spawn.
	if int(_phase_manager.get("current_phase")) == 0:
		_on_day_started.call_deferred()

func _resolve_base_origin() -> void:
	_base_origin = global_position
	if use_player_start_as_base:
		var player: Node2D = get_tree().get_first_node_in_group("player") as Node2D
		if player != null:
			_base_origin = player.global_position

func _on_day_started() -> void:
	if _day_active:
		return
	_day_active = true
	_clear_loot()
	var count: int = mini(base_loot_count + _day_number * loot_per_day, max_loot_count)
	_day_number += 1

	var placed: Array[Vector2] = []
	var attempts: int = 0
	while placed.size() < count and attempts < count * 12:
		attempts += 1
		var pos: Vector2 = _random_loot_position()
		if not _is_valid_spot(pos, placed):
			continue
		placed.append(pos)
		_spawn_loot(pos)
	print("DAY %d: scattered %d loot pickups." % [_day_number, placed.size()])

func _on_night_started() -> void:
	_day_active = false
	if clear_loot_at_night:
		_clear_loot()

func _random_loot_position() -> Vector2:
	var angle: float = randf() * TAU
	var distance: float = randf_range(min_radius, max_radius)
	return _base_origin + Vector2.from_angle(angle) * distance

func _is_valid_spot(pos: Vector2, placed: Array[Vector2]) -> bool:
	for other: Vector2 in placed:
		if pos.distance_to(other) < min_spacing:
			return false
	var player: Node2D = get_tree().get_first_node_in_group("player") as Node2D
	if player != null and pos.distance_to(player.global_position) < min_player_distance:
		return false
	return true

func _spawn_loot(pos: Vector2) -> void:
	var richness: float = inverse_lerp(min_radius, max_radius, pos.distance_to(_base_origin))
	var table: Array = TIER_NEAR
	if richness >= far_tier_start:
		table = TIER_FAR
	elif richness >= mid_tier_start:
		table = TIER_MID

	var entry: Dictionary = _pick_entry(table)
	var kind: String = String(entry.get("kind", "scrap"))
	var amount: int = randi_range(int(entry.get("min", 1)), int(entry.get("max", 1)))
	var pickup: Node2D = _create_pickup(kind, amount)
	if pickup == null:
		return
	pickup.add_to_group(LOOT_GROUP)
	_get_world_container().add_child.call_deferred(pickup)
	pickup.set_deferred("global_position", pos)

func _pick_entry(table: Array) -> Dictionary:
	var total_weight: int = 0
	for entry: Dictionary in table:
		total_weight += int(entry.get("weight", 0))
	var roll: int = randi_range(1, maxi(total_weight, 1))
	for entry: Dictionary in table:
		roll -= int(entry.get("weight", 0))
		if roll <= 0:
			return entry
	return table[0]

func _create_pickup(kind: String, amount: int) -> Node2D:
	match kind:
		"scrap", "wood":
			if resource_pickup_scene == null:
				return null
			var resource: Node2D = resource_pickup_scene.instantiate() as Node2D
			if resource == null:
				return null
			if kind == "scrap":
				resource.set("material_id", "scrap_metal")
				resource.set("item_name", "Scrap Metal")
			else:
				resource.set("material_id", "wood")
				resource.set("item_name", "Wood")
			resource.set("amount", amount)
			return resource
		"medkit":
			return medkit_scene.instantiate() as Node2D if medkit_scene != null else null
		"full_heal_kit":
			return full_heal_kit_scene.instantiate() as Node2D if full_heal_kit_scene != null else null
	return null

func _clear_loot() -> void:
	for loot: Node in get_tree().get_nodes_in_group(LOOT_GROUP):
		if is_instance_valid(loot):
			loot.queue_free()

func _get_world_container() -> Node:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return get_tree().root
	var world: Node = scene.get_node_or_null("World")
	if world != null:
		return world
	return scene
