class_name CityTraffic
extends Node3D

const CAR: PackedScene = preload("res://assets/models/traffic_coupe.glb")
const TRUCK: PackedScene = preload("res://assets/models/traffic_pickup.glb")
const VAN: PackedScene = preload("res://assets/models/traffic_van.glb")
const PAINT: Array[Color] = [Color("#c62b36"), Color("#245ca0"), Color("#258875"), Color("#cf8228"), Color("#594b81")]

class Driver:
	var body: AnimatableBody3D
	var model: PackedScene
	var visual: Node3D
	var shape: BoxShape3D
	var road: Curve3D
	var progress: float
	var position: Vector3
	var speed: float = 0.0
	var cruise: float
	var ground_y: float = 0.04
	var ground_wait: float
	var wreck: ThrowableProp
	var wreck_time: float
	var braking: bool
	var probe_wait: float
	var player_contact: KinematicCollision3D = KinematicCollision3D.new()
	var blocked: bool
	var drivable: bool
	var distant_time: float
	var road_length: float

var _drivers: Array[Driver] = []
var _player: Antboy
var _shape: BoxShape3D = BoxShape3D.new()
var _utility_shape: BoxShape3D = BoxShape3D.new()
var _paint_materials: Array[StandardMaterial3D] = []


func configure(player: Antboy) -> void:
	_player = player
	_shape.size = Vector3(1.85, 1.19, 4.05)
	_utility_shape.size = Vector3(1.95, 1.59, 4.40)
	for tint: Color in PAINT:
		_paint_materials.append(SurfaceMaterials.road_paint(tint))
	_add_lane(PackedVector2Array([Vector2(131, 131), Vector2(381, 131), Vector2(381, 381), Vector2(131, 381)]), 8, 7.0)
	_add_lane(PackedVector2Array([Vector2(125, 125), Vector2(125, 387), Vector2(387, 387), Vector2(387, 125)]), 8, 10.0)
	_add_lane(PackedVector2Array([Vector2(69, 130), Vector2(126, 130), Vector2(126, 222), Vector2(69, 222)]), 5, 5.0)
	_add_lane(PackedVector2Array([Vector2(-893, 131), Vector2(-643, 131), Vector2(-643, 381), Vector2(-893, 381)]), 7, 9.5)
	_add_lane(PackedVector2Array([Vector2(-1150, -129), Vector2(-898, -129), Vector2(-898, 126), Vector2(-1150, 126)]), 5, 8.6)
	_add_lane(PackedVector2Array([Vector2(-898, 386), Vector2(-642, 386), Vector2(-642, 641), Vector2(-898, 641)]), 5, 9.2)


func _add_lane(corners: PackedVector2Array, count: int, speed: float) -> void:
	var road: Curve3D = Curve3D.new()
	for i: int in corners.size():
		var corner: Vector2 = corners[i]
		var incoming: Vector2 = corner.direction_to(corners[posmod(i - 1, corners.size())])
		var outgoing: Vector2 = corner.direction_to(corners[(i + 1) % corners.size()])
		var start: Vector2 = corner + incoming * 5.0
		var end: Vector2 = corner + outgoing * 5.0
		road.add_point(Vector3(start.x, 0.04, start.y), Vector3.ZERO, Vector3(-incoming.x, 0.0, -incoming.y) * 2.8)
		road.add_point(Vector3(end.x, 0.04, end.y), Vector3(-outgoing.x, 0.0, -outgoing.y) * 2.8)
	road.add_point(road.get_point_position(0), road.get_point_in(0), road.get_point_out(0))

	for slot: int in count:
		var driver: Driver = Driver.new()
		driver.road = road
		driver.road_length = road.get_baked_length()
		driver.progress = driver.road_length * (float(slot) + 0.27) / float(count)
		driver.cruise = speed
		var kind: int = _drivers.size() % 7
		driver.model = TRUCK if kind == 1 else (VAN if kind == 4 else CAR)
		driver.shape = _shape if driver.model == CAR else _utility_shape
		driver.body = AnimatableBody3D.new()
		driver.body.set_meta(&"traffic_controller", self)
		driver.body.set_meta(&"traffic_name", "Utility Truck" if driver.model == TRUCK else ("Delivery Van" if driver.model == VAN else "Coupe"))
		driver.probe_wait = float(slot % 6) * 0.015
		driver.body.add_to_group(&"antboy_throwables")
		driver.body.collision_layer = 0
		driver.body.collision_mask = 47
		driver.body.sync_to_physics = false
		driver.body.hide()
		driver.body.add_child(_collider(driver.shape))
		driver.visual = driver.model.instantiate() as Node3D
		driver.body.add_child(driver.visual)
		_apply_paint(driver.visual, _drivers.size() % PAINT.size())
		add_child(driver.body)
		driver.position = road.sample_baked(driver.progress)
		_place(driver)
		driver.body.reset_physics_interpolation()
		_drivers.append(driver)


func _physics_process(delta: float) -> void:
	var focus: Vector3 = _player.global_position
	var active_range: float = 165.0
	if GameManager.quality == GameManager.Quality.HIGH:
		active_range = 235.0
	elif GameManager.quality == GameManager.Quality.LOW:
		active_range = 125.0
	for driver: Driver in _drivers:
		if is_instance_valid(driver.wreck):
			_tick_wreck(driver, delta)
			continue
		var body: AnimatableBody3D = driver.body
		var range_m: float = active_range if body.visible else active_range - 25.0
		var nearby: bool = focus.y > -4.5 and driver.position.distance_squared_to(focus) < range_m * range_m
		var entering: bool = nearby and not body.visible
		if nearby != body.visible:
			body.visible = nearby
			body.collision_layer = 4 if nearby else 0
		if not nearby:
			driver.distant_time += delta
			if driver.distant_time < 0.12:
				continue
			_advance(driver, driver.cruise, driver.distant_time)
			driver.distant_time = 0.0
			continue
		if entering and driver.distant_time > 0.0:
			_advance(driver, driver.cruise, driver.distant_time)
			driver.distant_time = 0.0
		var target: float = driver.cruise
		driver.ground_wait -= delta
		if entering or driver.ground_wait <= 0.0:
			var surface: SurfaceContact = SurfaceContact.trace(get_world_3d().direct_space_state,
				driver.position + Vector3.UP * 0.7, driver.position - Vector3.UP * 0.8, 1, [])
			if surface != null:
				var target_y: float = surface.point.y + 0.034
				driver.ground_y = target_y if entering else lerpf(driver.ground_y, target_y, 0.45)
			driver.ground_wait = 0.18
		_place(driver)
		if entering:
			body.reset_physics_interpolation()
		var front: Vector3 = body.global_position - body.global_basis.z * 2.0 + Vector3.UP * 0.5
		var close_to_player: bool = body.global_position.distance_squared_to(focus) < 225.0
		if close_to_player and driver.speed > 2.2 and body.test_move(
			body.global_transform, -body.global_basis.z * (driver.speed * delta + 0.16), driver.player_contact, 0.015
		):
			var struck: Antboy = driver.player_contact.get_collider() as Antboy
			if struck != null:
				var impact: float = driver.speed + body.global_basis.z.dot(struck.velocity)
				struck.vehicle_impact(-body.global_basis.z, impact, driver.shape == _utility_shape)
				driver.blocked = true
				driver.speed *= 0.54
		driver.probe_wait -= delta
		if entering or driver.probe_wait <= 0.0:
			driver.probe_wait = 0.08
			var end: Vector3 = front - body.global_basis.z * (2.0 + driver.speed * 0.96)
			var obstacle: SurfaceContact = SurfaceContact.trace(get_world_3d().direct_space_state, front, end, 47, [body.get_rid()])
			driver.blocked = obstacle != null
			if obstacle != null:
				var closing: float = driver.speed
				if obstacle.body is RigidBody3D:
					closing += body.global_basis.z.dot((obstacle.body as RigidBody3D).linear_velocity)
				elif obstacle.body is CharacterBody3D:
					closing += body.global_basis.z.dot((obstacle.body as CharacterBody3D).velocity)
				if closing > 9.0 and front.distance_squared_to(obstacle.point) < 1.45:
					var struck: Antboy = obstacle.body as Antboy
					if struck != null:
						struck.vehicle_impact(-body.global_basis.z, closing, driver.shape == _utility_shape)
					crash(driver, closing)
					continue
				if not driver.braking and driver.speed > 6.0:
					CarCrashEffect.collision_sound(front, false)
		if driver.blocked:
			target = 0.0
		driver.braking = target == 0.0
		_advance(driver, target, delta)


func _advance(driver: Driver, target: float, delta: float) -> void:
	driver.speed = move_toward(driver.speed, target, delta * (9.0 if target == 0.0 else 3.2))
	driver.progress = fposmod(driver.progress + driver.speed * delta, driver.road_length)
	driver.position = driver.road.sample_baked(driver.progress)


func _place(driver: Driver) -> void:
	var current: Vector3 = driver.position
	var next: Vector3 = driver.road.sample_baked(fposmod(driver.progress + 0.65, driver.road_length))
	driver.body.position = Vector3(current.x, driver.ground_y, current.z)
	driver.body.rotation.y = atan2(current.x - next.x, current.z - next.z)


func _collider(shape: BoxShape3D) -> CollisionShape3D:
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = shape.size.y * 0.5 + 0.015
	return collision


func crash(driver: Driver, speed: float) -> void:
	_make_loose_vehicle(driver)
	var visual: Node3D = driver.wreck.get_node("Visual") as Node3D
	for item: Node in [visual] + visual.find_children("*", "MeshInstance3D", true, false):
		if item is MeshInstance3D:
			(item as MeshInstance3D).material_override = CarCrashEffect.CHARRED
	driver.wreck.linear_velocity = -driver.body.global_basis.z * speed * 0.52 + Vector3.UP * 3.3
	driver.wreck.angular_velocity = driver.body.global_basis * Vector3(2.4, 1.8, -2.6)
	CarCrashEffect.collision_sound(driver.wreck.global_position, true)
	CarCrashEffect.spawn(self, driver.wreck.global_position + Vector3.UP * 0.8)
	var distance: float = _player.global_position.distance_to(driver.wreck.global_position)
	if distance < 18.0:
		_player.view.shake(1.8 * (1.0 - distance / 18.0))
	if distance < 4.5 and not _player.riding:
		_player.velocity += (_player.global_position - driver.wreck.global_position).normalized() * 5.0


func external_collision(body: Node, speed: float) -> void:
	if not is_instance_valid(body):
		return
	for driver: Driver in _drivers:
		if driver.body == body and not is_instance_valid(driver.wreck):
			crash(driver, speed)
			return


func _tick_wreck(driver: Driver, delta: float) -> void:
	if driver.wreck.held:
		return
	if driver.drivable:
		var vehicle: BaseVehicle = driver.wreck as BaseVehicle
		if vehicle.state not in [BaseVehicle.State.PARKED, BaseVehicle.State.WRECKED]:
			return
		if vehicle.global_position.distance_squared_to(_player.global_position) < 1225.0:
			return
	driver.wreck_time -= delta
	if driver.wreck_time > 0.0:
		return
	driver.wreck.queue_free()
	driver.wreck = null
	driver.drivable = false
	driver.speed = 0.0
	driver.braking = false
	driver.progress = fposmod(driver.progress + driver.road.get_baked_length() * 0.36, driver.road.get_baked_length())
	driver.position = driver.road.sample_baked(driver.progress)


func can_grab(body: Node) -> bool:
	return body is AnimatableBody3D and (body as AnimatableBody3D).visible


func take_for_grab(body: Node3D) -> ThrowableProp:
	if not can_grab(body):
		return null
	for driver: Driver in _drivers:
		if driver.body == body and not is_instance_valid(driver.wreck):
			_make_loose_vehicle(driver)
			return driver.wreck
	return null


func nearby_vehicle() -> AnimatableBody3D:
	var closest: AnimatableBody3D
	var best: float = 22.0
	for driver: Driver in _drivers:
		if not driver.body.visible or is_instance_valid(driver.wreck):
			continue
		var offset: Vector3 = _player.global_position - driver.body.global_position
		if absf(offset.y) > 2.1:
			continue
		var gap: float = offset.length_squared()
		if gap < best and _player.ray(_player.middle(), driver.body.global_position + Vector3.UP * 0.65, 1) == null:
			closest = driver.body
			best = gap
	return closest


func claim_vehicle(body: AnimatableBody3D) -> BaseVehicle:
	for driver: Driver in _drivers:
		if driver.body != body or not body.visible or is_instance_valid(driver.wreck):
			continue
		var kind: VehicleCatalog.Kind = VehicleCatalog.Kind.COUPE
		if driver.model == TRUCK:
			kind = VehicleCatalog.Kind.TRUCK
		elif driver.model == VAN:
			kind = VehicleCatalog.Kind.VAN
		var scene: PackedScene = load(VehicleCatalog.SCENES[kind]) as PackedScene
		var vehicle: RaycastCar = scene.instantiate() as RaycastCar
		vehicle.display_name = str(body.get_meta(&"traffic_name", "Coupe"))
		vehicle.transform = body.transform.translated(Vector3.UP * (VehicleCatalog.RIDE_HEIGHT[kind] - 0.04))
		body.hide()
		body.collision_layer = 0
		add_child(vehicle)
		var visual: Node3D = vehicle.get_node("Visual") as Node3D
		_apply_paint(visual, _drivers.find(driver) % PAINT.size())
		vehicle.reset_physics_interpolation()
		driver.wreck = vehicle
		driver.drivable = true
		driver.wreck_time = 13.0
		return vehicle
	return null


func _make_loose_vehicle(driver: Driver) -> void:
	driver.wreck = ThrowableProp.new()
	driver.wreck.mass = 850.0 if driver.model == CAR else 1450.0
	driver.wreck.carry_radius = 2.15
	driver.wreck.collision_layer = 4
	driver.wreck.collision_mask = 47
	driver.wreck.continuous_cd = true
	driver.wreck.contact_monitor = true
	driver.wreck.max_contacts_reported = 4
	driver.wreck.add_to_group(&"antboy_throwables")
	driver.wreck.add_child(_collider(driver.shape))
	var visual: Node3D = driver.model.instantiate() as Node3D
	visual.name = "Visual"
	driver.wreck.add_child(visual)
	_apply_paint(visual, _drivers.find(driver) % PAINT.size())
	driver.wreck.transform = driver.body.transform
	add_child(driver.wreck)
	driver.wreck.reset_physics_interpolation()
	driver.wreck_time = 13.0
	driver.body.hide()
	driver.body.collision_layer = 0


func _apply_paint(visual: Node3D, paint_index: int) -> void:
	for item: Node in [visual] + visual.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = item as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		for index: int in mesh.mesh.get_surface_count():
			var material: Material = mesh.mesh.surface_get_material(index)
			if material != null and SurfaceMaterials.ROAD_BODY_COLORS.has(material.resource_name):
				mesh.set_surface_override_material(index, _paint_materials[paint_index])
		mesh.extra_cull_margin = 1.5
