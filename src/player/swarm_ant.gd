class_name SwarmAnt
extends PooledActor

const LIFETIME: float = 8.0

@onready var _visual: Node3D = $Visual

var _owner: Antboy
var _target: AntboyTarget
var _remaining: float = 0.0
var _attack: float = 0.0
var _scan: float = 0.0
var _angle: float
var _live: bool = false


func _ready() -> void:
	released.connect(_on_released)


func deploy(player: Antboy, angle: float) -> void:
	_owner = player
	_angle = angle
	_remaining = LIFETIME
	_scan = angle / TAU * 0.23
	_attack = 0.0
	_live = true


func _physics_process(delta: float) -> void:
	if not _live:
		return
	_remaining -= delta
	if _remaining <= 0.0 or not is_instance_valid(_owner):
		expire()
		return
	_scan -= delta
	_attack -= delta
	if _scan <= 0.0:
		_scan = 0.33
		_target = _owner.powers.closest_target(global_position, 14.0, Vector3.ZERO, -1.0)
	var offset: Vector3 = Vector3(cos(_angle), 0.0, sin(_angle)) * 1.18
	var destination: Vector3 = _owner.global_position + offset
	if is_instance_valid(_target) and _target.health > 0.0:
		destination = _target.global_position
		if global_position.distance_squared_to(destination) < 0.92 and _attack <= 0.0:
			_target.hit(8.0, 0.3)
			_attack = 0.8
	var displacement: Vector3 = (destination - global_position).slide(Vector3.UP)
	var travel: Vector3 = displacement.limit_length(delta * 4.6)
	var start: Vector3 = global_position + Vector3.UP * 0.13
	if not travel.is_zero_approx():
		var obstruction: SurfaceContact = _owner.ray(start, start + travel, 37)
		if obstruction != null:
			travel = travel.slide(obstruction.normal)
		global_position += travel
		if not travel.is_zero_approx():
			basis = Basis.looking_at(travel.normalized(), Vector3.UP)
	var floor_hit: SurfaceContact = _owner.ray(global_position + Vector3.UP * 0.55, global_position - Vector3.UP * 3.1, 1)
	if floor_hit != null:
		global_position.y = move_toward(global_position.y, floor_hit.point.y + 0.025, delta * 4.1)
	else:
		global_position.y -= delta * 3.0
	_visual.position.y = absf(sin(_remaining * 32.0 + _angle)) * 0.045 if travel.length_squared() > 0.00002 else 0.0


func expire() -> void:
	_live = false
	PoolManager.release(self)


func _on_released() -> void:
	_owner = null
	_target = null
	_live = false
