class_name Civilian
extends CharacterBody3D

@export var model: PackedScene
@export var route: PackedVector3Array
@export_range(0.8, 2.3) var pace: float = 1.45

var _origin: Vector3
var _waypoint: int
var _stride: float
var _wait: float
var _blocked: float
var _flee_time: float
var _flee_direction: Vector3
var _limbs: Array[Node3D] = []


func _ready() -> void:
	_origin = global_position
	var visual: Node3D = model.instantiate() as Node3D
	add_child(visual)
	for pivot: String in ["Leg_L", "Leg_R", "Arm_L", "Arm_R"]:
		_limbs.append(visual.find_child(pivot, true, false) as Node3D)
	_wait = pace - 0.75


func flee_from(point: Vector3) -> void:
	var away: Vector3 = (global_position - point).slide(Vector3.UP)
	if away.length_squared() < 625.0:
		_flee_time = 2.5
		_flee_direction = away.normalized()


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	var wanted: Vector3 = Vector3.ZERO
	if _flee_time > 0.0:
		_flee_time -= delta
		wanted = _flee_direction * 3.3
	elif _wait > 0.0:
		_wait -= delta
	elif not route.is_empty():
		var offset: Vector3 = (_origin + route[_waypoint] - global_position).slide(Vector3.UP)
		if offset.length_squared() < 0.11 or _blocked > 1.05:
			_waypoint = (_waypoint + 1) % route.size()
			_wait = 0.48
			_blocked = 0.0
		else:
			wanted = offset.normalized() * pace
	if wanted.length_squared() > 0.05:
		var heading: float = atan2(-wanted.x, -wanted.z)
		rotation.y = rotate_toward(rotation.y, heading, 4.5 * delta)
	velocity.x = move_toward(velocity.x, wanted.x, 5.0 * delta)
	velocity.z = move_toward(velocity.z, wanted.z, 5.0 * delta)
	move_and_slide()

	var walking_speed: float = get_real_velocity().slide(Vector3.UP).length()
	_blocked = _blocked + delta if walking_speed < 0.18 and wanted != Vector3.ZERO else 0.0
	_stride += delta * walking_speed * 4.8
	var swing: float = sin(_stride) * clampf(walking_speed * 0.29, 0.0, 0.53)
	for i: int in _limbs.size():
		var limb: Node3D = _limbs[i]
		if limb != null:
			var angle: float = swing if i in [0, 3] else -swing
			limb.rotation.x = lerpf(limb.rotation.x, angle, minf(1.0, delta * 17.0))
