extends Node

const BOOT: PackedScene = preload("res://src/core/boot.tscn")


func _ready() -> void:
	var boot: Node3D = BOOT.instantiate() as Node3D
	add_child(boot)
	await get_tree().create_timer(1.5).timeout
	var hud: Node = boot.get_node_or_null("HUD")
	if hud != null:
		hud.set("visible", false)
	for index: int in 4:
		if index > 0:
			boot.call("_select_model", index)
			await get_tree().create_timer(1.2).timeout
		await _capture("/tmp/opencode/hero_%d.png" % index)
	get_tree().quit()


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	var result: Error = image.save_png(path)
	print("saved ", path, " ", image.get_size(), " error=", result)
