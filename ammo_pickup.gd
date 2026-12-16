extends Area2D

@export var packs: int = 1

var _collected: bool = false

func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if _collected or body == null or not body.is_in_group("player"):
		return
	if not body.has_method("add_ammo_pack"):
		return
	body.call("add_ammo_pack", packs)
	_collected = true
	queue_free()
