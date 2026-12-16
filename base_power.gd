extends Node

@export var unit_capacity: float = 100.0
@export var starting_batteries: int = 1
@export var starting_solar_panels: int = 1
@export_range(0.0, 1.0, 0.05) var starter_panel_day_cap_ratio: float = 0.8
@export_range(0.0, 1.0, 0.05) var standby_floor_ratio: float = 0.5
@export var active_fire_drain_per_night_ratio: float = 4.0
@export var standby_drain_per_night_ratio: float = 0.25
@export var day_charge_per_day_ratio: float = 0.8
@export var power_center: Vector2 = Vector2.ZERO
@export var power_source_node_path: NodePath
@export var base_power_radius: float = 900.0
@export var radius_per_extra_panel: float = 220.0
@export var max_power_radius: float = 2400.0

var battery_count: int = 1
var solar_panel_count: int = 1
var current_charge: float = 100.0
var is_night: bool = false
var day_duration: float = 45.0
var night_duration: float = 25.0

var _tick_timer: float = 0.0
var _phase_manager: Node = null
var _power_source_node: Node2D = null

func _ready() -> void:
	if not is_in_group("save_state"):
		add_to_group("save_state")
	if not is_in_group("base_power"):
		add_to_group("base_power")
	if not is_in_group("power_manager"):
		add_to_group("power_manager")
	unit_capacity = maxf(unit_capacity, 1.0)
	battery_count = maxi(starting_batteries, 0)
	solar_panel_count = maxi(starting_solar_panels, 0)
	current_charge = get_max_capacity()
	_phase_manager = get_tree().get_first_node_in_group("phase_manager")
	if _phase_manager != null:
		if _phase_manager.has_signal("day_started"):
			_phase_manager.connect("day_started", Callable(self, "_on_day_started"))
		if _phase_manager.has_signal("night_started"):
			_phase_manager.connect("night_started", Callable(self, "_on_night_started"))
		_sync_cycle_from_phase_manager()
	_sync_hud()

func _process(delta: float) -> void:
	_tick_timer += delta
	if _tick_timer < 0.2:
		return
	var elapsed: float = _tick_timer
	_tick_timer = 0.0
	_step_power(elapsed)

func get_max_capacity() -> float:
	return float(maxi(battery_count, 0)) * maxf(unit_capacity, 0.0)

func _get_power_origin() -> Vector2:
	if _power_source_node == null or not is_instance_valid(_power_source_node):
		if power_source_node_path != NodePath(""):
			_power_source_node = get_node_or_null(power_source_node_path) as Node2D
		if _power_source_node == null:
			var house: Node = get_tree().get_first_node_in_group("houses")
			if house is Node2D:
				_power_source_node = house as Node2D
	if _power_source_node != null and is_instance_valid(_power_source_node):
		return _power_source_node.global_position
	return power_center

func get_power_radius() -> float:
	if battery_count <= 0:
		return 0.0
	var extra_panels: int = maxi(solar_panel_count - 1, 0)
	var raw_radius: float = maxf(base_power_radius, 0.0) + float(extra_panels) * maxf(radius_per_extra_panel, 0.0)
	return minf(raw_radius, maxf(max_power_radius, 0.0))

func is_position_powered(world_pos: Vector2) -> bool:
	if not has_power():
		return false
	var radius: float = get_power_radius()
	if radius <= 0.0:
		return false
	var origin: Vector2 = _get_power_origin()
	return origin.distance_squared_to(world_pos) <= radius * radius

func add_batteries_to_house(amount: int) -> void:
	if amount <= 0:
		return
	var previous_capacity: float = get_max_capacity()
	battery_count += amount
	var expanded_capacity: float = get_max_capacity()
	current_charge = clampf(current_charge + expanded_capacity - previous_capacity, 0.0, expanded_capacity)
	_sync_hud()

func add_solar_panel(amount: int = 1) -> void:
	if amount <= 0:
		return
	solar_panel_count += amount
	_sync_hud()

func set_cycle_state(night: bool, day_len: float, night_len: float) -> void:
	is_night = night
	day_duration = maxf(day_len, 1.0)
	night_duration = maxf(night_len, 1.0)

func has_power() -> bool:
	return battery_count > 0 and current_charge > 0.01

func is_turret_firing(turret: Node) -> bool:
	return turret != null and turret.has_method("is_firing_now") and bool(turret.call("is_firing_now"))

func _step_power(delta: float) -> void:
	var maximum: float = get_max_capacity()
	if maximum <= 0.0:
		return

	if not is_night:
		var charge_cap_ratio: float = starter_panel_day_cap_ratio if solar_panel_count <= 1 else 1.0
		var target_charge: float = maximum * charge_cap_ratio
		if current_charge < target_charge:
			var charge_rate: float = (maximum * day_charge_per_day_ratio * float(solar_panel_count)) / day_duration
			current_charge = minf(current_charge + charge_rate * delta, target_charge)
			_sync_hud()
		return

	var firing_turrets: int = 0
	var standby_turrets: int = 0
	for turret: Node in get_tree().get_nodes_in_group("turrets"):
		if not is_instance_valid(turret):
			continue
		if turret.has_method("is_powered") and not bool(turret.call("is_powered")):
			continue
		if is_turret_firing(turret):
			firing_turrets += 1
		else:
			standby_turrets += 1

	var before_charge: float = current_charge
	if firing_turrets > 0:
		var firing_rate: float = (unit_capacity * active_fire_drain_per_night_ratio * float(firing_turrets)) / night_duration
		current_charge = maxf(current_charge - firing_rate * delta, 0.0)

	var standby_floor: float = maximum * standby_floor_ratio
	if standby_turrets > 0 and current_charge > standby_floor:
		var standby_rate: float = (unit_capacity * standby_drain_per_night_ratio * float(standby_turrets)) / night_duration
		current_charge = maxf(current_charge - standby_rate * delta, standby_floor)
	if not is_equal_approx(before_charge, current_charge):
		_sync_hud()

func _sync_cycle_from_phase_manager() -> void:
	if _phase_manager == null or not is_instance_valid(_phase_manager):
		return
	var night_phase: int = int(_phase_manager.get("current_phase"))
	set_cycle_state(night_phase == 1, float(_phase_manager.get("day_duration")), float(_phase_manager.get("night_duration")))

func _on_day_started() -> void:
	_sync_cycle_from_phase_manager()

func _on_night_started() -> void:
	_sync_cycle_from_phase_manager()

func _sync_hud() -> void:
	var hud: Node = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("set_power_status"):
		hud.call("set_power_status", current_charge, get_max_capacity(), battery_count, solar_panel_count)

func get_save_data() -> Dictionary:
	return {
		"battery_count": battery_count,
		"solar_panel_count": solar_panel_count,
		"current_charge": current_charge,
		"is_night": is_night,
		"power_center": {"x": power_center.x, "y": power_center.y},
	}

func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	battery_count = maxi(int(data.get("battery_count", starting_batteries)), 0)
	solar_panel_count = maxi(int(data.get("solar_panel_count", starting_solar_panels)), 0)
	current_charge = clampf(float(data.get("current_charge", get_max_capacity())), 0.0, get_max_capacity())
	is_night = bool(data.get("is_night", is_night))
	var saved_center: Variant = data.get("power_center", {})
	if saved_center is Dictionary:
		power_center = Vector2(float(saved_center.get("x", power_center.x)), float(saved_center.get("y", power_center.y)))
	_sync_hud()
