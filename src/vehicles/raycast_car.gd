class_name RaycastCar
extends SuspensionVehicle

const WHEEL_NAMES: Array[String] = ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]
@export var alternate_visual: PackedScene
@export var tall_hull: float = 0.0
var _wheels: Array[Node3D] = []
var _doors: Array[Node3D] = []
var _wheel_health: PackedFloat32Array = PackedFloat32Array([100.0, 100.0, 100.0, 100.0])
var _spin: float = 0.0
var _brake_level: float = 0.0
var _brakes: OmniLight3D
var _fire_wait: float
@onready var _gun: Marker3D = $Gun


func _ready() -> void:
	if alternate_visual != null:
		var previous: Node3D = $Visual
		var replacement: Node3D = alternate_visual.instantiate() as Node3D
		replacement.position = previous.position
		remove_child(previous)
		previous.queue_free()
		replacement.name = "Visual"
		add_child(replacement)
	if tall_hull > 0.0:
		var hull: CollisionShape3D = $Hull
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = Vector3(1.86, tall_hull, 4.25)
		hull.position.y = tall_hull * 0.5 - 0.25
		hull.shape = shape
	super._ready()
	var model: Node3D = $Visual
	for wheel_name: String in WHEEL_NAMES:
		_wheels.append(model.find_child(wheel_name, true, false) as Node3D)
	_doors.append(model.find_child("Door_L", true, false) as Node3D)
	_doors.append(model.find_child("Door_R", true, false) as Node3D)
	_brakes = $BrakeGlow


func _steering_angle(index: int, speed: float) -> float:
	var factor: float = 1.0 - smoothstep(6.0, 28.0, absf(speed)) * 0.48
	return -_steer * 0.62 * factor if index < 2 else 0.0


func _wheel_drive(index: int) -> float:
	if _brake_level > 0.0 and not (command.brake and absf(_steer) > 0.25):
		return 0.0
	var drive: float = maxf(-0.65, command.throttle) if linear_velocity.dot(heading()) > -7.5 or command.throttle >= 0.0 else 0.0
	return drive * (1.8 if command.boost and drive > 0.0 else 1.0) * (1.55 if index >= 2 else 0.45)


func _grip_factor(index: int) -> float:
	if index >= 2 and has_controls() and command.brake and absf(_steer) > 0.22:
		return tire_grip * 0.52
	return tire_grip


func _brake_strength(speed: float) -> float:
	var direction_change: bool = absf(speed) > 1.25 and speed * command.throttle < -0.2
	_brake_level = 1.0 if command.brake or direction_change else 0.0
	return _brake_level


func _boost_speed() -> float:
	return 1.46


func _wheel_available(index: int) -> bool:
	return _wheel_health[index] > 0.0


func _tick_systems(delta: float) -> void:
	_fire_wait = maxf(0.0, _fire_wait - delta)
	if has_controls() and command.primary and _fire_wait <= 0.0:
		var forward: Vector3 = -global_basis.z
		var aim: Vector3 = (command.aim_point - _gun.global_position).normalized()
		if aim.dot(forward) < 0.45:
			aim = forward
		if VehicleArsenal.fire(self, _gun.global_position, aim, VehicleArsenal.Shot.GUN):
			play_fire_animation()
			_fire_wait = 0.21
	var forward_speed: float = linear_velocity.dot(-global_basis.z)
	_spin = wrapf(_spin + forward_speed / wheel_radius * delta, -PI, PI)
	var model: Node3D = $Visual
	for index: int in _wheels.size():
		var wheel: Node3D = _wheels[index]
		if wheel != null:
			var target: float = _mounts[index].y - _wheel_drop[index] - model.position.y
			wheel.position.y = lerpf(wheel.position.y, target, 1.0 - exp(-delta * 20.0))
			wheel.rotation = Vector3(-_spin, _steering_angle(index, forward_speed), 0.0)
	for index: int in _doors.size():
		var door: Node3D = _doors[index]
		if door != null and door.visible:
			var opening: float = access_pose if (index == 0) == left_access else 0.0
			door.rotation.y = opening * (-0.86 if index == 0 else 0.86)
	var reverse_lights: bool = command.throttle < -0.1 and forward_speed < 0.8
	_brakes.light_energy = 1.05 if has_controls() and (_brake_level > 0.0 or reverse_lights) else 0.0


func damage_assembly(world_hit: Vector3, amount: float) -> void:
	var local: Vector3 = to_local(world_hit)
	if absf(local.x) > 0.75 and local.y > 0.37 and absf(local.z) < 1.0:
		var side: int = 0 if local.x < 0.0 else 1
		var door: Node3D = _doors[side]
		if door != null and amount >= 28.0:
			door.hide()
		return
	var nearest: int = -1
	var best: float = 0.78
	for index: int in _mounts.size():
		var distance: float = local.distance_to(_mounts[index])
		if distance < best:
			best = distance
			nearest = index
	if nearest >= 0:
		_wheel_health[nearest] = maxf(0.0, _wheel_health[nearest] - amount * 1.45)
		if not _wheel_available(nearest) and _wheels[nearest] != null:
			_wheels[nearest].hide()


func reset_prop() -> void:
	super.reset_prop()
	repair_assembly()


func repair_assembly() -> void:
	_wheel_health = PackedFloat32Array([100.0, 100.0, 100.0, 100.0])
	for wheel: Node3D in _wheels:
		if wheel != null:
			wheel.show()
	for door: Node3D in _doors:
		if door != null:
			door.show()
