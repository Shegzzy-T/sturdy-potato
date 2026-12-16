extends Node

enum Phase { DAY, NIGHT }

signal day_started
signal night_started

@export var day_duration: float = 15.0
@export var night_duration: float = 20.0
@export var spawner_path: NodePath
@export var canvas_modulate_path: NodePath
@export var day_color: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var night_color: Color = Color(0.55, 0.62, 0.82, 1.0)
@export var tint_transition_seconds: float = 1.5

var current_phase: Phase = Phase.DAY
var _time_left: float = 0.0
var _tint_tween: Tween
var _hud: Node = null

func _ready() -> void:
	add_to_group("save_state")
	add_to_group("phase_manager")
	_start_day(true)

func _process(delta: float) -> void:
	_time_left -= delta
	_sync_hud()

	if _time_left <= 0.0:
		if current_phase == Phase.DAY:
			_start_night()
		else:
			_start_day(false)

func _start_day(instant: bool = false) -> void:
	current_phase = Phase.DAY
	_time_left = day_duration
	_set_spawner_active(false)
	_apply_tint(day_color, instant)
	_sync_hud()
	print("DAY phase started — scavenge and place turrets!")
	day_started.emit()

func _start_night() -> void:
	current_phase = Phase.NIGHT
	_time_left = night_duration
	_set_spawner_active(true)
	_apply_tint(night_color, false)
	_trigger_wave()
	_sync_hud()
	print("NIGHT phase started — defend against the horde!")
	night_started.emit()

func _apply_tint(target_color: Color, instant: bool) -> void:
	var mod: CanvasModulate = get_node_or_null(canvas_modulate_path) as CanvasModulate
	if mod == null:
		return
	if _tint_tween != null and _tint_tween.is_valid():
		_tint_tween.kill()
	if instant or tint_transition_seconds <= 0.0:
		mod.color = target_color
		return
	_tint_tween = create_tween()
	_tint_tween.tween_property(mod, "color", target_color, tint_transition_seconds)

func _set_spawner_active(active: bool) -> void:
	var spawner: Node = get_node_or_null(spawner_path)
	if spawner == null:
		return
	spawner.set_process(active)
	spawner.set_physics_process(active)
	for child: Node in spawner.get_children():
		if child is Timer:
			if active:
				child.start()
			else:
				child.stop()

func _trigger_wave() -> void:
	var spawner: Node = get_node_or_null(spawner_path)
	if spawner != null and spawner.has_method("start_next_wave"):
		spawner.start_next_wave()

func _sync_hud() -> void:
	if _hud == null or not is_instance_valid(_hud):
		_hud = get_tree().get_first_node_in_group("hud")
	if _hud != null and _hud.has_method("set_phase"):
		var label_name: String = "DAY" if current_phase == Phase.DAY else "NIGHT"
		_hud.set_phase(label_name, maxf(_time_left, 0.0))

func get_save_data() -> Dictionary:
	return {
		"phase": int(current_phase),
		"time_left": maxf(_time_left, 0.0),
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	current_phase = Phase.NIGHT if int(data.get("phase", Phase.DAY)) == Phase.NIGHT else Phase.DAY
	var phase_duration: float = night_duration if current_phase == Phase.NIGHT else day_duration
	_time_left = clampf(float(data.get("time_left", phase_duration)), 0.0, phase_duration)
	_set_spawner_active(current_phase == Phase.NIGHT)
	_apply_tint(night_color if current_phase == Phase.NIGHT else day_color, true)
	_sync_hud()
