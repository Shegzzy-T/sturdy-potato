extends CanvasLayer

signal turret_selected(turret_scene: PackedScene)
signal menu_closed

@export var standard_turret_scene: PackedScene
@export var shotgun_turret_scene: PackedScene

@onready var panel: Control = $Panel
@onready var standard_button: Button = $Panel/VBoxContainer/StandardButton
@onready var shotgun_button: Button = $Panel/VBoxContainer/ShotgunButton
@onready var close_button: Button = $Panel/VBoxContainer/CloseButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel.visible = false
	standard_button.text = _turret_button_text(standard_turret_scene, "Standard Turret")
	shotgun_button.text = _turret_button_text(shotgun_turret_scene, "Shotgun Turret")
	standard_button.disabled = standard_turret_scene == null
	shotgun_button.disabled = shotgun_turret_scene == null
	standard_button.pressed.connect(_on_standard_pressed)
	shotgun_button.pressed.connect(_on_shotgun_pressed)
	close_button.pressed.connect(close_menu)

func open_menu() -> void:
	if get_tree().paused:
		return
	panel.visible = true
	get_tree().paused = true
	standard_button.grab_focus()

func close_menu() -> void:
	if not panel.visible:
		return
	panel.visible = false
	get_tree().paused = false
	menu_closed.emit()

func _on_standard_pressed() -> void:
	if standard_turret_scene != null:
		turret_selected.emit(standard_turret_scene)
	close_menu()

func _on_shotgun_pressed() -> void:
	if shotgun_turret_scene != null:
		turret_selected.emit(shotgun_turret_scene)
	close_menu()

func _turret_button_text(turret_scene: PackedScene, fallback_name: String) -> String:
	if turret_scene == null:
		return "%s (Unavailable)" % fallback_name
	var preview: Node = turret_scene.instantiate()
	if preview == null:
		return "%s (Unavailable)" % fallback_name
	var turret_label: String = String(preview.get("turret_name")) if "turret_name" in preview else fallback_name
	var cost: int = int(preview.get("scrap_cost")) if "scrap_cost" in preview else 0
	preview.free()
	return "%s — %d Scrap" % [turret_label, cost]

func _unhandled_input(event: InputEvent) -> void:
	if panel.visible and event.is_action_pressed("ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()
