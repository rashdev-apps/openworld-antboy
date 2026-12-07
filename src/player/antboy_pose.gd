class_name AntboyPose
extends Node3D

const BODY_SIZES: Dictionary[StringName, Vector3] = {
	&"Hips": Vector3(0.18, 0.32, 15.0),
	&"Spine": Vector3(0.16, 0.43, 20.0),
	&"Head": Vector3(0.135, 0.30, 5.0),
	&"UpperArm.L": Vector3(0.075, 0.26, 4.0),
	&"UpperArm.R": Vector3(0.075, 0.26, 4.0),
	&"Forearm.L": Vector3(0.066, 0.25, 2.5),
	&"Forearm.R": Vector3(0.066, 0.25, 2.5),
	&"Thigh.L": Vector3(0.086, 0.39, 8.0),
	&"Thigh.R": Vector3(0.086, 0.39, 8.0),
	&"Shin.L": Vector3(0.073, 0.36, 4.5),
	&"Shin.R": Vector3(0.073, 0.36, 4.5),
}

var ragdoll_active: bool:
	get:
		return is_instance_valid(_simulator) and _simulator.is_simulating_physics()

var _skeleton: Skeleton3D
var _simulator: PhysicalBoneSimulator3D
var _physical: Array[PhysicalBone3D] = []
var _pelvis: PhysicalBone3D
var _indices: Dictionary[StringName, int] = {}
var _rests: Dictionary[StringName, Quaternion] = {}
var _axes: Dictionary[StringName, Vector3] = {}
var _stride: float = 0.0
var _anim: AnimationPlayer
var _clip: StringName = &""
var _clip_ready: bool = false
var _prev_attack: float = 0.0
var _talking: bool = false

const LOOPING_CLIPS: Array[StringName] = [&"idle", &"walk", &"run", &"climb", &"carry"]
const REQUIRED_CLIPS: Array[StringName] = [&"idle", &"walk", &"run", &"jump", &"attack"]


func _ready() -> void:
	var matches: Array[Node] = find_children("*", "Skeleton3D", true, false)
	if matches.is_empty():
		push_error("Antboy model requires a Skeleton3D.")
		return
	_skeleton = matches[0] as Skeleton3D
	for index: int in _skeleton.get_bone_count():
		var bone_name: StringName = _skeleton.get_bone_name(index)
		_indices[bone_name] = index
		_rests[bone_name] = _skeleton.get_bone_pose_rotation(index)
		_axes[bone_name] = (_skeleton.get_bone_global_rest(index).basis.inverse() * Vector3.RIGHT).normalized()
	_build_physical_bones()
	_bind_animation()


func _bind_animation() -> void:
	var players: Array[Node] = find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0] as AnimationPlayer
	AnimationPaths.repair(_anim)
	for clip: StringName in REQUIRED_CLIPS:
		if not _anim.has_animation(clip):
			push_warning("Antboy animation clip missing: %s" % clip)
			_anim = null
			return
	for clip: StringName in LOOPING_CLIPS:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_clip_ready = true
	_play_clip(&"idle", 0.0)


func _build_physical_bones() -> void:
	_simulator = PhysicalBoneSimulator3D.new()
	_simulator.name = "PhysicalBoneSimulator"
	_skeleton.add_child(_simulator)
	for bone_name: StringName in BODY_SIZES:
		if not _indices.has(bone_name):
			continue
		var params: Vector3 = BODY_SIZES[bone_name]
		var body: PhysicalBone3D = PhysicalBone3D.new()
		body.name = String(bone_name).replace(".", "_")
		body.collision_layer = 128
		body.collision_mask = 5
		body.mass = params.z
		body.linear_damp = 1.1
		body.angular_damp = 2.7
		body.set(&"bone_name", bone_name)
		if bone_name != &"Hips":
			body.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			body.set(&"joint_constraints/swing_span", 32.0 if bone_name == &"Spine" else 52.0)
			body.set(&"joint_constraints/twist_span", 26.0)
		body.body_offset = Transform3D(Basis.IDENTITY, Vector3.UP * params.y * 0.34)
		var hitbox: CollisionShape3D = CollisionShape3D.new()
		var capsule: CapsuleShape3D = CapsuleShape3D.new()
		capsule.radius = params.x
		capsule.height = params.y
		hitbox.shape = capsule
		body.add_child(hitbox)
		_simulator.add_child(body)
		_physical.append(body)
		if bone_name == &"Hips":
			_pelvis = body
	_simulator.active = false


func animate_pose(
	velocity: Vector3, up: Vector3, size: float, climbing: bool, grounded: bool,
	attack: float, holding: bool, delta: float,
	attack_clip: StringName, attack_duration: float, dashing: bool, guarding: bool
) -> void:
	if _skeleton == null or ragdoll_active:
		return
	if _clip_ready:
		_drive_clips(velocity, up, size, climbing, grounded, attack, holding, attack_clip, attack_duration, dashing, guarding)
		return
	_animate_procedural(velocity, up, size, climbing, grounded, attack, holding, delta)


func _drive_clips(
	velocity: Vector3, up: Vector3, size: float, climbing: bool, grounded: bool,
	attack: float, holding: bool, attack_clip: StringName, attack_duration: float, dashing: bool, guarding: bool
) -> void:
	if not is_instance_valid(_anim):
		return
	var speed: float = velocity.slide(up).length()
	var scaled_speed: float = speed / pow(maxf(size, 0.05), 0.35)
	var on_wall: bool = up.dot(Vector3.UP) < 0.55
	var wanted: StringName = &"idle"
	if climbing or on_wall:
		wanted = &"climb"
	elif dashing and _anim.has_animation(&"dash"):
		wanted = &"dash"
	elif attack_duration > 0.0:
		wanted = attack_clip if _anim.has_animation(attack_clip) else &"attack"
	elif guarding and grounded and _anim.has_animation(&"guard"):
		wanted = &"guard"
	elif not grounded:
		wanted = &"fall" if velocity.dot(up) < -0.7 and _anim.has_animation(&"fall") else &"jump"
	elif holding:
		wanted = &"carry"
	elif scaled_speed > (4.8 if _clip == &"run" else 5.2):
		wanted = &"run"
	elif scaled_speed > 0.22:
		wanted = &"walk"

	if wanted != _clip:
		var gait_switch: bool = _clip in [&"walk", &"run"] and wanted in [&"walk", &"run"]
		var phase: float = _anim.current_animation_position / maxf(_anim.current_animation_length, 0.01) if gait_switch else 0.0
		_play_clip(wanted, 0.04 if attack_duration > 0.0 or dashing else 0.12)
		if gait_switch:
			_anim.seek(phase * _anim.get_animation(wanted).length)
	elif wanted == attack_clip and attack > _prev_attack + 0.15:
		_anim.stop()
		_anim.play(wanted, 0.04)
	_prev_attack = attack

	match wanted:
		&"walk":
			_anim.speed_scale = clampf(speed / (maxf(size, 0.18) * 2.20), 0.12, 1.9)
		&"run":
			_anim.speed_scale = clampf(speed / (maxf(size, 0.18) * 4.85), 0.68, 1.55)
		&"climb":
			_anim.speed_scale = clampf(0.8 + scaled_speed * 0.06, 0.6, 1.4)
		_:
			_anim.speed_scale = _anim.get_animation(wanted).length / attack_duration if attack_duration > 0.0 and wanted in [attack_clip, &"attack"] else 1.0


func _play_clip(clip: StringName, blend: float) -> void:
	_clip = clip
	_anim.speed_scale = 1.0
	_anim.play(clip, blend)


func set_talking(active: bool) -> void:
	if not is_instance_valid(_anim) or active == _talking:
		return
	_talking = active
	_anim.process_mode = Node.PROCESS_MODE_ALWAYS if active else Node.PROCESS_MODE_INHERIT
	if active and _anim.has_animation(&"talk"):
		_anim.get_animation(&"talk").loop_mode = Animation.LOOP_LINEAR
		_play_clip(&"talk", 0.16)
	elif not active:
		_play_clip(&"idle", 0.16)


func _animate_procedural(
	velocity: Vector3, up: Vector3, size: float, climbing: bool, grounded: bool,
	attack: float, holding: bool, delta: float
) -> void:
	var intensity: float = clampf(velocity.slide(up).length() / (5.2 * pow(size, 0.35)), 0.0, 1.0)
	_stride += delta * (4.7 + 7.1 * intensity)
	var stride: float = sin(_stride) * intensity if climbing or grounded else 0.0
	var offset: float = -0.65 if climbing else 0.0
	var jump: float = 0.5 if not grounded and not climbing else 0.0
	_pose(&"UpperArm.L", -0.89 if holding else stride * 0.58 + offset - jump * 0.45, delta)
	_pose(&"UpperArm.R", -0.89 if holding else -stride * 0.58 + offset - attack * 1.42 - jump * 0.45, delta)
	_pose(&"Forearm.L", -0.58 if holding else -absf(stride) * 0.32 + offset * 0.6 - jump, delta)
	_pose(&"Forearm.R", -0.58 if holding else -absf(stride) * 0.32 + offset * 0.6 - attack * 0.36 - jump, delta)
	_pose(&"Thigh.L", -stride * 0.72 - jump, delta)
	_pose(&"Thigh.R", stride * 0.72 - jump * 0.62, delta)
	_pose(&"Shin.L", maxf(0.0, stride) * 0.94 + jump * 0.85, delta)
	_pose(&"Shin.R", maxf(0.0, -stride) * 0.94 + jump * 1.2, delta)
	_pose(&"Spine", 0.10 * intensity + attack * 0.18 + sin(_stride * 0.44) * 0.021, delta)


func animate_vehicle_access(progress: float, tall_chassis: bool, delta: float) -> void:
	if _skeleton == null or ragdoll_active:
		return
	if _clip_ready and is_instance_valid(_anim) and _anim.has_animation(&"climb"):
		if _clip != &"climb":
			_play_clip(&"climb", 0.08)
		_anim.speed_scale = 0.0
		_anim.seek(clampf(progress, 0.0, 1.0) * _anim.get_animation(&"climb").length, true)
		return
	var step: float = sin(PI * clampf(progress, 0.0, 1.0))
	var reach: float = step * (1.15 if tall_chassis else 0.68)
	_pose(&"UpperArm.L", -reach, delta)
	_pose(&"UpperArm.R", -reach * 0.47, delta)
	_pose(&"Forearm.L", -step * 0.62, delta)
	_pose(&"Forearm.R", -step * 0.31, delta)
	_pose(&"Thigh.L", -step * (0.96 if tall_chassis else 0.67), delta)
	_pose(&"Thigh.R", step * 0.18, delta)
	_pose(&"Shin.L", step * 0.79, delta)
	_pose(&"Shin.R", step * 0.33, delta)
	_pose(&"Spine", step * (0.28 if tall_chassis else 0.37), delta)


func _pose(bone_name: StringName, angle: float, delta: float) -> void:
	if not _indices.has(bone_name):
		return
	var index: int = _indices[bone_name]
	var target: Quaternion = _rests[bone_name] * Quaternion(_axes[bone_name], angle)
	var current: Quaternion = _skeleton.get_bone_pose_rotation(index)
	_skeleton.set_bone_pose_rotation(index, current.slerp(target, 1.0 - exp(-delta * 20.0)))


func ragdoll_start(push: Vector3) -> bool:
	if _simulator == null or _pelvis == null:
		return false
	if is_instance_valid(_anim):
		_anim.pause()
	_simulator.active = true
	_simulator.influence = 1.0
	_simulator.physical_bones_start_simulation()
	for body: PhysicalBone3D in _physical:
		body.linear_velocity = push
		body.angular_velocity = Vector3(0.44, 0.76, 1.1)
	return ragdoll_active


func pelvis_position() -> Vector3:
	return _pelvis.global_position if is_instance_valid(_pelvis) else global_position


func ragdoll_blend(influence: float) -> void:
	if _simulator != null:
		_simulator.influence = influence


func ragdoll_stop() -> void:
	if _simulator != null:
		_simulator.physical_bones_stop_simulation()
		_simulator.active = false
		_simulator.influence = 1.0
	_clip = &""
	if is_instance_valid(_anim):
		_anim.speed_scale = 1.0
