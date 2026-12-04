class_name BaseVehicle
extends ThrowableProp

signal state_changed(next: State)
signal pilot_displaced(previous: Node3D)
signal destroyed(vehicle: BaseVehicle)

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
var command: VehicleCommand = VehicleCommand.new()
var access_pose: float = 0.0
var left_access: bool = true
var _impact_cooldown: float = 0.0
var _sound_enabled: bool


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


func _physics_process(delta: float) -> void:
	_tick_throw(delta)
	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	if not held and global_position.y < -28.0 and state in [State.PARKED, State.WRECKED]:
		reset_prop()
	_tick_systems(delta)
	_update_engine(delta)
	if state in [State.AI, State.DRIVEN] and not is_instance_valid(pilot):
		release_pilot()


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
	return not held and state in [State.PARKED, State.WRECKED]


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


func _wreck() -> void:
	can_sleep = true
	_set_state(State.WRECKED)
	command.clear()
	access_pose = 0.0
	VehicleArsenal.blast(get_world_3d(), global_position + Vector3.UP * 0.55, 7.5, 68.0, get_rid())
	destroyed.emit(self)
	pilot = null


func _vehicle_contact(body: Node) -> void:
	var speed: float = linear_velocity.length()
	if _impact_cooldown <= 0.0 and speed > collision_damage_speed:
		_impact_cooldown = 0.4
		receiver.hit(minf(36.0, (speed - collision_damage_speed) * 4.5))
		if state == State.DRIVEN:
			Input.vibrate_handheld(26)
	_on_contact(body, speed)


func _on_contact(_body: Node, _speed: float) -> void:
	return


func _set_state(next: State) -> void:
	if state != next:
		state = next
		state_changed.emit(state)
