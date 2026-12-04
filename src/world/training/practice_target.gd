class_name PracticeTarget
extends StaticBody3D

const RESPAWN_TIME: float = 3.2

@onready var _visual: Node3D = $Visual
@onready var _label: Label3D = $Readout
@onready var receiver: AntboyTarget = $HitReceiver

var _respawn: float = 0.0
var _hit_remaining: float = 0.0
var _rest_height: float


func _ready() -> void:
	_rest_height = _visual.position.y
	receiver.damaged.connect(_on_hit)
	receiver.depleted.connect(_on_depleted)
	receiver.restored.connect(_on_restored)
	_update_label()


func _physics_process(delta: float) -> void:
	_hit_remaining = maxf(0.0, _hit_remaining - delta)
	_visual.rotation.z = lerpf(_visual.rotation.z, sin(_hit_remaining * 34.0) * _hit_remaining * 0.82, delta * 11.0)
	var desired_height: float = _rest_height if receiver.health > 0.0 else _rest_height - 0.43
	_visual.position.y = move_toward(_visual.position.y, desired_height, delta * 2.7)
	if _respawn > 0.0:
		_respawn = maxf(0.0, _respawn - delta)
		if _respawn == 0.0:
			receiver.restore()
	if receiver.health > 0.0 and _hit_remaining == 0.0:
		_update_label()


func _on_hit(amount: float) -> void:
	_hit_remaining = 0.25
	_label.text = "−%d" % roundi(amount)


func _on_depleted() -> void:
	_label.text = "DOWN"
	_respawn = RESPAWN_TIME
	set_deferred(&"collision_layer", 0)


func _on_restored() -> void:
	_respawn = 0.0
	_hit_remaining = 0.0
	_update_label()
	set_deferred(&"collision_layer", 8)


func _update_label() -> void:
	_label.text = "STUN" if receiver.stun_remaining > 0.0 else str(int(receiver.health))
