extends Node2D

@export var panel_id: String = "starter_solar_panel"
@export var register_with_base_power: bool = false

func _ready() -> void:
	if not is_in_group("solar_panels"):
		add_to_group("solar_panels")
	if register_with_base_power:
		var base_power: Node = get_tree().get_first_node_in_group("base_power")
		if base_power != null and base_power.has_method("add_solar_panel"):
			base_power.call("add_solar_panel", 1)

func get_save_data() -> Dictionary:
	return {
		"panel_id": panel_id,
		"scene_path": scene_file_path,
		"x": global_position.x,
		"y": global_position.y,
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	panel_id = String(data.get("panel_id", panel_id))
	set_deferred("global_position", Vector2(float(data.get("x", global_position.x)), float(data.get("y", global_position.y))))
