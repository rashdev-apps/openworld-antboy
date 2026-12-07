class_name MeleeEffects
extends Node3D

const ARC_TILT: Array[float] = [-0.68, 0.46, -0.12]
const LIFE: float = 0.16
const SWING: AudioStream = preload("res://assets/audio/melee_swing.wav")
const IMPACT: AudioStream = preload("res://assets/audio/melee_impact.wav")

var _arc: MeshInstance3D = MeshInstance3D.new()
var _impact: MeshInstance3D = MeshInstance3D.new()
var _arc_material: StandardMaterial3D = StandardMaterial3D.new()
var _impact_material: StandardMaterial3D = StandardMaterial3D.new()
var _life: float = 0.0


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for material: StandardMaterial3D in [_arc_material, _impact_material]:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_arc_material.vertex_color_use_as_albedo = true
	var mesh: ImmediateMesh = ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for segment: int in 15:
		var t: float = float(segment) / 14.0
		var angle: float = lerpf(-1.16, 0.65, t)
		var radial: Vector3 = Vector3(sin(angle), 0.0, -cos(angle))
		mesh.surface_set_color(Color(1.0, 0.72, 0.32, 0.0))
		mesh.surface_add_vertex(radial * 0.77)
		mesh.surface_set_color(Color(1.0, 0.91, 0.64, sin(t * PI)))
		mesh.surface_add_vertex(radial)
	mesh.surface_end()
	_arc.mesh = mesh
	_arc.material_override = _arc_material
	_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arc)
	var burst: SphereMesh = SphereMesh.new()
	burst.radial_segments = 6
	burst.rings = 3
	_impact.mesh = burst
	_impact.material_override = _impact_material
	_impact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_impact)
	stop()


func strike(origin: Vector3, forward: Vector3, combo: int, hit: Vector3) -> void:
	global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), origin)
	_arc.position = Vector3(0.0, 0.03 if combo != 2 else -0.22, -0.38)
	_arc.rotation = Vector3(-0.28, 0.0, ARC_TILT[combo])
	_arc.scale = Vector3(-1.0 if combo == 1 else 1.0, 1.0, 1.0) * (1.42 if combo == 2 else 1.02)
	_arc_material.albedo_color = Color(1.0, 0.9, 0.66, 0.81)
	_impact.visible = hit.is_finite()
	AudioManager.play_spatial(SWING, origin, AudioManager.SpatialBus.COMBAT, -6.0)
	if _impact.visible:
		_impact.global_position = hit
		_impact.scale = Vector3.ONE * (0.34 if combo == 2 else 0.23)
		_impact_material.albedo_color = Color(1.0, 0.71, 0.28, 0.94)
		AudioManager.play_spatial(IMPACT, hit, AudioManager.SpatialBus.COMBAT, -7.0 + 2.0 * combo)
	_life = LIFE
	show()
	set_process(true)


func _process(delta: float) -> void:
	_life = maxf(0.0, _life - delta)
	if _life == 0.0:
		stop()
		return
	_arc_material.albedo_color.a = 0.81 * _life / LIFE
	_impact_material.albedo_color.a = 0.94 * pow(_life / LIFE, 1.8)
	_impact.scale += Vector3.ONE * delta * 1.8


func stop() -> void:
	hide()
	set_process(false)
