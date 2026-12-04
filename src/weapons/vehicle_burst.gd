class_name VehicleBurst
extends PooledActor

@onready var _flash: MeshInstance3D = $Flash
@onready var _sparks: CPUParticles3D = $Sparks

var _age: float
var _radius: float


func play(radius: float) -> void:
	_age = 0.0
	_radius = radius
	_flash.scale = Vector3.ONE * radius * 0.25
	_flash.transparency = 0.0
	_sparks.scale = Vector3.ONE * maxf(0.65, radius)
	_sparks.restart()
	_sparks.emitting = true
	set_process(true)


func cancel() -> void:
	_sparks.emitting = false
	set_process(false)
	PoolManager.release(self)


func _process(delta: float) -> void:
	_age += delta
	var progress: float = clampf(_age / 0.26, 0.0, 1.0)
	_flash.scale = Vector3.ONE * lerpf(_radius * 0.25, _radius, progress)
	_flash.transparency = progress
	if _age > 0.5:
		cancel()
