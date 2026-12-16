extends Area2D

@export var interact_range: float = 72.0
@export var scrap_cost: int = 25

func _ready() -> void:
	add_to_group("save_points")

func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F5:
			_try_save()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F9 and _is_player_nearby():
			_try_load()
			get_viewport().set_input_as_handled()
			return


func interact(player: Node) -> void:
	var player_2d: Node2D = player as Node2D
	if player_2d == null or global_position.distance_to(player_2d.global_position) > interact_range:
		return
	_try_save()

func _try_pickup() -> void:
	var player: Node = get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("add_save_point"):
		return
	var player_2d: Node2D = player as Node2D
	if player_2d == null:
		return
	var nearest_point: Node2D = self
	var nearest_distance: float = global_position.distance_to(player_2d.global_position)
	for candidate: Node in get_tree().get_nodes_in_group("save_points"):
		if candidate is Node2D and is_instance_valid(candidate):
			var distance: float = (candidate as Node2D).global_position.distance_to(player_2d.global_position)
			if distance < nearest_distance:
				nearest_distance = distance
				nearest_point = candidate as Node2D
	if nearest_point != self:
		return
	if bool(player.call("add_save_point", 1)):
		remove_from_group("save_points")
		queue_free()
	else:
		print("Inventory is full; cannot pick up the save beacon.")

func _is_player_nearby() -> bool:
	var player: Node2D = get_tree().get_first_node_in_group("player") as Node2D
	return player != null and global_position.distance_to(player.global_position) <= interact_range

func _try_save() -> void:
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager != null and save_manager.has_method("save_game"):
		if not bool(save_manager.call("save_game")):
			push_warning("Save point could not write the save file.")

func _try_load() -> void:
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager == null or not save_manager.has_method("load_game"):
		return
	if not bool(save_manager.call("load_game")):
		print("No valid save file found.")

func get_save_data() -> Dictionary:
	return {
		"scene_path": scene_file_path,
		"x": global_position.x,
		"y": global_position.y,
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	var target_x: float = float(data.get("x", global_position.x))
	var target_y: float = float(data.get("y", global_position.y))
	set_deferred("global_position", Vector2(target_x, target_y))
