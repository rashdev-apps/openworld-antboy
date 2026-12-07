class_name VehicleDirector
extends Node3D

const TRANSITION_TIME: float = 0.38

var mounted: BaseVehicle
var candidate: BaseVehicle
var _player: Antboy
var _hud: AntboyHUD
var _transition: float = 0.0
var _boarding_from: Vector3
var _camera_forward: Vector3
var _exit_marker: Marker3D
var _next_scan: float = 0.0
var _next_hud: float = 0.0
var _traffic: CityTraffic
var _traffic_candidate: AnimatableBody3D
var _call_kind: int = -1
var _called_vehicle: BaseVehicle
var _call_shape: BoxShape3D = BoxShape3D.new()
var _call_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()


func _ready() -> void:
	VehicleArsenal.warmup()


func bind(player: Antboy, hud: AntboyHUD) -> void:
	_player = player
	_hud = hud
	_hud.vehicle_interact_requested.connect(interact)
	_hud.vehicle_call_requested.connect(request_call)
	_hud.enable_vehicle_phone()
	_call_query.shape = _call_shape
	_call_query.collision_mask = 47
	_call_query.exclude = [player.get_rid()]


func bind_traffic(traffic: CityTraffic) -> void:
	_traffic = traffic


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	if not _hud.world_input_available():
		if mounted != null:
			mounted.command.clear()
		return
	if _call_kind >= 0:
		var kind: int = _call_kind
		_call_kind = -1
		_call_vehicle(kind)
	if mounted == null:
		_next_scan -= delta
		if _next_scan <= 0.0:
			_next_scan = 0.085
			_refresh_candidate()
		return
	var vehicle: BaseVehicle = mounted
	_transition = minf(1.0, _transition + delta / TRANSITION_TIME)
	var progress: float = smoothstep(0.0, 1.0, _transition)
	var target: Vector3 = vehicle.seat.global_position
	match vehicle.state:
		BaseVehicle.State.BOARDING:
			vehicle.access_pose = sin(_transition * PI)
			target = _boarding_from.lerp(target, progress)
			if _transition >= 1.0:
				vehicle.finish_boarding()
		BaseVehicle.State.LEAVING:
			vehicle.access_pose = sin(_transition * PI)
			var exit: Vector3 = _ground_exit(vehicle, _exit_marker)
			if not exit.is_finite():
				vehicle.finish_leaving_cancelled()
				_hud.vehicle_feedback("Exit blocked")
			elif _transition >= 1.0:
				_disembark(exit)
				return
			else:
				target = target.lerp(exit, progress)
		BaseVehicle.State.DRIVEN:
			_update_command(vehicle)
	var in_transition: bool = vehicle.state != BaseVehicle.State.DRIVEN
	_player.seat_in_vehicle(target, vehicle.heading(), in_transition)
	if in_transition:
		_player.suit.animate_vehicle_access(progress, vehicle.kind != BaseVehicle.Kind.CAR, delta)
	var camera_heading: Vector3 = _camera_forward if vehicle.kind == BaseVehicle.Kind.TANK else vehicle.heading()
	var vehicle_speed: float = vehicle.linear_velocity.slide(Vector3.UP).length()
	var boosting: bool = vehicle.has_controls() and vehicle.command.boost and vehicle_speed > 2.0
	_player.view.follow_vehicle(vehicle.chase.global_position, vehicle.global_position, camera_heading, vehicle.chase_distance, delta, vehicle_speed, boosting)
	_next_hud -= delta
	if _next_hud <= 0.0:
		_next_hud = 0.09
		_hud.update_vehicle_status(vehicle)


func request_call(kind: int) -> void:
	if kind >= 0 and kind < VehicleCatalog.SCENES.size():
		_call_kind = kind


func _call_vehicle(kind: int) -> void:
	if mounted != null or _player.health <= 0.0:
		return
	if not _player.can_board_vehicle() or not _player.is_on_floor():
		_hud.vehicle_feedback("Stand on clear ground to call a vehicle")
		return
	var placement: Transform3D = _find_call_placement(kind)
	if not placement.origin.is_finite():
		_hud.vehicle_feedback("Find more space to call this vehicle")
		return
	var scene: PackedScene = load(VehicleCatalog.SCENES[kind]) as PackedScene
	var vehicle: BaseVehicle = scene.instantiate() as BaseVehicle
	vehicle.transform = global_transform.affine_inverse() * placement
	if is_instance_valid(_called_vehicle):
		_called_vehicle.queue_free()
	_called_vehicle = vehicle
	add_child(vehicle)
	vehicle.reset_physics_interpolation()
	_board(vehicle)
	_hud.vehicle_feedback(VehicleCatalog.NAMES[kind] + " ready")


func _find_call_placement(kind: int) -> Transform3D:
	var forward: Vector3 = _player.view.view_forward().slide(Vector3.UP).normalized()
	var right: Vector3 = forward.cross(Vector3.UP)
	var frame: Basis = Basis.looking_at(forward, Vector3.UP)
	var reach: float = 7.0 if kind == VehicleCatalog.Kind.HELICOPTER else 4.8
	var directions: Array[Vector3] = [forward, right, -right, -forward,
		(forward + right).normalized(), (forward - right).normalized(),
		(-forward + right).normalized(), (-forward - right).normalized()]
	var distances: Array[float] = [reach, reach + 2.5, reach + 5.0]
	if kind == VehicleCatalog.Kind.HELICOPTER:
		# Check gaps between the plaza beds without weakening rotor or ground clearance.
		for arc: int in [1, -1, 3, -3, 5, -5, 7, -7]:
			directions.append(forward.rotated(Vector3.UP, float(arc) * PI / 8.0))
		distances.append_array([reach + 7.5, reach + 10.0])
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var start: Vector3 = _player.global_position
	var dimensions: Vector3 = VehicleCatalog.CLEARANCE[kind]
	for distance: float in distances:
		for direction: Vector3 in directions:
			var top: Vector3 = start + direction * distance + Vector3.UP * 1.1
			var ground: SurfaceContact = _player.ray(top, top - Vector3.UP * 3.8, 1)
			if ground == null or ground.normal.y < 0.86:
				continue
			var sight: SurfaceContact = _player.ray(start + Vector3.UP * 0.42, ground.point + Vector3.UP * 1.0, 1)
			if sight != null:
				continue
			_call_shape.size = dimensions
			_call_query.transform = Transform3D(frame, ground.point + Vector3.UP * (dimensions.y * 0.5 + 0.10))
			if not space.intersect_shape(_call_query, 1).is_empty():
				continue
			if kind == VehicleCatalog.Kind.HELICOPTER:
				_call_shape.size = Vector3(9.6, 0.58, 9.6)
				_call_query.transform.origin = ground.point + Vector3.UP * 2.5
				if not space.intersect_shape(_call_query, 1).is_empty():
					continue
			var supported: bool = true
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				var check: Vector3 = ground.point + (right * corner.x * dimensions.x + forward * corner.y * dimensions.z) * 0.34
				var support: SurfaceContact = _player.ray(check + Vector3.UP * 0.6, check - Vector3.UP * 0.48, 1)
				if support == null or support.normal.y < 0.8:
					supported = false
					break
			if supported:
				return Transform3D(frame, ground.point + Vector3.UP * VehicleCatalog.RIDE_HEIGHT[kind])
	return Transform3D(Basis.IDENTITY, Vector3.INF)


func interact() -> void:
	if _player == null or not _hud.world_input_available():
		return
	if mounted == null:
		_refresh_candidate()
		var selected: BaseVehicle = candidate
		if is_instance_valid(_traffic_candidate):
			selected = _traffic.claim_vehicle(_traffic_candidate)
		if selected != null:
			_board(selected)
		return
	if mounted.state != BaseVehicle.State.DRIVEN:
		return
	if mounted.linear_velocity.length_squared() > 18.0:
		_hud.vehicle_feedback("Slow down to exit")
		return
	for marker: Marker3D in [mounted.left_exit, mounted.right_exit]:
		if _ground_exit(mounted, marker).is_finite():
			_exit_marker = marker
			mounted.left_access = marker == mounted.left_exit
			_transition = 0.0
			mounted.begin_leaving()
			return
	_hud.vehicle_feedback("Land on clear ground to exit" if mounted.kind == BaseVehicle.Kind.HELICOPTER else "Exit blocked")


func release_for_travel() -> void:
	if mounted == null:
		return
	var center: Vector3 = _emergency_exit(mounted)
	_disembark(center)


func _nearest_vehicle() -> BaseVehicle:
	if not _player.can_board_vehicle():
		return null
	var selected: BaseVehicle
	var distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(&"drivable_vehicles"):
		var option: BaseVehicle = node as BaseVehicle
		if option == null or not option.can_board():
			continue
		for marker: Marker3D in [option.left_exit, option.right_exit]:
			var gap: float = marker.global_position.distance_squared_to(_player.global_position)
			if gap > option.access_distance * option.access_distance or gap >= distance:
				continue
			var wall: SurfaceContact = _player.ray(_player.global_position, marker.global_position, 1)
			if wall == null:
				selected = option
				distance = gap
	return selected


func _refresh_candidate() -> void:
	candidate = _nearest_vehicle()
	_traffic_candidate = _traffic.nearby_vehicle() if is_instance_valid(_traffic) and _player.can_board_vehicle() else null
	if is_instance_valid(_traffic_candidate) and (candidate == null or
		_traffic_candidate.global_position.distance_squared_to(_player.global_position) < candidate.global_position.distance_squared_to(_player.global_position)):
		candidate = null
		_hud.set_traffic_candidate(str(_traffic_candidate.get_meta(&"traffic_name", "Coupe")))
	else:
		_traffic_candidate = null
		_hud.set_vehicle_candidate(candidate)


func _board(vehicle: BaseVehicle) -> void:
	if not vehicle.begin_boarding(_player):
		return
	candidate = null
	mounted = vehicle
	_transition = 0.0
	_boarding_from = _player.global_position
	vehicle.left_access = (
		vehicle.left_exit.global_position.distance_squared_to(_boarding_from)
		<= vehicle.right_exit.global_position.distance_squared_to(_boarding_from)
	)
	_camera_forward = vehicle.heading()
	vehicle.add_collision_exception_with(_player)
	_player.add_collision_exception_with(vehicle)
	_player.begin_vehicle_ride()
	_player.view.begin_vehicle_follow(vehicle.get_rid())
	_player.view.reset_frame(_player.global_position, Vector3.UP, vehicle.heading())
	vehicle.destroyed.connect(_vehicle_destroyed)
	vehicle.hard_impact.connect(_player.view.shake)
	_hud.set_mounted_vehicle(vehicle)


func _ground_exit(vehicle: BaseVehicle, marker: Marker3D) -> Vector3:
	if marker == null:
		return Vector3.INF
	var start: Vector3 = marker.global_position + Vector3.UP * 0.45
	var floor_hit: SurfaceContact = _player.ray(start, start - Vector3.UP * 2.05, 5, vehicle.get_rid())
	if floor_hit == null or floor_hit.normal.y < 0.62:
		return Vector3.INF
	var center: Vector3 = _player.vehicle_exit_center(floor_hit.point)
	return center if _player.vehicle_exit_clear(center) else Vector3.INF


func _vehicle_destroyed(vehicle: BaseVehicle) -> void:
	# Leave the current physics callback before restoring the player's collision layer.
	if mounted == vehicle:
		_eject.call_deferred(vehicle)


func _eject(vehicle: BaseVehicle) -> void:
	if mounted != vehicle or not _player.is_inside_tree():
		return
	var momentum: Vector3 = vehicle.linear_velocity.limit_length(9.0)
	_disembark(_emergency_exit(vehicle), momentum)
	_player.view.shake(1.65)
	_hud.vehicle_feedback("Vehicle destroyed")


func _emergency_exit(vehicle: BaseVehicle) -> Vector3:
	for marker: Marker3D in [vehicle.left_exit, vehicle.right_exit]:
		var to_ground: Vector3 = _ground_exit(vehicle, marker)
		if to_ground.is_finite():
			return to_ground
		var air: Vector3 = marker.global_position + Vector3.UP * 1.15
		if _player.vehicle_exit_clear(air):
			return air
	return vehicle.chase.global_position + Vector3.UP * 1.1


func _disembark(center: Vector3, momentum: Vector3 = Vector3.ZERO) -> void:
	var vehicle: BaseVehicle = mounted
	mounted = null
	_exit_marker = null
	_next_scan = 0.0
	vehicle.destroyed.disconnect(_vehicle_destroyed)
	vehicle.hard_impact.disconnect(_player.view.shake)
	vehicle.release_pilot()
	_player.view.stop_vehicle_follow()
	_player.finish_vehicle_ride(center, momentum)
	_hud.set_mounted_vehicle(null)
	_restore_rider_collision(vehicle)


func _restore_rider_collision(vehicle: BaseVehicle) -> void:
	# The solver needs the new rider transform before testing it against the chassis again.
	var tree: SceneTree = get_tree()
	await tree.physics_frame
	if not is_inside_tree():
		return
	await tree.physics_frame
	if is_inside_tree() and is_instance_valid(vehicle) and is_instance_valid(_player) and mounted != vehicle:
		vehicle.remove_collision_exception_with(_player)
		_player.remove_collision_exception_with(vehicle)


func _update_command(vehicle: BaseVehicle) -> void:
	var command: VehicleCommand = vehicle.command
	if vehicle.kind == BaseVehicle.Kind.HELICOPTER:
		var axes: Vector2 = (
			Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back") + _player.touch_move
		).limit_length()
		command.steering = axes.x
		command.throttle = -axes.y
	else:
		# Independent steering and throttle axes give full acceleration while cornering.
		command.steering = clampf(Input.get_axis(&"move_left", &"move_right") + _player.touch_move.x, -1.0, 1.0)
		command.throttle = clampf(Input.get_axis(&"move_back", &"move_forward") - _player.touch_move.y, -1.0, 1.0)
	if vehicle.kind == BaseVehicle.Kind.CAR:
		var gas: bool = _hud.vehicle_action_pressed(AntboyHUD.VehicleAction.GAS)
		var reverse: bool = _hud.vehicle_action_pressed(AntboyHUD.VehicleAction.REVERSE)
		if gas or reverse:
			command.throttle = float(gas) - float(reverse)
	command.primary = _action(AntboyHUD.VehicleAction.PRIMARY, &"ant_melee")
	command.secondary = _action(AntboyHUD.VehicleAction.SECONDARY, &"vehicle_secondary")
	if vehicle.kind == BaseVehicle.Kind.HELICOPTER:
		var keyboard_lift: float = Input.get_action_strength(&"ant_jump") - Input.get_action_strength(&"vehicle_descend")
		command.collective = clampf(keyboard_lift + _hud.vehicle_collective(), -1.0, 1.0)
		command.yaw = float(_action(AntboyHUD.VehicleAction.RIGHT, &"ant_grab")) - float(_action(AntboyHUD.VehicleAction.LEFT, &"ant_dash"))
		command.acquire_target = _action(AntboyHUD.VehicleAction.LOCK, &"ant_swarm")
	else:
		command.brake = _action(AntboyHUD.VehicleAction.BRAKE, &"ant_jump")
		command.boost = not command.brake and command.throttle >= 0.0 and _action(AntboyHUD.VehicleAction.BOOST, &"ant_dash")
		if vehicle.kind == BaseVehicle.Kind.CAR and command.boost:
			command.throttle = 1.0
	var camera: Camera3D = _player.view.camera
	var center: Vector2 = camera.get_viewport().get_visible_rect().size * 0.5
	var aim_from: Vector3 = camera.project_ray_origin(center)
	var aim_end: Vector3 = aim_from + camera.project_ray_normal(center) * 185.0
	command.aim_point = aim_end
	if command.primary or command.secondary or command.acquire_target:
		var hit: SurfaceContact = _player.ray(aim_from, aim_end, VehicleArsenal.HIT_MASK, vehicle.get_rid())
		if hit != null:
			command.aim_point = hit.point


func _action(action: AntboyHUD.VehicleAction, key: StringName) -> bool:
	return _hud.vehicle_action_pressed(action) or Input.is_action_pressed(key)


func _exit_tree() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"vehicle_ordnance"):
		if node is VehicleProjectile:
			var projectile: VehicleProjectile = node as VehicleProjectile
			projectile.cancel()
		elif node is VehicleBurst:
			var burst: VehicleBurst = node as VehicleBurst
			burst.cancel()
