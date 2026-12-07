class_name WorldClimate
extends Node3D

signal night_changed(active: bool)
signal display_changed(hour: String, weather: String)

enum Weather { CLEAR, FOG, RAIN }

const DAY_SECONDS: float = 480.0
const LAMP_RANGE: float = 48.0

@onready var _sun: DirectionalLight3D = $Sun
@onready var _moon: DirectionalLight3D = $Moon
@onready var _environment_node: WorldEnvironment = $WorldEnvironment
@onready var _rain: GPUParticles3D = $Rain
@onready var _lights: Node3D = $NearLamps

var night: bool = false
var weather: Weather = Weather.CLEAR
var hour: float = 15.2
var _visual_update: float = 0.0
var _sky_refresh: float = 0.0
var _lighting_elapsed: float = 0.0
var _underground: bool = false
var _weather_time: float = 118.0
var _fog: float = 0.0018
var _clouds: float = 0.24
var _environment: Environment
var _sky_material: ShaderMaterial
var _lamp_nodes: Array[OmniLight3D] = []
var _last_caption: String


func _ready() -> void:
	_environment = _environment_node.environment
	_sky_material = _environment.sky.sky_material as ShaderMaterial
	for child: Node in _lights.get_children():
		var lamp: OmniLight3D = child as OmniLight3D
		if lamp != null:
			_lamp_nodes.append(lamp)
	GameManager.quality_changed.connect(_quality)
	_quality(GameManager.quality)
	_update_light(1.0)


func tick(delta: float, focus: Vector3, chunks: Node3D) -> void:
	hour = fposmod(hour + delta * 24.0 / DAY_SECONDS, 24.0)
	_weather_time -= delta
	if _weather_time <= 0.0:
		advance_weather()
	if _rain.emitting:
		_rain.global_position = focus + Vector3.UP * 10.0
	_underground = focus.y < -4.5
	_lighting_elapsed += delta
	if _lighting_elapsed >= 0.16:
		_update_light(_lighting_elapsed)
		_lighting_elapsed = 0.0
	_visual_update -= delta
	if _visual_update <= 0.0:
		_visual_update = 0.19
		_update_near_lamps(focus, chunks)


func advance_weather() -> void:
	set_weather(((int(weather) + 1) % 3) as Weather)


func set_weather(next: Weather) -> void:
	weather = next
	_weather_time = 115.0 + float(weather) * 27.0
	_sky_refresh = 0.0
	_emit_caption()


func jump_time() -> void:
	set_hour(22.25 if hour >= 6.5 and hour <= 18.5 else 10.0)


func set_hour(next: float) -> void:
	hour = next
	_sky_refresh = 0.0
	_update_light(1.0)


func state_text() -> String:
	var hours: int = floori(hour)
	var minutes: int = floori((hour - hours) * 60.0)
	return "%02d:%02d" % [hours, minutes]


func weather_text() -> String:
	match weather:
		Weather.FOG:
			return "Fog"
		Weather.RAIN:
			return "Rain"
	return "Clear"


func _update_light(delta: float) -> void:
	var angle: float = (hour - 6.0) * TAU / 24.0
	var sun_direction: Vector3 = Vector3(cos(angle) * 0.76, sin(angle), -0.39).normalized()
	var is_day: float = smoothstep(-0.16, 0.22, sun_direction.y)
	var dusk: float = (1.0 - smoothstep(0.04, 0.38, absf(sun_direction.y))) * 0.86
	var wanted_night: bool = sun_direction.y < -0.075
	var weight: float = 1.0 - exp(-delta * 1.8)
	var sun_gain: float = 1.09
	if wanted_night != night:
		night = wanted_night
		night_changed.emit(night)
		_quality(GameManager.quality)
	_sun.basis = Basis.looking_at(-sun_direction, Vector3.UP)
	_moon.basis = Basis.looking_at(sun_direction, Vector3.UP)
	_sun.light_energy = maxf(0.0, smoothstep(-0.065, 0.58, sun_direction.y) * sun_gain)
	_sun.light_color = Color(1.0, 0.96, 0.88).lerp(Color(1.0, 0.74, 0.55), dusk)
	# Grazing light magnifies shadow-map depth error along flat ground.
	_sun.shadow_bias = lerpf(0.72, 0.32, smoothstep(0.16, 0.56, sun_direction.y))
	_sun.shadow_opacity = smoothstep(0.045, 0.25, sun_direction.y)
	_moon.light_energy = 0.39 * (1.0 - is_day)
	var ambient: Color = Color(0.62, 0.69, 0.82).lerp(Color(0.93, 0.94, 0.96), is_day)
	var ambient_energy: float = lerpf(0.63, 0.83, is_day)
	if _underground:
		ambient = Color(0.68, 0.58, 0.48)
		ambient_energy = 0.88
	_environment.ambient_light_color = _environment.ambient_light_color.lerp(ambient, weight)
	_environment.ambient_light_energy = lerpf(_environment.ambient_light_energy, ambient_energy, weight)
	var target_fog: float = 0.0029 if GameManager.quality != GameManager.Quality.HIGH else 0.0016
	var target_clouds: float = 0.28
	match weather:
		Weather.FOG:
			target_fog = 0.010
			target_clouds = 0.60
		Weather.RAIN:
			target_fog = 0.0055
			target_clouds = 0.92
	if _underground:
		target_fog = 0.002
	_fog = lerpf(_fog, target_fog, weight)
	_clouds = lerpf(_clouds, target_clouds, weight)
	_environment.fog_density = _fog
	_environment.fog_light_color = Color(0.13, 0.19, 0.28).lerp(Color(0.52, 0.60, 0.68), is_day)
	_rain.emitting = weather == Weather.RAIN and not _underground
	_sky_refresh -= delta
	if _sky_refresh <= 0.0:
		_sky_refresh = 1.35 if OS.has_feature("mobile") else 1.05
		_sky_material.set_shader_parameter(&"sun_direction", sun_direction)
		_sky_material.set_shader_parameter(&"daylight", is_day)
		_sky_material.set_shader_parameter(&"twilight", dusk)
		_sky_material.set_shader_parameter(&"cloud_cover", _clouds)
	_emit_caption()


func _update_near_lamps(focus: Vector3, chunks: Node3D) -> void:
	var positions: PackedVector3Array = PackedVector3Array()
	if night and focus.y >= -4.5:
		for child: Node in chunks.get_children():
			if child is OpenWorldChunk:
				var chunk: OpenWorldChunk = child as OpenWorldChunk
				chunk.append_lamp_positions(focus, LAMP_RANGE * LAMP_RANGE, positions)
	for lamp: OmniLight3D in _lamp_nodes:
		var best: int = -1
		var best_distance: float = INF
		for index: int in positions.size():
			var distance: float = focus.distance_squared_to(positions[index])
			if distance < best_distance:
				best = index
				best_distance = distance
		lamp.visible = best >= 0
		if best >= 0:
			lamp.global_position = positions[best]
			positions.remove_at(best)


func _quality(preset: GameManager.Quality) -> void:
	_sun.shadow_enabled = preset != GameManager.Quality.LOW and not night
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if preset == GameManager.Quality.HIGH and not OS.has_feature("mobile") else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	var shadow_range: float = 34.0 if OS.has_feature("mobile") else 46.0
	if preset == GameManager.Quality.HIGH:
		shadow_range = 54.0 if OS.has_feature("mobile") else 90.0
	_sun.directional_shadow_max_distance = shadow_range
	_sun.shadow_blur = 1.6 if preset == GameManager.Quality.HIGH else 1.05
	_environment.ssao_enabled = preset == GameManager.Quality.HIGH and RenderingServer.get_current_rendering_method() == "forward_plus"
	_environment.ssao_radius = 1.45
	_environment.ssao_intensity = 1.05
	_environment.glow_enabled = preset == GameManager.Quality.HIGH and not OS.has_feature("mobile")
	_rain.amount_ratio = 0.32 if OS.has_feature("mobile") else (0.5 if preset == GameManager.Quality.LOW else 1.0)
	_sky_material.set_shader_parameter(&"lightweight", OS.has_feature("mobile") or preset == GameManager.Quality.LOW)


func _emit_caption() -> void:
	var caption: String = state_text() + weather_text()
	if caption != _last_caption:
		_last_caption = caption
		display_changed.emit(state_text(), weather_text())
