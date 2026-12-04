class_name AttackHelicopter
extends BaseVehicle

@onready var _main: Node3D = $Visual.find_child("MainRotor", true, false) as Node3D
@onready var _tail: Node3D = $Visual.find_child("TailRotor", true, false) as Node3D
@onready var _main_blur: MeshInstance3D = $MainRotorBlur
@onready var _tail_blur: MeshInstance3D = $TailRotorBlur
@onready var _gun: Marker3D = $Minigun
@onready var _rockets: Marker3D = $RocketPod

var lock_progress: float = 0.0
var locked_target: AntboyTarget:
	get:
		return _lock_target if lock_progress >= 1.0 and is_instance_valid(_lock_target) else null

var _hold_height: float = 0.0
var _had_controls: bool = false
var _rotor_speed: float = 0.0
var _gun_wait: float = 0.0
var _rocket_wait: float = 0.0
var _scan_wait: float = 0.0
var _lock_target: AntboyTarget
var _rotor_player: AnimationPlayer
var _use_rotor_clip: bool = false


func _ready() -> void:
	super._ready()
	var source: AnimationPlayer = animation_player()
	if source == null or not source.has_animation(&"rotor_spin"):
		return
	_rotor_player = AnimationPlayer.new()
	_rotor_player.name = "RotorAnimation"
	# The copied track paths are relative to the source player's parent (Visual).
	source.get_parent().add_child(_rotor_player)
	var library: AnimationLibrary = source.get_animation_library("").duplicate(true) as AnimationLibrary
	_rotor_player.add_animation_library("", library)
	var clip: Animation = _rotor_player.get_animation(&"rotor_spin")
	clip.loop_mode = Animation.LOOP_LINEAR
	_rotor_player.play(&"rotor_spin")
	_rotor_player.speed_scale = 0.0
	_use_rotor_clip = true


func _integrate_forces(physics: PhysicsDirectBodyState3D) -> void:
	if not has_controls():
		_had_controls = false
		return
	var frame: Transform3D = physics.transform
	var height: float = frame.origin.y
	if not _had_controls:
		_hold_height = height
		_had_controls = true
	_hold_height = minf(185.0, _hold_height + command.collective * physics.step * 7.0)
	if command.collective < -0.08 and absf(physics.linear_velocity.y) < 0.3 and _hold_height < height - 1.2:
		_hold_height = height - 1.2
	var forward: Vector3 = (-frame.basis.z).slide(Vector3.UP).normalized()
	var right: Vector3 = forward.cross(Vector3.UP)
	var forward_accel: float = command.throttle * 0.48
	var strafe_accel: float = command.steering * 0.39
	var horizontal: Vector3 = physics.linear_velocity.slide(Vector3.UP)
	var tilt: Vector3 = (forward * forward_accel + right * strafe_accel - horizontal * 0.037).limit_length(0.61)
	var up: Vector3 = frame.basis.y.normalized()
	var desired_up: Vector3 = (Vector3.UP + tilt).normalized()
	var gravity: float = physics.total_gravity.length()
	var spring: float = clampf((_hold_height - height) * 3.7 - physics.linear_velocity.y * 2.8, -gravity, 12.5)
	var lift: float = maxf(0.0, gravity + spring) / maxf(up.y, 0.62)
	physics.apply_central_force(up * lift * mass - horizontal * mass * 0.13)

	var ang: Vector3 = physics.angular_velocity
	var stabilization: Vector3 = up.cross(desired_up) * 12.5 - ang.slide(Vector3.UP) * 4.3
	var yaw_accel: float = (-command.yaw * 1.35 - ang.y) * 4.1
	var torque_inertia: Vector3 = physics.inverse_inertia
	var frame_accel: Vector3 = frame.basis.inverse() * (stabilization + Vector3.UP * yaw_accel)
	if minf(torque_inertia.x, minf(torque_inertia.y, torque_inertia.z)) > 0.000001:
		physics.apply_torque(frame.basis * (frame_accel / torque_inertia))


func _tick_systems(delta: float) -> void:
	var active: bool = has_controls()
	_rotor_speed = move_toward(_rotor_speed, 31.0 if active else 0.0, delta * 16.0)
	if _use_rotor_clip and is_instance_valid(_rotor_player):
		_rotor_player.speed_scale = _rotor_speed / TAU
	else:
		_main.rotate_y(delta * _rotor_speed)
		_tail.rotate_x(delta * _rotor_speed * 1.8)
	_main_blur.visible = _rotor_speed > 21.0
	_tail_blur.visible = _rotor_speed > 21.0
	_gun_wait = maxf(0.0, _gun_wait - delta)
	_rocket_wait = maxf(0.0, _rocket_wait - delta)
	_scan_wait -= delta
	if not active:
		_lock_target = null
		lock_progress = 0.0
		return
	_update_lock(delta)
	if command.primary and _gun_wait <= 0.0:
		var forward: Vector3 = -global_basis.z
		var direction: Vector3 = (command.aim_point - _gun.global_position).normalized()
		if forward.dot(direction) < 0.70:
			direction = forward
		if VehicleArsenal.fire(self, _gun.global_position, direction, VehicleArsenal.Shot.GUN):
			play_fire_animation()
			_gun_wait = 0.095
	if command.secondary and _rocket_wait <= 0.0 and locked_target != null:
		if VehicleArsenal.fire(self, _rockets.global_position, -global_basis.z, VehicleArsenal.Shot.MISSILE, locked_target):
			play_fire_animation()
			_rocket_wait = 1.85


func _update_lock(delta: float) -> void:
	if not command.acquire_target and not command.secondary:
		_lock_target = null
		lock_progress = 0.0
		return
	if _scan_wait <= 0.0:
		_scan_wait = 0.17
		var wanted: AntboyTarget = _find_target()
		if wanted != _lock_target:
			_lock_target = wanted
			lock_progress = 0.0
	if is_instance_valid(_lock_target) and _lock_target.health > 0.0:
		lock_progress = minf(1.0, lock_progress + delta * 1.16)
	else:
		lock_progress = 0.0


func _find_target() -> AntboyTarget:
	var view_dir: Vector3 = (command.aim_point - _gun.global_position).normalized()
	var best: AntboyTarget
	var score: float = 0.0
	for item: Node in get_tree().get_nodes_in_group(&"antboy_targets"):
		var target: AntboyTarget = item as AntboyTarget
		if target == null or target == receiver or target.health <= 0.0:
			continue
		var offset: Vector3 = target.aim_point() - _gun.global_position
		var range_to_target: float = offset.length()
		if range_to_target > 140.0 or range_to_target < 2.0:
			continue
		var direction: Vector3 = offset / range_to_target
		var alignment: float = view_dir.dot(direction)
		var quality: float = alignment - range_to_target * 0.0016
		if alignment < 0.92 or direction.dot(-global_basis.z) < 0.50 or quality <= score:
			continue
		var block: SurfaceContact = SurfaceContact.trace(
			get_world_3d().direct_space_state, _gun.global_position, target.aim_point(), VehicleArsenal.HIT_MASK, [get_rid()]
		)
		if block != null and AntboyTarget.from_body(block.body) != target:
			continue
		score = quality
		best = target
	return best
