class_name WorldLayout
extends Resource

@export var bounds: Rect2
@export var surface_atlas: Texture2D
@export var colony_atlas: Texture2D
@export var chunks: Array[ChunkDefinition] = []
@export var landmarks: Array[WorldLandmark] = []
@export var road_points: PackedVector3Array = PackedVector3Array()
@export var road_edges: PackedInt32Array = PackedInt32Array()
@export var shortcuts: Array[WorldShortcut] = []
@export var generation: WorldGenerationSettings
@export var spawn: Vector3


func landmark(id: StringName) -> WorldLandmark:
	for item: WorldLandmark in landmarks:
		if item.id == id:
			return item
	return null
