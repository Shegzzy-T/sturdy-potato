extends Area2D

@export var bench_item_id: String = "workbench"
@export var bench_item_name: String = "Workbench"
@export var bench_max_stack: int = 8

func _ready() -> void:
	add_to_group("workbenches")

func interact(player: Node) -> void:
	var menu: Node = get_tree().current_scene.get_node_or_null("WorkbenchMenu")
	if menu != null and menu.has_method("open_for_workbench"):
		menu.call("open_for_workbench", self, player)
	else:
		print("WorkbenchMenu not found in current scene.")

func dismantle_to_inventory(player: Node) -> bool:
	if player == null or not player.has_method("add_item"):
		return false
	var added: bool = bool(player.call("add_item", bench_item_id, bench_item_name, "deployable", 1, bench_max_stack, scene_file_path))
	if not added:
		print("Inventory full! Could not dismantle workbench.")
		return false
	remove_from_group("workbenches")
	queue_free()
	print("Dismantled %s into inventory." % bench_item_name)
	return true

func get_save_data() -> Dictionary:
	return {"scene_path": scene_file_path, "x": global_position.x, "y": global_position.y}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	set_deferred("global_position", Vector2(float(data.get("x", global_position.x)), float(data.get("y", global_position.y))))
