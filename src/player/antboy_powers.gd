class_name AntboyPowers
extends Node

signal energy_changed(amount: float)
signal held_changed(holding: bool)
signal guard_changed(active: bool)

const ANT: PackedScene = preload("res://src/player/swarm_ant.tscn")
const ANT_POOL: StringName = &"antboy_swarm"
const FULL_ENERGY: float = 100.0
const COMBO_DAMAGE: Array[float] = [13.0, 18.0, 26.0]
const COMBO_TIME: Array[float] = [0.31, 0.37, 0.50]
const COMBO_REACH: Array[float] = [2.08, 2.22, 2.55]
const COMBO_CONTACT: Array[float] = [0.40, 0.46, 0.50]
const COMBO_NAME: Array[String] = ["Jab", "Hook", "Roundhouse"]
const COMBO_CLIP: Array[StringName] = [&"attack", &"attack_left", &"attack_heavy"]

var energy: float = FULL_ENERGY
var holding: bool:
	get:
		return is_instance_valid(_held)
var guarding: bool:
	get:
		return _guard_remaining > 0.0
var attack_phase: float:
	get:
		if _attack_remaining <= 0.0:
			return 0.0
		return sin(PI * clampf(_attack_remaining / COMBO_TIME[_combo], 0.0, 1.0))
var attack_duration: float:
	get:
		return COMBO_TIME[_combo] if _attack_remaining > 0.0 else 0.0
var attack_clip: StringName:
	get:
		return &"attack_rush" if _rush else COMBO_CLIP[_combo]
var strike_step: float:
	get:
		return (6.0 if _rush else 3.65) if _stepping and not _hit_landed else 0.0
var _rush: bool = false
var _stepping: bool
var _effects: MeleeEffects = MeleeEffects.new()
var _owner: Antboy
var _held: ThrowableProp
var _ants: Array[SwarmAnt] = []
var _regen_delay: float = 0.0
var _dash_remaining: float = 0.0
var _swarm_remaining: float = 0.0
var _attack_remaining: float = 0.0
var _combo_remaining: float = 0.0
var _combo: int = 0
var _hit_landed: bool = false
var _input_buffer: bool = false
var _guard_remaining: float
var _guard_cooldown: float


func bind_player(player: Antboy) -> void:
	_owner = player
	add_child(_effects)
	var ant_result: Error = PoolManager.prewarm(ANT_POOL, ANT, 12)
	if ant_result not in [OK, ERR_ALREADY_EXISTS]:
		push_error("Could not prepare Antboy's swarm pool.")


func use(action: Antboy.Action) -> void:
	match action:
		Antboy.Action.GUARD:
			if _guard_cooldown <= 0.0 and not holding and _spend(12.0):
				_guard_remaining = 1.20
				_guard_cooldown = 2.25
				guard_changed.emit(true)
				_owner.action_feedback.emit("Guard raised")
		Antboy.Action.MELEE:
			if holding:
				return
			if _attack_remaining <= 0.0:
				_start_attack()
			else:
				_input_buffer = true
		Antboy.Action.GRAB:
			if is_instance_valid(_held):
				_throw()
			else:
				_grab()
		Antboy.Action.DASH:
			if _dash_remaining <= 0.0 and _spend(17.0):
				_dash_remaining = 0.85
				_owner.begin_dash(_owner.view.view_forward())
				_owner.action_feedback.emit("Pheromone dash")
				Input.vibrate_handheld(28)
		Antboy.Action.SWARM:
			if _swarm_remaining <= 0.0 and energy >= 32.0 and _deploy_swarm():
				_spend(32.0)
				_swarm_remaining = 8.0
				_owner.action_feedback.emit("Ant swarm deployed")
			elif energy < 32.0:
				_owner.action_feedback.emit("Low energy")


func tick(delta: float) -> void:
	_guard_cooldown = maxf(0.0, _guard_cooldown - delta)
	if guarding:
		_guard_remaining = maxf(0.0, _guard_remaining - delta)
		if not guarding:
			guard_changed.emit(false)
	_dash_remaining = maxf(0.0, _dash_remaining - delta)
	_swarm_remaining = maxf(0.0, _swarm_remaining - delta)
	_regen_delay = maxf(0.0, _regen_delay - delta)
	_combo_remaining = maxf(0.0, _combo_remaining - delta)
	if _regen_delay == 0.0 and energy < FULL_ENERGY:
		energy = minf(FULL_ENERGY, energy + 14.0 * delta)
		energy_changed.emit(energy)
	if _owner.suit.ragdoll_active:
		_attack_remaining = 0.0
		_input_buffer = false
		return
	if _attack_remaining > 0.0:
		_attack_remaining = maxf(0.0, _attack_remaining - delta)
		if not _hit_landed and _attack_remaining <= COMBO_TIME[_combo] * (1.0 - COMBO_CONTACT[_combo]):
			_hit_landed = true
			_melee_hit()
		if _attack_remaining == 0.0 and _input_buffer:
			_start_attack()


func closest_target(origin: Vector3, reach: float, forward: Vector3, min_dot: float) -> AntboyTarget:
	var nearest: AntboyTarget
	var best: float = reach * reach
	for candidate: Node in get_tree().get_nodes_in_group(&"antboy_targets"):
		var target: AntboyTarget = candidate as AntboyTarget
		if target == null or target.health <= 0.0:
			continue
		var offset: Vector3 = target.aim_point() - origin
		var distance: float = offset.length_squared()
		if distance > best or (min_dot > -1.0 and forward.dot(offset.normalized()) < min_dot):
			continue
		var obstacle: SurfaceContact = _owner.ray(origin, target.aim_point(), 45)
		if obstacle == null or obstacle.body == target.get_parent():
			nearest = target
			best = distance
	return nearest


func reset_powers() -> void:
	clear_active_abilities()
	energy = FULL_ENERGY
	_dash_remaining = 0.0
	_swarm_remaining = 0.0
	_guard_cooldown = 0.0
	energy_changed.emit(energy)


func clear_active_abilities() -> void:
	drop_held()
	if guarding:
		_guard_remaining = 0.0
		guard_changed.emit(false)
	for ant: SwarmAnt in _ants:
		if is_instance_valid(ant):
			ant.expire()
	_ants.clear()
	_combo_remaining = 0.0
	_attack_remaining = 0.0
	_input_buffer = false
	_effects.stop()


func drop_held() -> void:
	if is_instance_valid(_held) and is_instance_valid(_owner) and _held.is_inside_tree():
		_held.let_go(Vector3.ZERO, _owner)
	_held = null
	held_changed.emit(false)


func _exit_tree() -> void:
	for ant: SwarmAnt in _ants:
		if is_instance_valid(ant):
			ant.expire()


func _spend(cost: float) -> bool:
	if energy < cost:
		_owner.action_feedback.emit("Low energy")
		return false
	energy -= cost
	_regen_delay = 1.15
	energy_changed.emit(energy)
	return true


func drain_energy(amount: float) -> void:
	energy = maxf(0.0, energy - amount)
	_regen_delay = 1.15
	energy_changed.emit(energy)


func recover_energy(amount: float) -> void:
	energy = minf(FULL_ENERGY, energy + amount)
	energy_changed.emit(energy)


func _start_attack() -> void:
	_combo = (_combo + 1) % COMBO_TIME.size() if _combo_remaining > 0.0 else 0
	_combo_remaining = COMBO_TIME[_combo] + 0.44
	_attack_remaining = COMBO_TIME[_combo]
	_hit_landed = false
	_input_buffer = false
	var run_active: bool = _owner.run_enabled or Input.is_action_pressed(&"ant_run")
	_rush = _combo == 0 and run_active and _owner.is_on_floor() and _owner.velocity.slide(Vector3.UP).length_squared() > 37.0
	var target: AntboyTarget = closest_target(_owner.middle(), COMBO_REACH[_combo] + (0.55 if _rush else 0.38), _owner.facing, 0.30)
	_stepping = _rush
	if target != null:
		_owner.face_threat(target.aim_point())
		_stepping = _rush or _owner.middle().distance_squared_to(target.aim_point()) > 2.7


func _melee_hit() -> void:
	var origin: Vector3 = _owner.middle()
	var forward: Vector3 = _owner.facing
	var reach: float = COMBO_REACH[_combo]
	var target: AntboyTarget = closest_target(origin, reach, forward, 0.46 if _combo == 0 else 0.26)
	if target == null:
		var nearby: AntboyTarget = closest_target(origin, minf(reach, 1.99), forward, -0.18)
		if nearby != null and nearby.get_parent().is_in_group(&"plaza_enemies"):
			target = nearby
			_owner.face_threat(target.aim_point())
	var contact: Vector3 = Vector3.INF
	if target != null:
		contact = target.aim_point()
		target.hit(COMBO_DAMAGE[_combo] + (5.0 if _rush else 0.0), 0.50 if _combo == 2 else (0.23 if _combo == 1 else 0.13))
		var enemy: CharacterBody3D = target.get_parent() as CharacterBody3D
		if enemy != null and enemy.is_in_group(&"plaza_enemies"):
			enemy.velocity += _owner.facing * (7.0 if _combo == 2 else 2.2)
	else:
		var hit: SurfaceContact = _owner.ray(origin, origin + forward * reach, 45)
		if hit != null and hit.body is RigidBody3D:
			var prop: RigidBody3D = hit.body as RigidBody3D
			var force: float = (4.2 if _combo == 2 else 2.8) * minf(prop.mass, 180.0)
			prop.apply_impulse((forward + Vector3.UP * 0.12) * force, hit.point - prop.global_position)
			contact = hit.point
	_effects.strike(origin, _owner.facing, _combo, contact)
	if contact.is_finite():
		_owner.action_feedback.emit("Running strike" if _rush else COMBO_NAME[_combo])
		_owner.view.shake(0.82 if _combo == 2 else 0.29)
		Input.vibrate_handheld(22 + 10 * _combo)



func _deploy_swarm() -> bool:
	var count: int = 0
	for index: int in range(6):
		var angle: float = TAU * float(index) / 6.0
		var offset: Vector3 = Vector3(cos(angle), 0.4, sin(angle)) * 1.2
		var start: Vector3 = _owner.global_position + offset
		var floor_hit: SurfaceContact = _owner.ray(start, start - Vector3.UP * 5.0, 1)
		if floor_hit == null:
			continue
		var ant: SwarmAnt = PoolManager.acquire(ANT_POOL, Transform3D(Basis.IDENTITY, floor_hit.point + Vector3.UP * 0.03)) as SwarmAnt
		if ant != null:
			ant.deploy(_owner, angle)
			if not _ants.has(ant):
				_ants.append(ant)
			count += 1
	return count > 0


func _grab() -> void:
	var origin: Vector3 = _owner.middle()
	var forward: Vector3 = _owner.view.aim_direction()
	var selected: Node3D
	var best: float = INF
	for entry: Node in get_tree().get_nodes_in_group(&"antboy_throwables"):
		if not entry is Node3D:
			continue
		var prop: ThrowableProp = entry as ThrowableProp
		var traffic: CityTraffic = entry.get_parent() as CityTraffic
		if prop != null and not prop.can_be_lifted():
			continue
		if prop == null and (traffic == null or not traffic.can_grab(entry)):
			continue
		var actor: Node3D = entry as Node3D
		var offset: Vector3 = actor.global_position - origin
		var distance: float = offset.length_squared()
		var limit: float = 2.8 + (minf(prop.carry_radius, 2.8) if prop != null else 1.9)
		var alignment: float = forward.dot(offset.normalized())
		var score: float = distance * (1.2 - 0.48 * alignment)
		if distance > limit * limit or score >= best:
			continue
		var hit: SurfaceContact = _owner.ray(origin, actor.global_position, 37)
		if hit == null or hit.body == actor:
			best = score
			selected = actor
	if selected == null:
		_owner.action_feedback.emit("Move closer to a vehicle or prop")
		return
	_held = selected as ThrowableProp
	if _held == null:
		var controller: CityTraffic = selected.get_parent() as CityTraffic
		_held = controller.take_for_grab(selected)
	if _held == null:
		return
	if guarding:
		_guard_remaining = 0.0
		guard_changed.emit(false)
	_owner.face_threat(_held.global_position)
	_held.pick_up()
	held_changed.emit(true)
	Input.vibrate_handheld(20)


func follow_held(delta: float) -> void:
	if not is_instance_valid(_held):
		return
	var facing: Vector3 = _owner.view.view_forward()
	var origin: Vector3 = _owner.middle()
	var arm_length: float = 0.72 + _held.carry_radius
	var point: Vector3 = origin + facing * arm_length
	var hit: SurfaceContact = _owner.ray(origin, point + facing * _held.carry_radius, 5)
	if hit != null:
		var clearance: float = origin.distance_to(hit.point) - _held.carry_radius
		if clearance < 0.42:
			drop_held()
			return
		point = origin + facing * minf(clearance, arm_length)
	var target: Transform3D = Transform3D(Basis.looking_at(facing, _owner.surface_normal), point)
	_held.global_transform = _held.global_transform.interpolate_with(target, 1.0 - exp(-delta * 22.0))


func _throw() -> void:
	var launch_direction: Vector3 = (_owner.view.aim_direction() + _owner.surface_normal * 0.24).normalized()
	var speed: float = clampf(9.0 + 4.0 * sqrt(Antboy.MASS / _held.mass), 9.0, 23.0)
	_held.let_go(launch_direction * speed, _owner)
	_held = null
	held_changed.emit(false)
	Input.vibrate_handheld(33)
