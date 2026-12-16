extends CharacterBody2D

@export var speed: float = 200.0
@export var max_place_distance: float = 220.0
@export var bullet_scene: PackedScene
@export var bullet_damage: int = 35
@export var bullet_max_range: float = 560.0
@export var zombie_cue_range: float = 420.0
@export var zombie_cue_cooldown: float = 4.0
@export var zombie_cue_stream: AudioStream
@export var save_point_scene: PackedScene
@export var save_point_place_distance: float = 160.0
@export var fire_cooldown: float = 0.2
@export var gun_pickup_range: float = 64.0
@export var max_hp: int = 100
@export var invuln_time: float = 0.6
@export var speed_boost_multiplier: float = 1.35
@export var speed_boost_duration: float = 5.0
@export var magazine_size: int = 12
@export var starting_reserve_ammo: int = 48
@export var ammo_per_pack: int = 25
@export var reload_duration: float = 0.85
@export var deploy_ghost_script: Script = preload("res://deploy_ghost.gd")

@onready var gun: Node2D = get_node_or_null("Gun") as Node2D

var scrap: int = 0
var saved_save_points: int = 0
var hp: int = 100
var magazine_ammo: int = 12
var reserve_ammo: int = 48
var _speed_boost_timer: float = 0.0
var _is_reloading: bool = false
var _reload_timer: float = 0.0
var _dry_fire_notified: bool = false
var _zombie_cue_timer: float = 0.0
var _cue_check_timer: float = 0.0
var _cue_player: AudioStreamPlayer = null
var _can_shoot: bool = true
var _is_dead: bool = false
var _invuln_timer: float = 0.0
var _selected_turret_scene: PackedScene = null
var _placement_scene: PackedScene = null
var _placement_slot_index: int = -1
var _placement_costed_turret: bool = false
var _placement_range: float = 220.0
var _deploy_ghost: Node2D = null

func _ready() -> void:
	_setup_deploy_ghost()
	_setup_zombie_cue_audio()
	magazine_size = maxi(magazine_size, 1)
	magazine_ammo = clampi(magazine_size, 0, magazine_size)
	reserve_ammo = maxi(starting_reserve_ammo, 0)
	_init_inventory()
	hp = max_hp
	if is_instance_valid(gun):
		gun.position = Vector2(24.0, -16.0)
		add_item(GUN_ITEM_ID, "Gun", "weapon", 1, 1, "res://gun.tscn")
	selected_hotbar_index = 0
	var turret_menu: Node = get_tree().current_scene.get_node_or_null("TurretMenu")
	if turret_menu != null and turret_menu.has_signal("turret_selected"):
		turret_menu.connect("turret_selected", Callable(self, "_on_turret_selected"))
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_signal("turret_menu_requested"):
		hud.connect("turret_menu_requested", Callable(self, "_open_turret_menu"))
	if hud != null and hud.has_signal("quickbar_slot_requested"):
		hud.connect("quickbar_slot_requested", Callable(self, "select_inventory_slot"))	
	if hud != null and hud.has_signal("quickbar_item_requested"):
		hud.connect("quickbar_item_requested", Callable(self, "use_slot_item"))
	_sync_hud_scrap()
	_sync_hud_hp()
	_sync_hud_ammo()
	_emit_inventory_changed()
	_sync_selected_hand()

func _process(delta: float) -> void:
	if _is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_finish_reload()
	_update_zombie_audio_cue(delta)

func _setup_zombie_cue_audio() -> void:
	_cue_player = AudioStreamPlayer.new()
	_cue_player.name = "ZombieProximityCue"
	_cue_player.bus = "Master"
	_cue_player.volume_db = -12.0
	_cue_player.stream = zombie_cue_stream if zombie_cue_stream != null else _make_low_warning_tone()
	add_child(_cue_player)

func _update_zombie_audio_cue(delta: float) -> void:
	if _zombie_cue_timer > 0.0:
		_zombie_cue_timer = maxf(_zombie_cue_timer - delta, 0.0)
	_cue_check_timer += delta
	if _cue_check_timer < 0.2:
		return
	_cue_check_timer = 0.0
	if _zombie_cue_timer > 0.0 or _cue_player == null or _is_dead:
		return
	var max_dist_sq: float = zombie_cue_range * zombie_cue_range
	for node: Node in get_tree().get_nodes_in_group("zombies"):
		var zombie: Node2D = node as Node2D
		if zombie == null or not is_instance_valid(zombie):
			continue
		if global_position.distance_squared_to(zombie.global_position) <= max_dist_sq:
			_cue_player.play()
			_zombie_cue_timer = maxf(zombie_cue_cooldown, 0.0)
			return

func _make_low_warning_tone() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration: float = 0.22
	var sample_count: int = int(sample_rate * duration)
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	var samples: PackedByteArray = PackedByteArray()
	samples.resize(sample_count)
	for i: int in range(sample_count):
		var t: float = float(i) / float(sample_rate)
		var progress: float = float(i) / float(sample_count)
		var envelope: float = 1.0 - progress
		var frequency: float = lerpf(135.0, 82.0, progress)
		var wave_value: float = sin(TAU * frequency * t) * 0.35 * envelope
		samples[i] = clampi(int((wave_value + 0.5) * 255.0), 0, 255)
	wav.data = samples
	return wav

func _physics_process(delta: float) -> void:
	if _is_dead:
		velocity = Vector2.ZERO
		move_and_slide()
		return

	if _invuln_timer > 0.0:
		_invuln_timer = maxf(_invuln_timer - delta, 0.0)
	if _speed_boost_timer > 0.0:
		_speed_boost_timer = maxf(_speed_boost_timer - delta, 0.0)

	var active_speed: float = speed * (speed_boost_multiplier if _speed_boost_timer > 0.0 else 1.0)
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity = input_dir * active_speed
	move_and_slide()
	look_at(get_global_mouse_position())

	if not _is_in_placement_mode() and _is_weapon_selected() and Input.is_action_pressed("shoot") and _can_shoot and is_instance_valid(gun):
		_shoot()

func add_scrap(amount: int) -> void:
	add_scrap_metal(amount)
	_sync_hud_scrap()

func spend_scrap(amount: int) -> bool:
	var ok: bool = consume_materials({"scrap_metal": amount})
	_sync_hud_scrap()
	return ok

func get_item_count(item_id: String) -> int:
	var total: int = 0
	for slot: Dictionary in inventory_slots:
		if not slot.is_empty() and String(slot.get("id", "")) == item_id:
			total += maxi(int(slot.get("count", 0)), 0)
	return total

func has_materials(requirements: Dictionary) -> bool:
	for item_id: Variant in requirements.keys():
		var needed: int = int(requirements[item_id])
		if needed < 0 or get_item_count(String(item_id)) < needed:
			return false
	return true

func consume_materials(requirements: Dictionary) -> bool:
	if not has_materials(requirements):
		return false
	for item_id: Variant in requirements.keys():
		var id_str: String = String(item_id)
		var remaining: int = int(requirements[item_id])
		for i: int in range(INVENTORY_SIZE):
			if remaining <= 0:
				break
			var slot: Dictionary = inventory_slots[i]
			if slot.is_empty() or String(slot.get("id", "")) != id_str:
				continue
			var current: int = int(slot.get("count", 0))
			var taken: int = mini(current, remaining)
			remaining -= taken
			if current == taken:
				inventory_slots[i] = {}
			else:
				slot["count"] = current - taken
	_sync_saved_save_point_count()
	_sync_hud_scrap()
	_emit_inventory_changed()
	return true

func add_scrap_metal(amount: int) -> bool:
	return add_item("scrap_metal", "Scrap Metal", "material", amount, MATERIAL_MAX_STACK)

func add_wood(amount: int) -> bool:
	return add_item("wood", "Wood", "material", amount, MATERIAL_MAX_STACK)

func add_ammo_pack(packs: int = 1) -> void:
	var gained: int = maxi(packs, 1) * maxi(ammo_per_pack, 0)
	reserve_ammo += gained
	_dry_fire_notified = false
	_sync_hud_ammo()
	print("Picked up ammo (+%d reserve). Mag: %d/%d | Reserve: %d" % [gained, magazine_ammo, magazine_size, reserve_ammo])

func start_reload() -> void:
	if _is_reloading or _is_dead or magazine_ammo >= magazine_size:
		return
	if reserve_ammo <= 0:
		print("No reserve ammo left to reload!")
		return
	_is_reloading = true
	_reload_timer = maxf(reload_duration, 0.0)
	print("Reloading...")
	if _reload_timer == 0.0:
		_finish_reload()

func _finish_reload() -> void:
	_is_reloading = false
	var needed: int = magazine_size - magazine_ammo
	var load_amount: int = mini(needed, reserve_ammo)
	magazine_ammo += load_amount
	reserve_ammo -= load_amount
	_dry_fire_notified = false
	_sync_hud_ammo()
	print("Reloaded! Mag: %d/%d | Reserve: %d" % [magazine_ammo, magazine_size, reserve_ammo])

func apply_healing(amount: int, heal_to_full: bool = false) -> bool:
	if _is_dead or hp >= max_hp:
		return false
	hp = max_hp if heal_to_full else mini(hp + maxi(amount, 0), max_hp)
	_sync_hud_hp()
	print("Player healed: ", hp, "/", max_hp)
	return true

func take_damage(amount: int) -> void:
	if _is_dead or _invuln_timer > 0.0:
		return

	hp = max(hp - amount, 0)
	_invuln_timer = invuln_time
	_sync_hud_hp()
	print("Player HP: ", hp, "/", max_hp)

	if hp <= 0:
		_die()

func _die() -> void:
	_is_dead = true
	_cancel_deploy_placement()
	print("Player defeated! Press F9 to restart.")
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_game_over"):
		hud.set_game_over(true)

func _sync_hud_scrap() -> void:
	scrap = get_item_count("scrap_metal")
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_scrap"):
		hud.set_scrap(scrap)
	if hud != null and hud.has_method("set_wood"):
		hud.set_wood(get_item_count("wood"))

func _sync_hud_hp() -> void:
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_hp"):
		hud.set_hp(hp, max_hp)

func _sync_hud_ammo() -> void:
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_ammo"):
		hud.call("set_ammo", magazine_ammo, reserve_ammo)

func _unhandled_input(event: InputEvent) -> void:
	if _is_dead:
		if event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9):
			get_tree().reload_current_scene()
		return
	if get_tree().paused:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and _is_in_placement_mode():
			_confirm_deploy_placement()
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if _is_in_placement_mode():
				_cancel_deploy_placement()
			else:
				use_slot_item(selected_hotbar_index)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_inventory_selection(-1)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_inventory_selection(1)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_cancel") and _selected_turret_scene != null:
		_cancel_deploy_placement()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and _is_in_placement_mode():
		_cancel_deploy_placement()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			start_reload()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_E:
			_interact_nearby()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_X:
			_pickup_nearby_world_item()
			get_viewport().set_input_as_handled()
			return
		if event.keycode >= KEY_1 and event.keycode <= KEY_4:
			select_inventory_slot(int(event.keycode - KEY_1))
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("pickup_drop_gun"):
		_pickup_or_drop_gun()


func select_inventory_slot(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= INVENTORY_SIZE:
		return
	if _is_in_placement_mode():
		_cancel_deploy_placement()
	selected_hotbar_index = slot_index
	var slot: Dictionary = inventory_slots[slot_index]
	if not slot.is_empty() and String(slot.get("type", "")) == "weapon":
		_equip_gun_if_needed()
	elif is_instance_valid(gun):
		gun.visible = false
	_sync_selected_hand()

func _cycle_inventory_selection(direction: int) -> void:
	if inventory_slots.is_empty():
		return
	var next_index: int = selected_hotbar_index
	for _step: int in range(INVENTORY_SIZE):
		next_index = posmod(next_index + direction, INVENTORY_SIZE)
		if not inventory_slots[next_index].is_empty():
			select_inventory_slot(next_index)
			return

func _sync_selected_hand() -> void:
	var selected_name: String = "Empty"
	if selected_hotbar_index >= 0 and selected_hotbar_index < inventory_slots.size() and not inventory_slots[selected_hotbar_index].is_empty():
		selected_name = String(inventory_slots[selected_hotbar_index].get("name", "Item"))
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_selected_slot"):
		hud.call("set_selected_slot", selected_hotbar_index, selected_name)

func _is_weapon_selected() -> bool:
	if selected_hotbar_index < 0 or selected_hotbar_index >= inventory_slots.size():
		return false
	return String(inventory_slots[selected_hotbar_index].get("type", "")) == "weapon" and is_instance_valid(gun) and gun.visible

func _equip_gun_if_needed() -> void:
	if not is_instance_valid(gun):
		var packed: PackedScene = load("res://gun.tscn") as PackedScene
		if packed == null:
			return
		gun = packed.instantiate() as Node2D
		if gun == null:
			return
		add_child(gun)
	gun.position = Vector2(24.0, -16.0)
	gun.rotation = 0.0
	gun.visible = true

func _interact_nearby() -> void:
	var nearest_save_point: Node = null
	var nearest_distance: float = 72.0
	for candidate: Node in get_tree().get_nodes_in_group("save_points"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var distance: float = global_position.distance_to((candidate as Node2D).global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_save_point = candidate
	if nearest_save_point != null and nearest_save_point.has_method("interact"):
		nearest_save_point.call("interact", self)
		return
	var nearest_workbench: Node2D = null
	nearest_distance = 72.0
	for candidate: Node in get_tree().get_nodes_in_group("workbenches"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var distance: float = global_position.distance_to((candidate as Node2D).global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_workbench = candidate as Node2D
	if nearest_workbench != null and nearest_workbench.has_method("interact"):
		nearest_workbench.call("interact", self)
		return
	var nearest_door: Node2D = null
	nearest_distance = 56.0
	for candidate: Node in get_tree().get_nodes_in_group("house_doors"):
		var door: Node2D = candidate as Node2D
		if door == null or not is_instance_valid(door) or not door.has_method("interact"):
			continue
		var distance: float = global_position.distance_to(door.global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_door = door
	if nearest_door != null:
		nearest_door.call("interact", self)
		return
	var nearest_house: Node2D = null
	nearest_distance = 96.0
	for candidate: Node in get_tree().get_nodes_in_group("houses"):
		var house: Node2D = candidate as Node2D
		if house == null or not is_instance_valid(house):
			continue
		var distance: float = global_position.distance_to(house.global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_house = house
	if nearest_house != null and nearest_house.has_method("interact"):
		nearest_house.call("interact", self)
		return
	if _pick_up_dropped_gun():
		return
	_pickup_nearby_world_item()
func _pickup_nearby_world_item() -> void:
	var pickup_range: float = 80.0
	var nearest_item: Node2D = null
	var nearest_kind: String = ""
	var nearest_distance: float = pickup_range
	for save_point: Node in get_tree().get_nodes_in_group("save_points"):
		if not save_point is Node2D or not is_instance_valid(save_point):
			continue
		var distance: float = global_position.distance_to((save_point as Node2D).global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_item = save_point as Node2D
			nearest_kind = "save_point"
	for turret: Node in get_tree().get_nodes_in_group("turrets"):
		if not turret is Node2D or not is_instance_valid(turret):
			continue
		var distance: float = global_position.distance_to((turret as Node2D).global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_item = turret as Node2D
			nearest_kind = "turret"
	if nearest_item == null:
		print("No beacon or turret nearby to pick up.")
		return
	if nearest_kind == "save_point":
		if add_save_point(1):
			nearest_item.remove_from_group("save_points")
			nearest_item.queue_free()
			print("Picked up a Save Beacon.")
		else:
			print("Inventory is full; cannot pick up the save beacon.")
		return

	var scene_path: String = nearest_item.scene_file_path
	if not scene_path.begins_with("res://"):
		print("This turret has no saved scene to store.")
		return
	var item_name: String = String(nearest_item.get("turret_name")) if "turret_name" in nearest_item else "Turret"
	var scene_basename: String = scene_path.get_file().get_basename().to_lower()
	var item_id: String = "turret_" + scene_basename
	if scene_basename == "shotgun_turret":
		item_id = "turret_shotgun"
	elif scene_basename == "turret":
		item_id = "turret_standard"
	if add_item(item_id, item_name, "deployable", 1, 16, scene_path):
		nearest_item.remove_from_group("turrets")
		nearest_item.queue_free()
		print("Picked up %s." % item_name)
	else:
		print("Inventory is full; cannot pick up the turret.")

func _pickup_or_drop_gun() -> void:
	if is_instance_valid(gun) and get_item_count(GUN_ITEM_ID) > 0:
		for i: int in range(INVENTORY_SIZE):
			if String(inventory_slots[i].get("id", "")) == GUN_ITEM_ID:
				remove_item_at(i, 1)
				break
		var dropped_gun: Node2D = gun
		if dropped_gun.get_parent() != null:
			dropped_gun.get_parent().remove_child(dropped_gun)
		_get_world_container().add_child(dropped_gun)
		dropped_gun.global_position = global_position + Vector2.from_angle(global_rotation) * 36.0
		dropped_gun.global_rotation = global_rotation
		dropped_gun.visible = true
		dropped_gun.add_to_group("dropped_guns")
		gun = null
		select_inventory_slot(_first_nonempty_inventory_slot())
		print("Dropped gun.")
		return
	_pick_up_dropped_gun()

func _pick_up_dropped_gun() -> bool:
	var nearest_gun: Node2D = null
	var nearest_distance: float = gun_pickup_range
	for candidate: Node in get_tree().get_nodes_in_group("dropped_guns"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var distance: float = global_position.distance_to((candidate as Node2D).global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_gun = candidate as Node2D
	if nearest_gun == null:
		return false
	if not add_item(GUN_ITEM_ID, "Gun", "weapon", 1, 1, "res://gun.tscn"):
		print("Inventory is full; cannot pick up the gun.")
		return false
	nearest_gun.remove_from_group("dropped_guns")
	if nearest_gun.get_parent() != null:
		nearest_gun.get_parent().remove_child(nearest_gun)
	if is_instance_valid(gun):
		gun.queue_free()
	add_child(nearest_gun)
	nearest_gun.position = Vector2(24.0, -16.0)
	nearest_gun.rotation = 0.0
	nearest_gun.visible = true
	gun = nearest_gun
	select_inventory_slot(_find_item_slot(GUN_ITEM_ID))
	print("Picked up gun into inventory.")
	return true

func _find_item_slot(item_id: String) -> int:
	for i: int in range(INVENTORY_SIZE):
		if String(inventory_slots[i].get("id", "")) == item_id:
			return i
	return -1

func _first_nonempty_inventory_slot() -> int:
	for i: int in range(INVENTORY_SIZE):
		if not inventory_slots[i].is_empty():
			return i
	return 0

func _open_turret_menu() -> void:
	var turret_menu: Node = get_tree().current_scene.get_node_or_null("TurretMenu")
	if turret_menu != null and turret_menu.has_method("open_menu"):
		turret_menu.call("open_menu")
	else:
		print("Turret selection menu is unavailable.")

func _on_turret_selected(turret_scene: PackedScene) -> void:
	if turret_scene == null:
		return
	var preview_instance: Node = turret_scene.instantiate()
	var selected_name: String = String(preview_instance.get("turret_name")) if "turret_name" in preview_instance else "Turret"
	preview_instance.free()
	_start_deploy_placement(turret_scene, -1, true, max_place_distance, selected_name, true)
	_selected_turret_scene = turret_scene
	print("Selected %s. Left-click to place, or right-click/Esc to cancel." % selected_name)

func _try_place_selected_turret() -> void:
	_confirm_deploy_placement()

func _try_deploy_save_point() -> void:
	var save_point_slot: int = _find_item_slot("save_point")
	if save_point_slot < 0:
		print("No save point available in inventory.")
		return
	_deploy_item_from_slot(save_point_slot)


const INVENTORY_SIZE: int = 16
const QUICKBAR_SIZE: int = 4
const MATERIAL_MAX_STACK: int = 99
const GUN_ITEM_ID: String = "weapon_gun"
func has_save_point() -> bool:
	return saved_save_points > 0

func add_save_point(amount: int = 1) -> bool:
	if amount <= 0:
		return false
	var scene_path: String = save_point_scene.resource_path if save_point_scene != null else "res://save_point.tscn"
	return add_item("save_point", "Save Beacon", "deployable", amount, 8, scene_path)

func consume_save_point(amount: int = 1) -> bool:
	if amount <= 0 or not has_save_point() or saved_save_points < amount:
		print("No save points in inventory!")
		return false
	var remaining: int = amount
	for i: int in range(INVENTORY_SIZE):
		if remaining <= 0:
			break
		if String(inventory_slots[i].get("id", "")) != "save_point":
			continue
		var count: int = int(inventory_slots[i].get("count", 0))
		var to_remove: int = mini(count, remaining)
		if remove_item_at(i, to_remove):
			remaining -= to_remove
	return remaining == 0

func place_save_point_at_cursor(slot_index: int = -1) -> void:
	if save_point_scene == null or not has_save_point():
		print("No save point available in inventory.")
		return
	var target_pos: Vector2 = get_global_mouse_position()
	if global_position.distance_to(target_pos) > save_point_place_distance:
		print("Too far to deploy save point!")
		return
	var instance: Node2D = save_point_scene.instantiate() as Node2D
	if instance == null:
		return
	var consumed: bool = false
	if slot_index >= 0 and slot_index < INVENTORY_SIZE:
		if String(inventory_slots[slot_index].get("id", "")) == "save_point":
			consumed = remove_item_at(slot_index, 1)
	else:
		consumed = consume_save_point(1)
	if not consumed:
		instance.free()
		return
	_get_world_container().add_child(instance)
	instance.global_position = target_pos
	print("Deployed save point at ", target_pos)

func _sync_saved_save_point_count() -> void:
	saved_save_points = 0
	for slot: Dictionary in inventory_slots:
		if String(slot.get("id", "")) == "save_point":
			saved_save_points += maxi(int(slot.get("count", 0)), 0)

signal inventory_changed(slots: Array[Dictionary])

var inventory_slots: Array[Dictionary] = []
var selected_hotbar_index: int = 0

func _init_inventory() -> void:
	inventory_slots.clear()
	saved_save_points = 0
	for i: int in range(INVENTORY_SIZE):
		inventory_slots.append({})

func _emit_inventory_changed() -> void:
	inventory_changed.emit(inventory_slots.duplicate(true))

func add_item(item_id: String, item_name: String, item_type: String, amount: int = 1, max_stack: int = 16, scene_path: String = "") -> bool:
	if item_id.is_empty() or amount <= 0:
		return false
	var is_deployable: bool = item_type == "deployable" or item_type == "turret"
	if is_deployable:
		if not scene_path.begins_with("res://") or not ResourceLoader.exists(scene_path):
			push_warning("Cannot add deployable '%s' without a valid scene_path." % item_id)
			return false
		var deployable_scene: PackedScene = ResourceLoader.load(scene_path) as PackedScene
		if deployable_scene == null:
			push_warning("Deployable scene_path is not a PackedScene: %s" % scene_path)
			return false
	elif item_id in ["medkit", "full_heal_kit", "ammo_pack", "adrenaline"]:
		if item_type != "consumable" or not scene_path.is_empty():
			push_warning("Consumable '%s' must use type 'consumable' and an empty scene_path." % item_id)
			return false
	var updated_slots: Array[Dictionary] = inventory_slots.duplicate(true)
	var remaining: int = amount
	var stack_limit: int = maxi(max_stack, 1)
	for i: int in range(INVENTORY_SIZE):
		if remaining <= 0:
			break
		var slot: Dictionary = updated_slots[i]
		if slot.is_empty() or String(slot.get("id", "")) != item_id:
			continue
		var current: int = int(slot.get("count", 0))
		var slot_max: int = maxi(int(slot.get("max_stack", stack_limit)), 1)
		var to_add: int = mini(slot_max - current, remaining)
		if to_add > 0:
			slot["count"] = current + to_add
			remaining -= to_add
	for i: int in range(INVENTORY_SIZE):
		if remaining <= 0:
			break
		if updated_slots[i].is_empty():
			var to_add: int = mini(stack_limit, remaining)
			updated_slots[i] = {
				"id": item_id,
				"name": item_name,
				"type": item_type,
				"count": to_add,
				"max_stack": stack_limit,
				"scene_path": scene_path,
			}
			remaining -= to_add
	if remaining > 0:
		return false
	inventory_slots = updated_slots
	_sync_saved_save_point_count()
	_sync_hud_scrap()
	_emit_inventory_changed()
	_sync_selected_hand()
	return true

func remove_item_at(slot_index: int, amount: int = 1) -> bool:
	if slot_index < 0 or slot_index >= INVENTORY_SIZE or amount <= 0:
		return false
	var slot: Dictionary = inventory_slots[slot_index]
	if slot.is_empty():
		return false
	var current: int = int(slot.get("count", 0))
	if current < amount:
		return false
	current -= amount
	if current == 0:
		inventory_slots[slot_index] = {}
	else:
		slot["count"] = current
	_sync_saved_save_point_count()
	_sync_hud_scrap()
	_emit_inventory_changed()
	_sync_selected_hand()
	return true

func move_slot_to_hotbar(source_index: int) -> bool:
	if source_index < QUICKBAR_SIZE or source_index >= INVENTORY_SIZE or inventory_slots[source_index].is_empty():
		return false
	var destination_index: int = 0
	for i: int in range(QUICKBAR_SIZE):
		if inventory_slots[i].is_empty():
			destination_index = i
			break
	var temp: Dictionary = inventory_slots[destination_index]
	inventory_slots[destination_index] = inventory_slots[source_index]
	inventory_slots[source_index] = temp
	selected_hotbar_index = destination_index
	_emit_inventory_changed()
	select_inventory_slot(destination_index)
	return true

func move_inventory_slot(from_index: int, to_index: int) -> bool:
	if from_index == to_index:
		return false
	if from_index < 0 or from_index >= INVENTORY_SIZE or to_index < 0 or to_index >= INVENTORY_SIZE:
		return false
	var source: Dictionary = inventory_slots[from_index]
	if source.is_empty():
		return false
	var target: Dictionary = inventory_slots[to_index]

	var selected_source: bool = selected_hotbar_index == from_index
	var selected_target: bool = selected_hotbar_index == to_index

	# Matching stacks merge up to the destination stack limit; other items swap.
	if not target.is_empty() and String(target.get("id", "")) == String(source.get("id", "")):
		var stack_limit: int = maxi(int(target.get("max_stack", 1)), 1)
		var room: int = maxi(stack_limit - int(target.get("count", 0)), 0)
		if room > 0:
			var moved: int = mini(room, int(source.get("count", 0)))
			target["count"] = int(target.get("count", 0)) + moved
			var left_over: int = int(source.get("count", 0)) - moved
			if left_over <= 0:
				inventory_slots[from_index] = {}
				if selected_source:
					selected_hotbar_index = to_index
			else:
				source["count"] = left_over
			_after_inventory_move()
			return true

	# Empty targets move the item; occupied targets swap the two inventory slots.
	inventory_slots[to_index] = source
	inventory_slots[from_index] = target
	if selected_source:
		selected_hotbar_index = to_index
	elif selected_target:
		selected_hotbar_index = from_index
	_after_inventory_move()
	return true

func _after_inventory_move() -> void:
	_sync_saved_save_point_count()
	_sync_hud_scrap()
	_emit_inventory_changed()
	# Re-sync the hand: the selected hotbar slot may now hold a different item.
	select_inventory_slot(selected_hotbar_index)

func use_slot_item(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= INVENTORY_SIZE:
		return
	var slot: Dictionary = inventory_slots[slot_index]
	if slot.is_empty():
		return
	var item_id: String = String(slot.get("id", ""))
	var item_type: String = String(slot.get("type", ""))
	if item_type == "deployable" or item_type == "turret":
		_deploy_item_from_slot(slot_index)
	elif item_type == "weapon":
		select_inventory_slot(slot_index)
	elif item_id == "medkit" and apply_healing(50, false):
		remove_item_at(slot_index, 1)
	elif item_id == "full_heal_kit" and apply_healing(0, true):
		remove_item_at(slot_index, 1)
	elif item_id == "ammo_pack":
		add_ammo_pack(1)
		remove_item_at(slot_index, 1)
	elif item_id == "adrenaline":
		_speed_boost_timer = maxf(speed_boost_duration, 0.0)
		remove_item_at(slot_index, 1)
		print("Used Adrenaline! Speed boosted for %.1fs." % speed_boost_duration)
	else:
		print("No use action configured for item: %s" % item_id)

func swap_slots(index_a: int, index_b: int) -> void:
	if index_a < 0 or index_a >= INVENTORY_SIZE or index_b < 0 or index_b >= INVENTORY_SIZE or index_a == index_b:
		return
	var temp: Dictionary = inventory_slots[index_a]
	inventory_slots[index_a] = inventory_slots[index_b]
	inventory_slots[index_b] = temp
	if selected_hotbar_index == index_a:
		selected_hotbar_index = index_b
	elif selected_hotbar_index == index_b:
		selected_hotbar_index = index_a
	_after_inventory_move()

func _deploy_item_from_slot(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= inventory_slots.size():
		return
	var slot: Dictionary = inventory_slots[slot_index]
	var scene_path: String = String(slot.get("scene_path", ""))
	if not scene_path.begins_with("res://") or not ResourceLoader.exists(scene_path):
		push_warning("Missing scene_path for deployable item: %s" % String(slot.get("id", "")))
		return
	var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
	if packed == null:
		return
	var item_id: String = String(slot.get("id", ""))
	var max_distance: float = save_point_place_distance if item_id == "save_point" else max_place_distance
	var needs_power_coverage: bool = item_id.begins_with("turret_") or String(slot.get("type", "")) == "turret"
	_start_deploy_placement(packed, slot_index, false, max_distance, String(slot.get("name", "Item")), needs_power_coverage, item_id)
	print("Ready to place %s. Left-click to place; right-click or Esc to cancel." % String(slot.get("name", "Item")))
func _setup_deploy_ghost() -> void:
	if deploy_ghost_script == null:
		return
	_deploy_ghost = Node2D.new()
	_deploy_ghost.name = "DeployGhost"
	_deploy_ghost.set_script(deploy_ghost_script)
	_deploy_ghost.process_mode = Node.PROCESS_MODE_ALWAYS
	var world_container: Node = _get_world_container()
	world_container.call_deferred("add_child", _deploy_ghost)
	if _deploy_ghost.has_signal("placement_interrupted"):
		_deploy_ghost.connect("placement_interrupted", Callable(self, "_cancel_deploy_placement"))

func _start_deploy_placement(packed: PackedScene, slot_index: int, costed_turret: bool, place_distance: float, item_name: String, require_power_coverage: bool = false, item_id: String = "") -> void:
	if packed == null:
		return
	if _deploy_ghost == null or not is_instance_valid(_deploy_ghost):
		_setup_deploy_ghost()
	if _deploy_ghost == null:
		return
	_placement_scene = packed
	_placement_slot_index = slot_index
	_placement_costed_turret = costed_turret
	_placement_range = maxf(place_distance, 0.0)
	_selected_turret_scene = packed if costed_turret else null
	var resolved_item_id: String = item_id
	if resolved_item_id.is_empty():
		resolved_item_id = "turret" if costed_turret else item_name.to_lower().replace(" ", "_")
	_deploy_ghost.call("set_preview_scene", packed, self, _placement_range, require_power_coverage, resolved_item_id)
func _is_in_placement_mode() -> bool:
	return _placement_scene != null

func _confirm_deploy_placement() -> void:
	if not _is_in_placement_mode() or _deploy_ghost == null or not _deploy_ghost.has_method("is_valid_placement"):
		return
	if not bool(_deploy_ghost.call("is_valid_placement")):
		print("Cannot place here. Follow the placement warning on the HUD.")
		return
	var target_pos: Vector2 = _deploy_ghost.global_position
	var target_rotation: float = _deploy_ghost.global_rotation
	var target_house_id: String = String(_deploy_ghost.call("get_target_house_id")) if _deploy_ghost.has_method("get_target_house_id") else ""
	var instance: Node2D = _placement_scene.instantiate() as Node2D
	if instance == null:
		return
	var item_name: String = "Deployable"
	var placed_item_id: String = ""
	if _placement_costed_turret:
		var cost: int = int(instance.get("scrap_cost")) if "scrap_cost" in instance else -1
		item_name = String(instance.get("turret_name")) if "turret_name" in instance else "Turret"
		if cost < 0:
			instance.free()
			return
		if not spend_scrap(cost):
			instance.free()
			print("Not enough Scrap Metal to place %s." % item_name)
			return
	elif _placement_slot_index >= 0:
		if _placement_slot_index >= inventory_slots.size() or inventory_slots[_placement_slot_index].is_empty():
			instance.free()
			_cancel_deploy_placement()
			return
		var slot: Dictionary = inventory_slots[_placement_slot_index]
		item_name = String(slot.get("name", "Deployable"))
		placed_item_id = String(slot.get("id", ""))
		if placed_item_id in ["house_wall", "house_door"]:
			instance.set("house_id", target_house_id)
		elif placed_item_id == "house_anchor":
			instance.set("house_id", "player_house_%d_%d" % [roundi(target_pos.x), roundi(target_pos.y)])
		if not remove_item_at(_placement_slot_index, 1):
			instance.free()
			return
	instance.position = target_pos
	instance.rotation = target_rotation
	_get_world_container().add_child(instance)
	_cancel_deploy_placement()
	print("Placed %s." % item_name)
func _cancel_deploy_placement() -> void:
	_placement_scene = null
	_placement_slot_index = -1
	_placement_costed_turret = false
	_selected_turret_scene = null
	if _deploy_ghost != null and is_instance_valid(_deploy_ghost) and _deploy_ghost.has_method("clear_preview"):
		_deploy_ghost.call("clear_preview")

func _deploy_save_point_from_slot(slot_index: int) -> void:
	place_save_point_at_cursor(slot_index)

func get_save_data() -> Dictionary:
	return {
		"x": global_position.x,
		"y": global_position.y,
		"hp": hp,
		"max_hp": max_hp,
		"magazine_ammo": magazine_ammo,
		"reserve_ammo": reserve_ammo,
		"scrap": get_item_count("scrap_metal"),
		"has_gun": get_item_count(GUN_ITEM_ID) > 0,
		"inventory_slots": inventory_slots.duplicate(true),
		"selected_hotbar_index": selected_hotbar_index,
		"saved_save_points": saved_save_points,
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	var target_x: float = float(data.get("x", global_position.x))
	var target_y: float = float(data.get("y", global_position.y))
	var target_position := Vector2(target_x, target_y)
	set_deferred("global_position", target_position)

	max_hp = maxi(int(data.get("max_hp", max_hp)), 1)
	hp = clampi(int(data.get("hp", max_hp)), 0, max_hp)
	if data.has("magazine_ammo") or data.has("reserve_ammo"):
		magazine_ammo = clampi(int(data.get("magazine_ammo", magazine_size)), 0, magazine_size)
		reserve_ammo = maxi(int(data.get("reserve_ammo", starting_reserve_ammo)), 0)
	elif data.has("ammo"):
		var legacy_ammo: int = maxi(int(data.get("ammo", 0)), 0)
		magazine_ammo = mini(legacy_ammo, magazine_size)
		reserve_ammo = maxi(legacy_ammo - magazine_ammo, 0)
	_is_dead = hp <= 0
	var legacy_scrap: int = maxi(int(data.get("scrap", scrap)), 0)
	_init_inventory()
	var saved_slots: Array = data.get("inventory_slots", [])
	for i: int in range(mini(saved_slots.size(), INVENTORY_SIZE)):
		if saved_slots[i] is Dictionary:
			inventory_slots[i] = (saved_slots[i] as Dictionary).duplicate(true)
	_sync_saved_save_point_count()
	if get_item_count("scrap_metal") == 0 and legacy_scrap > 0:
		add_scrap_metal(legacy_scrap)
	if bool(data.get("has_gun", false)) and get_item_count(GUN_ITEM_ID) == 0:
		add_item(GUN_ITEM_ID, "Gun", "weapon", 1, 1, "res://gun.tscn")
	var saved_point_count: int = maxi(int(data.get("saved_save_points", saved_save_points)), 0)
	if saved_point_count > saved_save_points:
		add_save_point(saved_point_count - saved_save_points)
	selected_hotbar_index = clampi(int(data.get("selected_hotbar_index", 0)), 0, INVENTORY_SIZE - 1)
	var should_have_gun: bool = get_item_count(GUN_ITEM_ID) > 0
	if not should_have_gun and is_instance_valid(gun):
		var dropped_gun := gun
		remove_child(dropped_gun)
		_get_world_container().add_child(dropped_gun)
		dropped_gun.global_position = target_position + Vector2(36.0, 0.0)
		dropped_gun.global_rotation = global_rotation
		dropped_gun.add_to_group("dropped_guns")
		gun = null
	elif should_have_gun:
		_equip_gun_if_needed()

	_sync_hud_hp()
	_sync_hud_ammo()
	_sync_hud_scrap()
	_emit_inventory_changed()
	select_inventory_slot(selected_hotbar_index)
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_game_over"):
		hud.set_game_over(_is_dead)

func _shoot() -> void:
	if _is_reloading:
		return
	if not is_instance_valid(gun):
		return
	if magazine_ammo <= 0:
		if reserve_ammo > 0:
			start_reload()
		elif not _dry_fire_notified:
			_dry_fire_notified = true
			print("Out of ammo!")
		return
	if bullet_scene == null:
		print("Assign bullet_scene on Player in the Inspector!")
		return

	_can_shoot = false
	magazine_ammo -= 1
	_dry_fire_notified = false
	_sync_hud_ammo()
	var bullet_inst: Area2D = bullet_scene.instantiate()
	if "damage" in bullet_inst:
		bullet_inst.set("damage", bullet_damage)
	if "max_range" in bullet_inst:
		bullet_inst.set("max_range", bullet_max_range)
	_get_world_container().add_child.call_deferred(bullet_inst)
	var muzzle: Marker2D = gun.get_node("Muzzle") as Marker2D
	_show_muzzle_flash(muzzle)
	bullet_inst.global_position = muzzle.global_position
	bullet_inst.rotation = gun.global_rotation

	await get_tree().create_timer(fire_cooldown).timeout
	_can_shoot = true

func _show_muzzle_flash(muzzle: Marker2D) -> void:
	var flash := muzzle.get_node_or_null("Flash") as CanvasItem
	var flash_core := muzzle.get_node_or_null("FlashCore") as CanvasItem
	if flash == null:
		return
	flash.visible = true
	if flash_core != null:
		flash_core.visible = true
	_hide_muzzle_flash_after_delay(flash, flash_core)

func _hide_muzzle_flash_after_delay(flash: CanvasItem, flash_core: CanvasItem) -> void:
	await get_tree().create_timer(0.06).timeout
	if is_instance_valid(flash):
		flash.visible = false
	if is_instance_valid(flash_core):
		flash_core.visible = false

func _get_world_container() -> Node:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return get_tree().root
	var world: Node = scene.get_node_or_null("World")
	if world != null:
		return world
	return scene
