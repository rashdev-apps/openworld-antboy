extends SceneTree

## Headless asset verifier. Usage:
##   godot --headless --path . --script tools/verify_animations.gd -- <scene.glb>


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("pass a .glb path after --")
		quit(1)
		return
	var path: String = args[0]
	var packed: PackedScene = load(path) as PackedScene
	if packed == null:
		push_error("could not load " + path)
		quit(1)
		return
	var instance: Node = packed.instantiate()
	root.add_child(instance)

	var skeletons: Array[Node] = instance.find_children("*", "Skeleton3D", true, false)
	var players: Array[Node] = instance.find_children("*", "AnimationPlayer", true, false)

	print("ASSET ", path)
	print("ROOT ", instance.name, " (", instance.get_class(), ")")
	if skeletons.is_empty():
		print("BONES 0 (static node rig)")
	else:
		for node: Node in skeletons:
			var skeleton: Skeleton3D = node as Skeleton3D
			var names: PackedStringArray = []
			for index: int in skeleton.get_bone_count():
				names.append(skeleton.get_bone_name(index))
			print("SKELETON ", instance.get_path_to(skeleton), " bones=",
				skeleton.get_bone_count(), " ", names)

	if players.is_empty():
		print("ANIMATIONS 0 (no AnimationPlayer)")
	else:
		for node: Node in players:
			var player: AnimationPlayer = node as AnimationPlayer
			var list: PackedStringArray = player.get_animation_list()
			print("ANIMATIONPLAYER ", instance.get_path_to(player), " clips=",
				list.size(), " ", list)
			for clip: StringName in list:
				var anim: Animation = player.get_animation(clip)
				print("  ", clip, " length=", snappedf(anim.length, 0.001),
					" tracks=", anim.get_track_count(),
					" loop=", anim.loop_mode)

	for wanted: String in ["MainRotor", "TailRotor", "TankTurret", "TankBarrel",
			"MuzzleSocket", "Wheel_FL", "Wheel_RR", "Door_L", "Arm_L", "Leg_R"]:
		var found: Node = instance.find_child(wanted, true, false)
		if found != null:
			print("FOUND ", wanted, " -> ", instance.get_path_to(found))

	instance.queue_free()
	quit(0)
