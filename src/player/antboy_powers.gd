class_name AntboyPowers
extends Node

signal energy_changed(amount: float)
signal held_changed(holding: bool)

const PROJECTILE: PackedScene = preload("res://src/player/bio_projectile.tscn")
const ANT: PackedScene = preload("res://src/player/swarm_ant.tscn")
const PROJECTILE_POOL: StringName = &"antboy_bio"
const ANT_POOL: StringName = &"antboy_swarm"
const FULL_ENERGY: float = 100.0
const COMBO_DAMAGE: Array[float] = [13.0, 18.0, 26.0]
const COMBO_TIME: Array[float] = [0.30, 0.32, 0.44]

var energy: float = FULL_ENERGY
var holding: bool:
	get:
		return is_instance_valid(_held)
var attack_phase: float:
	get:
		if _attack_remaining <= 0.0:
			return 0.0
		return sin(PI * clampf(_attack_remaining / COMBO_TIME[_combo], 0.0, 1.0))
var _owner: Antboy
var _held: ThrowableProp
var _projectiles: Array[BioProjectile] = []
var _ants: Array[SwarmAnt] = []
var _regen_delay: float = 0.0
var _dash_remaining: float = 0.0
var _blast_remaining: float = 0.0
var _swarm_remaining: float = 0.0
var _attack_remaining: float = 0.0
var _combo_remaining: float = 0.0
var _combo: int = 0
var _hit_landed: bool = false
var _input_buffer: bool = false


func bind_player(player: Antboy) -> void:
	_owner = player
	var projectile_result: Error = PoolManager.prewarm(PROJECTILE_POOL, PROJECTILE, 10)
	var ant_result: Error = PoolManager.prewarm(ANT_POOL, ANT, 12)
	if projectile_result not in [OK, ERR_ALREADY_EXISTS] or ant_result not in [OK, ERR_ALREADY_EXISTS]:
		push_error("Could not prepare Antboy power pools.")


func use(action: Antboy.Action) -> void:
	match action:
		Antboy.Action.MELEE:
			if _attack_remaining <= 0.0:
				_start_attack()
			elif _attack_remaining < 0.19:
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
		Antboy.Action.BLAST:
			if _blast_remaining <= 0.0 and energy >= 12.0 and _fire():
				_spend(12.0)
				_blast_remaining = 0.31
			elif energy < 12.0:
				_owner.action_feedback.emit("Low energy")
		Antboy.Action.SWARM:
			if _swarm_remaining <= 0.0 and energy >= 32.0 and _deploy_swarm():
				_spend(32.0)
				_swarm_remaining = 8.0
				_owner.action_feedback.emit("Ant swarm deployed")
			elif energy < 32.0:
				_owner.action_feedback.emit("Low energy")


func tick(delta: float) -> void:
	_dash_remaining = maxf(0.0, _dash_remaining - delta)
	_blast_remaining = maxf(0.0, _blast_remaining - delta)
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
		if not _hit_landed and _attack_remaining <= COMBO_TIME[_combo] * 0.58:
			_hit_landed = true
			_melee_hit()
		if _attack_remaining == 0.0 and _input_buffer:
			_start_attack()
	_update_held()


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
	_blast_remaining = 0.0
	_swarm_remaining = 0.0
	energy_changed.emit(energy)


func clear_active_abilities() -> void:
	drop_held()
	for projectile: BioProjectile in _projectiles:
		if is_instance_valid(projectile):
			projectile.expire()
	for ant: SwarmAnt in _ants:
		if is_instance_valid(ant):
			ant.expire()
	_projectiles.clear()
	_ants.clear()
	_combo_remaining = 0.0
	_attack_remaining = 0.0
	_input_buffer = false


func drop_held() -> void:
	if is_instance_valid(_held) and is_instance_valid(_owner) and _held.is_inside_tree():
		_held.let_go(Vector3.ZERO, _owner)
	_held = null
	held_changed.emit(false)


func _exit_tree() -> void:
	for projectile: BioProjectile in _projectiles:
		if is_instance_valid(projectile):
			projectile.expire()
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


func _start_attack() -> void:
	_combo = (_combo + 1) % COMBO_TIME.size() if _combo_remaining > 0.0 else 0
	_combo_remaining = 0.82
	_attack_remaining = COMBO_TIME[_combo]
	_hit_landed = false
	_input_buffer = false


func _melee_hit() -> void:
	var size: float = _owner.current_scale
	var target: AntboyTarget = closest_target(_owner.middle(), 1.7 + size * 0.36, _owner.facing, 0.54)
	if target == null:
		var nearby: AntboyTarget = closest_target(_owner.middle(), 1.75 + size * 0.24, _owner.facing, -0.18)
		if nearby != null and nearby.get_parent().is_in_group(&"plaza_enemies"):
			target = nearby
			_owner.face_threat(target.aim_point())
	if target == null:
		return
	var damage: float = COMBO_DAMAGE[_combo] * lerpf(0.65, 1.48, clampf(size / 2.35, 0.0, 1.0))
	target.hit(damage, 0.46 if _combo == 2 else 0.12)
	Input.vibrate_handheld(22 + 8 * _combo)


func _fire() -> bool:
	var direction: Vector3 = _owner.view.aim_direction().normalized()
	var muzzle: Vector3 = _owner.middle() + _owner.facing * (0.29 * _owner.current_scale)
	var view_origin: Vector3 = _owner.view.camera.get_camera_transform().origin
	var sight: SurfaceContact = _owner.ray(view_origin, view_origin + direction * 38.0, 45)
	var destination: Vector3 = sight.point if sight != null else view_origin + direction * 38.0
	var target: AntboyTarget = closest_target(muzzle, 23.0, direction, 0.986)
	if target != null:
		destination = destination.lerp(target.aim_point(), 0.68)
	var shot: Vector3 = (destination - muzzle).normalized()
	if shot.dot(direction) < 0.25:
		shot = direction
	var shot_up: Vector3 = _owner.surface_normal
	if absf(shot_up.dot(shot)) > 0.98:
		shot_up = _owner.view.view_forward()
	var spawn: Transform3D = Transform3D(Basis.looking_at(shot, shot_up), muzzle)
	var projectile: BioProjectile = PoolManager.acquire(PROJECTILE_POOL, spawn) as BioProjectile
	if projectile == null:
		return false
	projectile.launch(_owner, shot)
	if not _projectiles.has(projectile):
		_projectiles.append(projectile)
	Input.vibrate_handheld(13)
	return true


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
	var reach: float = 1.95 + _owner.current_scale * 0.84
	var forward: Vector3 = _owner.view.view_forward()
	var max_mass: float = _owner.effective_mass * 4.0
	var best: float = INF
	for entry: Node in get_tree().get_nodes_in_group(&"antboy_throwables"):
		var prop: ThrowableProp = entry as ThrowableProp
		if prop == null or not prop.can_be_lifted():
			continue
		var offset: Vector3 = prop.global_position - origin
		var distance: float = offset.length_squared()
		var limit: float = reach + minf(prop.carry_radius, 1.0)
		if distance > limit * limit or distance > best or offset.normalized().dot(forward) < 0.35:
			continue
		var hit: SurfaceContact = _owner.ray(origin, prop.global_position, 37)
		if hit != null and hit.body == prop:
			best = distance
			_held = prop
	if _held == null:
		_owner.action_feedback.emit("Face a crate or vehicle to lift it")
		return
	if _held.mass > max_mass:
		_held = null
		_owner.action_feedback.emit("Grow larger to lift this")
		return
	_held.pick_up()
	held_changed.emit(true)
	Input.vibrate_handheld(20)


func _update_held() -> void:
	if not is_instance_valid(_held):
		return
	if _held.mass > _owner.effective_mass * 4.0:
		drop_held()
		return
	var facing: Vector3 = _owner.view.view_forward()
	var origin: Vector3 = _owner.middle()
	var arm_length: float = 0.66 * _owner.current_scale + _held.carry_radius
	var point: Vector3 = origin + facing * arm_length
	var hit: SurfaceContact = _owner.ray(origin, point + facing * _held.carry_radius, 5)
	if hit != null:
		var clearance: float = origin.distance_to(hit.point) - _held.carry_radius
		if clearance < _owner.current_scale * 0.42:
			drop_held()
			return
		point = origin + facing * minf(clearance, arm_length)
	_held.global_transform = Transform3D(Basis.looking_at(facing, _owner.surface_normal), point)


func _throw() -> void:
	var launch_direction: Vector3 = (_owner.view.aim_direction() + _owner.surface_normal * 0.24).normalized()
	var speed: float = clampf(9.0 + 4.0 * sqrt(_owner.effective_mass / _held.mass), 9.0, 23.0)
	_held.let_go(launch_direction * speed, _owner)
	_held = null
	held_changed.emit(false)
	Input.vibrate_handheld(33)
