class_name ChunkDefinition
extends Resource

@export var coordinate: Vector2i = Vector2i.ZERO
@export_file("*.tscn") var detail_scene: String = ""
@export_file("*.tscn") var proxy_scene: String = ""

@export var zone_id: StringName
