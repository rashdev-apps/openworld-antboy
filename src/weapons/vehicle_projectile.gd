class_name VehicleProjectile
extends PooledActor

const SHELL_SPEED: float = 79.0
const SHELL_DROP: float = 9.8

@onready var _tracer: MeshInstance3D = $Tracer
@onready var _missile: Node3D = $Missile

var _shot: VehicleArsenal.Shot
var _velocity: Vector3
var _life: float
var _ignore: Array[RID] = []
var _target: AntboyTarget
var _query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()


func launch(source: RID, direction: Vector3, shot: VehicleArsenal.Shot, target: AntboyTarget) -> void:
	_shot = shot
	_target = target
	_ignore.assign([source])
	_query.exclude = _ignore
	_query.collision_mask = VehicleArsenal.HIT_MASK
	var speed: float = 138.0
	_life = 1.2
	match _shot:
		VehicleArsenal.Shot.SHELL:
			speed = SHELL_SPEED
			_life = 3.0
		VehicleArsenal.Shot.MISSILE:
			speed = 52.0
			_life = 5.0
	_velocity = direction * speed
	_tracer.visible = _shot != VehicleArsenal.Shot.MISSILE
	_tracer.scale = Vector3(1.0, 1.8, 1.0) if _shot == VehicleArsenal.Shot.GUN else Vector3(1.35, 0.75, 1.35)
	_missile.visible = _shot == VehicleArsenal.Shot.MISSILE
	_orient()
	reset_physics_interpolation()
	set_physics_process(true)


func cancel() -> void:
	_target = null
	set_physics_process(false)
	PoolManager.release(self)


func _physics_process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0:
		cancel()
		return
	if _shot == VehicleArsenal.Shot.MISSILE and is_instance_valid(_target) and _target.health > 0.0:
		var desired: Vector3 = (_target.aim_point() - global_position).normalized()
		_velocity = _velocity.normalized().lerp(desired, 1.0 - exp(-5.1 * delta)).normalized() * 52.0
	elif _shot == VehicleArsenal.Shot.SHELL:
		_velocity.y -= SHELL_DROP * delta
	_query.from = global_position
	_query.to = global_position + _velocity * delta
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_query)
	if hit.is_empty():
		global_position = _query.to
		_orient()
		return
	@warning_ignore("unsafe_cast")
	var point: Vector3 = hit["position"] as Vector3
	var collider: Variant = hit.get("collider")
	var body: Node3D
	if collider is Node3D:
		@warning_ignore("unsafe_cast")
		body = collider as Node3D
	match _shot:
		VehicleArsenal.Shot.GUN:
			VehicleArsenal.strike(body, point, 19.0)
			VehicleArsenal.burst(point, 0.65, false)
		VehicleArsenal.Shot.SHELL, VehicleArsenal.Shot.MISSILE:
			var shell: bool = _shot == VehicleArsenal.Shot.SHELL
			VehicleArsenal.strike(body, point, 68.0 if shell else 53.0)
			VehicleArsenal.blast(get_world_3d(), point, 7.5 if shell else 6.0, 82.0 if shell else 70.0, _ignore[0])
	cancel()


func _orient() -> void:
	var direction: Vector3 = _velocity.normalized()
	if direction.length_squared() > 0.1:
		global_basis = Basis.looking_at(direction, Vector3.RIGHT if absf(direction.y) > 0.97 else Vector3.UP)
