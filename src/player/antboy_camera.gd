class_name AntboyCamera
extends Node3D

const ORBIT_SENSITIVITY: float = 0.0045

@onready var _yaw_node: Node3D = $Yaw
@onready var _pitch_node: Node3D = $Yaw/Pitch
@onready var _arm: SpringArm3D = $Yaw/Pitch/SpringArm
@onready var camera: Camera3D = $Yaw/Pitch/SpringArm/Camera

var _yaw: float = 0.0
var _pitch: float = -0.16
var _frame: Basis = Basis.IDENTITY
var _target_frame: Basis = Basis.IDENTITY
var _offset: Vector3 = Vector3.ZERO
var _scale: float = 1.0
var _player_rid: RID
var _vehicle_rid: RID
var _shake: float = 0.0


func setup(player_rid: RID, start: Vector3) -> void:
	top_level = true
	_player_rid = player_rid
	_arm.add_excluded_object(player_rid)
	global_position = start
	_arm.spring_length = 4.8
	_pitch_node.rotation.x = _pitch
	reset_physics_interpolation()


func orbit(delta: Vector2) -> void:
	_yaw = wrapf(_yaw - delta.x * ORBIT_SENSITIVITY, -PI, PI)
	_pitch = clampf(_pitch - delta.y * ORBIT_SENSITIVITY, -1.22, 0.94)


func reset_frame(target: Vector3, normal: Vector3, forward: Vector3) -> void:
	_target_frame = Basis.looking_at(forward, normal)
	_frame = _target_frame
	_yaw = 0.0
	_pitch = -0.16
	global_position = target
	basis = _frame
	_yaw_node.rotation.y = _yaw
	_pitch_node.rotation.x = _pitch
	reset_physics_interpolation()


func reorient(up: Vector3, forward: Vector3) -> void:
	_target_frame = Basis.looking_at(forward, up)


func view_forward() -> Vector3:
	return -(_target_frame * Basis(Vector3.UP, _yaw)).z


func aim_direction() -> Vector3:
	return -(global_basis * Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)).z


func follow(world_center: Vector3, player_up: Vector3, size: float, delta: float, dashing: bool = false) -> void:
	var weight: float = 1.0 - exp(-delta * 15.0)
	_frame = _frame.slerp(_target_frame, weight).orthonormalized()
	_scale = lerpf(_scale, size, weight)
	_offset = _offset.lerp(player_up * (0.49 * size), weight)
	global_position = world_center + _offset
	basis = _frame
	_yaw_node.rotation.y = _yaw
	_pitch_node.rotation.x = _pitch
	var shoulder: float = (0.31 + minf(_scale, 1.0) * 0.56) + maxf(0.0, _scale - 1.0) * 0.38
	var lateral: Vector3 = _yaw_node.global_basis.x * shoulder
	var ignored: Array[RID] = [_player_rid]
	var obstacle: SurfaceContact = SurfaceContact.trace(
		get_world_3d().direct_space_state, global_position, global_position + lateral, 37, ignored
	)
	if obstacle != null:
		shoulder = maxf(0.0, global_position.distance_to(obstacle.point) - 0.25)
	_arm.position.x = shoulder
	_arm.spring_length = lerpf(2.35, 4.85, clampf(_scale, 0.0, 1.0)) + maxf(0.0, _scale - 1.0) * 2.55
	camera.fov = lerpf(camera.fov, 77.0 if dashing else 71.0, weight)


func begin_vehicle_follow(vehicle_rid: RID) -> void:
	_vehicle_rid = vehicle_rid
	_arm.add_excluded_object(_vehicle_rid)


func stop_vehicle_follow() -> void:
	if _vehicle_rid.is_valid():
		_arm.remove_excluded_object(_vehicle_rid)
	_vehicle_rid = RID()
	_shake = 0.0
	camera.h_offset = 0.0
	camera.v_offset = 0.0


func follow_vehicle(
	anchor: Vector3, heading: Vector3, distance: float, delta: float,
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
	_arm.position.x = lerpf(_arm.position.x, 0.0, weight)
	_arm.spring_length = lerpf(_arm.spring_length, distance, weight)
	var target_fov: float = 71.0 + clampf(speed * 0.24, 0.0, 6.0) + (3.5 if boosting else 0.0)
	camera.fov = lerpf(camera.fov, target_fov, weight)
	_shake = move_toward(_shake, 0.0, delta * 3.6)
	var clock: float = float(Time.get_ticks_msec()) * 0.09
	camera.h_offset = sin(clock) * _shake * 0.14
	camera.v_offset = cos(clock * 1.52) * _shake * 0.10


func shake(strength: float) -> void:
	_shake = maxf(_shake, strength)
