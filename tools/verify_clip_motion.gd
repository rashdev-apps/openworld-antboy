extends SceneTree

## Confirms each imported clip actually drives the skeleton and that looping
## clips close on their first pose. Motion is measured across every bone.

const CLIPS: Array[String] = ["idle", "walk", "run", "climb", "carry", "jump", "attack"]
const LOOPING: Array[String] = ["idle", "walk", "run", "climb", "carry"]


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var path: String = args[0] if not args.is_empty() else "res://assets/models/antboy.glb"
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
		if motion < 0.8:
			ok = false
		if LOOPING.has(clip) and loop_gap > 2.5:
			ok = false
	print("RESULT ", "PASS" if ok else "FAIL")
	instance.queue_free()
	quit(0 if ok else 1)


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
