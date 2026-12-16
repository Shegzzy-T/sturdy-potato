extends Area2D

@export var heal_amount: int = 50
@export var heal_to_full: bool = false
@export var pickup_name: String = "Medkit (+50 HP)"

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("player") or not body.has_method("add_item"):
		return
	var item_id: String = "full_heal_kit" if heal_to_full else "medkit"
	if bool(body.call("add_item", item_id, pickup_name, "consumable", 1, 16)):
		print("Added ", pickup_name, " to inventory.")
		queue_free()
	else:
		print("Inventory is full; cannot pick up ", pickup_name, ".")
