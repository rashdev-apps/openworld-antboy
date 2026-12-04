class_name WorldHeadlights
extends Node3D


func _ready() -> void:
	add_to_group(&"world_headlights")


func set_night(active: bool) -> void:
	visible = active
