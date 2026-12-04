extends Node

signal stars_changed(previous: int, current: int)
signal dispatch_requested(unit: Unit, last_known_position: Vector3)

enum Unit { FOOT_POLICE, PATROL_CAR, SWAT_VAN, TANK, HELICOPTER }

const STAR_THRESHOLDS: Array[float] = [1.0, 24.0, 48.0, 72.0, 94.0]
const DISPATCH_INTERVALS: Array[float] = [0.0, 9.0, 7.0, 6.0, 5.0, 4.0]
const HEAT_DECAY: float = 3.0
const PURSUIT_GRACE: float = 12.0

var stars: int:
	get:
		return _stars

var _heat: float = 0.0
var _stars: int = 0
var _grace_remaining: float = 0.0
var _dispatch_remaining: float = 0.0
var _last_known_position: Vector3 = Vector3.ZERO
var _active_units: Dictionary[Unit, int] = {}


func report_incident(amount: float, location: Vector3) -> void:
	if not is_finite(amount) or amount <= 0.0 or not location.is_finite():
		return
	_last_known_position = location
	_grace_remaining = PURSUIT_GRACE
	_set_heat(_heat + amount)


func report_sighting(location: Vector3) -> void:
	if _stars > 0 and location.is_finite():
		_last_known_position = location
		_grace_remaining = PURSUIT_GRACE


func clear_heat() -> void:
	_grace_remaining = 0.0
	_set_heat(0.0)


func unit_entered(unit: Unit) -> void:
	_active_units[unit] = _unit_count(unit) + 1


func unit_exited(unit: Unit) -> void:
	_active_units[unit] = maxi(0, _unit_count(unit) - 1)


func _process(delta: float) -> void:
	if _heat <= 0.0:
		return
	_grace_remaining = maxf(0.0, _grace_remaining - delta)
	if _grace_remaining == 0.0:
		_set_heat(_heat - HEAT_DECAY * delta)
	if _stars == 0:
		return
	_dispatch_remaining = maxf(0.0, _dispatch_remaining - delta)
	if _dispatch_remaining == 0.0:
		_dispatch_remaining = DISPATCH_INTERVALS[_stars]
		_request_unit()


func _set_heat(value: float) -> void:
	_heat = clampf(value, 0.0, 100.0)
	var new_stars: int = 0
	for threshold: float in STAR_THRESHOLDS:
		if _heat >= threshold:
			new_stars += 1
	if new_stars != _stars:
		var previous: int = _stars
		_stars = new_stars
		_dispatch_remaining = 0.0
		stars_changed.emit(previous, _stars)


func _request_unit() -> void:
	if _stars >= 5 and _unit_count(Unit.HELICOPTER) < 1:
		dispatch_requested.emit(Unit.HELICOPTER, _last_known_position)
	elif _stars >= 4 and _unit_count(Unit.TANK) < 1:
		dispatch_requested.emit(Unit.TANK, _last_known_position)
	elif _stars >= 3 and _unit_count(Unit.SWAT_VAN) < 1:
		dispatch_requested.emit(Unit.SWAT_VAN, _last_known_position)
	elif _stars >= 2 and _unit_count(Unit.PATROL_CAR) < 2:
		dispatch_requested.emit(Unit.PATROL_CAR, _last_known_position)
	elif _unit_count(Unit.FOOT_POLICE) < mini(4, _stars + 1):
		dispatch_requested.emit(Unit.FOOT_POLICE, _last_known_position)


func _unit_count(unit: Unit) -> int:
	return _active_units.get(unit, 0)
