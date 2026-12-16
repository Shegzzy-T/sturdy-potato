extends Area2D

@export var material_id: String = "scrap_metal"
@export var item_name: String = "Scrap Metal"
@export var amount: int = 5
@export var max_stack: int = 99

var _collected: bool = false

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	var visual: Polygon2D = get_node_or_null("Visual") as Polygon2D
	if visual != null:
		visual.color = Color(0.65, 0.72, 0.76, 1) if material_id == "scrap_metal" else Color(0.48, 0.29, 0.14, 1)

func _on_body_entered(body: Node2D) -> void:
	if _collected or body == null or not body.is_in_group("player") or not body.has_method("add_item"):
		return
	var ok: bool = bool(body.call("add_item", material_id, item_name, "material", amount, max_stack, ""))
	if ok:
		_collected = true
		queue_free()
