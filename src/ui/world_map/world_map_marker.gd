class_name WorldMapMarker
extends Marker3D

enum Kind { MISSION, ENEMY, TANK, HELICOPTER, POLICE }

@export var kind: Kind = Kind.MISSION
@export var marker_name: String


func _ready() -> void:
	add_to_group(&"world_map_markers")
