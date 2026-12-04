class_name Antboy
extends CharacterBody3D

signal size_changed(mode: SizeMode)
signal action_feedback(message: String)
signal health_changed(value: float)
signal defeated

enum SizeMode { MICRO, NORMAL, GIANT }
enum Action { JUMP, SIZE, MELEE, GRAB, DASH, BLAST, SWARM }

const SIZES: Array[float] = [0.32, 1.0, 2.35]
const HEIGHT: float = 2.08
const RADIUS: float = 0.36
const SKIN: float = 0.027
const WORLD_UP: Vector3 = Vector3.UP
const SIZE_TIME: float = 0.39
const HARD_LANDING_SPEED: float = 14.8

@onready var view: AntboyCamera = $CameraRig
@onready var suit: AntboyPose = $Suit
@onready var powers: AntboyPowers = $Powers
@onready var _collision: CollisionShape3D = $Capsule
@onready var _model: Node3D = $Suit/Visual

var riding: bool = false
var health: float = 100.0
var _damage_grace: float = 0.0
var touch_move: Vector2 = Vector2.ZERO
var size_mode: SizeMode = SizeMode.NORMAL
var current_scale: float = 1.0
var effective_mass: float:
	get:
		return 76.0 * current_scale * current_scale * current_scale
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
var _sizes_from: float = 1.0
var _sizes_to: float = 1.0
var _size_elapsed: float = SIZE_TIME
var _size_target: SizeMode = SizeMode.NORMAL
var _size_blocked: bool = false
var _queued_actions: Array[Action] = []
var _capsule: CapsuleShape3D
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
	_capsule = _collision.shape.duplicate() as CapsuleShape3D
	_collision.shape = _capsule
	_base_layer = collision_layer
	_base_mask = collision_mask
	_exclude.append(get_rid())
	_spawn = global_position
	@warning_ignore("unsafe_cast")
	_gravity = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8) as float
	view.setup(get_rid(), global_position)
	view.reset_frame(global_position, _up, _reference_forward)
	powers.bind_player(self)
	_apply_dimensions(1.0)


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
	return not riding and not suit.ragdoll_active and not _recovering \
		and current_scale <= 1.05 and _size_target != SizeMode.GIANT


func begin_vehicle_ride() -> void:
	riding = true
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
	return ground + Vector3.UP * (HEIGHT * SIZES[size_mode] * 0.5 + SKIN)


func vehicle_exit_clear(center: Vector3) -> bool:
	return _fits(center, Basis.IDENTITY, SIZES[size_mode])


func finish_vehicle_ride(center: Vector3, inherited_velocity: Vector3 = Vector3.ZERO) -> void:
	riding = false
	_place_player(center)
	velocity = inherited_velocity
	set_physics_process(true)


func receive_damage(amount: float) -> void:
	if health <= 0.0 or amount <= 0.0 or riding or _dash_clock > 0.0 or _damage_grace > 0.0:
		return
	health = maxf(0.0, health - amount)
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


func face_threat(point: Vector3) -> void:
	var direction: Vector3 = (point - global_position).slide(Vector3.UP)
	if direction.length_squared() > 0.02:
		_facing = direction.normalized()


func reset_player() -> void:
	restore_health()
	powers.reset_powers()
	size_mode = SizeMode.NORMAL
	_place_player(_spawn)


func relocate_to_ground(ground: Vector3) -> void:
	powers.clear_active_abilities()
	_place_player(ground + Vector3.UP * (HEIGHT * SIZES[size_mode] * 0.5 + SKIN))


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
	_size_target = size_mode
	_size_elapsed = SIZE_TIME
	_size_blocked = false
	_dash_clock = 0.0
	_coyote = 0.0
	_air_jumps = 0
	_apply_dimensions(SIZES[size_mode])
	_update_model(0.0)
	reset_physics_interpolation()
	size_changed.emit(size_mode)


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
	return global_position + _up * (0.22 * current_scale)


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
		_queued_actions.clear()
		_update_ragdoll(delta)
		powers.tick(delta)
		return
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	_handle_actions()
	_update_size(delta)
	var input: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	if touch_move.length_squared() > input.length_squared():
		input = touch_move
	var forward: Vector3 = view.view_forward()
	var right: Vector3 = forward.cross(_up).normalized()
	var wish: Vector3 = right * input.x - forward * input.y
	var strength: float = minf(1.0, wish.length())
	if strength > 0.02:
		_facing = wish.normalized()
	powers.tick(delta)
	_move_free(wish, strength, delta)
	_update_model(delta)
	view.follow(global_position, _up, current_scale, delta, _dash_clock > 0.0)
	suit.animate_pose(
		velocity, _up, current_scale, false, is_on_floor(), powers.attack_phase, powers.holding, delta
	)


func _read_keys() -> void:
	if Input.is_action_just_pressed(&"ant_jump"):
		queue_action(Action.JUMP)
	if Input.is_action_just_pressed(&"ant_size"):
		queue_action(Action.SIZE)
	if Input.is_action_just_pressed(&"ant_melee"):
		queue_action(Action.MELEE)
	if Input.is_action_just_pressed(&"ant_grab"):
		queue_action(Action.GRAB)
	if Input.is_action_just_pressed(&"ant_dash"):
		queue_action(Action.DASH)
	if Input.is_action_just_pressed(&"ant_blast"):
		queue_action(Action.BLAST)
	if Input.is_action_just_pressed(&"ant_swarm"):
		queue_action(Action.SWARM)


func _handle_actions() -> void:
	for action: Action in _queued_actions:
		match action:
			Action.JUMP:
				_jump_buffer = 0.14
			Action.SIZE:
				_begin_size(((_size_target + 1) % SIZES.size()) as SizeMode)
			_:
				powers.use(action)
	_queued_actions.clear()


func _move_free(wish: Vector3, strength: float, delta: float) -> void:
	var grounded: bool = is_on_floor()
	_coyote = 0.11 if grounded else maxf(0.0, _coyote - delta)
	if grounded:
		_air_jumps = 0
	if _jump_buffer > 0.0 and (_coyote > 0.0 or _air_jumps < 2):
		var is_first: bool = _coyote > 0.0
		var jump_speed: float = (7.0 if is_first else 8.5) * pow(current_scale, 0.22)
		velocity.y = jump_speed
		_air_jumps = 1 if is_first else 2
		_coyote = 0.0
		_jump_buffer = 0.0
		Input.vibrate_handheld(15 if is_first else 25)
	elif not grounded:
		velocity.y -= _gravity * delta

	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var acceleration: float = 28.0 if grounded else 13.0
	var desired: Vector3 = wish * (_run_speed() if strength >= 0.84 else _walk_speed())
	horizontal = horizontal.move_toward(desired, delta * acceleration)
	if _dash_clock > 0.0:
		_dash_clock = maxf(0.0, _dash_clock - delta)
		horizontal = _dash_direction.slide(WORLD_UP) * _dash_speed()
		velocity.y = maxf(0.0, velocity.y)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	var falling_speed: float = -velocity.y
	_step_over(horizontal * delta, grounded)
	move_and_slide()
	if not grounded and is_on_floor() and falling_speed >= HARD_LANDING_SPEED:
		heavy_impact(WORLD_UP * minf(falling_speed * 0.26, 6.0) + _facing * 1.6)


func _begin_size(target: SizeMode) -> void:
	_sizes_from = current_scale
	_size_target = target
	_sizes_to = SIZES[target]
	_size_elapsed = 0.0
	_size_blocked = false


func _update_size(delta: float) -> void:
	if _size_elapsed >= SIZE_TIME:
		return
	var elapsed: float = minf(_size_elapsed + delta, SIZE_TIME)
	var weight: float = smoothstep(0.0, SIZE_TIME, elapsed)
	var next: float = lerpf(_sizes_from, _sizes_to, weight)
	var center: Vector3 = global_position
	if is_on_floor():
		center += _up * ((next - current_scale) * HEIGHT * 0.5)
	if next > current_scale and not _fits(center, global_basis, next):
		if not _size_blocked:
			_size_blocked = true
			action_feedback.emit("Need more room to grow")
		return
	_size_blocked = false
	_size_elapsed = elapsed
	global_position = center
	_apply_dimensions(next)
	if _size_elapsed >= SIZE_TIME:
		size_mode = _size_target
		size_changed.emit(size_mode)
		Input.vibrate_handheld(25)


func _apply_dimensions(value: float) -> void:
	current_scale = value
	_capsule.radius = RADIUS * value
	_capsule.height = HEIGHT * value
	floor_snap_length = 0.17 * value
	_model.position.y = -_half_height()
	_model.scale = Vector3.ONE * value


func _fits(center: Vector3, frame: Basis, next_size: float) -> bool:
	_probe_capsule.radius = RADIUS * next_size * 0.98
	_probe_capsule.height = HEIGHT * next_size - 0.022 * minf(1.0, next_size)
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
	var raise: Vector3 = WORLD_UP * (0.24 * current_scale)
	var lifted: Transform3D = global_transform.translated(raise)
	if test_move(global_transform, raise) or test_move(lifted, displacement):
		return
	var down: KinematicCollision3D = KinematicCollision3D.new()
	var advanced: Transform3D = lifted.translated(displacement)
	if test_move(advanced, -raise, down) and down.get_normal().dot(WORLD_UP) > 0.73:
		global_position = advanced.origin + down.get_travel()
		velocity.x = 0.0
		velocity.z = 0.0


func _update_model(delta: float) -> void:
	var target: Basis = Basis.looking_at(_facing, _up)
	var weight: float = 1.0 - exp(-delta * 18.0) if delta > 0.0 else 1.0
	_visual_frame = _visual_frame.slerp(target, weight).orthonormalized()
	suit.global_transform = Transform3D(_visual_frame, global_position)


func _update_ragdoll(delta: float) -> void:
	_ragdoll_clock += delta
	view.follow(suit.pelvis_position(), WORLD_UP, current_scale, delta)
	if _ragdoll_clock < 0.95:
		return
	var pelvis: Vector3 = suit.pelvis_position()
	var ground: SurfaceContact = ray(pelvis + WORLD_UP * (_half_height() + 0.24), pelvis - WORLD_UP * 4.0, 1)
	var center: Vector3 = pelvis + WORLD_UP * (_half_height() * 0.35)
	if ground != null:
		center.y = ground.point.y + _half_height() + SKIN
	if not _recovering:
		if ground != null and _fits(center, Basis.IDENTITY, current_scale):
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
	return _capsule.height * 0.5


func _walk_speed() -> float:
	return 4.15 * pow(current_scale, 0.37)


func _run_speed() -> float:
	return 6.5 * pow(current_scale, 0.35)


func _dash_speed() -> float:
	return 16.0 * pow(current_scale, 0.32)
