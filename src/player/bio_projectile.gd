class_name BioProjectile
extends PooledActor

const SPEED: float = 28.0
const LIFETIME: float = 1.65

var _owner: Antboy
var _direction: Vector3
var _remaining: float = 0.0
var _live: bool = false


func _ready() -> void:
	released.connect(_on_released)


func launch(player: Antboy, direction: Vector3) -> void:
	_owner = player
	_direction = direction.normalized()
	_remaining = LIFETIME
	_live = true


func _physics_process(delta: float) -> void:
	if not _live:
		return
	_remaining -= delta
	if _remaining <= 0.0 or not is_instance_valid(_owner):
		expire()
		return
	var next: Vector3 = global_position + _direction * (SPEED * delta)
	var hit: SurfaceContact = _owner.ray(global_position, next, 45)
	if hit != null:
		var target: AntboyTarget = AntboyTarget.from_body(hit.body)
		if target != null:
			target.hit(26.0, 1.6)
			target.apply_acid()
		expire()
		return
	global_position = next


func expire() -> void:
	_live = false
	PoolManager.release(self)


func _on_released() -> void:
	_owner = null
	_remaining = 0.0
	_live = false
