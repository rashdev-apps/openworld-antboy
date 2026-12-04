class_name WorldLandmark
extends Resource

@export var id: StringName
@export var zone: StringName
@export var title: String
@export var zone_title: String
@export var arrival: Vector3
@export var label_position: Vector2
@export var accent: Color = Color.WHITE


func underground() -> bool:
	return arrival.y < -4.5
