class_name OpenWorldChunk
extends Node3D

const TREE: PackedScene = preload("res://assets/models/world/park_tree.glb")
const GRASS: PackedScene = preload("res://assets/models/world/park_grass.glb")
const LAMP: PackedScene = preload("res://assets/models/world/streetlamp.glb")

@export var tree_layout: PackedVector4Array = PackedVector4Array()
@export var grass_layout: PackedVector4Array = PackedVector4Array()
@export var lamp_layout: PackedVector4Array = PackedVector4Array()

static var _meshes: Dictionary[String, Mesh] = {}
var _lenses: MultiMeshInstance3D
var _day_lens: StandardMaterial3D


static func release_shared_meshes() -> void:
	_meshes.clear()


func _ready() -> void:
	_batch("Trees", _mesh_resource(TREE, "Tree"), tree_layout, true, 190.0)
	_batch("Grass", _mesh_resource(GRASS, "Grass"), grass_layout, true, 62.0)
	_batch("LampPoles", _mesh_resource(LAMP, "LampPole"), lamp_layout, false, 215.0)
	_lenses = _batch("LampLenses", _mesh_resource(LAMP, "LampLens"), lamp_layout, false, 215.0)
	if _lenses != null:
		_day_lens = StandardMaterial3D.new()
		_day_lens.albedo_color = Color(0.73, 0.62, 0.46)
		_day_lens.roughness = 0.65
		set_night(false)


func set_night(active: bool) -> void:
	if is_instance_valid(_lenses):
		_lenses.material_override = null if active else _day_lens


func append_lamp_positions(center: Vector3, radius_squared: float, result: PackedVector3Array) -> void:
	for row: Vector4 in lamp_layout:
		var base: Vector3 = Vector3(row.x, row.y, row.z)
		var lens_offset: Vector3 = Vector3(0.0, 5.44, -1.92).rotated(Vector3.UP, row.w)
		var point: Vector3 = to_global(base + lens_offset)
		if point.distance_squared_to(center) <= radius_squared:
			result.append(point)


static func _mesh_resource(scene: PackedScene, target: String) -> Mesh:
	if _meshes.has(target):
		return _meshes[target]
	var temporary: Node = scene.instantiate()
	var model: MeshInstance3D = temporary as MeshInstance3D
	if model == null or model.name != target:
		model = temporary.find_child(target, true, false) as MeshInstance3D
	var mesh: Mesh = model.mesh if model != null else null
	temporary.free()
	if mesh != null:
		_meshes[target] = mesh
	return mesh


func _batch(
	tag: String, asset: Mesh, entries: PackedVector4Array, vegetation: bool, max_distance: float
) -> MultiMeshInstance3D:
	if asset == null or entries.is_empty():
		return null
	var instances: MultiMesh = MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = asset
	instances.instance_count = entries.size()
	for index: int in entries.size():
		var item: Vector4 = entries[index]
		var variation: float = fposmod(item.x * 1.61 + item.z * 0.73, TAU)
		var orientation: float = variation if vegetation else item.w
		var factor: float = item.w if vegetation else 1.0
		var frame: Basis = Basis(Vector3.UP, orientation).scaled(Vector3.ONE * factor)
		instances.set_instance_transform(index, Transform3D(frame, Vector3(item.x, item.y, item.z)))
	var batch: MultiMeshInstance3D = MultiMeshInstance3D.new()
	batch.name = tag
	batch.multimesh = instances
	batch.visibility_range_end = max_distance
	batch.visibility_range_end_margin = 13.0
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	return batch
