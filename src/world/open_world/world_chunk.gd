class_name OpenWorldChunk
extends Node3D

const TREE: PackedScene = preload("res://assets/models/world/park_tree.glb")
const REGIONAL_TREES: String = "res://assets/models/world/regional_trees.glb"
const GRASS: PackedScene = preload("res://assets/models/world/park_grass.glb")
const LAMP: PackedScene = preload("res://assets/models/world/streetlamp.glb")
const CONTACT: Shader = preload("res://assets/shaders/ground_contact.gdshader")
const GRASS_WIND: Shader = preload("res://assets/shaders/district_grass.gdshader")

@export var tree_layout: PackedVector4Array = PackedVector4Array()
@export var grass_layout: PackedVector4Array = PackedVector4Array()
@export var lamp_layout: PackedVector4Array = PackedVector4Array()
@export var vegetation_profile: StringName

const TREE_VARIANTS: PackedStringArray = ["TreeBroad", "TreeOak", "TreeTall"]

static var _meshes: Dictionary[String, Mesh] = {}
static var _trunk_shapes: Dictionary[int, CylinderShape3D] = {}
static var _lamp_shape: CylinderShape3D
static var _grass_wind_material: ShaderMaterial
static var _contact_mesh: QuadMesh
var _lenses: MultiMeshInstance3D
var _day_lens: StandardMaterial3D


static func release_shared_meshes() -> void:
	_meshes.clear()
	_trunk_shapes.clear()
	_lamp_shape = null
	_grass_wind_material = null
	_contact_mesh = null


func _ready() -> void:
	_batch_trees()
	_batch_tree_shade()
	var grass: MultiMeshInstance3D = _batch("Grass", _mesh_resource(GRASS, "Grass"), grass_layout, true, 62.0, false)
	if grass != null and not vegetation_profile.is_empty():
		if _grass_wind_material == null:
			_grass_wind_material = ShaderMaterial.new()
			_grass_wind_material.shader = GRASS_WIND
		grass.material_override = _grass_wind_material
	_batch("LampPoles", _mesh_resource(LAMP, "LampPole"), lamp_layout, false, 215.0, false)
	_lenses = _batch("LampLenses", _mesh_resource(LAMP, "LampLens"), lamp_layout, false, 215.0, false)
	if _lenses != null:
		_day_lens = StandardMaterial3D.new()
		_day_lens.albedo_color = Color(0.73, 0.62, 0.46)
		_day_lens.roughness = 0.65
		set_night(false)
	_build_prop_collision()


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


func _batch_trees() -> void:
	if tree_layout.is_empty():
		return
	var variants: PackedStringArray = TREE_VARIANTS.duplicate()
	var regional: PackedScene
	if vegetation_profile in [&"ridge", &"forest", &"orchard", &"countryside"]:
		regional = load(REGIONAL_TREES) as PackedScene
		if regional != null:
			if vegetation_profile in [&"ridge", &"forest"]:
				variants = ["TreePine", "TreePine", "TreeBroad"]
			else:
				variants = ["TreeOak", "TreeBroad", "TreePalm"]
	var buckets: Dictionary[String, PackedVector4Array] = {}
	for item: Vector4 in tree_layout:
		var slot: int = absi(roundi(item.x * 7.0 + item.z * 13.0)) % variants.size()
		var variant: String = variants[slot]
		var entries: PackedVector4Array = buckets.get(variant, PackedVector4Array())
		entries.append(item)
		buckets[variant] = entries
	for variant: String in buckets:
		var source: PackedScene = regional if variant in ["TreePine", "TreePalm"] else TREE
		var mesh: Mesh = _mesh_resource(source, variant)
		if mesh == null:
			mesh = _mesh_resource(TREE, "Tree")
		_batch(variant + "s", mesh, buckets[variant], true, 195.0, true)


func _batch_tree_shade() -> void:
	if tree_layout.is_empty() or GameManager.quality != GameManager.Quality.LOW:
		return
	if _contact_mesh == null:
		var shadow: ShaderMaterial = ShaderMaterial.new()
		shadow.shader = CONTACT
		shadow.set_shader_parameter(&"strength", 0.31)
		_contact_mesh = QuadMesh.new()
		_contact_mesh.orientation = PlaneMesh.FACE_Y
		_contact_mesh.size = Vector2(3.7, 3.3)
		_contact_mesh.material = shadow
	var entries: PackedVector4Array = PackedVector4Array()
	for tree: Vector4 in tree_layout:
		entries.append(Vector4(tree.x + 0.42 * tree.w, tree.y + 0.028, tree.z + 0.33 * tree.w, tree.w))
	_batch("TreeContact", _contact_mesh, entries, true, 98.0, false)


func _build_prop_collision() -> void:
	if not tree_layout.is_empty():
		var trunks: StaticBody3D = StaticBody3D.new()
		trunks.name = "TreeTrunks"
		trunks.collision_layer = 1
		trunks.collision_mask = 0
		trunks.add_to_group(&"climb_surface")
		for item: Vector4 in tree_layout:
			var bucket: int = clampi(roundi(item.w * 10.0), 5, 20)
			if not _trunk_shapes.has(bucket):
				var shape: CylinderShape3D = CylinderShape3D.new()
				var factor: float = float(bucket) * 0.1
				shape.radius = 0.28 * factor
				shape.height = 3.8 * factor
				_trunk_shapes[bucket] = shape
			var cylinder: CylinderShape3D = _trunk_shapes[bucket]
			var collider: CollisionShape3D = CollisionShape3D.new()
			collider.shape = cylinder
			collider.position = Vector3(item.x, item.y + cylinder.height * 0.5, item.z)
			trunks.add_child(collider)
		add_child(trunks)
	if not lamp_layout.is_empty():
		if _lamp_shape == null:
			_lamp_shape = CylinderShape3D.new()
			_lamp_shape.radius = 0.16
			_lamp_shape.height = 5.5
		var poles: StaticBody3D = StaticBody3D.new()
		poles.name = "LampPoles"
		poles.collision_layer = 1
		poles.collision_mask = 0
		for item: Vector4 in lamp_layout:
			var collider: CollisionShape3D = CollisionShape3D.new()
			collider.shape = _lamp_shape
			collider.position = Vector3(item.x, item.y + _lamp_shape.height * 0.5, item.z)
			poles.add_child(collider)
		add_child(poles)


func _batch(
	tag: String, asset: Mesh, entries: PackedVector4Array, vegetation: bool,
	max_distance: float, cast_shadows: bool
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
	batch.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	add_child(batch)
	return batch
