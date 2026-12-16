extends CharacterBody2D

@export var speed: float = 110.0
@export var hp: int = 100
@export var scrap_scene: PackedScene
@export var scrap_drop_amount: int = 10
@export_range(0.0, 1.0, 0.05) var drop_chance: float = 0.75
@export var contact_damage: int = 15
@export var attack_cooldown: float = 1.0
@export var turret_aggro_range: float = 140.0
@export var turret_attack_range: float = 34.0
@export var turret_scan_interval: float = 0.25
@onready var sprite: Sprite2D = $Sprite2D
var _hit_tween: Tween = null
var _attack_timer: float = 0.0
var _turret_scan_timer: float = 0.0
var target: Node2D = null
var target_turret: Node2D = null

func _ready() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		target = players[0]

func _check_player_contact() -> void:
	if _attack_timer > 0.0:
		return

	for i: int in range(get_slide_collision_count()):
		var col: KinematicCollision2D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if collider is Node and (collider as Node).is_in_group("player"):
			if collider.has_method("take_damage"):
				collider.take_damage(contact_damage)
				_attack_timer = attack_cooldown
				break

func _find_nearest_turret() -> Node2D:
	var best_turret: Node2D = null
	var best_dist_sq: float = turret_aggro_range * turret_aggro_range

	for node: Node in get_tree().get_nodes_in_group("turrets"):
		if node is Node2D and is_instance_valid(node):
			var t := node as Node2D
			var dist_sq := global_position.distance_squared_to(t.global_position)
			if dist_sq <= best_dist_sq:
				best_dist_sq = dist_sq
				best_turret = t

	return best_turret

func _physics_process(delta: float) -> void:
	if _attack_timer > 0.0:
		_attack_timer = maxf(_attack_timer - delta, 0.0)

	_turret_scan_timer -= delta
	if _turret_scan_timer <= 0.0:
		_turret_scan_timer = turret_scan_interval
		target_turret = _find_nearest_turret()
	elif target_turret != null and not is_instance_valid(target_turret):
		target_turret = null

	# Priority 1: Attack a nearby placed turret within aggro range
	if target_turret != null and is_instance_valid(target_turret):
		var dist_to_turret := global_position.distance_to(target_turret.global_position)
		look_at(target_turret.global_position)
		if dist_to_turret > turret_attack_range:
			var turret_dir := (target_turret.global_position - global_position).normalized()
			velocity = turret_dir * speed
			move_and_slide()
		else:
			velocity = Vector2.ZERO
			move_and_slide()
			if _attack_timer <= 0.0 and target_turret.has_method("take_damage"):
				target_turret.take_damage(contact_damage)
				_attack_timer = attack_cooldown
		return

	# Priority 2: Chase and attack the player
	if target == null or not is_instance_valid(target):
		velocity = Vector2.ZERO
		move_and_slide()
		return

	_check_player_contact()
	var direction := (target.global_position - global_position).normalized()
	velocity = direction * speed
	move_and_slide()
	look_at(target.global_position)

func _flash_hit() -> void:
	if sprite == null:
		return
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.modulate = Color(1.0, 0.15, 0.15, 1.0)
	_hit_tween = create_tween()
	_hit_tween.tween_interval(0.06)
	_hit_tween.tween_property(sprite, "modulate", Color.WHITE, 0.14)

func take_damage(amount: int) -> void:
	hp -= amount
	_flash_hit()
	if hp <= 0:
		
		_drop_scrap()
		queue_free()

func _drop_scrap() -> void:
	if scrap_scene == null:
		return
	if randf() > drop_chance:
		return

	var drop_pos: Vector2 = global_position
	var parent_node: Node = get_tree().current_scene
	if parent_node == null:
		return
	var world: Node = parent_node.get_node_or_null("World")
	if world != null:
		parent_node = world

	var scrap_inst: Node2D = scrap_scene.instantiate()
	if "material_id" in scrap_inst:
		scrap_inst.set("material_id", "scrap_metal")
	if "item_name" in scrap_inst:
		scrap_inst.set("item_name", "Scrap Metal")
	if "amount" in scrap_inst:
		scrap_inst.set("amount", scrap_drop_amount)
	parent_node.add_child.call_deferred(scrap_inst)
	scrap_inst.set_deferred("global_position", drop_pos)
