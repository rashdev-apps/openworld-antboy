class_name AnimationPaths
extends RefCounted


## Imported glTF clips keep the source model root in their track paths. When a
## scene renames the instanced root (for example to "Visual"), those prefix
## segments no longer resolve. Strip leading segments until each track targets a
## real node under the player's parent.
static func repair(player: AnimationPlayer) -> void:
	if player == null:
		return
	var root: Node = player.get_parent()
	if root == null:
		return
	for clip: StringName in player.get_animation_list():
		var animation: Animation = player.get_animation(clip)
		for track: int in animation.get_track_count():
			var path: NodePath = animation.track_get_path(track)
			var fixed: NodePath = _resolve(root, path)
			if fixed != path:
				animation.track_set_path(track, fixed)


static func _resolve(root: Node, path: NodePath) -> NodePath:
	if _resolves(root, path):
		return path
	var names: PackedStringArray = PackedStringArray()
	for index: int in path.get_name_count():
		names.append(String(path.get_name(index)))
	var subnames: String = path.get_concatenated_subnames()
	while names.size() > 1:
		names.remove_at(0)
		var candidate: NodePath = NodePath("/".join(names))
		if not subnames.is_empty():
			candidate = NodePath("%s:%s" % [candidate, subnames])
		if _resolves(root, candidate):
			return candidate
	return path


static func _resolves(root: Node, path: NodePath) -> bool:
	var names: PackedStringArray = PackedStringArray()
	for index: int in path.get_name_count():
		names.append(String(path.get_name(index)))
	if names.is_empty():
		return false
	return root.has_node(NodePath("/".join(names)))
