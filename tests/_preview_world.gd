extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")


func _ready() -> void:
	var world: Node3D = WORLD.instantiate() as Node3D
	add_child(world)
	var hud: Node = world.get_node_or_null("HUD")
	if hud != null:
		hud.set("visible", false)
	var map_hud: Node = world.get_node_or_null("WorldMapHUD")
	if map_hud != null:
		map_hud.set("visible", false)
	var labels: Array[Node] = world.find_children("*", "Label3D", true, false)
	for label: Node in labels:
		label.set("visible", false)
	await get_tree().create_timer(7.0).timeout
	var seen: Dictionary[String, bool] = {}
	_dump_materials(world, seen)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 62.0
	camera.near = 0.08
	camera.far = 500.0
	add_child(camera)
	camera.global_position = Vector3(132.0, 17.0, 191.0)
	camera.look_at(Vector3(157.0, 4.0, 153.0), Vector3.UP)
	camera.make_current()
	await _capture("/tmp/opencode/godot_world.png")
	camera.global_position = Vector3(148.0, 5.0, 174.0)
	camera.look_at(Vector3(160.0, 2.0, 156.0), Vector3.UP)
	await _capture("/tmp/opencode/godot_plaza.png")
	camera.global_position = Vector3(196.0, 15.0, 170.0)
	camera.look_at(Vector3(150.0, 12.0, 150.0), Vector3.UP)
	await _capture("/tmp/opencode/godot_facade.png")
	get_tree().quit()


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	var result: Error = image.save_png(path)
	print("saved ", path, " ", image.get_size(), " error=", result)


func _dump_materials(node: Node, seen: Dictionary[String, bool]) -> void:
	if node is MeshInstance3D:
		var mesh_instance: MeshInstance3D = node as MeshInstance3D
		if mesh_instance.mesh != null:
			_dump_mesh(mesh_instance.mesh, mesh_instance, seen)
	if node is MultiMeshInstance3D:
		var multimesh_instance: MultiMeshInstance3D = node as MultiMeshInstance3D
		if multimesh_instance.multimesh != null and multimesh_instance.multimesh.mesh != null:
			_dump_mesh(multimesh_instance.multimesh.mesh, null, seen)
	for child: Node in node.get_children():
		_dump_materials(child, seen)


func _dump_mesh(mesh: Mesh, mesh_instance: MeshInstance3D, seen: Dictionary[String, bool]) -> void:
	for index: int in mesh.get_surface_count():
		var source: Material = mesh.surface_get_material(index)
		var source_name: String = "<null>"
		if source != null:
			source_name = source.resource_name
		if seen.has(source_name):
			continue
		seen[source_name] = true
		var albedo_path: String = ""
		var emission_energy: float = -1.0
		var override_material: Material = null
		if mesh_instance != null:
			override_material = mesh_instance.get_surface_override_material(index)
		if override_material == null:
			override_material = source
		if override_material is StandardMaterial3D:
			var standard: StandardMaterial3D = override_material as StandardMaterial3D
			if standard.albedo_texture != null:
				albedo_path = standard.albedo_texture.resource_path
			emission_energy = standard.emission_energy_multiplier
		print(source_name, " -> ", albedo_path, " night=", emission_energy)
