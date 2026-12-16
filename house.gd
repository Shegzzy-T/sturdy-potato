extends Area2D

@export var house_id: String = ""
@export var starting_battery_count: int = 2
@export var claimed: bool = true
@export var has_solar_farm: bool = false
@export var is_battery_stash: bool = true
@export var construction_enabled: bool = false
@export var room_size: Vector2i = Vector2i(4, 4)
@export var segment_size: float = 64.0
@export var roof_wood_cost: int = 25
@export var has_roof: bool = false

var battery_count: int = 2
var _player_inside: bool = false
var _interior_player: Node = null
@onready var battery_label: Label = get_node_or_null("BatteryCount") as Label
@onready var roof_visual: CanvasItem = get_node_or_null("RoofVisual") as CanvasItem
@onready var body_visual: Polygon2D = get_node_or_null("BodyVisual") as Polygon2D
@onready var interior_shape: CollisionShape2D = get_node_or_null("InteriorArea/CollisionShape2D") as CollisionShape2D

func _ready() -> void:
	if house_id.is_empty():
		house_id = "house_%d_%d" % [roundi(global_position.x), roundi(global_position.y)]
	add_to_group("houses")
	if is_battery_stash:
		add_to_group("battery_stashes")
		battery_count = maxi(starting_battery_count, 0)
	if construction_enabled:
		room_size = Vector2i(maxi(room_size.x, 2), maxi(room_size.y, 2))
		_update_footprint()
	_refresh_visuals()
	_sync_battery_label()

func configure_footprint(size_in_segments: Vector2i, start_roof: bool = false, is_claimed: bool = false) -> void:
	room_size = Vector2i(maxi(size_in_segments.x, 2), maxi(size_in_segments.y, 2))
	has_roof = start_roof
	claimed = is_claimed
	if is_node_ready():
		_update_footprint()
		_refresh_visuals()

func _update_footprint() -> void:
	var half_size: Vector2 = Vector2(room_size) * segment_size * 0.5
	if body_visual != null:
		body_visual.polygon = PackedVector2Array([
			Vector2(-half_size.x, -half_size.y), Vector2(half_size.x, -half_size.y),
			Vector2(half_size.x, half_size.y), Vector2(-half_size.x, half_size.y)
		])
	if interior_shape != null:
		var rect := RectangleShape2D.new()
		rect.size = half_size * 2.0 - Vector2(12.0, 12.0)
		interior_shape.shape = rect

func _refresh_visuals() -> void:
	if roof_visual != null:
		roof_visual.visible = has_roof
		roof_visual.modulate.a = 0.24 if _player_inside else 1.0
	if body_visual != null:
		body_visual.modulate = Color(0.48, 0.38, 0.25, 1.0) if claimed else Color(0.36, 0.34, 0.28, 0.8)

func _on_interior_area_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		_player_inside = true
		_interior_player = body
		_refresh_visuals()

func _on_interior_area_body_exited(body: Node2D) -> void:
	if body == _interior_player:
		_player_inside = false
		_interior_player = null
		_refresh_visuals()

func interact(player: Node) -> void:
	if construction_enabled and not has_roof:
		if not has_valid_enclosure():
			print("House is not enclosed. Complete every wall segment and add a door before building the roof.")
			return
		if player == null or not player.has_method("consume_materials"):
			return
		if not bool(player.call("consume_materials", {"wood": roof_wood_cost})):
			print("Building the roof requires %d Wood." % roof_wood_cost)
			return
		has_roof = true
		claimed = true
		_refresh_visuals()
		print("Roof built for %d Wood. The house is now claimed." % roof_wood_cost)
		return
	if is_battery_stash and player != null and player.has_method("get_item_count") and player.has_method("consume_materials"):
		var carried_batteries: int = int(player.call("get_item_count", "battery"))
		if carried_batteries > 0 and bool(player.call("consume_materials", {"battery": carried_batteries})):
			if add_batteries_to_house(carried_batteries):
				print("Stored %d batteries in the house bank. Total: %d." % [carried_batteries, battery_count])
				return
	var base_power: Node = get_tree().get_first_node_in_group("base_power")
	var charge_text: String = "Power grid unavailable"
	if base_power != null:
		charge_text = "Power: %d/%d" % [roundi(float(base_power.get("current_charge"))), roundi(float(base_power.call("get_max_capacity")))]
	print("House battery bank: %d | %s. Bring batteries and press E to deposit." % [battery_count, charge_text])

func get_perimeter_slots() -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	var cols: int = maxi(room_size.x, 2)
	var rows: int = maxi(room_size.y, 2)
	var half_w: float = float(cols) * segment_size * 0.5
	var half_h: float = float(rows) * segment_size * 0.5
	for i: int in range(cols):
		var x: float = -half_w + segment_size * (float(i) + 0.5)
		slots.append({"position": global_position + Vector2(x, -half_h), "rotation": 0.0})
		slots.append({"position": global_position + Vector2(x, half_h), "rotation": 0.0})
	for j: int in range(rows):
		var y: float = -half_h + segment_size * (float(j) + 0.5)
		slots.append({"position": global_position + Vector2(-half_w, y), "rotation": 90.0})
		slots.append({"position": global_position + Vector2(half_w, y), "rotation": 90.0})
	return slots

func find_nearest_open_perimeter_slot(world_pos: Vector2, max_distance: float = 56.0) -> Dictionary:
	var occupied: Array[Node] = get_tree().get_nodes_in_group("house_walls")
	occupied.append_array(get_tree().get_nodes_in_group("house_doors"))
	var best: Dictionary = {}
	var best_distance: float = max_distance
	for slot: Dictionary in get_perimeter_slots():
		var slot_pos: Vector2 = slot["position"]
		var is_taken: bool = false
		for piece: Node in occupied:
			if not is_instance_valid(piece) or String(piece.get("house_id")) != house_id or not piece is Node2D:
				continue
			if (piece as Node2D).global_position.distance_to(slot_pos) <= 8.0:
				is_taken = true
				break
		if is_taken:
			continue
		var distance: float = world_pos.distance_to(slot_pos)
		if distance <= best_distance:
			best_distance = distance
			best = {"position": slot_pos, "rotation": float(slot["rotation"]), "house_id": house_id}
	return best

func has_valid_enclosure() -> bool:
	var slots: Array[Dictionary] = get_perimeter_slots()
	var pieces: Array[Node] = get_tree().get_nodes_in_group("house_walls")
	pieces.append_array(get_tree().get_nodes_in_group("house_doors"))
	var door_count: int = 0
	for slot: Dictionary in slots:
		var found: Node = null
		for piece: Node in pieces:
			if not is_instance_valid(piece) or not piece is Node2D or String(piece.get("house_id")) != house_id:
				continue
			if (piece as Node2D).global_position.distance_to(slot["position"]) <= 8.0:
				found = piece
				break
		if found == null:
			return false
		if found.is_in_group("house_doors"):
			door_count += 1
	return door_count > 0

func add_batteries_to_house(amount: int) -> bool:
	if amount <= 0 or not is_battery_stash:
		return false
	var base_power: Node = get_tree().get_first_node_in_group("base_power")
	if base_power == null or not base_power.has_method("add_batteries_to_house"):
		return false
	base_power.call("add_batteries_to_house", amount)
	battery_count = int(base_power.get("battery_count"))
	_sync_battery_label()
	return true

func _sync_battery_label() -> void:
	if battery_label != null:
		battery_label.text = "BAT x%d" % battery_count

func get_save_data() -> Dictionary:
	return {
		"house_id": house_id, "scene_path": scene_file_path,
		"x": global_position.x, "y": global_position.y,
		"battery_count": battery_count, "claimed": claimed,
		"has_solar_farm": has_solar_farm, "is_battery_stash": is_battery_stash,
		"construction_enabled": construction_enabled, "room_w": room_size.x,
		"room_h": room_size.y, "has_roof": has_roof,
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	house_id = String(data.get("house_id", house_id))
	battery_count = maxi(int(data.get("battery_count", battery_count)), 0)
	claimed = bool(data.get("claimed", claimed))
	has_solar_farm = bool(data.get("has_solar_farm", has_solar_farm))
	is_battery_stash = bool(data.get("is_battery_stash", is_battery_stash))
	construction_enabled = bool(data.get("construction_enabled", construction_enabled))
	room_size = Vector2i(maxi(int(data.get("room_w", room_size.x)), 2), maxi(int(data.get("room_h", room_size.y)), 2))
	has_roof = bool(data.get("has_roof", has_roof))
	global_position = Vector2(float(data.get("x", global_position.x)), float(data.get("y", global_position.y)))
	if is_node_ready():
		_update_footprint()
		_refresh_visuals()
	_sync_battery_label()
