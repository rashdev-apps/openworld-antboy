extends SceneTree

func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var packed: PackedScene = load(args[0]) as PackedScene
	var instance: Node = packed.instantiate()
	root.add_child(instance)
	print("SCENE ROOT ", instance.name)
	for node: Node in instance.find_children("*", "AnimationPlayer", true, false):
		var player: AnimationPlayer = node as AnimationPlayer
		print("PLAYER ", instance.get_path_to(player), " root_node=", player.root_node,
			" parent=", instance.get_path_to(player.get_parent()))
		for clip: StringName in player.get_animation_list():
			var anim: Animation = player.get_animation(clip)
			var paths: Array[String] = []
			for i: int in anim.get_track_count():
				paths.append(str(anim.track_get_path(i)))
			print("  ", clip, " -> ", paths)
	instance.queue_free()
	quit(0)
