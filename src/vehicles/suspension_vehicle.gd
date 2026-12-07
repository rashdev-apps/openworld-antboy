class_name SuspensionVehicle
extends BaseVehicle

@export var travel: float = 0.54
@export var wheel_radius: float = 0.35
@export var spring_rate: float = 23_000.0
@export var spring_damping: float = 3_400.0
@export var tire_grip: float = 1.2
@export var motor_force: float = 5_900.0
@export var top_speed: float = 27.0
@export_flags_3d_physics var support_mask: int = 5
@export var anti_roll_rate: float = 0.0

var _mounts: Array[Vector3] = []
var _rays: Array[PhysicsRayQueryParameters3D] = []
var _loads: PackedFloat32Array = PackedFloat32Array()
var _wheel_drop: PackedFloat32Array = PackedFloat32Array()
var _steer: float = 0.0
var _parked_still: float
var surface_grip: float = 1.0
var activity_engine_scale: float = 1.0


func has_ground_contact() -> bool:
	for load: float in _loads:
		if load > 1.0:
			return true
	return false


func _ready() -> void:
	super._ready()
	var points: Node3D = $Suspension
	for child: Node in points.get_children():
		if child is Marker3D:
			var mount: Marker3D = child as Marker3D
			_mounts.append(points.position + mount.position)
			var hit: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
			hit.collision_mask = support_mask
			hit.exclude = [get_rid()]
			_rays.append(hit)
			_loads.append(0.0)
			_wheel_drop.append(travel)


func _integrate_forces(physics: PhysicsDirectBodyState3D) -> void:
	if held:
		return
	var active: bool = has_controls()
	var desired_steer: float = command.steering if active else 0.0
	var steer_rate: float = 6.2 if absf(desired_steer) < 0.05 else 4.6
	_steer = move_toward(_steer, desired_steer, physics.step * steer_rate)
	var frame: Transform3D = physics.transform
	var up: Vector3 = frame.basis.y.normalized()
	var forward: Vector3 = -frame.basis.z.normalized()
	var speed: float = physics.linear_velocity.dot(forward)
	var wheel_mass: float = mass / maxf(1.0, _mounts.size())
	var speed_limit: float = top_speed * (_boost_speed() if active and command.boost else 1.0)
	speed_limit *= lerpf(0.68, 1.0, surface_grip) * sqrt(activity_engine_scale)
	var brake_strength: float = _brake_strength(speed) if active else 1.0
	var space: PhysicsDirectSpaceState3D = physics.get_space_state()
	for index: int in _mounts.size():
		if not _wheel_available(index):
			_loads[index] = 0.0
			_wheel_drop[index] = travel
			continue
		var origin: Vector3 = frame * _mounts[index]
		var query: PhysicsRayQueryParameters3D = _rays[index]
		query.from = origin
		query.to = origin - up * (travel + wheel_radius)
		var result: Dictionary = space.intersect_ray(query)
		if result.is_empty():
			_loads[index] = 0.0
			_wheel_drop[index] = travel
			continue
		@warning_ignore("unsafe_cast")
		var point: Vector3 = result["position"] as Vector3
		@warning_ignore("unsafe_cast")
		var normal: Vector3 = result["normal"] as Vector3
		if normal.dot(up) < 0.45 or normal.y < 0.48:
			_loads[index] = 0.0
			_wheel_drop[index] = travel
			continue
		var offset: Vector3 = origin - frame.origin
		var mount_speed: Vector3 = physics.linear_velocity + physics.angular_velocity.cross(
			offset - physics.center_of_mass
		)
		var extension: float = clampf(origin.distance_to(point) - wheel_radius, 0.0, travel)
		_wheel_drop[index] = extension
		var compression: float = travel - extension
		var spring: float = compression * spring_rate - mount_speed.dot(up) * spring_damping
		var load: float = clampf(spring, 0.0, wheel_mass * 22.0)
		_loads[index] = load

		var patch_offset: Vector3 = point - frame.origin
		var patch_speed: Vector3 = physics.linear_velocity + physics.angular_velocity.cross(
			patch_offset - physics.center_of_mass
		)
		var steering_angle: float = _steering_angle(index, speed)
		var along: Vector3 = forward.rotated(up, steering_angle).slide(normal).normalized()
		var across: Vector3 = along.cross(normal).normalized()
		var grip: float = load * _grip_factor(index) * surface_grip
		var lateral: float = clampf(-patch_speed.dot(across) * wheel_mass * 3.9, -grip, grip)
		var motor: float = _wheel_drive(index) * motor_force * wheel_mass / mass * (1.0 - brake_strength) if active else 0.0
		motor *= lerpf(0.72, 1.0, surface_grip) * activity_engine_scale
		var patch_forward: float = patch_speed.dot(along)
		if signf(patch_forward) == signf(motor):
			motor *= 1.0 - smoothstep(speed_limit * 0.79, speed_limit, absf(patch_forward))
		var rolling: float = clampf(-patch_forward * wheel_mass * (0.24 + brake_strength * 7.0), -grip, grip)
		var longitudinal: float = clampf(motor + rolling, -grip, grip)
		var traction: Vector3 = (along * longitudinal + across * lateral).limit_length(grip)
		physics.apply_force(up * load, offset)
		physics.apply_force(traction, patch_offset)
	if anti_roll_rate > 0.0:
		for left: int in range(0, _mounts.size() - 1, 2):
			var right: int = left + 1
			if _loads[left] <= 0.0 or _loads[right] <= 0.0:
				continue
			var balance: float = clampf(
				(_wheel_drop[right] - _wheel_drop[left]) * anti_roll_rate,
				-_loads[left] * .55, _loads[right] * .55
			)
			physics.apply_force(up * balance, frame.basis * _mounts[left])
			physics.apply_force(-up * balance, frame.basis * _mounts[right])
	if state == State.PARKED and physics.linear_velocity.length_squared() < 0.012 and physics.angular_velocity.length_squared() < 0.012 and has_ground_contact():
		_parked_still += physics.step
		if _parked_still > 0.55:
			_parked_still = 0.0
			physics.linear_velocity = Vector3.ZERO
			physics.angular_velocity = Vector3.ZERO
			physics.sleeping = true
			return
	else:
		_parked_still = 0.0
	var speed_magnitude: float = physics.linear_velocity.length()
	physics.apply_central_force(-physics.linear_velocity * speed_magnitude * 0.45)


func _wheel_available(_index: int) -> bool:
	return true


func _steering_angle(_index: int, _speed: float) -> float:
	return 0.0


func _wheel_drive(_index: int) -> float:
	return command.throttle


func _grip_factor(_index: int) -> float:
	return tire_grip


func _boost_speed() -> float:
	return 1.0


func _brake_strength(_speed: float) -> float:
	return 1.0 if command.brake else 0.0
