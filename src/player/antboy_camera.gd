class_name AntboyCamera
extends Node3D

const ORBIT_SENSITIVITY: float = 0.0045

@onready var _yaw_node: Node3D = $Yaw
@onready var _pitch_node: Node3D = $Yaw/Pitch
@onready var _boom_end: Node3D = $Yaw/Pitch/BoomEnd
@onready var camera: Camera3D = $Camera

var _yaw: float = 0.0
var _pitch: float = -0.16
var _frame: Basis = Basis.IDENTITY
var _target_frame: Basis = Basis.IDENTITY
var _offset: Vector3 = Vector3.ZERO
var _player_rid: RID
var _vehicle_rid: RID
var _shake: float = 0.0
var _shake_time: float = 0.0
var _target_fov: float = 71.0
var _shoulder: float = 0.0
var _boom_length: float = 4.8
var _pivot_height: float
var _near_wall: bool = false
var _sweep: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()


func _process(delta: float) -> void:
	# Sample the collision-limited boom in the same render frame as interpolated actors.
	camera.global_transform = _boom_end.get_global_transform_interpolated()
	camera.fov = lerpf(camera.fov, _target_fov, 1.0 - exp(-delta * 15.0))
	_shake = move_toward(_shake, 0.0, delta * 3.6)
	_shake_time += delta * 74.0
	camera.h_offset = 0.0 if _near_wall else sin(_shake_time) * _shake * 0.14
	camera.v_offset = 0.0 if _near_wall else cos(_shake_time * 1.52) * _shake * 0.10


func setup(player_rid: RID, start: Vector3) -> void:
	top_level = true
	_player_rid = player_rid
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.31
	_sweep.shape = sphere
	_sweep.collision_mask = 1
	global_position = start
	_pivot_height = start.y
	_pitch_node.rotation.x = _pitch
	reset_physics_interpolation()
	camera.global_transform = _boom_end.global_transform


func orbit(delta: Vector2) -> void:
	_yaw = wrapf(_yaw - delta.x * ORBIT_SENSITIVITY, -PI, PI)
	_pitch = clampf(_pitch - delta.y * ORBIT_SENSITIVITY, -1.22, 0.94)


func reset_frame(target: Vector3, normal: Vector3, forward: Vector3) -> void:
	_target_frame = Basis.looking_at(forward, normal)
	_frame = _target_frame
	_yaw = 0.0
	_pitch = -0.16
	global_position = target
	_pivot_height = target.y
	_boom_length = 4.8
	_boom_end.position = Vector3(0, 0, 4.8)
	basis = _frame
	_yaw_node.rotation.y = _yaw
	_pitch_node.rotation.x = _pitch
	reset_physics_interpolation()
	camera.global_transform = _boom_end.global_transform


func reorient(up: Vector3, forward: Vector3) -> void:
	_target_frame = Basis.looking_at(forward, up)


func view_forward() -> Vector3:
	return -(_target_frame * Basis(Vector3.UP, _yaw)).z


func aim_direction() -> Vector3:
	return -(global_basis * Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)).z


func follow(world_center: Vector3, player_up: Vector3, delta: float, dashing: bool = false) -> void:
	var weight: float = 1.0 - exp(-delta * 15.0)
	_frame = _frame.slerp(_target_frame, weight).orthonormalized()
	_offset = _offset.lerp(player_up * 0.49, weight)
	if absf(_pivot_height - world_center.y) > 6.0:
		_pivot_height = world_center.y
	_pivot_height = lerpf(_pivot_height, world_center.y, 1.0 - exp(-delta * 19.0))
	global_position = Vector3(world_center.x, _pivot_height, world_center.z) + _offset
	basis = _frame
	_yaw_node.rotation.y = _yaw
	_pitch_node.rotation.x = _pitch
	_place_boom(world_center, 4.85, 0.68, delta)
	_target_fov = 77.0 if dashing else 71.0


func begin_vehicle_follow(vehicle_rid: RID) -> void:
	_vehicle_rid = vehicle_rid


func stop_vehicle_follow() -> void:
	_vehicle_rid = RID()
	_shoulder = 0.0


func follow_vehicle(
	anchor: Vector3, body_center: Vector3, heading: Vector3, distance: float, delta: float,
	speed: float = 0.0, boosting: bool = false
) -> void:
	var weight: float = 1.0 - exp(-delta * 7.5)
	reorient(Vector3.UP, heading)
	_frame = _frame.slerp(_target_frame, weight).orthonormalized()
	global_position = global_position.lerp(anchor, weight)
	basis = _frame
	if speed > 1.8:
		_yaw = lerp_angle(_yaw, 0.0, 1.0 - exp(-delta * 1.15))
	_yaw_node.rotation.y = _yaw
	_pitch_node.rotation.x = _pitch
	_place_boom(body_center, distance, 0.0, delta)
	_target_fov = 71.0 + clampf(speed * 0.24, 0.0, 6.0) + (3.5 if boosting else 0.0)


func shake(strength: float) -> void:
	_shake = maxf(_shake, minf(1.0, strength * 0.6))


func _place_boom(safe_origin: Vector3, distance: float, desired_shoulder: float, delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var exclude: Array[RID] = [_player_rid]
	if _vehicle_rid.is_valid():
		exclude.append(_vehicle_rid)
	_sweep.exclude = exclude
	var axes: Basis = _pitch_node.global_basis
	var weight: float = 1.0 - exp(-delta * 10.0)
	var shoulder: float = lerpf(_shoulder, desired_shoulder, weight)
	var offset: Vector3 = global_position - safe_origin + axes.x * shoulder
	# Constrain the pivot as well as the boom. A smoothed pivot can cross the
	# inside of a corner while the rider goes around its outside.
	var pivot_fraction: float = _clear_fraction(space, safe_origin, offset)
	var pivot: Vector3 = safe_origin + offset * pivot_fraction
	_shoulder = shoulder * pivot_fraction
	var clearance: float = distance * _clear_fraction(space, pivot, axes.z * distance)
	var length_before: float = _boom_length
	_boom_length = minf(clearance, lerpf(_boom_length, clearance, 1.0 - exp(-delta * 7.0)))
	_boom_end.global_position = pivot + axes.z * _boom_length
	_near_wall = pivot_fraction < 1.0 or clearance < distance
	if _near_wall and (pivot_fraction < 1.0 or length_before - _boom_length > 0.1):
		_boom_end.reset_physics_interpolation()


func _clear_fraction(space: PhysicsDirectSpaceState3D, origin: Vector3, motion: Vector3) -> float:
	if motion.length_squared() < 0.0001:
		return 1.0
	_sweep.transform = Transform3D(Basis.IDENTITY, origin)
	_sweep.motion = motion
	var fractions: PackedFloat32Array = space.cast_motion(_sweep)
	if fractions.is_empty() or fractions[0] >= 1.0:
		return 1.0
	return maxf(0.0, fractions[0] - 0.055 / motion.length())
