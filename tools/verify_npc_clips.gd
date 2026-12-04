extends SceneTree

## Confirms NPC GLBs import with a real skin and that every clip moves the
## skeleton. Looping clips must close on their first pose.

const CLIPS: Array[String] = ["idle", "walk", "run", "attack"]
const LOOPING: Array[String] = ["idle", "walk", "run"]
const ASSETS: Array[String] = [
	"res://assets/models/civilian_teal.glb",
	"res://assets/models/civilian_brick.glb",
	"res://assets/models/plaza_raider.glb",
	"res://assets/models/plaza_officer.glb",
]


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var paths: Array[String] = []
	for path: String in args:
		paths.append(path)
	if paths.is_empty():
		paths = ASSETS
	var ok: bool = true
	for path: String in paths:
		ok = _check(path) and ok
	print("RESULT ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _check(path: String) -> bool:
	var packed: PackedScene = load(path) as PackedScene
	var instance: Node = packed.instantiate()
	root.add_child(instance)
	var players: Array[Node] = instance.find_children("*", "AnimationPlayer", true, false)
	var skeletons: Array[Node] = instance.find_children("*", "Skeleton3D", true, false)
	if players.is_empty() or skeletons.is_empty():
		print("FAIL ", path, " missing player/skeleton")
		instance.queue_free()
		return false
	var player: AnimationPlayer = players[0] as AnimationPlayer
	var skeleton: Skeleton3D = skeletons[0] as Skeleton3D
	var skinned: int = 0
	for node: Node in instance.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		if mesh.skin != null:
			skinned += 1
	print("ASSET ", path, " bones=", skeleton.get_bone_count(), " skinned_meshes=", skinned)
	var ok: bool = skinned > 0
	for clip: String in CLIPS:
		if not player.has_animation(clip):
			print("  MISSING ", clip)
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
		print("  %-6s motion=%6.2f deg  end_gap=%6.2f deg  len=%.3f"
			% [clip, motion, loop_gap, anim.length])
		if motion < 0.8:
			ok = false
		if LOOPING.has(clip) and loop_gap > 2.5:
			ok = false
	instance.queue_free()
	return ok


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
