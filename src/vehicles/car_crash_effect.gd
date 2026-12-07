class_name CarCrashEffect
extends Node3D

const SCENE_PATH: String = "res://src/vehicles/car_crash_effect.tscn"
const CRUNCH: AudioStream = preload("res://assets/audio/car_crunch.wav")
const SCREECH: AudioStream = preload("res://assets/audio/car_screech.wav")
const BLAST: AudioStream = preload("res://assets/audio/vehicle_blast.wav")
const CHARRED: StandardMaterial3D = preload("res://src/vehicles/charred_car.tres")

@onready var _ring: MeshInstance3D = $Shockwave
@onready var _flash: OmniLight3D = $Flash
@onready var _core: MeshInstance3D = $FireCore
var _ring_paint: StandardMaterial3D
var _fire_paint: StandardMaterial3D
var _age: float = 0.0


static func collision_sound(point: Vector3, hard: bool) -> void:
	AudioManager.play_spatial(CRUNCH if hard else SCREECH, point, AudioManager.SpatialBus.COMBAT, -6.0)


static func spawn(parent: Node3D, point: Vector3) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	var effects: Array[Node] = parent.get_tree().get_nodes_in_group(&"car_crash_effects")
	if effects.size() >= 4:
		effects[0].queue_free()
	var packed: PackedScene = load(SCENE_PATH) as PackedScene
	var effect: CarCrashEffect = packed.instantiate() as CarCrashEffect
	effect.position = parent.to_local(point)
	parent.add_child(effect)
	AudioManager.play_spatial(BLAST, point, AudioManager.SpatialBus.COMBAT, -4.0)


func _ready() -> void:
	_ring_paint = _ring.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	_fire_paint = _core.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	_ring.material_override = _ring_paint
	_core.material_override = _fire_paint
	reset_physics_interpolation()
	for child: Node in get_children():
		var emitter: GPUParticles3D = child as GPUParticles3D
		if emitter != null:
			emitter.restart()
			emitter.emitting = true


func _process(delta: float) -> void:
	_age += delta
	var pulse: float = clampf(_age / 0.72, 0.0, 1.0)
	_ring.scale = Vector3.ONE * lerpf(0.55, 6.3, ease(pulse, 0.5))
	_ring_paint.albedo_color.a = 0.68 * (1.0 - pulse)
	_ring.visible = pulse < 1.0
	var fire: float = clampf(_age / 0.50, 0.0, 1.0)
	_core.scale = Vector3.ONE * lerpf(0.42, 3.15, ease(fire, 0.5))
	_fire_paint.albedo_color = Color(1.0, 0.87, 0.32, 0.94).lerp(Color(0.91, 0.19, 0.025, 0.0), fire)
	_core.visible = fire < 1.0
	_flash.light_energy = 6.0 * exp(-_age * 13.0)
	_flash.visible = _age < 0.38
	if _age > 5.0:
		queue_free()
