class_name OpenWorldBreakable
extends StaticBody3D

signal broken(id: StringName)

@export var persistence_id: StringName

@onready var _receiver: AntboyTarget = $HitReceiver


func _ready() -> void:
	_receiver.depleted.connect(_break)


func remove_from_world() -> void:
	hide()
	_receiver.remove_from_group(&"antboy_targets")
	set_deferred(&"collision_layer", 0)


func _break() -> void:
	if visible:
		remove_from_world()
		broken.emit(persistence_id)
