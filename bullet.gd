extends Area2D

@export var speed: float = 650.0
@export var damage: int = 25
@export var max_range: float = 520.0
@export var lifetime: float = 2.0

var _traveled: float = 0.0

func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	# Auto-delete bullet after lifetime so stray bullets don't linger forever
	get_tree().create_timer(lifetime).timeout.connect(queue_free)

func _physics_process(delta: float) -> void:
	var step_vec: Vector2 = Vector2.from_angle(global_rotation) * speed * delta
	global_position += step_vec
	_traveled += step_vec.length()
	if _traveled >= max_range:
		queue_free()

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("zombies") and body.has_method("take_damage"):
		body.take_damage(damage)
		queue_free()
