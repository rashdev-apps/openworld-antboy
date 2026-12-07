class_name PlazaEnemy
extends CharacterBody3D

signal defeated

enum Role { BRAWLER, SPITTER, OFFICER }

@export var art: PackedScene
@export var art_tint: Color = Color.WHITE

@onready var receiver: AntboyTarget = $HitReceiver
@onready var _readout: Label3D = $Readout
@onready var _telegraph: MeshInstance3D = $Telegraph

var role: Role
var _player: Antboy
var _fleet: VehicleDirector
var _visual: Node3D
var _limbs: Array[Node3D] = []
var _windup: float
var _cooldown: float
var _step: float
var _strike_at: Vector3
var _last_seen: Vector3
var _side: float = 1.0
var _visible_active: bool
var _anim: AnimationPlayer
var _clip: StringName = &""
var _animation_ready: bool
var _attack_remaining: float

func bind_player(player: Antboy, fleet: VehicleDirector) -> void:
	_player = player
	_fleet = fleet


func _ready() -> void:
	_visual = art.instantiate() as Node3D
	add_child(_visual)
	var mesh: MeshInstance3D = _visual.find_child("CharacterMesh", true, false) as MeshInstance3D
	if mesh != null and art_tint != Color.WHITE:
		var material: StandardMaterial3D = mesh.get_active_material(0) as StandardMaterial3D
		if material != null:
			var tinted: StandardMaterial3D = material.duplicate() as StandardMaterial3D
			tinted.albedo_color *= art_tint
			mesh.material_override = tinted
	for part: String in ["Leg_L", "Leg_R", "Arm_L", "Arm_R"]:
		_limbs.append(_visual.find_child(part, true, false) as Node3D)
	_bind_animation()
	receiver.damaged.connect(_hit_reaction)
	receiver.depleted.connect(_fall)
	_set_readout()
	set_physics_process(false)
	_visible_active = false
	_disable_for_pool()


func _bind_animation() -> void:
	var players: Array[Node] = _visual.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0] as AnimationPlayer
	AnimationPaths.repair(_anim)
	for clip: StringName in [&"idle", &"walk", &"run"]:
		if not _anim.has_animation(clip):
			return
		_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation_ready = true
	_play_clip(&"idle", 0.0)


func _play_clip(clip: StringName, blend: float) -> void:
	if _clip == clip:
		return
	_clip = clip
	_anim.play(clip, blend)


func _play_attack(duration: float) -> void:
	if not _animation_ready or not _anim.has_animation(&"attack"):
		return
	_attack_remaining = duration
	_clip = &"attack"
	var clip_length: float = _anim.get_animation(&"attack").length
	_anim.speed_scale = clampf(clip_length / maxf(duration, 0.1), 0.6, 1.6)
	_anim.play(&"attack", 0.06)


func deploy(at: Vector3, style: Role, tougher: bool) -> void:
	role = style
	_cooldown = 1.25 if role == Role.SPITTER else 0.60
	receiver.maximum_health = 55.0 + (12.0 if tougher else 0.0)
	receiver.restore()
	global_position = at
	reset_physics_interpolation()
	rotation = Vector3.ZERO
	_visual.rotation = Vector3.ZERO
	_windup = 0.0
	_attack_remaining = 0.0
	_side = 1.0
	_clip = &""
	if _animation_ready and is_instance_valid(_anim):
		_anim.speed_scale = 1.0
		_play_clip(&"idle", 0.0)
	_last_seen = _player.global_position
	_visible_active = true
	collision_layer = 8
	collision_mask = 47
	_telegraph.hide()
	_set_readout()
	show()
	set_physics_process(true)


func deactivate() -> void:
	_visible_active = false
	_disable_for_pool()


func _disable_for_pool() -> void:
	set_physics_process(false)
	velocity = Vector3.ZERO
	_telegraph.hide()
	hide()
	collision_layer = 0
	collision_mask = 0
	receiver.health = 0.0


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or _player.health <= 0.0:
		return
	var offset: Vector3 = _player.global_position - global_position
	var flat: Vector3 = offset.slide(Vector3.UP)
	var distance: float = flat.length()
	var direction: Vector3 = flat.normalized()
	_cooldown = maxf(0.0, _cooldown - delta)
	var walk: Vector3 = Vector3.ZERO
	var reach: float = 9.2 if role == Role.SPITTER else 2.0
	var sees_player: bool = _has_sight() if role == Role.OFFICER or distance <= reach else false
	if role == Role.OFFICER:
		if sees_player:
			_last_seen = _player.global_position
		else:
			flat = (_last_seen - global_position).slide(Vector3.UP)
			distance = flat.length()
			direction = flat.normalized() if distance > .7 else Vector3.ZERO
	var can_strike: bool = absf(offset.y) < 2.45 and distance <= reach and sees_player
	if direction.length_squared() > .001 and _windup <= 0.0:
		rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), delta * 8.0)
	if receiver.stun_remaining > 0.0:
		_cancel_attack()
	elif _windup > 0.0:
		_windup -= delta
		if _windup <= 0.0:
			_strike()
	elif can_strike and _cooldown == 0.0:
		_start_attack()
	elif distance > reach * .85 or not can_strike:
		walk = _steer(direction) * (3.65 if role != Role.SPITTER else 2.55)
	elif role == Role.SPITTER and distance < 5.0:
		walk = _steer(-direction) * 2.15
	velocity.x = move_toward(velocity.x, walk.x, delta * 17.0)
	velocity.z = move_toward(velocity.z, walk.z, delta * 17.0)
	if not is_on_floor():
		velocity.y -= delta * 9.8
	move_and_slide()
	_animate(delta)


func _steer(heading: Vector3) -> Vector3:
	if heading.length_squared() < .01:
		return Vector3.ZERO
	var start: Vector3 = global_position + Vector3.UP * .74
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if SurfaceContact.trace(space, start, start + heading * 1.15, 45, [get_rid()]) == null:
		return heading
	for side: float in [_side, -_side]:
		var around: Vector3 = heading.rotated(Vector3.UP, side * 1.05)
		if SurfaceContact.trace(space, start, start + around * 1.18, 45, [get_rid()]) == null:
			_side = side
			return around
	return Vector3.ZERO


func _has_sight() -> bool:
	return SurfaceContact.trace(get_world_3d().direct_space_state, global_position + Vector3.UP,
		_player.global_position, 1, [get_rid()]) == null


func _start_attack() -> void:
	_windup = .84 if role == Role.SPITTER else .57
	_play_attack(_windup)
	_readout.text = "DODGE" if role == Role.SPITTER else "!"
	_readout.modulate = Color(1.0, .67, .25)
	if role == Role.SPITTER:
		var origin: Vector3 = _player.global_position
		var floor_hit: SurfaceContact = _player.ray(origin, origin - Vector3.UP * 4.0, 1)
		_strike_at = floor_hit.point if floor_hit != null else origin - Vector3.UP
		_telegraph.global_position = _strike_at + Vector3.UP * .075
		_telegraph.show()


func _strike() -> void:
	_cooldown = 2.15 if role == Role.SPITTER else 1.1
	var separation: Vector3 = _player.global_position - (_strike_at if role == Role.SPITTER else global_position)
	var reach: float = 1.65 if role == Role.SPITTER else 2.25
	var forward: Vector3 = -global_basis.z
	var facing: bool = role == Role.SPITTER or separation.normalized().dot(forward) > .30
	if separation.slide(Vector3.UP).length() <= reach and absf(separation.y) < 2.45 and facing and _has_sight():
		if is_instance_valid(_fleet.mounted):
			_fleet.mounted.receiver.hit(13.0)
		else:
			_player.receive_damage(19.0 if role == Role.SPITTER else 15.0)
	_telegraph.hide()
	_set_readout()


func _cancel_attack() -> void:
	if _windup > 0.0:
		_windup = 0.0
		_attack_remaining = 0.0
		_cooldown = maxf(.4, _cooldown)
		if _animation_ready and is_instance_valid(_anim):
			_anim.speed_scale = 1.0
			_clip = &""
			_play_clip(&"idle", 0.14)
		_telegraph.hide()
		_set_readout()


func _hit_reaction(_damage: float) -> void:
	_cancel_attack()
	_set_readout()


func _fall() -> void:
	if _visible_active:
		_visible_active = false
		_attack_remaining = 0.0
		if is_instance_valid(_anim):
			_anim.stop()
		_disable_for_pool.call_deferred()
		defeated.emit()


func _set_readout() -> void:
	var title: String = "Brawler"
	if role == Role.SPITTER:
		title = "Spitter"
	elif role == Role.OFFICER:
		title = "Officer"
	_readout.text = "%s  %d" % [title, ceili(receiver.health)]
	_readout.modulate = Color(.99, .53, .44)


func _animate(delta: float) -> void:
	var speed: float = get_real_velocity().slide(Vector3.UP).length()
	if _animation_ready and is_instance_valid(_anim):
		if _attack_remaining > 0.0:
			_attack_remaining = maxf(0.0, _attack_remaining - delta)
			return
		var wanted: StringName = &"idle"
		if speed > 2.55:
			wanted = &"run"
		elif speed > 0.18:
			wanted = &"walk"
		if _clip != wanted:
			_anim.speed_scale = 1.0
			_play_clip(wanted, 0.18)
		if wanted == &"run":
			_anim.speed_scale = clampf(speed / 3.65, 0.8, 1.4)
		elif wanted == &"walk":
			_anim.speed_scale = clampf(speed / 2.6, 0.7, 1.45)
		return
	_step += delta * speed * 4.3
	var swing: float = sin(_step) * minf(.64, speed * .23)
	for index: int in _limbs.size():
		var limb: Node3D = _limbs[index]
		if limb == null:
			continue
		var angle: float = swing if index in [0, 3] else -swing
		if _windup > 0.0 and index >= 2:
			angle = -.95
		limb.rotation.x = lerpf(limb.rotation.x, angle, minf(1.0, delta * 17.0))
