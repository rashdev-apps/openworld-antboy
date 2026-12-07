class_name Antboy
extends CharacterBody3D

signal action_feedback(message: String)
signal health_changed(value: float)
signal defeated

enum Action { JUMP, GUARD, MELEE, GRAB, DASH, SWARM }

const HEIGHT: float = 2.08
const RADIUS: float = 0.36
const MASS: float = 76.0
const SKIN: float = 0.027
const WORLD_UP: Vector3 = Vector3.UP
const HARD_LANDING_SPEED: float = 14.8

@onready var view: AntboyCamera = $CameraRig
@onready var suit: AntboyPose = $Suit
@onready var _contact_shade: MeshInstance3D = $GroundContact
@onready var powers: AntboyPowers = $Powers

var riding: bool = false
var health: float = 100.0
var _damage_grace: float = 0.0
var run_enabled: bool = false
var touch_move: Vector2 = Vector2.ZERO
var surface_normal: Vector3:
	get:
		return _up
var facing: Vector3:
	get:
		return _facing

var _up: Vector3 = WORLD_UP
var _facing: Vector3 = Vector3.FORWARD
var _reference_forward: Vector3 = Vector3.FORWARD
var _visual_frame: Basis = Basis.IDENTITY
var _jump_buffer: float = 0.0
var _coyote: float = 0.0
var _air_jumps: int = 0
var _queued_actions: Array[Action] = []
var _step_collision: KinematicCollision3D = KinematicCollision3D.new()
var _probe_capsule: CapsuleShape3D = CapsuleShape3D.new()
var _exclude: Array[RID] = []
var _spawn: Vector3
var _gravity: float = 9.8
var _ragdoll_clock: float = 0.0
var _recovering: bool = false
var _base_layer: int
var _base_mask: int
var _dash_clock: float = 0.0
var _dash_direction: Vector3


func _ready() -> void:
	_probe_capsule.radius = RADIUS * 0.98
	_probe_capsule.height = HEIGHT - 0.022
	_base_layer = collision_layer
	_base_mask = collision_mask
	_exclude.append(get_rid())
	_spawn = global_position
	@warning_ignore("unsafe_cast")
	_gravity = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8) as float
	view.setup(get_rid(), global_position)
	view.reset_frame(global_position, _up, _reference_forward)
	powers.bind_player(self)


func queue_action(action: Action) -> void:
	if _queued_actions.size() < 12:
		_queued_actions.append(action)


func orbit(relative: Vector2) -> void:
	if not get_tree().paused:
		view.orbit(relative)


func clear_controls() -> void:
	touch_move = Vector2.ZERO
	_queued_actions.clear()
	_jump_buffer = 0.0


func can_board_vehicle() -> bool:
	return not riding and not suit.ragdoll_active and not _recovering and not powers.holding


func begin_vehicle_ride() -> void:
	riding = true
	_contact_shade.hide()
	powers.clear_active_abilities()
	clear_controls()
	velocity = Vector3.ZERO
	_dash_clock = 0.0
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)


func seat_in_vehicle(center: Vector3, heading: Vector3, show_suit: bool) -> void:
	_facing = heading
	global_transform = Transform3D(Basis.looking_at(heading, Vector3.UP), center)
	suit.visible = show_suit


func vehicle_exit_center(ground: Vector3) -> Vector3:
	return ground + Vector3.UP * (_half_height() + SKIN)


func vehicle_exit_clear(center: Vector3) -> bool:
	return _fits(center, Basis.IDENTITY)


func finish_vehicle_ride(center: Vector3, inherited_velocity: Vector3 = Vector3.ZERO) -> void:
	riding = false
	_place_player(center)
	velocity = inherited_velocity
	set_physics_process(true)


func receive_damage(amount: float) -> void:
	if health <= 0.0 or amount <= 0.0 or riding or _dash_clock > 0.0 or _damage_grace > 0.0:
		return
	health = maxf(0.0, health - amount * (0.32 if powers.guarding else 1.0))
	_damage_grace = 0.34
	health_changed.emit(health)
	Input.vibrate_handheld(38)
	if health == 0.0:
		clear_controls()
		set_physics_process(false)
		defeated.emit()


func restore_health() -> void:
	health = 100.0
	_damage_grace = 0.0
	health_changed.emit(health)


func vehicle_impact(direction: Vector3, closing_speed: float, heavy_vehicle: bool) -> void:
	if closing_speed < 2.8 or health <= 0.0 or riding or _dash_clock > 0.0 or _damage_grace > 0.0:
		return
	var impact: float = closing_speed * (1.3 if heavy_vehicle else 1.0)
	powers.drain_energy(clampf(impact * 2.9, 9.0, 58.0))
	receive_damage(320.0 if impact >= 20.0 else clampf(impact * 4.8 - 4.0, 8.0, 95.0))
	if health > 0.0:
		velocity += direction * minf(impact * 0.53, 7.0) + Vector3.UP * minf(impact * 0.17, 2.5)
	view.shake(minf(impact * 0.12, 1.5))


func face_threat(point: Vector3) -> void:
	var direction: Vector3 = (point - global_position).slide(Vector3.UP)
	if direction.length_squared() > 0.02:
		_facing = direction.normalized()


func reset_player() -> void:
	restore_health()
	powers.reset_powers()
	_place_player(_spawn)


func relocate_to_ground(ground: Vector3) -> void:
	powers.clear_active_abilities()
	_place_player(ground + Vector3.UP * (_half_height() + SKIN))


func _place_player(center: Vector3) -> void:
	suit.show()
	clear_controls()
	_up = WORLD_UP
	_facing = Vector3.FORWARD
	_reference_forward = Vector3.FORWARD
	_visual_frame = Basis.IDENTITY
	view.reset_frame(center, _up, _reference_forward)
	global_transform = Transform3D(Basis.IDENTITY, center)
	force_update_transform()
	_end_ragdoll()
	velocity = Vector3.ZERO
	up_direction = WORLD_UP
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	_dash_clock = 0.0
	_coyote = 0.0
	_air_jumps = 0
	_update_model(0.0)
	reset_physics_interpolation()


func begin_dash(direction: Vector3) -> void:
	_dash_direction = direction
	_dash_clock = 0.22


func heavy_impact(impulse: Vector3) -> void:
	if riding:
		return
	if suit.ragdoll_active or not impulse.is_finite():
		return
	powers.drop_held()
	_dash_clock = 0.0
	velocity = Vector3.ZERO
	_ragdoll_clock = 0.0
	_recovering = false
	if suit.ragdoll_start(impulse):
		collision_layer = 0
		collision_mask = 0
		action_feedback.emit("Heavy impact")
		Input.vibrate_handheld(55)


func middle() -> Vector3:
	return global_position + _up * 0.22


func ray(start: Vector3, end: Vector3, mask: int, extra: RID = RID()) -> SurfaceContact:
	var ignore: Array[RID] = _exclude
	if extra.is_valid():
		ignore = _exclude.duplicate()
		ignore.append(extra)
	return SurfaceContact.trace(get_world_3d().direct_space_state, start, end, mask, ignore)


func _physics_process(delta: float) -> void:
	_damage_grace = maxf(0.0, _damage_grace - delta)
	_read_keys()
	if suit.ragdoll_active:
		_contact_shade.hide()
		_queued_actions.clear()
		_update_ragdoll(delta)
		powers.tick(delta)
		return
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	_handle_actions()
	var input: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	if touch_move.length_squared() > input.length_squared():
		input = touch_move
	var forward: Vector3 = view.view_forward()
	var right: Vector3 = forward.cross(_up).normalized()
	var wish: Vector3 = right * input.x - forward * input.y
	var strength: float = minf(1.0, wish.length())
	if strength > 0.02 and powers.attack_duration == 0.0:
		_facing = wish.normalized()
	powers.tick(delta)
	_move_free(wish, delta)
	var grounded_shade: bool = GameManager.quality == GameManager.Quality.LOW and is_on_floor() and get_floor_normal().y >= 0.94
	if _contact_shade.visible != grounded_shade:
		_contact_shade.visible = grounded_shade
	_update_model(delta)
	powers.follow_held(delta)
	view.follow(global_position, _up, delta, _dash_clock > 0.0)
	suit.animate_pose(
		velocity, _up, 1.0, false, is_on_floor(), powers.attack_phase, powers.holding, delta,
		powers.attack_clip, powers.attack_duration, _dash_clock > 0.0, powers.guarding
	)


func _read_keys() -> void:
	if Input.is_action_just_pressed(&"ant_jump"):
		queue_action(Action.JUMP)
	if Input.is_action_just_pressed(&"ant_guard"):
		queue_action(Action.GUARD)
	if Input.is_action_just_pressed(&"ant_melee"):
		queue_action(Action.MELEE)
	if Input.is_action_just_pressed(&"ant_grab"):
		queue_action(Action.GRAB)
	if Input.is_action_just_pressed(&"ant_dash"):
		queue_action(Action.DASH)
	if Input.is_action_just_pressed(&"ant_swarm"):
		queue_action(Action.SWARM)


func _handle_actions() -> void:
	for action: Action in _queued_actions:
		match action:
			Action.JUMP:
				_jump_buffer = 0.14
			_:
				powers.use(action)
	_queued_actions.clear()


func _move_free(wish: Vector3, delta: float) -> void:
	var grounded: bool = is_on_floor()
	_coyote = 0.11 if grounded else maxf(0.0, _coyote - delta)
	if grounded:
		_air_jumps = 0
	if _jump_buffer > 0.0 and (_coyote > 0.0 or _air_jumps < 2):
		var is_first: bool = _coyote > 0.0
		var jump_speed: float = 7.0 if is_first else 8.5
		velocity.y = jump_speed
		_air_jumps = 1 if is_first else 2
		_coyote = 0.0
		_jump_buffer = 0.0
		Input.vibrate_handheld(15 if is_first else 25)
	elif not grounded:
		velocity.y -= _gravity * delta

	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var acceleration: float = 28.0 if grounded else 13.0
	var sprinting: bool = run_enabled or Input.is_action_pressed(&"ant_run")
	var desired: Vector3 = wish * (7.35 if sprinting else 4.15)
	if powers.attack_duration > 0.0:
		desired = desired.limit_length(1.25)
		if grounded:
			desired += _facing * powers.strike_step
	if powers.guarding:
		desired = desired.limit_length(2.5)
	horizontal = horizontal.move_toward(desired, delta * acceleration)
	if _dash_clock > 0.0:
		_dash_clock = maxf(0.0, _dash_clock - delta)
		horizontal = _dash_direction.slide(WORLD_UP) * 16.0
		velocity.y = maxf(0.0, velocity.y)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	var falling_speed: float = -velocity.y
	_step_over(horizontal * delta, grounded)
	move_and_slide()
	if horizontal.length_squared() > 144.0:
		for index: int in get_slide_collision_count():
			var collision: KinematicCollision3D = get_slide_collision(index)
			var obstacle: Node = collision.get_collider() as Node
			var impact: float = horizontal.dot(-collision.get_normal())
			if obstacle != null and impact > 12.0 and obstacle.has_meta(&"traffic_controller"):
				@warning_ignore("unsafe_cast")
				var traffic: Node = obstacle.get_meta(&"traffic_controller") as Node
				traffic.call_deferred(&"external_collision", obstacle, impact)
	if not grounded and is_on_floor() and falling_speed >= HARD_LANDING_SPEED:
		heavy_impact(WORLD_UP * minf(falling_speed * 0.26, 6.0) + _facing * 1.6)


func _fits(center: Vector3, frame: Basis) -> bool:
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _probe_capsule
	query.transform = Transform3D(frame, center)
	query.exclude = _exclude
	query.collision_mask = _base_mask
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _step_over(displacement: Vector3, grounded: bool) -> void:
	if not grounded or velocity.y > 0.05 or displacement.length_squared() < 0.00002:
		return
	if not test_move(global_transform, displacement):
		return
	var raise: Vector3 = WORLD_UP * 0.24
	var lifted: Transform3D = global_transform.translated(raise)
	if test_move(global_transform, raise) or test_move(lifted, displacement):
		return
	var advanced: Transform3D = lifted.translated(displacement)
	if test_move(advanced, -raise, _step_collision) and _step_collision.get_normal().dot(WORLD_UP) > 0.73:
		global_position.y += raise.y + _step_collision.get_travel().y + 0.005


func _update_model(delta: float) -> void:
	var target: Basis = Basis.looking_at(_facing, _up)
	var weight: float = 1.0 - exp(-delta * 18.0) if delta > 0.0 else 1.0
	_visual_frame = _visual_frame.slerp(target, weight).orthonormalized()
	suit.global_transform = Transform3D(_visual_frame, global_position)


func _update_ragdoll(delta: float) -> void:
	_ragdoll_clock += delta
	view.follow(suit.pelvis_position(), WORLD_UP, delta)
	if _ragdoll_clock < 0.95:
		return
	var pelvis: Vector3 = suit.pelvis_position()
	var ground: SurfaceContact = ray(pelvis + WORLD_UP * (_half_height() + 0.24), pelvis - WORLD_UP * 4.0, 1)
	var center: Vector3 = pelvis + WORLD_UP * (_half_height() * 0.35)
	if ground != null:
		center.y = ground.point.y + _half_height() + SKIN
	if not _recovering:
		if ground != null and _fits(center, Basis.IDENTITY):
			global_basis = Basis.IDENTITY
			global_position = center
			_up = WORLD_UP
			_reference_forward = Vector3.FORWARD
			_facing = Vector3.FORWARD
			_update_model(0.0)
			view.reorient(_up, _reference_forward)
			_recovering = true
			_ragdoll_clock = 0.95
		elif _ragdoll_clock > 3.5:
			reset_player()
		return
	suit.ragdoll_blend(1.0 - clampf((_ragdoll_clock - 0.95) / 0.26, 0.0, 1.0))
	if _ragdoll_clock >= 1.21:
		_end_ragdoll()
		_air_jumps = 0


func _end_ragdoll() -> void:
	suit.ragdoll_stop()
	_recovering = false
	collision_layer = _base_layer
	collision_mask = _base_mask
	up_direction = WORLD_UP
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED


func _half_height() -> float:
	return HEIGHT * 0.5
