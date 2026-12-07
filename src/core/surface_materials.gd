extends Node

## Applies triplanar PBR detail to imported glTF materials at runtime.
##
## The source models are procedural and carry no UVs or textures. Rather than
## re-authoring every mesh, this director clones each imported StandardMaterial3D
## and adds CC0 albedo/normal/roughness maps with object-space triplanar mapping.
## Vehicle finishes use shared resources with separate paint, glass and rubber.


class SurfaceConfig:
	var albedo: Texture2D
	var normal: Texture2D
	var roughness: Texture2D
	var tint: Color = Color.WHITE
	var use_source_tint: bool = false
	var scale: float = 0.4
	var normal_scale: float = 0.6
	var roughness_base: float = -1.0
	var sharpness: float = 4.0


const DISTRICT_SHADER: Shader = preload("res://assets/shaders/district_surfaces.gdshader")
const DISTRICT_ATLAS: Texture2D = preload("res://assets/textures/pbr/district_material_atlas.jpg")
const TEXTURE_ROOT: String = "res://assets/textures/pbr/processed/"
const ROAD_BODY_COLORS: Dictionary[String, Color] = {
	"CarPaint": Color("#c62b36"), "TrafficPaint": Color("#c62b36"),
	"TrafficPickup": Color("#258875"), "TrafficVan": Color("#cf8228"),
}
const CLOSED_GROUND: PackedStringArray = [
	"Asphalt", "ConcreteWarm", "Curb", "Floor", "Gutter", "Marsh",
	"Paver", "PaverShade", "Road", "Sand", "Sidewalk", "TunnelFloor",
	"CanalBank", "FieldSoil", "ForestSoil", "GravelTrack", "IndustrialSlab", "MudTrack", "RockFace",
]

var _configs: Dictionary[String, SurfaceConfig] = {}
var _enhanced: Dictionary[int, Material] = {}
var _road_surfaces: Dictionary[String, StandardMaterial3D] = {}
var _ground_materials: Dictionary[String, Material] = {}
var _facade_materials: Dictionary[String, Material] = {}
var _processed_meshes: Dictionary[int, bool] = {}
var _window_materials: Array[StandardMaterial3D] = []
var _window_energy: Array[float] = []
var _window_day_energy: Array[float] = []
var _night_active: bool = false
var _detail_normal: Texture2D
var _detail_rough: Texture2D
var _panel_normal: Texture2D
var _panel_rough: Texture2D
var _grime_albedo: Texture2D
var _grime_rough: Texture2D
var _fallback: SurfaceConfig
var _configured: bool = false
var _skip_fragments: PackedStringArray = PackedStringArray([
	"Glass", "Window", "Visor", "Optic", "Lamp", "Water", "Skin", "Hair", "Face", "Eye",
])


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_build_configs()
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		_apply_visual.call_deferred(node.get_instance_id())
	elif node.has_signal("night_changed"):
		if not node.is_connected("night_changed", _on_night_changed):
			node.connect("night_changed", _on_night_changed)


func _apply_visual(id: int) -> void:
	var node: Object = instance_from_id(id)
	if node is MeshInstance3D:
		_apply_mesh(node as MeshInstance3D)
	elif node is MultiMeshInstance3D:
		_apply_multimesh(node as MultiMeshInstance3D)


func _on_night_changed(active: bool) -> void:
	_night_active = active
	for index: int in _window_materials.size():
		var material: StandardMaterial3D = _window_materials[index]
		if is_instance_valid(material):
			material.emission_energy_multiplier = _window_energy[index] if active else _window_day_energy[index]


func _apply_mesh(mesh_instance: MeshInstance3D) -> void:
	if not is_instance_valid(mesh_instance) or not mesh_instance.is_inside_tree() or mesh_instance.mesh == null:
		return
	if mesh_instance.material_override != null:
		return
	var mesh: Mesh = mesh_instance.mesh
	var surface_count: int = mesh.get_surface_count()
	var terrain: bool = mesh_instance.name in [&"DetailedGeometry", &"ProxyGeometry"]
	for index: int in surface_count:
		if mesh_instance.get_surface_override_material(index) != null:
			continue
		var source: Material = mesh.surface_get_material(index)
		if source is StandardMaterial3D:
			var enhanced: Material = _enhance(source as StandardMaterial3D, terrain)
			if enhanced != source:
				mesh_instance.set_surface_override_material(index, enhanced)


func _apply_multimesh(multimesh_instance: MultiMeshInstance3D) -> void:
	if not is_instance_valid(multimesh_instance) or multimesh_instance.multimesh == null:
		return
	if multimesh_instance.material_override != null:
		return
	var mesh: Mesh = multimesh_instance.multimesh.mesh
	if mesh == null:
		return
	var key: int = mesh.get_instance_id()
	if _processed_meshes.has(key):
		return
	var array_mesh: ArrayMesh = mesh as ArrayMesh
	if array_mesh == null:
		return
	_processed_meshes[key] = true
	var surface_count: int = array_mesh.get_surface_count()
	for index: int in surface_count:
		var source: Material = array_mesh.surface_get_material(index)
		if source is StandardMaterial3D:
			var enhanced: Material = _enhance(source as StandardMaterial3D)
			if enhanced != source:
				array_mesh.surface_set_material(index, enhanced)


func _enhance_window(source: StandardMaterial3D) -> Material:
	var key: int = source.get_instance_id()
	if _enhanced.has(key):
		return _enhanced[key]
	var enhanced: StandardMaterial3D = source.duplicate() as StandardMaterial3D
	var tint: Color = source.albedo_color.darkened(0.55)
	enhanced.albedo_color = Color(tint.r, tint.g, tint.b, 1.0)
	enhanced.metallic = 0.75
	enhanced.roughness = 0.08
	enhanced.emission_enabled = true
	enhanced.emission = source.emission if source.emission_enabled else source.albedo_color
	enhanced.clearcoat_enabled = true
	enhanced.clearcoat = 1.0
	enhanced.clearcoat_roughness = 0.05
	enhanced.normal_enabled = true
	enhanced.normal_texture = _detail_normal
	enhanced.normal_scale = 0.035
	enhanced.uv1_triplanar = true
	enhanced.uv1_world_triplanar = false
	enhanced.uv1_scale = Vector3(2.0, 2.0, 2.0)
	enhanced.uv1_triplanar_sharpness = 2.0
	enhanced.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var day_energy: float = 0.10 if source.resource_name == "WindowWarm" else 0.05
	var night_energy: float = maxf(1.0, source.emission_energy_multiplier) * 1.1
	enhanced.emission_energy_multiplier = night_energy if _night_active else day_energy
	_enhanced[key] = enhanced
	_window_materials.append(enhanced)
	_window_energy.append(night_energy)
	_window_day_energy.append(day_energy)
	return enhanced


func _enhance_glass(source: StandardMaterial3D) -> Material:
	var key: int = source.get_instance_id()
	if _enhanced.has(key):
		return _enhanced[key]
	var enhanced: StandardMaterial3D = source.duplicate() as StandardMaterial3D
	var tint: Color = source.albedo_color.darkened(0.45)
	enhanced.albedo_color = Color(tint.r, tint.g, tint.b, 1.0)
	enhanced.metallic = 0.25
	enhanced.roughness = 0.32
	enhanced.clearcoat_enabled = true
	enhanced.clearcoat = 0.30
	enhanced.clearcoat_roughness = 0.16
	enhanced.metallic_specular = 0.8
	enhanced.normal_enabled = false
	_enhanced[key] = enhanced
	return enhanced


func _enhance_lens(source: StandardMaterial3D) -> Material:
	var key: int = source.get_instance_id()
	if _enhanced.has(key):
		return _enhanced[key]
	var enhanced: StandardMaterial3D = source.duplicate() as StandardMaterial3D
	enhanced.albedo_color = source.albedo_color
	enhanced.metallic = 0.25
	enhanced.roughness = 0.16
	enhanced.clearcoat_enabled = true
	enhanced.clearcoat = 0.60
	enhanced.clearcoat_roughness = 0.08
	enhanced.emission_enabled = true
	enhanced.emission = source.emission if source.emission_enabled else source.albedo_color
	enhanced.emission_energy_multiplier = maxf(0.55, source.emission_energy_multiplier)
	_enhanced[key] = enhanced
	return enhanced


func _enhance(source: StandardMaterial3D, terrain: bool = false) -> Material:
	var material_name: String = source.resource_name
	if material_name in ["FacadePaint", "FacadeMetal", "FacadeGlass"]:
		if not _facade_materials.has(material_name):
			if material_name == "FacadePaint":
				var tiled: ShaderMaterial = ShaderMaterial.new()
				tiled.shader = DISTRICT_SHADER
				tiled.set_shader_parameter(&"material_atlas", DISTRICT_ATLAS)
				tiled.set_shader_parameter(&"finish_roughness", source.roughness)
				_facade_materials[material_name] = tiled
			else:
				var tinted: StandardMaterial3D = source.duplicate() as StandardMaterial3D
				tinted.vertex_color_use_as_albedo = true
				_facade_materials[material_name] = tinted
		return _facade_materials[material_name]
	if ROAD_BODY_COLORS.has(material_name):
		if not _road_surfaces.has(material_name):
			_road_surfaces[material_name] = road_paint(ROAD_BODY_COLORS[material_name])
		return _road_surfaces[material_name]
	if material_name in ["TrafficGlass", "TrafficUtilityGlass", "TrafficRubber", "TireEdge"]:
		return _road_detail(material_name)
	if material_name == "WindowWarm" or material_name == "WindowCool":
		return _enhance_window(source)
	if material_name == "Glass":
		return _enhance_glass(source)
	if material_name == "Visor" or material_name == "Optics":
		return _enhance_lens(source)
	if material_name.is_empty() or _should_skip(material_name, source):
		return source
	var key: int = source.get_instance_id()
	var ground_key: String = ""
	if terrain:
		ground_key = "%s|%s|%s|%s|%s" % [
			material_name, source.albedo_color.to_html(), source.roughness, source.metallic, source.cull_mode,
		]
		if _ground_materials.has(ground_key):
			return _ground_materials[ground_key]
	elif _enhanced.has(key):
		return _enhanced[key]
	var config: SurfaceConfig = null
	if _configs.has(material_name):
		config = _configs[material_name]
	var reverse_shadow_ready: bool = material_name in CLOSED_GROUND or (terrain and material_name == "Grass")
	if OS.has_feature("mobile") and (config == null or config.albedo == null):
		if not reverse_shadow_ready or source.cull_mode == BaseMaterial3D.CULL_BACK:
			return source
		var closed: StandardMaterial3D = source.duplicate() as StandardMaterial3D
		closed.cull_mode = BaseMaterial3D.CULL_BACK
		if terrain:
			_ground_materials[ground_key] = closed
		else:
			_enhanced[key] = closed
		return closed
	if config == null:
		config = _fallback
	if config == null or (config.albedo == null and config.normal == null and config.roughness == null):
		return source
	var enhanced: StandardMaterial3D = source.duplicate() as StandardMaterial3D
	if reverse_shadow_ready:
		enhanced.cull_mode = BaseMaterial3D.CULL_BACK
	if config.albedo != null:
		enhanced.albedo_texture = config.albedo
		enhanced.albedo_color = _source_tint(source.albedo_color) if config.use_source_tint else config.tint
	if config.normal != null and not OS.has_feature("mobile"):
		enhanced.normal_enabled = true
		enhanced.normal_texture = config.normal
		enhanced.normal_scale = config.normal_scale
	if config.roughness != null and not OS.has_feature("mobile"):
		enhanced.roughness_texture = config.roughness
		enhanced.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		if config.roughness_base >= 0.0:
			enhanced.roughness = config.roughness_base
	if material_name == "MilitaryGreen":
		enhanced.metallic = 0.0
		enhanced.metallic_specular = 0.0
		enhanced.clearcoat_enabled = false
	elif material_name == "AircraftGray":
		enhanced.metallic = 0.05
		enhanced.metallic_specular = 0.20
		enhanced.clearcoat_enabled = false
	elif material_name in ["Ceramic", "CeramicBlue"]:
		enhanced.clearcoat_enabled = true
		enhanced.clearcoat = 0.10
		enhanced.clearcoat_roughness = 0.20
	elif material_name == "CeramicOlive":
		enhanced.metallic_specular = 0.0
		enhanced.clearcoat_enabled = false
	elif material_name in ["Copper", "ChitinEdge"]:
		enhanced.metallic = maxf(enhanced.metallic, 0.72)
		enhanced.metallic_specular = 0.55
		enhanced.clearcoat_enabled = true
		enhanced.clearcoat = 0.25
		enhanced.clearcoat_roughness = 0.12
	elif material_name in ["ArmorDeep", "AntShell"]:
		enhanced.albedo_color = source.albedo_color.lightened(0.08)
		enhanced.metallic = minf(enhanced.metallic, 0.24)
		enhanced.metallic_specular = 0.42
		enhanced.clearcoat_enabled = false
	elif material_name in ["Graphite", "BlackSteel", "Steel", "Titanium", "Anodized", "RallyWheel"]:
		enhanced.metallic_specular = 0.45
	elif material_name == "Rubber":
		enhanced.metallic_specular = 0.10
	enhanced.uv1_triplanar = true
	enhanced.uv1_world_triplanar = false
	enhanced.uv1_scale = Vector3(config.scale, config.scale, config.scale)
	enhanced.uv1_triplanar_sharpness = config.sharpness
	enhanced.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if OS.has_feature("mobile") else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if terrain:
		_ground_materials[ground_key] = enhanced
	else:
		_enhanced[key] = enhanced
	return enhanced


func road_paint(color: Color) -> StandardMaterial3D:
	var result: StandardMaterial3D = StandardMaterial3D.new()
	result.resource_name = "TrafficBody"
	result.albedo_color = color
	# Keep the paint diffuse across GLES drivers, including in direct sun.
	result.metallic = 0.0
	result.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	result.roughness = 0.64
	return result


func _road_detail(material_name: String) -> StandardMaterial3D:
	if not _road_surfaces.has(material_name):
		var glass: bool = material_name.contains("Glass")
		var result: StandardMaterial3D = StandardMaterial3D.new()
		result.resource_name = material_name
		result.albedo_color = Color("#202d39") if glass else Color("#191b1d")
		result.metallic_specular = 0.17 if glass else 0.0
		result.roughness = 0.47 if glass else 0.94
		_road_surfaces[material_name] = result
	return _road_surfaces[material_name]


func _should_skip(material_name: String, source: StandardMaterial3D) -> bool:
	if source.vertex_color_use_as_albedo or material_name.begins_with("Traffic") or material_name.begins_with("Hero"):
		return true
	if source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return true
	if source.emission_enabled:
		return true
	if source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return true
	if source.albedo_color.a < 0.99:
		return true
	if source.albedo_texture != null or source.roughness_texture != null:
		return true
	if material_name == "Paint" or material_name.begins_with("Flower"):
		return true
	for fragment: String in _skip_fragments:
		if material_name.contains(fragment):
			return true
	return false


func _source_tint(color: Color) -> Color:
	return Color(
		minf(1.0, color.r * 1.06 + 0.02),
		minf(1.0, color.g * 1.06 + 0.02),
		minf(1.0, color.b * 1.06 + 0.02),
		1.0
	)


func _texture(file_name: String) -> Texture2D:
	var path: String = TEXTURE_ROOT + file_name
	var texture: Texture2D = load(path) as Texture2D
	if texture == null:
		push_warning("SurfaceMaterials: missing texture " + path)
	return texture


func _make(
	set_name: String,
	natural: bool,
	tint: Color,
	scale: float,
	normal_scale: float,
	roughness_base: float,
	sharpness: float = 4.0
) -> SurfaceConfig:
	var config: SurfaceConfig = SurfaceConfig.new()
	config.albedo = _texture(set_name + ("_alb.jpg" if natural else "_gray.jpg"))
	if not OS.has_feature("mobile"):
		config.normal = _texture(set_name + "_nor.jpg")
		config.roughness = _texture(set_name + "_rough.jpg")
	config.use_source_tint = not natural
	config.tint = tint
	config.scale = scale
	config.normal_scale = normal_scale
	config.roughness_base = roughness_base
	config.sharpness = sharpness
	return config


func _detail(scale: float, normal_scale: float) -> SurfaceConfig:
	var config: SurfaceConfig = SurfaceConfig.new()
	config.normal = _detail_normal
	config.roughness = _detail_rough
	config.scale = scale
	config.normal_scale = normal_scale
	config.sharpness = 2.0
	return config


func _detail_only(scale: float, normal_scale: float, roughness_base: float) -> SurfaceConfig:
	var config: SurfaceConfig = SurfaceConfig.new()
	config.normal = _detail_normal
	config.roughness = _detail_rough
	config.scale = scale
	config.normal_scale = normal_scale
	config.roughness_base = roughness_base
	config.sharpness = 3.0
	return config


func _weathered(scale: float, normal_scale: float, roughness_base: float) -> SurfaceConfig:
	var config: SurfaceConfig = _panel_detail(scale, normal_scale, roughness_base)
	config.albedo = _grime_albedo
	config.roughness = _grime_rough
	config.use_source_tint = true
	return config


func _panel_detail(scale: float, normal_scale: float, roughness_base: float) -> SurfaceConfig:
	var config: SurfaceConfig = SurfaceConfig.new()
	config.normal = _panel_normal
	config.roughness = _panel_rough
	config.scale = scale
	config.normal_scale = normal_scale
	config.roughness_base = roughness_base
	config.sharpness = 3.0
	return config


func _build_configs() -> void:
	if _configured:
		return
	_configured = true
	if not OS.has_feature("mobile"):
		_detail_normal = _texture("detail_nor.jpg")
		_detail_rough = _texture("detail_rough.jpg")
		_panel_normal = _texture("panel_nor.jpg")
		_panel_rough = _texture("panel_rough.jpg")
		_grime_albedo = _texture("grime_albedo.jpg")
		_grime_rough = _texture("grime_rough.jpg")
	_fallback = _detail(8.0, 0.14)

	# Roads, paving and natural ground.
	_configs["Road"] = _make("asphalt_02", true, Color(0.72, 0.75, 0.80), 0.16, 0.8, 1.0, 5.0)
	_configs["Asphalt"] = _configs["Road"]
	_configs["Sidewalk"] = _make("concrete_floor_worn_001", true, Color(0.98, 0.96, 0.92), 0.25, 0.8, 1.0)
	_configs["Curb"] = _make("concrete_pavement", true, Color(0.92, 0.91, 0.88), 0.6, 0.55, 1.0, 5.0)
	_configs["Gutter"] = _make("concrete_pavement", true, Color(0.72, 0.72, 0.7), 0.5, 0.55, 1.0, 5.0)
	_configs["Paver"] = _make("rectangular_paving", true, Color(1.0, 0.96, 0.9), 0.42, 0.65, 1.0)
	_configs["PaverShade"] = _make("rectangular_paving", true, Color(0.82, 0.82, 0.8), 0.46, 0.65, 1.0)
	_configs["Stone"] = _make("rectangular_paving", true, Color(0.96, 0.94, 0.89), 0.38, 0.6, 1.0)
	_configs["Sand"] = _make("aerial_sand", true, Color(1.0, 0.95, 0.86), 0.10, 0.9, 1.0, 3.0)
	_configs["Marsh"] = _make("aerial_grass_rock", true, Color(0.9, 1.0, 0.85), 0.12, 0.9, 1.0, 3.0)
	_configs["Grass"] = _make("grass_ground", true, Color.WHITE, 0.8, 0.8, 1.0, 3.0)
	# Inspection-bay deck: the imported floor is almost black, which killed the
	# contact shadow. Give it a neutral worn-concrete studio surface.
	_configs["Floor"] = _make("concrete_floor_worn_001", true, Color(0.56, 0.60, 0.66), 0.22, 0.75, 0.95)
	# The bay wall is the studio backdrop; keep it a cool slate so the
	# window mullions and hero silhouettes stay clearly lit.
	_configs["Wall"] = _make("concrete_pavement", true, Color(0.30, 0.35, 0.42), 0.35, 0.55, 0.9)

	# Foliage and timber: preserve crisp green leaf colours with micro normal/roughness.
	_configs["FoliageMid"] = _detail_only(2.4, 0.35, 0.76)
	_configs["FoliageDeep"] = _detail_only(2.2, 0.35, 0.80)
	_configs["FoliageLight"] = _detail_only(2.6, 0.35, 0.70)
	_configs["LeafLight"] = _detail_only(3.0, 0.30, 0.72)
	_configs["Grass"] = _detail_only(2.4, 0.35, 0.82)
	_configs["TreeBark"] = _detail_only(3.2, 0.50, 0.88)
	_configs["Wood"] = _make("wood_floor_deck", true, Color(1.0, 0.94, 0.86), 0.72, 0.6, 1.0)
	_configs["BenchWood"] = _make("wood_floor_deck", true, Color(1.0, 0.93, 0.84), 0.6, 0.6, 1.0)

	# Masonry and roofs.
	_configs["ConcreteWarm"] = _make("concrete_pavement", true, Color(0.82, 0.79, 0.73), 0.32, 0.52, 0.96)
	_configs["IndustrialSlab"] = _make("concrete_floor_worn_001", true, Color(0.9, 0.92, 0.94), 0.38, 0.58, 1.0)
	_configs["ForestSoil"] = _make("aerial_grass_rock", true, Color(0.73, 0.77, 0.59), 0.25, 0.67, 1.0)
	_configs["FieldSoil"] = _make("aerial_sand", true, Color(0.76, 0.63, 0.49), 0.23, 0.63, 1.0)
	_configs["GravelTrack"] = _make("aerial_grass_rock", true, Color(0.89, 0.81, 0.71), 0.32, 0.9, 1.0)
	_configs["MudTrack"] = _make("aerial_sand", true, Color(0.66, 0.54, 0.40), 0.35, 0.9, 1.0)
	_configs["RockFace"] = _configs["GravelTrack"]
	_configs["GlazedTeal"] = _make("plastered_wall", false, Color.WHITE, 0.45, 0.55, 0.95)
	_configs["Terracotta"] = _make("brick_wall_001", false, Color.WHITE, 0.5, 0.8, 1.0)
	_configs["RoofRed"] = _make("clay_roof_tiles", true, Color(1.0, 0.92, 0.84), 0.55, 0.8, 1.0)

	# Structural and vehicle metals.
	# Hero surfaces keep their authored colour and get only micro-normal and
	# roughness detail; noisy albedo maps read as rust and grime at close range.
	_configs["MetalDark"] = _make("metal_plate_02", false, Color.WHITE, 0.9, 0.6, 0.75, 5.0)
	_configs["MetalBlue"] = _make("metal_plate_02", false, Color.WHITE, 0.9, 0.6, 0.7, 5.0)
	_configs["Mullion"] = _make("metal_plate_02", false, Color.WHITE, 1.0, 0.5, 0.6, 5.0)
	_configs["Titanium"] = _detail_only(4.0, 0.10, 0.45)
	_configs["BlackSteel"] = _detail_only(5.0, 0.12, 0.52)
	_configs["Steel"] = _detail_only(4.5, 0.10, 0.48)
	_configs["Anodized"] = _detail_only(5.0, 0.10, 0.46)
	_configs["Graphite"] = _detail_only(6.0, 0.14, 0.60)
	_configs["CarPaint"] = _panel_detail(0.45, 0.65, 0.34)
	_configs["MilitaryGreen"] = _weathered(0.55, 0.90, 1.0)
	_configs["AircraftGray"] = _weathered(0.55, 0.80, 0.80)
	_configs["CobaltPanel"] = _detail_only(5.0, 0.10, 0.45)
	_configs["ArmorAmber"] = _detail_only(4.0, 0.10, 0.38)
	_configs["RallyWheel"] = _detail_only(6.0, 0.12, 0.50)
	_configs["CargoGreen"] = _make("painted_metal_shutter", false, Color.WHITE, 0.8, 0.7, 0.8)
	_configs["SignGreen"] = _make("painted_metal_shutter", false, Color.WHITE, 0.9, 0.6, 0.75)
	_configs["HazardYellow"] = _make("painted_metal_shutter", false, Color.WHITE, 0.9, 0.6, 0.75)

	# Clean ceramic armour and aircraft markings.
	_configs["Ceramic"] = _panel_detail(0.55, 0.30, 0.46)
	_configs["CeramicBlue"] = _panel_detail(0.55, 0.30, 0.46)
	_configs["CeramicOlive"] = _weathered(0.55, 0.55, 0.70)

	# Copper, chitin and carapace: rich brushed metallic superhero armor.
	_configs["Copper"] = _panel_detail(0.65, 0.35, 0.36)
	_configs["ChitinEdge"] = _panel_detail(0.72, 0.32, 0.34)
	_configs["ArmorDeep"] = _panel_detail(0.68, 0.35, 0.44)
	_configs["AntShell"] = _panel_detail(0.65, 0.35, 0.42)

	# Soft rubber surfaces get micro-detail only.
	_configs["Rubber"] = _detail(10.0, 0.45)
	_configs["TireEdge"] = _detail(12.0, 0.3)
