class_name VehicleArsenal
extends RefCounted

enum Shot { GUN, SHELL, MISSILE }

const SHOTS: StringName = &"vehicle_shots"
const BURSTS: StringName = &"vehicle_bursts"
const HIT_MASK: int = 45
const FIRE_AUDIO: Array[AudioStream] = [
	preload("res://assets/audio/vehicle_gun.wav"), preload("res://assets/audio/vehicle_cannon.wav"),
	preload("res://assets/audio/vehicle_rocket.wav"),
]
const BLAST_AUDIO: AudioStream = preload("res://assets/audio/vehicle_blast.wav")


static func warmup() -> void:
	var shot_scene: PackedScene = load("res://src/weapons/vehicle_projectile.tscn") as PackedScene
	var burst_scene: PackedScene = load("res://src/weapons/vehicle_burst.tscn") as PackedScene
	PoolManager.prewarm(SHOTS, shot_scene, 36)
	PoolManager.prewarm(BURSTS, burst_scene, 20)


static func fire(
		source: PhysicsBody3D, origin: Vector3, direction: Vector3, shot: Shot,
		target: AntboyTarget = null
) -> bool:
	if direction.length_squared() < 0.01:
		return false
	var projectile: VehicleProjectile = PoolManager.acquire(
		SHOTS, Transform3D(Basis.IDENTITY, origin)) as VehicleProjectile
	if projectile == null:
		return false
	projectile.launch(source.get_rid(), direction.normalized(), shot, target)
	if source is BaseVehicle:
		var vehicle: BaseVehicle = source as BaseVehicle
		if vehicle.pilot is Antboy:
			WantedManager.report_incident(0.8 if shot == Shot.GUN else 8.0, origin)
			if shot != Shot.GUN:
				Input.vibrate_handheld(35)
				var driver: Antboy = vehicle.pilot as Antboy
				driver.view.shake(0.95 if shot == Shot.SHELL else 0.5)
	AudioManager.play_spatial(FIRE_AUDIO[shot], origin, AudioManager.SpatialBus.COMBAT, -14.0 if shot == Shot.GUN else -5.0)
	burst(origin + direction * 0.32, 0.68 if shot == Shot.GUN else 1.15, false)
	return true


static func strike(body: Node3D, point: Vector3, damage: float) -> void:
	var target: AntboyTarget = AntboyTarget.from_body(body)
	if target == null or target.health <= 0.0:
		return
	if body is RaycastCar:
		var car: RaycastCar = body as RaycastCar
		car.damage_assembly(point, damage)
	target.hit(damage)


static func blast(world: World3D, point: Vector3, radius: float, damage: float, excluded: RID, basic_effect: bool = true) -> void:
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = radius
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform.origin = point
	query.collision_mask = HIT_MASK & ~1
	query.exclude = [excluded]
	var processed: Dictionary[Node3D, bool] = {}
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	for item: Dictionary in space.intersect_shape(query, 24):
		var collider: Variant = item.get("collider")
		if not collider is Node3D:
			continue
		@warning_ignore("unsafe_cast")
		var body: Node3D = collider as Node3D
		if not is_instance_valid(body) or processed.has(body):
			continue
		processed[body] = true
		var target: AntboyTarget = AntboyTarget.from_body(body)
		var center: Vector3 = target.aim_point() if target != null else body.global_position
		var offset: Vector3 = center - point
		var falloff: float = clampf(1.0 - offset.length() / radius, 0.0, 1.0)
		if falloff <= 0.0:
			continue
		if SurfaceContact.trace(space, point + Vector3.UP * 0.1, center, 1, []) != null:
			continue
		if body is RigidBody3D:
			var prop: RigidBody3D = body as RigidBody3D
			prop.apply_central_impulse((offset.normalized() + Vector3.UP * 0.36) * prop.mass * falloff * 7.0)
		VehicleArsenal.strike(body, center, damage * lerpf(0.18, 1.0, falloff))
	if basic_effect:
		AudioManager.play_spatial(BLAST_AUDIO, point, AudioManager.SpatialBus.COMBAT, -3.0)
		burst(point, minf(2.8, radius * 0.42))


static func burst(point: Vector3, size: float, sparks: bool = true) -> void:
	var fx: VehicleBurst = PoolManager.acquire(BURSTS, Transform3D(Basis.IDENTITY, point)) as VehicleBurst
	if fx != null:
		fx.play(size, sparks)
