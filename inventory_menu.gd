extends CanvasLayer

@onready var panel: Control = $Panel
@onready var grid: GridContainer = $Panel/VBoxContainer/GridContainer
@onready var info_label: Label = $Panel/VBoxContainer/InfoLabel
@onready var use_button: Button = $Panel/VBoxContainer/Buttons/UseButton
@onready var hotbar_button: Button = $Panel/VBoxContainer/Buttons/ToHotbarButton
@onready var close_button: Button = $Panel/VBoxContainer/Buttons/CloseButton

var _player: Node = null
var _selected_index: int = -1
var _slot_buttons: Array[Button] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel.visible = false
	for i: int in range(grid.get_child_count()):
		var button: Button = grid.get_child(i) as Button
		if button != null:
			_slot_buttons.append(button)
			button.pressed.connect(_on_slot_pressed.bind(i))
			button.gui_input.connect(_on_slot_gui_input.bind(i))
			button.set_drag_forwarding(_get_slot_drag_data.bind(i), _can_drop_on_slot.bind(i), _drop_on_slot.bind(i))
	use_button.pressed.connect(_on_use_pressed)
	hotbar_button.pressed.connect(_on_hotbar_pressed)
	close_button.pressed.connect(close_menu)
	_find_player()
	if _player != null and _player.has_signal("inventory_changed"):
		_player.inventory_changed.connect(_refresh_slots)
		_refresh_slots(_player.inventory_slots)

func _find_player() -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player")

func toggle_menu() -> void:
	if panel.visible:
		close_menu()
	else:
		open_menu()

func open_menu() -> void:
	_find_player()
	if get_tree().paused:
		return
	panel.visible = true
	get_tree().paused = true
	if _player != null and "inventory_slots" in _player:
		_refresh_slots(_player.get("inventory_slots"))
	if not _slot_buttons.is_empty():
		_slot_buttons[0].grab_focus()

func close_menu() -> void:
	panel.visible = false
	_selected_index = -1
	if get_tree().paused:
		get_tree().paused = false

func _refresh_slots(slots: Array[Dictionary]) -> void:
	for i: int in range(_slot_buttons.size()):
		var button: Button = _slot_buttons[i]
		var prefix: String = "[%d] " % (i + 1) if i < 4 else ""
		button.modulate = Color(1.0, 0.82, 0.38, 1.0) if i == int(_player.get("selected_hotbar_index")) else Color.WHITE
		if i < slots.size() and not slots[i].is_empty():
			button.text = "%s%s x%d" % [prefix, String(slots[i].get("name", "Item")), int(slots[i].get("count", 1))]
		else:
			button.text = "%sEmpty" % prefix
	_update_selection_info()

func _on_slot_pressed(index: int) -> void:
	_selected_index = index
	_update_selection_info()

func _update_selection_info() -> void:
	_find_player()
	if _player == null or not ("inventory_slots" in _player):
		info_label.text = "Inventory unavailable"
		use_button.disabled = true
		hotbar_button.disabled = true
		return
	var slots: Array[Dictionary] = _player.get("inventory_slots")
	if _selected_index < 0 or _selected_index >= slots.size() or slots[_selected_index].is_empty():
		info_label.text = "Select a slot to inspect it.\nHold left-click and drag items between slots."
		use_button.disabled = true
		hotbar_button.disabled = true
		return
	var slot: Dictionary = slots[_selected_index]
	var item_type: String = String(slot.get("type", "item"))
	info_label.text = "%s (x%d)\n%s" % [String(slot.get("name", "Item")), int(slot.get("count", 1)), item_type.capitalize()]
	use_button.text = "Select / Hold"
	use_button.disabled = false
	hotbar_button.disabled = _selected_index < 4

func _on_use_pressed() -> void:
	_find_player()
	if _player != null and _selected_index >= 0 and _player.has_method("select_inventory_slot"):
		var slot_to_select: int = _selected_index
		close_menu()
		_player.call("select_inventory_slot", slot_to_select)

# --- Drag and drop: press and hold left click on a slot, move, release over any slot. ---

func _get_slot_drag_data(_at_position: Vector2, from_index: int) -> Variant:
	_find_player()
	if _player == null or not ("inventory_slots" in _player):
		return null
	var slots: Array[Dictionary] = _player.get("inventory_slots")
	if from_index < 0 or from_index >= slots.size() or slots[from_index].is_empty():
		return null
	var slot: Dictionary = slots[from_index]
	var preview: Label = Label.new()
	preview.text = "%s x%d" % [String(slot.get("name", "Item")), int(slot.get("count", 1))]
	preview.modulate = Color(1.0, 1.0, 1.0, 0.85)
	preview.add_theme_color_override("font_outline_color", Color.BLACK)
	preview.add_theme_constant_override("outline_size", 6)
	_slot_buttons[from_index].set_drag_preview(preview)
	return {"kind": "inventory_slot", "from": from_index}

func _can_drop_on_slot(_at_position: Vector2, data: Variant, to_index: int) -> bool:
	return data is Dictionary and data.get("kind", "") == "inventory_slot" and int(data.get("from", -1)) != to_index

func _drop_on_slot(_at_position: Vector2, data: Variant, to_index: int) -> void:
	if not (data is Dictionary) or data.get("kind", "") != "inventory_slot":
		return
	_find_player()
	if _player == null or not _player.has_method("move_inventory_slot"):
		return
	_selected_index = to_index
	_player.call("move_inventory_slot", int(data.get("from", -1)), to_index)

func _on_slot_gui_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_find_player()
		if _player != null and _player.has_method("use_slot_item"):
			close_menu()
			_player.call("select_inventory_slot", index)
			_player.call("use_slot_item", index)
			get_viewport().set_input_as_handled()

func _on_hotbar_pressed() -> void:
	_find_player()
	if _player == null or _selected_index < 4 or not _player.has_method("move_slot_to_hotbar"):
		return
	if bool(_player.call("move_slot_to_hotbar", _selected_index)):
		_refresh_slots(_player.get("inventory_slots"))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_I or event.keycode == KEY_TAB):
		if not panel.visible and get_tree().paused:
			return
		toggle_menu()
		get_viewport().set_input_as_handled()
	elif panel.visible and event.is_action_pressed("ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()
