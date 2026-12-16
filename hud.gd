extends CanvasLayer

signal turret_menu_requested
signal quickbar_slot_requested(slot_index: int)
signal quickbar_item_requested(slot_index: int)

enum BeaconMode { AUTO_NEAREST, SAVE_POINT, WORKBENCH }

@export var pixels_per_meter: float = 16.0
@export var arrived_distance_px: float = 64.0
@export var spawn_anchor_position: Vector2 = Vector2.ZERO
@export var use_spawn_fallback: bool = false
@export var zombie_alert_range_px: float = 420.0
@export var zombie_danger_range_px: float = 180.0

@onready var status_label: Label = $StatusLabel
@onready var quickbar_slots: Array[Button] = [
	$QuickBar/Slot0,
	$QuickBar/Slot1,
	$QuickBar/Slot2,
	$QuickBar/Slot3,
]
@onready var gear_label: Label = $QuickBar/GearLabel
@onready var turret_button: Button = $QuickBar/TurretButton
@onready var resource_summary_label: Label = get_node_or_null("ResourceSummaryLabel") as Label
@onready var beacon_pointer: Control = get_node_or_null("BeaconPointer") as Control
@onready var beacon_label: Label = get_node_or_null("BeaconLabel") as Label
@onready var zombie_alert_label: Label = get_node_or_null("ZombieAlertLabel") as Label
@onready var zombie_alert_flash: CanvasItem = get_node_or_null("ZombieAlertFlash") as CanvasItem
@onready var power_label: Label = get_node_or_null("PowerLabel") as Label

var _scrap: int = 0
var _wood: int = 0
var _selected_slot: int = 0
var _selected_item_name: String = "Gun"
var _wave: int = 0
var _hp: int = 100
var _max_hp: int = 100
var _magazine_ammo: int = 12
var _reserve_ammo: int = 48
var _phase_text: String = "DAY"
var _last_shown_second: int = -1 # -1 = no timer shown
var _game_over: bool = false
var _placement_warning_label: Label = null
var _beacon_update_timer: float = 0.0
var _beacon_mode: int = BeaconMode.AUTO_NEAREST

func _ready() -> void:
	_placement_warning_label = Label.new()
	_placement_warning_label.name = "PlacementWarningLabel"
	_placement_warning_label.position = Vector2(16.0, 162.0)
	_placement_warning_label.size = Vector2(600.0, 28.0)
	_placement_warning_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.32, 1.0))
	_placement_warning_label.add_theme_font_size_override("font_size", 16)
	_placement_warning_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placement_warning_label.visible = false
	add_child(_placement_warning_label)
	if turret_button != null:
		turret_button.pressed.connect(_on_turret_button_pressed)
	for i: int in range(quickbar_slots.size()):
		quickbar_slots[i].pressed.connect(_on_quickbar_slot_pressed.bind(i))
		quickbar_slots[i].gui_input.connect(_on_quickbar_gui_input.bind(i))
	_refresh_label()
	var player: Node = get_tree().get_first_node_in_group("player")
	if player != null and player.has_signal("inventory_changed"):
		player.inventory_changed.connect(update_quickbar)
		update_quickbar(player.inventory_slots)
	_update_beacon_indicator()
	_update_zombie_proximity_cue(_get_player_position())

func set_placement_warning(message: String) -> void:
	if _placement_warning_label == null:
		return
	_placement_warning_label.text = message
	_placement_warning_label.visible = not message.is_empty()

func _process(delta: float) -> void:
	_beacon_update_timer += delta
	if _beacon_update_timer >= 0.2:
		_beacon_update_timer = 0.0
		_update_beacon_indicator()
		_update_zombie_proximity_cue(_get_player_position())

func _get_player_position() -> Vector2:
	var player: Node2D = get_tree().get_first_node_in_group("player") as Node2D
	return player.global_position if player != null and is_instance_valid(player) else Vector2.ZERO

func _update_zombie_proximity_cue(player_pos: Vector2) -> void:
	var nearby_count: int = 0
	var closest_dist_sq: float = INF
	var alert_range_sq: float = zombie_alert_range_px * zombie_alert_range_px
	for node: Node in get_tree().get_nodes_in_group("zombies"):
		var zombie: Node2D = node as Node2D
		if zombie == null or not is_instance_valid(zombie):
			continue
		var dist_sq: float = player_pos.distance_squared_to(zombie.global_position)
		if dist_sq <= alert_range_sq:
			nearby_count += 1
			closest_dist_sq = minf(closest_dist_sq, dist_sq)

	if nearby_count == 0:
		if zombie_alert_label != null:
			zombie_alert_label.text = ""
			zombie_alert_label.hide()
		if zombie_alert_flash != null:
			zombie_alert_flash.hide()
		return

	var closest_dist: float = sqrt(closest_dist_sq)
	var dist_m: int = maxi(1, roundi(closest_dist / maxf(pixels_per_meter, 1.0)))
	var is_danger: bool = closest_dist <= zombie_danger_range_px
	if zombie_alert_label != null:
		zombie_alert_label.show()
		if is_danger:
			zombie_alert_label.text = "DANGER CLOSE! x%d (%dm)" % [nearby_count, dist_m]
			zombie_alert_label.modulate = Color(1.0, 0.35, 0.35, 1.0)
		else:
			zombie_alert_label.text = "Zombies nearby: x%d (%dm)" % [nearby_count, dist_m]
			zombie_alert_label.modulate = Color(1.0, 0.85, 0.35, 1.0)

	if zombie_alert_flash != null:
		var pulse: float = (sin(float(Time.get_ticks_msec()) / 350.0) + 1.0) * 0.5
		var alpha: float = lerpf(0.05, 0.14, pulse) if not is_danger else lerpf(0.14, 0.28, pulse)
		zombie_alert_flash.show()
		zombie_alert_flash.modulate = Color(1.0, 0.28, 0.12, alpha) if is_danger else Color(1.0, 0.72, 0.18, alpha)

func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		_cycle_beacon_mode()
		get_viewport().set_input_as_handled()

func _cycle_beacon_mode() -> void:
	_beacon_mode = (_beacon_mode + 1) % 3
	_update_beacon_indicator()

func _update_beacon_indicator() -> void:
	if beacon_pointer == null:
		return
	var player: Node2D = get_tree().get_first_node_in_group("player") as Node2D
	if player == null or not is_instance_valid(player):
		beacon_pointer.hide()
		if beacon_label != null:
			beacon_label.text = "No beacon"
		return

	var target: Dictionary = _resolve_beacon_target(player.global_position)
	if target.is_empty():
		beacon_pointer.hide()
		if beacon_label != null:
			beacon_label.text = "No beacon"
		return

	var target_pos: Vector2 = target["pos"]
	var target_title: String = String(target["label"])
	var to_target: Vector2 = target_pos - player.global_position
	var dist_px: float = to_target.length()
	if dist_px <= arrived_distance_px:
		beacon_pointer.hide()
		if beacon_label != null:
			beacon_label.text = "%s (here)" % target_title
		return

	beacon_pointer.show()
	beacon_pointer.rotation = to_target.angle()
	if beacon_label != null:
		var dist_m: int = maxi(1, roundi(dist_px / maxf(pixels_per_meter, 1.0)))
		beacon_label.text = "%s: %dm [B]" % [target_title, dist_m]

func _resolve_beacon_target(origin: Vector2) -> Dictionary:
	match _beacon_mode:
		BeaconMode.SAVE_POINT:
			var save_point: Node2D = _find_nearest_in_group("save_points", origin)
			if save_point != null:
				return {"pos": save_point.global_position, "label": "Save Beacon"}
		BeaconMode.WORKBENCH:
			var workbench: Node2D = _find_nearest_in_group("workbenches", origin)
			if workbench != null:
				return {"pos": workbench.global_position, "label": "Workbench"}
		BeaconMode.AUTO_NEAREST:
			var nearest_save_point: Node2D = _find_nearest_in_group("save_points", origin)
			if nearest_save_point != null:
				return {"pos": nearest_save_point.global_position, "label": "Save Beacon"}
			var nearest_workbench: Node2D = _find_nearest_in_group("workbenches", origin)
			if nearest_workbench != null:
				return {"pos": nearest_workbench.global_position, "label": "Workbench"}

	if use_spawn_fallback:
		return {"pos": spawn_anchor_position, "label": "Camp Spawn"}
	return {}

func _find_nearest_in_group(group_name: String, origin: Vector2) -> Node2D:
	var best_node: Node2D = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group(group_name):
		var node_2d: Node2D = node as Node2D
		if node_2d == null or not is_instance_valid(node_2d):
			continue
		var distance: float = origin.distance_squared_to(node_2d.global_position)
		if distance < best_dist:
			best_dist = distance
			best_node = node_2d
	return best_node

func _on_turret_button_pressed() -> void:
	turret_menu_requested.emit()

func _on_quickbar_slot_pressed(slot_index: int) -> void:
	quickbar_slot_requested.emit(slot_index)

func _on_quickbar_gui_input(event: InputEvent, slot_index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		quickbar_item_requested.emit(slot_index)
		get_viewport().set_input_as_handled()

func set_selected_slot(slot_index: int, item_name: String) -> void:
	_selected_slot = slot_index
	_selected_item_name = item_name
	_refresh_quickbar_highlight()
	_refresh_gear_label()

func set_wood(amount: int) -> void:
	if amount == _wood:
		return
	_wood = amount
	_refresh_label()
	_refresh_gear_label()

func update_quickbar(slots: Array[Dictionary]) -> void:
	var scrap_metal_total: int = 0
	var wood_total: int = 0
	var save_beacon_total: int = 0
	var deployable_total: int = 0
	for slot: Dictionary in slots:
		if slot.is_empty():
			continue
		var item_id: String = String(slot.get("id", ""))
		var item_type: String = String(slot.get("type", ""))
		var count: int = int(slot.get("count", 0))
		if item_id == "scrap_metal":
			scrap_metal_total += count
		elif item_id == "wood":
			wood_total += count
		if item_type == "deployable" or item_type == "turret":
			deployable_total += count
			if item_id == "save_point":
				save_beacon_total += count

	for i: int in range(quickbar_slots.size()):
		var button: Button = quickbar_slots[i]
		if i < slots.size() and not slots[i].is_empty():
			button.text = "[%d] %s x%d" % [i + 1, String(slots[i].get("name", "Item")), int(slots[i].get("count", 1))]
		else:
			button.text = "[%d] ---" % (i + 1)
	if resource_summary_label != null:
		resource_summary_label.text = "Scrap Metal: %d | Wood: %d | Beacons: %d | Deployables: %d" % [
			scrap_metal_total,
			wood_total,
			save_beacon_total,
			deployable_total,
		]
	_refresh_quickbar_highlight()
	_refresh_gear_label()

func _refresh_quickbar_highlight() -> void:
	for i: int in range(quickbar_slots.size()):
		quickbar_slots[i].modulate = Color(1.0, 0.82, 0.38, 1.0) if i == _selected_slot else Color.WHITE

func _refresh_gear_label() -> void:
	if gear_label == null:
		return
	var has_gun: bool = player_has_gun()
	gear_label.text = "Hand: %s | Gun: %s | Ammo: %d/%d | Scrap: %d | Wood: %d" % [_selected_item_name, "Ready" if has_gun else "None", _magazine_ammo, _reserve_ammo, _scrap, _wood]

func player_has_gun() -> bool:
	var player: Node = get_tree().get_first_node_in_group("player")
	return player != null and "gun" in player and is_instance_valid(player.get("gun"))

func set_scrap(amount: int) -> void:
	if amount == _scrap:
		return
	_scrap = amount
	_refresh_label()
	_refresh_gear_label()

func set_ammo(magazine_amount: int, reserve_amount: int) -> void:
	if magazine_amount == _magazine_ammo and reserve_amount == _reserve_ammo:
		return
	_magazine_ammo = maxi(magazine_amount, 0)
	_reserve_ammo = maxi(reserve_amount, 0)
	_refresh_gear_label()

func set_power_status(charge: float, capacity: float, batteries: int, solar_panels: int) -> void:
	if power_label == null:
		return
	power_label.text = "Power: %d/%d | Batteries: %d | Solar: %d" % [roundi(charge), roundi(capacity), batteries, solar_panels]

func set_wave(wave_num: int) -> void:
	if wave_num == _wave:
		return
	_wave = wave_num
	_refresh_label()

func set_hp(current_hp: int, max_hp_val: int) -> void:
	if current_hp == _hp and max_hp_val == _max_hp:
		return
	_hp = current_hp
	_max_hp = max_hp_val
	_refresh_label()

func set_phase(phase_name: String, seconds_left: float = -1.0) -> void:
	# Only the displayed whole second matters, so sub-second changes are ignored.
	var shown_second: int = -1 if seconds_left < 0.0 else int(ceil(seconds_left))
	if phase_name == _phase_text and shown_second == _last_shown_second:
		return
	_phase_text = phase_name
	_last_shown_second = shown_second
	_refresh_label()

func set_game_over(is_over: bool) -> void:
	if is_over == _game_over:
		return
	_game_over = is_over
	_refresh_label()

func _refresh_label() -> void:
	if status_label == null:
		return
	var line_1: String = "HP: %d/%d  |  Scrap Metal: %d  |  Wood: %d  |  Wave: %d" % [_hp, _max_hp, _scrap, _wood, _wave]
	var line_2: String = "Phase: %s" % _phase_text
	if _last_shown_second >= 0:
		line_2 += " (%ds)" % _last_shown_second
	if _game_over:
		line_2 += "  |  GAME OVER - Press R to Restart"
	status_label.text = line_1 + "\n" + line_2
