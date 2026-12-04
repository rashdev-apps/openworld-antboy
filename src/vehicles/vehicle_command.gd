class_name VehicleCommand
extends RefCounted

var steering: float = 0.0
var throttle: float = 0.0
var brake: bool = false
var boost: bool = false
var primary: bool = false
var secondary: bool = false
var collective: float = 0.0
var yaw: float = 0.0
var acquire_target: bool = false
var aim_point: Vector3 = Vector3.ZERO


func clear() -> void:
	steering = 0.0
	throttle = 0.0
	brake = false
	boost = false
	primary = false
	secondary = false
	collective = 0.0
	yaw = 0.0
	acquire_target = false
