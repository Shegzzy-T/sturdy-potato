extends Node2D

signal placement_interrupted

@export var valid_color: Color = Color(0.35, 0.85, 1.0, 0.55)
@export var invalid_color: Color = Color(1.0, 0.35, 0.35, 0.55)

var _preview_root: Node2D = null
var _player: Node2D = null
var _max_place_distance: float = 220.0
var _requires_power_coverage: bool = false
var _item_id: String = ""
var _target_house_id: String = ""
var _warning_message: String = ""
var _is_valid: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_valid(_is_valid)

func set_preview_scene(packed: PackedScene, player: Node2D, place_distance: float, require_power_coverage: bool = false, item_id: String = "") -> void:
	clear_preview()
	if packed == null:
		return
	_player = player
	_max_place_distance = maxf(place_distance, 0.0)
	_requires_power_coverage = require_power_coverage
	_item_id = item_id
	var instance: Node = packed.instantiate()
	_preview_root = instance as Node2D
	if _preview_root == null:
		instance.free()
		return
	add_child(_preview_root)
	_disable_gameplay_behavior(_preview_root)
	set_valid(true)

func clear_preview() -> void:
	if _preview_root != null and is_instance_valid(_preview_root):
		_preview_root.queue_free()
	_preview_root = null
	_player = null
	_requires_power_coverage = false
	_item_id = ""
	_target_house_id = ""
	_is_valid = false
	visible = false
	_set_warning("")

func set_valid(is_valid: bool) -> void:
	_is_valid = is_valid
	visible = _preview_root != null
	if visible:
		modulate = valid_color if is_valid else invalid_color

func is_valid_placement() -> bool:
	return _preview_root != null and _is_valid

func get_target_house_id() -> String:
	return _target_house_id

func _process(_delta: float) -> void:
	if _preview_root == null or not is_instance_valid(_preview_root):
		return
	if get_tree().paused:
		placement_interrupted.emit()
		clear_preview()
		return
	var cursor_pos: Vector2 = get_global_mouse_position()
	_target_house_id = ""
	global_rotation = 0.0
	var warning: String = ""
	if _item_id == "house_wall" or _item_id == "house_door":
		var nearest_slot: Dictionary = {}
		var nearest_house: Node2D = null
		var nearest_distance: float = INF
		for candidate: Node in get_tree().get_nodes_in_group("houses"):
			var house: Node2D = candidate as Node2D
			if house == null or not is_instance_valid(house) or not bool(house.get("construction_enabled")):
				continue
			if not house.has_method("find_nearest_open_perimeter_slot"):
				continue
			var slot: Dictionary = house.call("find_nearest_open_perimeter_slot", cursor_pos, 72.0)
			if slot.is_empty():
				continue
			var distance: float = cursor_pos.distance_to(slot["position"])
			if distance < nearest_distance:
				nearest_distance = distance
				nearest_slot = slot
				nearest_house = house
		if nearest_house == null:
			global_position = cursor_pos
			warning = "NO OPEN HOUSE SLOT — aim at a construction perimeter."
		else:
			global_position = nearest_slot["position"]
			global_rotation = deg_to_rad(float(nearest_slot["rotation"]))
			_target_house_id = String(nearest_slot["house_id"])
	else:
		global_position = cursor_pos

	var player: Node2D = _player
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node2D
		_player = player
	var in_player_range: bool = player != null and player.global_position.distance_to(global_position) <= _max_place_distance
	if warning.is_empty() and not in_player_range:
		warning = "OUT OF PLAYER RANGE — move the cursor closer."
	elif warning.is_empty() and _item_id == "house_anchor":
		for candidate: Node in get_tree().get_nodes_in_group("houses"):
			var existing: Node2D = candidate as Node2D
			if existing != null and is_instance_valid(existing) and global_position.distance_to(existing.global_position) < 180.0:
				warning = "TOO CLOSE TO ANOTHER HOUSE — choose a clear site."
				break
	if warning.is_empty() and _requires_power_coverage:
		var base_power: Node = get_tree().get_first_node_in_group("base_power")
		if base_power != null and base_power.has_method("is_position_powered") and not bool(base_power.call("is_position_powered", global_position)):
			warning = "OUT OF POWER RANGE — move closer to the house or add batteries."
	_set_warning(warning)
	set_valid(warning.is_empty())

func _disable_gameplay_behavior(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	node.set_process_unhandled_input(false)
	if node is CollisionShape2D:
		(node as CollisionShape2D).set_deferred("disabled", true)
	elif node is CollisionPolygon2D:
		(node as CollisionPolygon2D).set_deferred("disabled", true)
	if node is Area2D:
		var area: Area2D = node as Area2D
		area.set_deferred("monitoring", false)
		area.set_deferred("monitorable", false)
	if node is CollisionObject2D:
		var collision_object: CollisionObject2D = node as CollisionObject2D
		collision_object.collision_layer = 0
		collision_object.collision_mask = 0
	for child: Node in node.get_children():
		_disable_gameplay_behavior(child)

func _set_warning(message: String) -> void:
	if message == _warning_message:
		return
	_warning_message = message
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_placement_warning"):
		hud.call("set_placement_warning", message)
