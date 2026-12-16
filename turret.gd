extends Node2D

@export var turret_name: String = "Standard Turret"
@export var scrap_cost: int = 25
@export var pellet_count: int = 1
@export var spread_angle_deg: float = 0.0
@export var fire_cooldown: float = 0.25
@export var turn_speed: float = 12.0
@export var bullet_scene: PackedScene
@export var bullet_damage: int = 30
@export var power_node_path: NodePath
@export var max_hp: int = 300

@onready var head: Node2D = $TurretHead
@onready var muzzle: Marker2D = $TurretHead/Muzzle
@onready var detection_area: Area2D = $DetectionArea
@onready var fire_timer: Timer = $FireTimer
@onready var body_sprite: Sprite2D = $TurretHead/Sprite2D

var targets_in_range: Array[Node2D] = []
var current_target: Node2D = null
var hp: int = 300
var _is_destroyed: bool = false
var _is_firing_now: bool = false
var _power_node: Node = null

func _ready() -> void:
	hp = max_hp
	if not is_in_group("turrets"):
		add_to_group("turrets")
	if power_node_path != NodePath(""):
		_power_node = get_node_or_null(power_node_path)
	if _power_node == null:
		_power_node = get_tree().get_first_node_in_group("base_power")

	fire_timer.wait_time = fire_cooldown
	fire_timer.one_shot = true
	detection_area.body_entered.connect(_on_body_entered)
	detection_area.body_exited.connect(_on_body_exited)

func take_damage(amount: int) -> void:
	if _is_destroyed:
		return
	hp = max(hp - amount, 0)
	print("Turret hit! HP: ", hp, "/", max_hp)
	if body_sprite != null:
		var tween := create_tween()
		body_sprite.modulate = Color(1.0, 0.35, 0.35, 1.0)
		tween.tween_property(body_sprite, "modulate", Color.WHITE, 0.12)
	if hp <= 0:
		_is_destroyed = true
		print("Turret destroyed!")
		queue_free()

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("zombies") and body not in targets_in_range:
		targets_in_range.append(body)

func _on_body_exited(body: Node2D) -> void:
	targets_in_range.erase(body)
	if current_target == body:
		current_target = null

func _pick_closest_target() -> Node2D:
	targets_in_range = targets_in_range.filter(func(z): return is_instance_valid(z))
	
	var best_target: Node2D = null
	var best_dist_sq: float = INF
	
	for zombie in targets_in_range:
		var dist_sq := global_position.distance_squared_to(zombie.global_position)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_target = zombie
			
	return best_target

func _process(delta: float) -> void:
	_is_firing_now = false
	current_target = _pick_closest_target()
	
	if current_target == null:
		return
	var target_angle := (current_target.global_position - head.global_position).angle()
	head.rotation = lerp_angle(head.rotation, target_angle, turn_speed * delta)
	if not _has_base_power():
		return
	
	var angle_diff: float = abs(angle_difference(head.rotation, target_angle))
	if angle_diff < 0.25:
		_is_firing_now = true
		if fire_timer.is_stopped():
			_shoot()
			fire_timer.start()

func is_firing_now() -> bool:
	return _is_firing_now

func is_powered() -> bool:
	return _has_base_power()

func _has_base_power() -> bool:
	if _power_node == null or not is_instance_valid(_power_node):
		_power_node = get_tree().get_first_node_in_group("base_power")
	if _power_node == null:
		return true
	if _power_node.has_method("is_position_powered"):
		return bool(_power_node.call("is_position_powered", global_position))
	if _power_node.has_method("has_power"):
		return bool(_power_node.call("has_power"))
	return true

func _shoot() -> void:
	if bullet_scene == null:
		return

	var base_angle: float = head.global_rotation
	var count: int = maxi(pellet_count, 1)
	var total_spread_rad: float = deg_to_rad(spread_angle_deg)
	var world_container: Node = _get_world_container()
	for i: int in range(count):
		var angle_offset: float = 0.0
		if count > 1:
			var t: float = float(i) / float(count - 1) - 0.5
			angle_offset = t * total_spread_rad

		var bullet: Node2D = bullet_scene.instantiate()
		if "damage" in bullet:
			bullet.set("damage", bullet_damage)
		world_container.add_child(bullet)
		bullet.global_position = muzzle.global_position
		bullet.rotation = base_angle + angle_offset

	_show_muzzle_flash()

func get_save_data() -> Dictionary:
	return {
		"scene_path": scene_file_path,
		"x": global_position.x,
		"y": global_position.y,
		"hp": hp,
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	var target_x: float = float(data.get("x", global_position.x))
	var target_y: float = float(data.get("y", global_position.y))
	set_deferred("global_position", Vector2(target_x, target_y))
	hp = clampi(int(data.get("hp", hp)), 0, max_hp)
	if hp <= 0:
		queue_free()

func _get_world_container() -> Node:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return get_tree().root
	var world: Node = scene.get_node_or_null("World")
	if world != null:
		return world
	return scene

func _show_muzzle_flash() -> void:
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
