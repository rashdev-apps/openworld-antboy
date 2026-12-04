class_name VehicleHitReceiver
extends AntboyTarget

@export var maximum_armor: float = 0.0

var armor: float


func _ready() -> void:
	super._ready()
	armor = maximum_armor


func hit(damage: float, stun: float = 0.0) -> void:
	if health <= 0.0 or not is_finite(damage) or damage <= 0.0:
		return
	var absorbed: float = minf(armor, damage * 0.64)
	armor -= absorbed
	super.hit(damage - absorbed, stun)


func restore() -> void:
	armor = maximum_armor
	super.restore()
