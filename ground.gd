extends Node2D

@export var ground_texture: Texture2D
@export var ground_size: Vector2 = Vector2(4096.0, 4096.0)
@export var tile_size: float = 64.0
@export var ground_tint: Color = Color(0.82, 0.9, 0.78, 1.0)

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()

func _process(_delta: float) -> void:
	var player: Node2D = get_tree().get_first_node_in_group("player") as Node2D
	if player == null or not is_instance_valid(player) or tile_size <= 0.0:
		return
	var snapped_anchor := Vector2(
		floor(player.global_position.x / tile_size) * tile_size,
		floor(player.global_position.y / tile_size) * tile_size
	)
	if global_position != snapped_anchor:
		global_position = snapped_anchor

func _draw() -> void:
	if ground_texture == null:
		return
	draw_texture_rect(ground_texture, Rect2(-ground_size * 0.5, ground_size), true, ground_tint)
