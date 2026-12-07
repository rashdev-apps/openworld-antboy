extends SceneTree

## Confirms each imported clip actually drives the skeleton and that looping
## clips close on their first pose. Motion is measured across every bone.

const CLIPS: Array[String] = ["idle", "walk", "run", "climb", "carry", "jump", "fall", "attack", "attack_left", "attack_rush", "attack_heavy", "dash", "talk", "guard"]
const LOOPING: Array[String] = ["idle", "walk", "run", "climb", "carry", "talk"]


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var path: String = args[0] if not args.is_empty() else "res://assets/models/antboy_midnight.glb"
	var packed: PackedScene = load(path) as PackedScene
	var instance: Node = packed.instantiate()
	root.add_child(instance)
	var players: Array[Node] = instance.find_children("*", "AnimationPlayer", true, false)
	var skeletons: Array[Node] = instance.find_children("*", "Skeleton3D", true, false)
	var player: AnimationPlayer = players[0] as AnimationPlayer
	var skeleton: Skeleton3D = skeletons[0] as Skeleton3D
	print("ASSET ", path, " bones=", skeleton.get_bone_count())
	var ok: bool = true
	for clip: String in CLIPS:
		if not player.has_animation(clip):
			print("MISSING ", clip)
			ok = false
			continue
		var anim: Animation = player.get_animation(clip)
		player.play(clip)
		player.seek(0.0, true)
		var start: Array[Quaternion] = _snapshot(skeleton)
		player.seek(anim.length * 0.4, true)
		var mid: Array[Quaternion] = _snapshot(skeleton)
		player.seek(anim.length, true)
		var finish: Array[Quaternion] = _snapshot(skeleton)
		var motion: float = _max_delta(start, mid)
		var loop_gap: float = _max_delta(start, finish)
		var tag: String = "loop" if LOOPING.has(clip) else "oneshot"
		print("  %-7s %-7s motion=%6.2f deg  end_gap=%6.2f deg  len=%.3f"
			% [clip, tag, motion, loop_gap, anim.length])
		if clip not in ["fall", "guard"] and motion < 0.8:
			ok = false
		if LOOPING.has(clip) and loop_gap > 2.5:
			ok = false
	if path == "res://assets/models/antboy_midnight.glb":
		ok = _check_suit_gait(player, skeleton) and _check_roundhouse(player, skeleton) and ok
	print("RESULT ", "PASS" if ok else "FAIL")
	instance.queue_free()
	quit(0 if ok else 1)


func _check_roundhouse(player: AnimationPlayer, skeleton: Skeleton3D) -> bool:
	var kicking_leg: int = skeleton.find_bone(&"Thigh.R")
	var standing_leg: int = skeleton.find_bone(&"Thigh.L")
	if kicking_leg < 0 or standing_leg < 0:
		return false
	player.play(&"attack_heavy")
	player.seek(0.0, true)
	var kick_rest: Quaternion = skeleton.get_bone_pose_rotation(kicking_leg)
	var standing_rest: Quaternion = skeleton.get_bone_pose_rotation(standing_leg)
	player.seek(player.current_animation_length * 0.5, true)
	var kick_angle: float = rad_to_deg(kick_rest.angle_to(skeleton.get_bone_pose_rotation(kicking_leg)))
	var standing_angle: float = rad_to_deg(standing_rest.angle_to(skeleton.get_bone_pose_rotation(standing_leg)))
	print("  roundhouse leg rotation %.1f deg, standing leg %.1f deg" % [kick_angle, standing_angle])
	return kick_angle > 65.0 and standing_angle < 15.0


func _check_suit_gait(player: AnimationPlayer, skeleton: Skeleton3D) -> bool:
	var left: int = skeleton.find_bone(&"Foot.L")
	var right: int = skeleton.find_bone(&"Foot.R")
	if left < 0 or right < 0:
		return false
	var rest_width: float = absf(skeleton.get_bone_global_rest(left).origin.x - skeleton.get_bone_global_rest(right).origin.x)
	var digits: PackedInt32Array = PackedInt32Array()
	for side: String in ["L", "R"]:
		for digit: String in ["Index", "Middle", "Ring", "Little", "Thumb"]:
			for joint: String in ["", "Tip"]:
				var index: int = skeleton.find_bone(StringName(digit + joint + "." + side))
				if index < 0:
					print("  missing finger joint ", digit, joint, ".", side)
					return false
				digits.append(index)
	player.play(&"idle")
	player.seek(0.0, true)
	var resting: Array[Quaternion] = _snapshot(skeleton)
	var valid: bool = rest_width >= 0.20 and rest_width <= 0.31
	for clip: StringName in [&"walk", &"run"]:
		player.play(clip)
		var width: float = 0.0
		var weakest_grip: float = INF
		for phase: int in 16:
			player.seek(float(phase) / 16.0 * player.current_animation_length, true)
			skeleton.force_update_all_bone_transforms()
			width = maxf(width, absf(skeleton.get_bone_global_pose(left).origin.x - skeleton.get_bone_global_pose(right).origin.x))
			for index: int in digits:
				weakest_grip = minf(weakest_grip, resting[index].angle_to(skeleton.get_bone_pose_rotation(index)))
		print("  %s max lateral ankle gap %.3f m, minimum finger curl %.1f deg over idle" % [clip, width, rad_to_deg(weakest_grip)])
		valid = valid and width < 0.36 and weakest_grip > 0.26
	print("  suit rest ankle gap %.3f m, %d finger joints" % [rest_width, digits.size()])
	return valid


func _snapshot(skeleton: Skeleton3D) -> Array[Quaternion]:
	var out: Array[Quaternion] = []
	for index: int in skeleton.get_bone_count():
		out.append(skeleton.get_bone_pose_rotation(index))
	return out


func _max_delta(a: Array[Quaternion], b: Array[Quaternion]) -> float:
	var best: float = 0.0
	for index: int in a.size():
		best = maxf(best, rad_to_deg(a[index].angle_to(b[index])))
	return best
