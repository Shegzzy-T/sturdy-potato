extends Node2D

@export var zombie_scene: PackedScene
@export var spawn_radius: float = 550.0
@export var spawn_interval: float = 2.0
@export var base_wave_size: int = 6
@export var wave_increase: int = 2
@export var max_active_zombies: int = 35
@export var base_spawn_interval: float = 2.0
@export var spawn_interval_step: float = 0.25
@export var min_spawn_interval: float = 0.5
@export var zombie_base_hp: int = 100
@export var zombie_hp_per_wave: int = 20
@export var zombie_base_speed: float = 110.0
@export var zombie_speed_per_wave: float = 7.5
@export var max_zombie_speed: float = 160.0

@onready var spawn_timer: Timer = $SpawnTimer

var wave_number: int = 0
var zombies_remaining_in_wave: int = 0
var wave_active: bool = false

func _ready() -> void:
	add_to_group("save_state")
	add_to_group("wave_spawner")
	spawn_timer.one_shot = true
	spawn_timer.wait_time = spawn_interval
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)

func start_next_wave() -> void:
	wave_number += 1
	_apply_wave_cadence(wave_number)

	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_wave"):
		hud.set_wave(wave_number)

	zombies_remaining_in_wave = base_wave_size + (wave_number - 1) * wave_increase
	wave_active = true
	print("Wave ", wave_number, " started! Zombies: ", zombies_remaining_in_wave, " | Interval: ", spawn_interval)

	_spawn_one_zombie()
	if zombies_remaining_in_wave > 0:
		spawn_timer.start(spawn_interval)

func _on_spawn_timer_timeout() -> void:
	if not wave_active:
		return
	if zombies_remaining_in_wave > 0:
		_spawn_one_zombie()
		if zombies_remaining_in_wave > 0:
			spawn_timer.start(spawn_interval)
	else:
		wave_active = false
		print("Wave ", wave_number, " cleared!")

func _apply_wave_cadence(wave: int) -> void:
	var wave_index: int = max(wave - 1, 0)
	var next_interval: float = maxf(
		base_spawn_interval - (spawn_interval_step * float(wave_index)),
		min_spawn_interval
	)
	spawn_interval = next_interval
	if spawn_timer != null:
		spawn_timer.wait_time = next_interval

func _spawn_one_zombie() -> void:
	if zombie_scene == null:
		print("Assign zombie_scene on ZombieSpawner in the Inspector!")
		return

	# Cap active zombies so performance stays smooth
	var active_count: int = get_tree().get_nodes_in_group("zombies").size()
	if active_count >= max_active_zombies:
		return

	var center_pos: Vector2 = global_position
	var players: Array[Node] = get_tree().get_nodes_in_group("player")
	if players.size() > 0 and players[0] is Node2D:
		center_pos = (players[0] as Node2D).global_position

	var angle: float = randf() * TAU
	var offset: Vector2 = Vector2(cos(angle), sin(angle)) * spawn_radius
	var spawn_pos: Vector2 = center_pos + offset

	var wave_index: int = max(wave_number - 1, 0)
	var scaled_hp: int = zombie_base_hp + (zombie_hp_per_wave * wave_index)
	var scaled_speed: float = minf(
		zombie_base_speed + (zombie_speed_per_wave * float(wave_index)),
		max_zombie_speed
	)

	var zombie_inst: Node2D = zombie_scene.instantiate()
	if "hp" in zombie_inst:
		zombie_inst.hp = scaled_hp
	if "speed" in zombie_inst:
		zombie_inst.speed = scaled_speed

	_get_world_container().add_child.call_deferred(zombie_inst)
	zombie_inst.set_deferred("global_position", spawn_pos)

	zombies_remaining_in_wave -= 1

func _get_world_container() -> Node:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return get_tree().root
	var world: Node = scene.get_node_or_null("World")
	if world != null:
		return world
	return scene

func get_save_data() -> Dictionary:
	return {
		"wave_number": wave_number,
		"spawn_interval": spawn_interval,
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	wave_number = maxi(int(data.get("wave_number", wave_number)), 0)
	spawn_interval = maxf(float(data.get("spawn_interval", spawn_interval)), min_spawn_interval)
	wave_active = false
	zombies_remaining_in_wave = 0
	if spawn_timer != null:
		spawn_timer.wait_time = spawn_interval
		spawn_timer.stop()
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_wave"):
		hud.set_wave(wave_number)
