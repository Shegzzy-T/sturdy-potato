extends Node

const SAVE_PATH: String = "user://save_game.json"

var has_pending_load: bool = false
var _pending_data: Dictionary = {}

func has_save_file() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func save_game() -> bool:
	var payload: Dictionary = _collect_world_state()
	var json_text: String = JSON.stringify(payload, "\t")
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager: Could not open %s for writing." % SAVE_PATH)
		return false
	file.store_string(json_text)
	file.close()
	print("Game saved to ", SAVE_PATH)
	return true

func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("SaveManager: Could not open %s for reading." % SAVE_PATH)
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		push_warning("SaveManager: Invalid save JSON format.")
		return false

	_pending_data = parsed as Dictionary
	has_pending_load = true
	get_tree().reload_current_scene()
	return true

func consume_pending_load() -> Dictionary:
	if not has_pending_load:
		return {}
	has_pending_load = false
	var data: Dictionary = _pending_data
	_pending_data = {}
	return data

func _collect_world_state() -> Dictionary:
	var world: Node = _get_world_container()
	var turrets_data: Array[Dictionary] = []
	for turret_node: Node in get_tree().get_nodes_in_group("turrets"):
		if is_instance_valid(turret_node) and turret_node.has_method("get_save_data"):
			turrets_data.append(turret_node.call("get_save_data"))

	var save_points_data: Array[Dictionary] = []
	for save_point: Node in get_tree().get_nodes_in_group("save_points"):
		if is_instance_valid(save_point) and save_point.has_method("get_save_data"):
			save_points_data.append(save_point.call("get_save_data"))

	var workbenches_data: Array[Dictionary] = []
	for workbench: Node in get_tree().get_nodes_in_group("workbenches"):
		if is_instance_valid(workbench) and workbench.has_method("get_save_data"):
			workbenches_data.append(workbench.call("get_save_data"))

	var houses_data: Array[Dictionary] = []
	for house: Node in get_tree().get_nodes_in_group("houses"):
		if is_instance_valid(house) and house.has_method("get_save_data"):
			houses_data.append(house.call("get_save_data"))

	var solar_panels_data: Array[Dictionary] = []
	for panel: Node in get_tree().get_nodes_in_group("solar_panels"):
		if is_instance_valid(panel) and panel.has_method("get_save_data"):
			solar_panels_data.append(panel.call("get_save_data"))

	var player_data: Dictionary = {}
	var player: Node = get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("get_save_data"):
		player_data = player.call("get_save_data")

	var spawner_data: Dictionary = {}
	var phase_data: Dictionary = {}
	var power_data: Dictionary = {}
	var base_power_data: Dictionary = {}
	for state_node: Node in get_tree().get_nodes_in_group("save_state"):
		if not is_instance_valid(state_node) or not state_node.has_method("get_save_data"):
			continue
		if state_node.is_in_group("wave_spawner"):
			spawner_data = state_node.call("get_save_data")
		elif state_node.is_in_group("phase_manager"):
			phase_data = state_node.call("get_save_data")
		elif state_node.is_in_group("power_manager"):
			power_data = state_node.call("get_save_data")
		if state_node.is_in_group("base_power"):
			base_power_data = state_node.call("get_save_data")

	return {
		"version": 1,
		"player": player_data,
		"turrets": turrets_data,
		"save_points": save_points_data,
		"workbenches": workbenches_data,
		"houses": houses_data,
		"solar_panels": solar_panels_data,
		"spawner": spawner_data,
		"phase": phase_data,
		"base_power": base_power_data if not base_power_data.is_empty() else power_data,
		"world_name": String(world.name) if world != null else "Main",
	}

func apply_loaded_state(data: Dictionary) -> void:
	if data.is_empty():
		return

	var world: Node = _get_world_container()
	for existing_turret: Node in get_tree().get_nodes_in_group("turrets"):
		if is_instance_valid(existing_turret):
			existing_turret.queue_free()
	for existing_save_point: Node in get_tree().get_nodes_in_group("save_points"):
		if is_instance_valid(existing_save_point):
			existing_save_point.queue_free()
	for existing_workbench: Node in get_tree().get_nodes_in_group("workbenches"):
		if is_instance_valid(existing_workbench):
			existing_workbench.queue_free()

	_restore_scenes(data.get("turrets", []), world)
	_restore_scenes(data.get("save_points", []), world)
	_restore_scenes(data.get("workbenches", []), world)
	if data.has("houses"):
		for house: Node in get_tree().get_nodes_in_group("houses"):
			if is_instance_valid(house):
				house.queue_free()
		_restore_scenes(data.get("houses", []), world)
	if data.has("solar_panels"):
		for panel: Node in get_tree().get_nodes_in_group("solar_panels"):
			if is_instance_valid(panel):
				panel.queue_free()
		_restore_scenes(data.get("solar_panels", []), world)

	var player: Node = get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("apply_save_data"):
		player.call("apply_save_data", data.get("player", {}))

	var spawner_data: Dictionary = data.get("spawner", {})
	for spawner: Node in get_tree().get_nodes_in_group("wave_spawner"):
		if is_instance_valid(spawner) and spawner.has_method("apply_save_data") and not spawner_data.is_empty():
			spawner.call("apply_save_data", spawner_data)

	var phase_data: Dictionary = data.get("phase", {})
	for phase_manager: Node in get_tree().get_nodes_in_group("phase_manager"):
		if is_instance_valid(phase_manager) and phase_manager.has_method("apply_save_data") and not phase_data.is_empty():
			phase_manager.call("apply_save_data", phase_data)

	var power_data: Dictionary = data.get("base_power", data.get("power", {}))
	var base_power: Node = get_tree().get_first_node_in_group("base_power")
	if base_power == null:
		base_power = get_tree().get_first_node_in_group("power_manager")
	if base_power != null and base_power.has_method("apply_save_data") and not power_data.is_empty():
		base_power.call("apply_save_data", power_data)

func _restore_scenes(entries: Variant, world: Node) -> void:
	if not (entries is Array):
		return
	for item: Variant in entries:
		if not (item is Dictionary):
			continue
		var entry: Dictionary = item as Dictionary
		var path: String = String(entry.get("scene_path", ""))
		if not path.begins_with("res://") or not ResourceLoader.exists(path):
			continue
		var packed: PackedScene = ResourceLoader.load(path) as PackedScene
		if packed == null:
			continue
		var instance: Node = packed.instantiate()
		world.add_child(instance)
		if instance.has_method("apply_save_data"):
			instance.call("apply_save_data", entry)

func _get_world_container() -> Node:
	for node: Node in get_tree().get_nodes_in_group("world"):
		if is_instance_valid(node):
			return node
	var scene: Node = get_tree().current_scene
	if scene == null:
		return get_tree().root
	var world: Node = scene.get_node_or_null("World")
	return world if world != null else scene
