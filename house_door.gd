extends StaticBody2D

@export var house_id: String = ""
@export var hit_points: int = 150
@export var is_open: bool = false

@onready var collision_shape: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var door_visual: CanvasItem = get_node_or_null("DoorVisual") as CanvasItem

func _ready() -> void:
	add_to_group("house_doors")
	_apply_door_state()

func interact(_player: Node) -> void:
	is_open = not is_open
	_apply_door_state()
	print("Door %s." % ("opened" if is_open else "closed"))

func _apply_door_state() -> void:
	if collision_shape != null:
		collision_shape.set_deferred("disabled", is_open)
	if door_visual != null:
		door_visual.modulate = Color(0.65, 0.85, 0.62, 0.65) if is_open else Color.WHITE

func take_damage(amount: int) -> void:
	hit_points = maxi(hit_points - maxi(amount, 0), 0)
	if hit_points <= 0:
		remove_from_group("house_doors")
		queue_free()

func get_save_data() -> Dictionary:
	return {"scene_path": scene_file_path, "house_id": house_id, "x": global_position.x, "y": global_position.y, "rotation": global_rotation, "hit_points": hit_points, "is_open": is_open}

func apply_save_data(data: Dictionary) -> void:
	house_id = String(data.get("house_id", house_id))
	hit_points = maxi(int(data.get("hit_points", hit_points)), 1)
	is_open = bool(data.get("is_open", is_open))
	global_position = Vector2(float(data.get("x", global_position.x)), float(data.get("y", global_position.y)))
	global_rotation = float(data.get("rotation", global_rotation))
	if is_node_ready():
		_apply_door_state()
