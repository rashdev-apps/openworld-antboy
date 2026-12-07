class_name VehicleBurst
extends PooledActor

@onready var _flash: MeshInstance3D = $Flash
@onready var _sparks: CPUParticles3D = $Sparks

var _age: float
var _radius: float
var _duration: float


func play(radius: float, particles: bool = true) -> void:
	_age = 0.0
	_radius = radius
	_duration = 0.5 if particles else 0.12
	_flash.scale = Vector3.ONE * radius * 0.62
	_flash.show()
	if particles:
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
	var progress: float = clampf(_age / minf(_duration, 0.23), 0.0, 1.0)
	_flash.scale = Vector3.ONE * _radius * sin((0.2 + 0.8 * progress) * PI)
	_flash.visible = progress < 1.0
	if _age >= _duration:
		cancel()
