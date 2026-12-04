class_name TrackedTank
extends SuspensionVehicle

@onready var _turret: Node3D = $Visual.find_child("TankTurret", true, false) as Node3D
@onready var _barrel: Node3D = $Visual.find_child("TankBarrel", true, false) as Node3D
@onready var _muzzle: Node3D = $Visual.find_child("MuzzleSocket", true, false) as Node3D

var _reload: float = 0.0
var _coax: float = 0.0
var _recoil: float = 0.0
var _barrel_home: Vector3


func _ready() -> void:
	super._ready()
	_barrel_home = _barrel.position


func _wheel_drive(index: int) -> float:
	if command.brake:
		return 0.0
	var differential: float = _steer * (0.95 - absf(command.throttle) * 0.53)
	return clampf(command.throttle + differential * (-signf(_mounts[index].x)), -1.0, 1.0)


func _grip_factor(_index: int) -> float:
	return tire_grip * lerpf(1.0, 0.57, absf(_steer))


func _tick_systems(delta: float) -> void:
	_reload = maxf(0.0, _reload - delta)
	_coax = maxf(0.0, _coax - delta)
	_recoil = move_toward(_recoil, 0.0, delta * 1.1)
	_barrel.position = _barrel_home + _barrel.basis.z * _recoil
	if not has_controls():
		return
	var aim: Vector3 = global_basis.inverse() * (command.aim_point - _turret.global_position)
	if aim.length_squared() > 0.25:
		var yaw_angle: float = atan2(-aim.x, -aim.z)
		var elevation: Vector3 = global_basis.inverse() * (command.aim_point - _muzzle.global_position)
		var flight: float = Vector2(elevation.x, elevation.z).length() / VehicleProjectile.SHELL_SPEED
		var drop: float = 0.5 * VehicleProjectile.SHELL_DROP * flight * flight
		var pitch_angle: float = clampf(atan2(elevation.y + drop, Vector2(elevation.x, elevation.z).length()), -0.18, 0.62)
		_turret.rotation.y = rotate_toward(_turret.rotation.y, yaw_angle, delta * 1.8)
		_barrel.rotation.x = move_toward(_barrel.rotation.x, pitch_angle, delta * 1.5)
	var direction: Vector3 = -_muzzle.global_basis.z
	if command.primary and _reload <= 0.0:
		if VehicleArsenal.fire(self, _muzzle.global_position, direction, VehicleArsenal.Shot.SHELL):
			play_fire_animation()
			_reload = 2.2
			_recoil = 0.24
			apply_impulse(-direction * mass * 0.39, _muzzle.global_position - global_position)
	if command.secondary and _coax <= 0.0:
		if VehicleArsenal.fire(self, _muzzle.global_position + _turret.global_basis.x * 0.27, direction, VehicleArsenal.Shot.GUN):
			play_fire_animation()
			_coax = 0.13


func _on_contact(body: Node, speed: float) -> void:
	if not has_controls() or speed < 3.2 or not body is Node3D:
		return
	var obstacle: Node3D = body as Node3D
	if body is BaseVehicle and not body is RaycastCar:
		return
	VehicleArsenal.strike(obstacle, obstacle.global_position, minf(180.0, 52.0 + speed * 12.0))
