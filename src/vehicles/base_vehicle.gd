class_name BaseVehicle
extends ThrowableProp

signal state_changed(next: State)
signal pilot_displaced(previous: Node3D)
signal destroyed(vehicle: BaseVehicle)
signal hard_impact(strength: float)

enum Kind { CAR, TANK, HELICOPTER }
enum State { PARKED, AI, BOARDING, DRIVEN, LEAVING, WRECKED }

@export var display_name: String = "Vehicle"
@export var kind: Kind = Kind.CAR
@export_range(1.0, 24.0) var access_distance: float = 4.4
@export var chase_distance: float = 6.7
@export var collision_damage_speed: float = 12.0

@onready var seat: Marker3D = $Seat
@onready var left_exit: Marker3D = $ExitLeft
@onready var right_exit: Marker3D = $ExitRight
@onready var chase: Marker3D = $Chase
@onready var receiver: VehicleHitReceiver = $HitReceiver
@onready var _smoke: CPUParticles3D = $Smoke
@onready var _flame: CPUParticles3D = $Flame
@onready var _engine: AudioStreamPlayer3D = $Engine

var state: State = State.PARKED
var pilot: Node3D
var road_contacts: int = 0
var command: VehicleCommand = VehicleCommand.new()
var access_pose: float = 0.0
var left_access: bool = true
var _impact_cooldown: float = 0.0
var _approach_velocity: Vector3
var _wreck_age: float
var _sound_enabled: bool
var _anim: AnimationPlayer
var _anim_clip: StringName = &""
var _fire_animation: float = 0.0

const TURRET_NODES: Array[String] = ["TankTurret", "TankBarrel"]
const ROTOR_NODES: Array[String] = ["MainRotor", "TailRotor"]


func _ready() -> void:
	super._ready()
	add_to_group(&"drivable_vehicles")
	_sound_enabled = DisplayServer.get_name() != "headless"
	var loop: AudioStreamWAV = _engine.stream as AudioStreamWAV
	if loop != null:
		loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
		loop.loop_end = roundi(loop.get_length() * loop.mix_rate)
	receiver.damaged.connect(_damaged)
	receiver.depleted.connect(_wreck)
	receiver.restored.connect(_restore_effects)
	body_entered.connect(_vehicle_contact)
	_bind_animation()


func _bind_animation() -> void:
	var players: Array[Node] = find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0] as AnimationPlayer
	AnimationPaths.repair(_anim)
	_prune_animation_tracks()
	for clip: StringName in [&"idle_engine", &"move"]:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR


func _prune_animation_tracks() -> void:
	match kind:
		Kind.TANK:
			_prune_exclusive_tracks(&"turret_aim", TURRET_NODES)
		Kind.HELICOPTER:
			_prune_exclusive_tracks(&"rotor_spin", ROTOR_NODES)


## Godot's glTF importer copies every non-skinned track into every clip. Keep
## gameplay-driven nodes (turret, rotors) out of clips that would fight the
## procedural code, and keep their own clip limited to them.
func _prune_exclusive_tracks(exclusive_clip: StringName, node_names: Array[String]) -> void:
	for clip: StringName in _anim.get_animation_list():
		var animation: Animation = _anim.get_animation(clip)
		var keep_related: bool = clip == exclusive_clip
		for index: int in range(animation.get_track_count() - 1, -1, -1):
			var related: bool = _track_targets(animation.track_get_path(index), node_names)
			if related != keep_related:
				animation.remove_track(index)


func _track_targets(path: NodePath, node_names: Array[String]) -> bool:
	var target: String = str(path)
	var slash: int = target.rfind("/")
	if slash >= 0:
		target = target.substr(slash + 1)
	var colon: int = target.find(":")
	if colon >= 0:
		target = target.substr(0, colon)
	return node_names.has(target)


func animation_player() -> AnimationPlayer:
	return _anim


func play_fire_animation() -> void:
	if _anim == null or not _anim.has_animation(&"fire"):
		return
	_fire_animation = 0.42
	_anim_clip = &"fire"
	_anim.speed_scale = 1.0
	_anim.play(&"fire", 0.04)


func _update_animation(delta: float) -> void:
	if _anim == null:
		return
	_fire_animation = maxf(0.0, _fire_animation - delta)
	if _fire_animation > 0.0:
		return
	if not has_controls():
		if _anim.is_playing():
			_anim.pause()
		return
	var moving: bool = (
		absf(command.throttle) > 0.04 or absf(command.steering) > 0.04
		or absf(command.yaw) > 0.04 or absf(command.collective) > 0.04
		or linear_velocity.length() > 2.0)
	var wanted: StringName = &"move" if moving and _anim.has_animation(&"move") else &"idle_engine"
	if _anim.has_animation(wanted) and (wanted != _anim_clip or not _anim.is_playing()):
		_anim_clip = wanted
		_anim.play(wanted, 0.2)
	_anim.speed_scale = clampf(0.85 + linear_velocity.length() * 0.03, 0.85, 1.6) \
		if wanted == &"move" else 1.0


func _physics_process(delta: float) -> void:
	_tick_throw(delta)
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if state == State.WRECKED and kind == Kind.CAR and not held:
		_wreck_age += delta
		var audience: Camera3D = get_viewport().get_camera_3d()
		if _wreck_age > 16.0 and (audience == null or global_position.distance_squared_to(audience.global_position) > 144.0):
			reset_prop()
	if not held and global_position.y < -28.0 and state in [State.PARKED, State.WRECKED]:
		reset_prop()
	_tick_systems(delta)
	_update_animation(delta)
	_update_engine(delta)
	if state in [State.AI, State.DRIVEN] and not is_instance_valid(pilot):
		release_pilot()
	_approach_velocity = linear_velocity


func _update_engine(delta: float) -> void:
	if not _sound_enabled:
		return
	var active: bool = has_controls()
	if active and not _engine.playing:
		_engine.play()
	elif not active and _engine.playing:
		_engine.stop()
	if active:
		var load_factor: float = maxf(absf(command.throttle), absf(command.collective))
		var pitch: float = 0.88 + minf(0.42, speed_kph() * 0.004) + load_factor * 0.23
		_engine.pitch_scale = lerpf(_engine.pitch_scale, pitch, minf(1.0, delta * 5.0))


func _exit_tree() -> void:
	if is_instance_valid(_engine) and _engine.playing:
		_engine.stop()


func _tick_systems(_delta: float) -> void:
	return


func can_be_lifted() -> bool:
	return not held and state in [State.PARKED, State.AI, State.WRECKED]


func pick_up() -> void:
	if state == State.AI:
		var previous: Node3D = pilot
		release_pilot()
		if is_instance_valid(previous):
			pilot_displaced.emit(previous)
	super.pick_up()


func can_board() -> bool:
	return not held and state in [State.PARKED, State.AI] and linear_velocity.length_squared() < 64.0


func has_controls() -> bool:
	return state in [State.DRIVEN, State.AI] and is_instance_valid(pilot)


func assign_ai(new_pilot: Node3D) -> bool:
	if state != State.PARKED or held or not is_instance_valid(new_pilot):
		return false
	pilot = new_pilot
	can_sleep = false
	sleeping = false
	_set_state(State.AI)
	return true


func begin_boarding(driver: Antboy) -> bool:
	if not can_board():
		return false
	var previous: Node3D = pilot
	pilot = driver
	command.clear()
	can_sleep = false
	sleeping = false
	_set_state(State.BOARDING)
	if is_instance_valid(previous):
		pilot_displaced.emit(previous)
	return true


func finish_boarding() -> void:
	if state == State.BOARDING:
		_set_state(State.DRIVEN)


func begin_leaving() -> void:
	if state == State.DRIVEN:
		command.clear()
		_set_state(State.LEAVING)


func finish_leaving_cancelled() -> void:
	if state == State.LEAVING:
		access_pose = 0.0
		_set_state(State.DRIVEN)


func release_pilot() -> void:
	can_sleep = true
	pilot = null
	command.clear()
	access_pose = 0.0
	if state != State.WRECKED:
		_set_state(State.PARKED)


func reset_prop() -> void:
	can_sleep = true
	super.reset_prop()
	pilot = null
	command.clear()
	access_pose = 0.0
	receiver.restore()
	_set_state(State.PARKED)


func speed_kph() -> float:
	return linear_velocity.slide(Vector3.UP).length() * 3.6


func heading() -> Vector3:
	var flat: Vector3 = (-global_basis.z).slide(Vector3.UP)
	return flat.normalized() if flat.length_squared() > 0.005 else Vector3.FORWARD


func _damaged(_amount: float) -> void:
	var health_fraction: float = receiver.health / receiver.maximum_health
	_smoke.emitting = health_fraction <= 0.58
	_flame.emitting = health_fraction <= 0.24


func _restore_effects() -> void:
	_smoke.emitting = false
	_flame.emitting = false
	if kind == Kind.CAR:
		for node: Node in $Visual.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).material_override = null


func _wreck() -> void:
	can_sleep = true
	_set_state(State.WRECKED)
	command.clear()
	access_pose = 0.0
	var point: Vector3 = global_position + Vector3.UP * 0.65
	VehicleArsenal.blast(get_world_3d(), point, 7.5, 68.0, get_rid(), kind != Kind.CAR)
	if kind == Kind.CAR:
		_wreck_age = 0.0
		_flame.emitting = false
		_smoke.emitting = false
		for node: Node in $Visual.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).material_override = CarCrashEffect.CHARRED
		CarCrashEffect.spawn.call_deferred(get_parent() as Node3D, point)
	destroyed.emit(self)
	pilot = null


func _vehicle_contact(body: Node) -> void:
	var speed: float = linear_velocity.length()
	var player: Antboy = body as Antboy
	if player != null and not held:
		var toward_player: Vector3 = (player.global_position - global_position).slide(Vector3.UP).normalized()
		var approach: float = (_approach_velocity - player.velocity).dot(toward_player)
		player.vehicle_impact.call_deferred(toward_player, approach, mass >= 1400.0)
	if kind == Kind.CAR and body is Node3D and state != State.WRECKED:
		var offset: Vector3 = (body as Node3D).global_position - global_position
		var toward: Vector3 = offset.slide(Vector3.UP).normalized()
		var relative: Vector3 = _approach_velocity
		if body is RigidBody3D:
			relative -= (body as RigidBody3D).linear_velocity
		elif body is CharacterBody3D:
			relative -= (body as CharacterBody3D).velocity
		# World collision bodies can have a shared origin far from the actual contact.
		speed = (_approach_velocity - linear_velocity).slide(Vector3.UP).length() if body is StaticBody3D else maxf(0.0, relative.dot(toward))
		if speed > 1.5:
			road_contacts += 1
		if body.has_meta(&"traffic_controller") and speed > 12.0:
			@warning_ignore("unsafe_cast")
			var traffic: Node = body.get_meta(&"traffic_controller") as Node
			traffic.call_deferred(&"external_collision", body, speed)
	if _impact_cooldown <= 0.0 and speed > collision_damage_speed:
		_impact_cooldown = 0.4
		if kind == Kind.CAR and state != State.WRECKED:
			CarCrashEffect.collision_sound(global_position, true)
			hard_impact.emit(clampf(speed * 0.07, 0.45, 1.8))
			if speed > 24.0:
				apply_central_impulse(Vector3.UP * mass * 3.2)
				apply_torque_impulse(global_basis.z * mass * 2.2)
		receiver.hit(150.0 if kind == Kind.CAR and speed > 24.0 else minf(36.0, (speed - collision_damage_speed) * 4.5))
		if state == State.DRIVEN:
			Input.vibrate_handheld(26)
	_on_contact(body, speed)


func _on_contact(_body: Node, _speed: float) -> void:
	return


func _set_state(next: State) -> void:
	if state != next:
		state = next
		state_changed.emit(state)
