extends CanvasLayer

@export var standard_turret_scene: PackedScene
@export var standard_turret_scrap_cost: int = 25
@export var standard_turret_stack: int = 16
@export var shotgun_turret_scene: PackedScene
@export var shotgun_turret_scrap_cost: int = 40
@export var shotgun_turret_stack: int = 16
@export var workbench_scene: PackedScene
@export var workbench_wood_cost: int = 20
@export var workbench_stack: int = 8
@export var ammo_pack_scrap_cost: int = 10
@export var house_anchor_scene: PackedScene
@export var house_anchor_wood_cost: int = 40
@export var house_anchor_stack: int = 8
@export var house_wall_scene: PackedScene
@export var house_wall_wood_cost: int = 10
@export var house_wall_stack: int = 32
@export var house_door_scene: PackedScene
@export var house_door_wood_cost: int = 8
@export var house_door_stack: int = 8

@onready var panel: Control = $Panel
@onready var craft_standard_btn: Button = $Panel/VBoxContainer/CraftStandardButton
@onready var craft_shotgun_btn: Button = $Panel/VBoxContainer/CraftShotgunButton
@onready var craft_bench_btn: Button = $Panel/VBoxContainer/CraftBenchButton
@onready var craft_ammo_btn: Button = get_node_or_null("Panel/VBoxContainer/CraftAmmoButton") as Button
@onready var build_pieces_btn: Button = get_node_or_null("Panel/VBoxContainer/BuildPiecesButton") as Button
@onready var dismantle_btn: Button = $Panel/VBoxContainer/DismantleButton
@onready var close_btn: Button = $Panel/VBoxContainer/CloseButton
@onready var building_panel: Control = get_node_or_null("BuildingPanel") as Control
@onready var craft_anchor_btn: Button = get_node_or_null("BuildingPanel/VBoxContainer/CraftAnchorButton") as Button
@onready var craft_wall_btn: Button = get_node_or_null("BuildingPanel/VBoxContainer/CraftWallButton") as Button
@onready var craft_door_btn: Button = get_node_or_null("BuildingPanel/VBoxContainer/CraftDoorButton") as Button
@onready var building_back_btn: Button = get_node_or_null("BuildingPanel/VBoxContainer/BackButton") as Button

var _active_workbench: Node = null
var _player: Node = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel.visible = false
	if building_panel != null:
		building_panel.visible = false
	if craft_standard_btn != null:
		craft_standard_btn.pressed.connect(_on_craft_standard_pressed)
		craft_standard_btn.text = "Craft Standard Turret (%d Scrap Metal)" % standard_turret_scrap_cost
	if craft_shotgun_btn != null:
		craft_shotgun_btn.pressed.connect(_on_craft_shotgun_pressed)
		craft_shotgun_btn.text = "Craft Shotgun Turret (%d Scrap Metal)" % shotgun_turret_scrap_cost
	if craft_bench_btn != null:
		craft_bench_btn.pressed.connect(_on_craft_bench_pressed)
		craft_bench_btn.text = "Craft Workbench (%d Wood)" % workbench_wood_cost
	if craft_ammo_btn != null:
		craft_ammo_btn.text = "Craft Ammo Pack (%d Scrap Metal)" % ammo_pack_scrap_cost
		craft_ammo_btn.pressed.connect(_on_craft_ammo_pressed)
	if build_pieces_btn != null:
		build_pieces_btn.pressed.connect(_open_building_menu)
	if craft_anchor_btn != null:
		craft_anchor_btn.pressed.connect(_on_craft_anchor_pressed)
	if craft_wall_btn != null:
		craft_wall_btn.pressed.connect(_on_craft_wall_pressed)
	if craft_door_btn != null:
		craft_door_btn.pressed.connect(_on_craft_door_pressed)
	if building_back_btn != null:
		building_back_btn.pressed.connect(_close_building_menu)
	if dismantle_btn != null:
		dismantle_btn.pressed.connect(_on_dismantle_pressed)
	if close_btn != null:
		close_btn.pressed.connect(close_menu)

func open_for_workbench(bench: Node, player: Node) -> void:
	_active_workbench = bench
	_player = player
	panel.visible = true
	if building_panel != null:
		building_panel.visible = false
	get_tree().paused = true
	if craft_standard_btn != null:
		craft_standard_btn.grab_focus()

func close_menu() -> void:
	panel.visible = false
	if building_panel != null:
		building_panel.visible = false
	_active_workbench = null
	_player = null
	get_tree().paused = false

func _open_building_menu() -> void:
	panel.visible = false
	if building_panel != null:
		building_panel.visible = true
	if craft_anchor_btn != null:
		craft_anchor_btn.grab_focus()

func _close_building_menu() -> void:
	if building_panel != null:
		building_panel.visible = false
	panel.visible = true
	if build_pieces_btn != null:
		build_pieces_btn.grab_focus()

func _craft_with_materials(costs: Dictionary, item_id: String, item_name: String, packed: PackedScene, max_stack: int) -> void:
	if not is_instance_valid(_player) or packed == null:
		return
	if not bool(_player.call("consume_materials", costs)):
		print("Not enough materials to craft %s!" % item_name)
		return
	var added: bool = bool(_player.call("add_item", item_id, item_name, "deployable", 1, max_stack, packed.resource_path))
	if not added:
		for mat_id: Variant in costs.keys():
			var amount: int = int(costs[mat_id])
			if String(mat_id) == "scrap_metal":
				_player.call("add_scrap_metal", amount)
			elif String(mat_id) == "wood":
				_player.call("add_wood", amount)
		print("Inventory full! Refunded materials.")
		return
	print("Crafted %s into inventory." % item_name)

func _on_craft_standard_pressed() -> void:
	_craft_with_materials({"scrap_metal": standard_turret_scrap_cost}, "turret_standard", "Standard Turret", standard_turret_scene, standard_turret_stack)

func _on_craft_shotgun_pressed() -> void:
	_craft_with_materials({"scrap_metal": shotgun_turret_scrap_cost}, "turret_shotgun", "Shotgun Turret", shotgun_turret_scene, shotgun_turret_stack)

func _on_craft_bench_pressed() -> void:
	_craft_with_materials({"wood": workbench_wood_cost}, "workbench", "Workbench", workbench_scene, workbench_stack)

func _on_craft_ammo_pressed() -> void:
	if not is_instance_valid(_player) or not _player.has_method("add_ammo_pack") or not _player.has_method("consume_materials"):
		return
	if not bool(_player.call("consume_materials", {"scrap_metal": ammo_pack_scrap_cost})):
		print("Not enough Scrap Metal to craft Ammo Pack!")
		return
	_player.call("add_ammo_pack", 1)
	print("Crafted Ammo Pack; reserve ammo increased.")

func _on_craft_anchor_pressed() -> void:
	_craft_with_materials({"wood": house_anchor_wood_cost}, "house_anchor", "House Foundation", house_anchor_scene, house_anchor_stack)

func _on_craft_wall_pressed() -> void:
	_craft_with_materials({"wood": house_wall_wood_cost}, "house_wall", "House Wall", house_wall_scene, house_wall_stack)

func _on_craft_door_pressed() -> void:
	_craft_with_materials({"wood": house_door_wood_cost}, "house_door", "House Door", house_door_scene, house_door_stack)

func _on_dismantle_pressed() -> void:
	if is_instance_valid(_active_workbench) and is_instance_valid(_player) and _active_workbench.has_method("dismantle_to_inventory"):
		if not bool(_active_workbench.call("dismantle_to_inventory", _player)):
			return
	close_menu()

func _unhandled_input(event: InputEvent) -> void:
	if panel.visible and event.is_action_pressed("ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()
	elif building_panel != null and building_panel.visible and event.is_action_pressed("ui_cancel"):
		_close_building_menu()
		get_viewport().set_input_as_handled()
