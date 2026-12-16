extends StaticBody2D

@export var house_id: String = ""
@export var hit_points: int = 150

func _ready() -> void:
	add_to_group("house_walls")

func take_damage(amount: int) -> void:
	hit_points = maxi(hit_points - maxi(amount, 0), 0)
	if hit_points <= 0:
		remove_from_group("house_walls")
		queue_free()

func get_save_data() -> Dictionary:
	return {"scene_path": scene_file_path, "house_id": house_id, "x": global_position.x, "y": global_position.y, "rotation": global_rotation, "hit_points": hit_points}

func apply_save_data(data: Dictionary) -> void:
	house_id = String(data.get("house_id", house_id))
	hit_points = maxi(int(data.get("hit_points", hit_points)), 1)
	global_position = Vector2(float(data.get("x", global_position.x)), float(data.get("y", global_position.y)))
	global_rotation = float(data.get("rotation", global_rotation))
