class_name AntboyTarget
extends Node3D

signal damaged(amount: float)
signal depleted
signal restored

@export var maximum_health: float = 100.0
@export var aim_offset: Vector3 = Vector3(0.0, 1.07, 0.0)

var health: float
var stun_remaining: float = 0.0
var _acid_ticks: int = 0
var _until_acid_tick: float = 0.0


func _ready() -> void:
	health = maximum_health
	add_to_group(&"antboy_targets")


func _physics_process(delta: float) -> void:
	stun_remaining = maxf(0.0, stun_remaining - delta)
	if health <= 0.0 or _acid_ticks == 0:
		return
	_until_acid_tick -= delta
	if _until_acid_tick <= 0.0:
		_acid_ticks -= 1
		_until_acid_tick += 0.36
		hit(3.0)


static func from_body(body: Node3D) -> AntboyTarget:
	if not is_instance_valid(body):
		return null
	return body.get_node_or_null("HitReceiver") as AntboyTarget


func aim_point() -> Vector3:
	return to_global(aim_offset)


func hit(damage: float, stun: float = 0.0) -> void:
	if health <= 0.0 or not is_finite(damage) or damage <= 0.0:
		return
	var applied: float = minf(health, damage)
	health -= applied
	stun_remaining = maxf(stun_remaining, stun)
	damaged.emit(applied)
	if health <= 0.0:
		depleted.emit()


func apply_acid() -> void:
	if _acid_ticks == 0:
		_until_acid_tick = 0.36
	_acid_ticks = 3


func restore() -> void:
	health = maximum_health
	stun_remaining = 0.0
	_acid_ticks = 0
	restored.emit()
