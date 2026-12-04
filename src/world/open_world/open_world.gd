extends Node3D

const BAY: String = "res://src/core/boot.tscn"
const TRAVEL_TIMEOUT_MSEC: int = 7_500
const MAP_PAUSE_REASON: StringName = &"free_roam_map"
const DOWNTOWN_CIVILIANS: PackedScene = preload("res://src/npcs/downtown_civilians.tscn")
const PAD: PackedScene = preload("res://assets/models/world/travel_pad.glb")

@export var layout: WorldLayout

@onready var _chunks: Node3D = $Chunks
@onready var _landmarks: Node3D = $Landmarks
@onready var _player: Antboy = $Antboy
@onready var _controls: AntboyHUD = $HUD/Controls
@onready var _map: WorldMapHUD = $WorldMapHUD/Root
@onready var _navigation: WorldNavigation = $Navigation
@onready var _climate: WorldClimate = $Climate
@onready var _encounter: PlazaEncounter = $PlazaEncounter
@onready var _vehicles: VehicleDirector = $Vehicles
@onready var _beacon: Label3D = $GPSBeacon

var _zones: Dictionary[Vector2i, StringName] = {}
var _broken: Dictionary[StringName, bool] = {}
var _region: StringName
var _travel_active: bool = false
var _travel_from: Vector3
var _travel_destination: Vector3
var _travel_deadline: int
var _initial_travel: bool = true
var _gps_visible: bool = true
var _world_update: float = 0.0


func _ready() -> void:
	_controls.bind(_player)
	_controls.set_world_mode()
	_vehicles.bind(_player, _controls)
	_encounter.bind(_player, _vehicles, _controls)
	_encounter.respawn_requested.connect(_respawn_from_combat)
	_controls.return_requested.connect(_return_to_bay)
	_controls.reset_requested.connect(_return_to_plaza)
	_player.view.camera.far = 775.0

	_navigation.configure(layout)
	_map.bind(_navigation, _player)
	_map.visibility_toggled.connect(_map_toggled)
	_map.fast_travel_requested.connect(_fast_travel)
	_map.weather_requested.connect(_climate.advance_weather)
	_map.time_requested.connect(_climate.jump_time)
	_map.beacon_toggled.connect(_toggle_beacon)
	_climate.night_changed.connect(_night_changed)
	_climate.display_changed.connect(_map.set_climate)
	_map.set_climate(_climate.state_text(), _climate.weather_text())

	for definition: ChunkDefinition in layout.chunks:
		_zones[definition.coordinate] = definition.zone_id
	_build_landmarks()
	WorldStreamer.chunk_attached.connect(_chunk_entered)
	WorldStreamer.chunk_load_failed.connect(_chunk_error)
	WorldStreamer.bind_world(_chunks, layout.chunks, 0, 2, 46.0)
	GameManager.set_state(GameManager.State.PLAYING)
	_start_travel(layout.spawn, "Entering Downtown")


func _process(delta: float) -> void:
	if _travel_active:
		_finish_travel_when_ready()
		return
	_encounter.set_ground_ready(WorldStreamer.is_detail_loaded(Vector2i.ZERO))
	var position: Vector3 = _player.global_position
	if position.y < -21.0:
		_return_to_plaza()
		return
	WorldStreamer.set_focus(position)
	_climate.tick(delta, position, _chunks)
	_world_update -= delta
	if _world_update <= 0.0:
		var elapsed: float = 0.16 - _world_update
		_world_update = 0.16
		var zone: StringName = _zone_for(position)
		if zone != _region:
			_region = zone
			_controls.set_location(_zone_title(zone))
		_navigation.tick(position, zone, elapsed)
		_update_beacon(position)


func _exit_tree() -> void:
	_navigation.save_discoveries()
	GameManager.set_pause_reason(MAP_PAUSE_REASON, false)
	GameManager.set_state(GameManager.State.MENU)
	WorldStreamer.chunk_attached.disconnect(_chunk_entered)
	WorldStreamer.chunk_load_failed.disconnect(_chunk_error)
	WorldStreamer.clear_world()
	OpenWorldChunk.release_shared_meshes()


func _build_landmarks() -> void:
	var slab: CylinderShape3D = CylinderShape3D.new()
	slab.radius = 2.52
	slab.height = 0.22
	for item: WorldLandmark in layout.landmarks:
		var pad: StaticBody3D = StaticBody3D.new()
		pad.name = item.id
		pad.collision_mask = 0
		pad.position = item.arrival
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.shape = slab
		shape.position.y = 0.11
		pad.add_child(shape)
		pad.add_child(PAD.instantiate())
		_landmarks.add_child(pad)


func _zone_for(position: Vector3) -> StringName:
	var coordinate: Vector2i = WorldStreamer.world_to_chunk(position)
	if position.y < -4.5 and coordinate in [Vector2i(-1, 1), Vector2i(0, 1)]:
		return &"colony"
	return _zones.get(coordinate, &"")


func _zone_title(zone: StringName) -> String:
	for item: WorldLandmark in layout.landmarks:
		if item.zone == zone:
			return item.zone_title
	return "Free roam"


func _map_toggled(open: bool) -> void:
	_controls.set_external_input_blocked(open or _travel_active)
	GameManager.set_pause_reason(MAP_PAUSE_REASON, open)


func _fast_travel(id: StringName) -> void:
	if not _navigation.can_travel(id):
		return
	var item: WorldLandmark = layout.landmark(id)
	if item != null:
		_start_travel(item.arrival, "Travelling to " + item.title)


func _start_travel(destination: Vector3, message: String) -> void:
	if _travel_active:
		return
	GameManager.resume_game()
	_vehicles.release_for_travel()
	_player.powers.clear_active_abilities()
	_player.clear_controls()
	_player.set_physics_process(false)
	_controls.set_external_input_blocked(true)
	_beacon.hide()
	_travel_active = true
	_travel_from = _player.global_position
	_travel_destination = destination
	_travel_deadline = Time.get_ticks_msec() + TRAVEL_TIMEOUT_MSEC
	_map.set_loading(message)
	WorldStreamer.set_focus(destination, _travel_from)


func _finish_travel_when_ready() -> void:
	var target: Vector2i = WorldStreamer.world_to_chunk(_travel_destination)
	if WorldStreamer.is_detail_loaded(target):
		_player.relocate_to_ground(_travel_destination + Vector3.UP * 0.23)
		if not _initial_travel:
			_navigation.clear_waypoint()
		_complete_travel("")
	elif WorldStreamer.has_detail_failed(target):
		_abort_travel("Could not load the destination sector")
	elif Time.get_ticks_msec() >= _travel_deadline:
		_abort_travel("Sector loading took too long")


func _abort_travel(message: String) -> void:
	if not WorldStreamer.is_detail_loaded(WorldStreamer.world_to_chunk(_travel_from)):
		_player.relocate_to_ground(layout.spawn + Vector3.UP * 0.23)
	_complete_travel(message)


func _complete_travel(message: String) -> void:
	_travel_active = false
	_initial_travel = false
	WorldStreamer.set_focus(_player.global_position)
	_player.set_physics_process(true)
	_controls.set_external_input_blocked(false)
	_map.set_loading("")
	_world_update = 0.0
	if not message.is_empty():
		_player.action_feedback.emit(message)


func _return_to_bay() -> void:
	GameManager.resume_game()
	var result: Error = get_tree().change_scene_to_file(BAY)
	if result != OK:
		_player.action_feedback.emit(error_string(result))


func _respawn_from_combat() -> void:
	WantedManager.clear_heat()
	_player.restore_health()
	_player.powers.reset_powers()
	_start_travel(layout.spawn, "Returning to Civic Plaza")


func _return_to_plaza() -> void:
	_start_travel(layout.spawn, "Returning to Civic Plaza")


func _chunk_entered(coordinate: Vector2i, detail: bool) -> void:
	if not detail:
		return
	var chunk: OpenWorldChunk = WorldStreamer.get_chunk(coordinate) as OpenWorldChunk
	if chunk == null:
		return
	chunk.set_night(_climate.night)
	if coordinate == Vector2i.ZERO and not chunk.has_node("DowntownCivilians"):
		chunk.add_child(DOWNTOWN_CIVILIANS.instantiate())
	for entry: Node in chunk.find_children("*", "StaticBody3D", true, false):
		var prop: OpenWorldBreakable = entry as OpenWorldBreakable
		if prop != null:
			if _broken.has(prop.persistence_id):
				prop.remove_from_world()
			else:
				prop.broken.connect(_remember_break)
	for entry: Node in chunk.find_children("Headlights", "Node3D", true, false):
		var headlights: WorldHeadlights = entry as WorldHeadlights
		if headlights != null:
			headlights.set_night(_climate.night)


func _night_changed(active: bool) -> void:
	for child: Node in _chunks.get_children():
		var detail: OpenWorldChunk = child as OpenWorldChunk
		if detail != null:
			detail.set_night(active)
	for entry: Node in get_tree().get_nodes_in_group(&"world_headlights"):
		var headlights: WorldHeadlights = entry as WorldHeadlights
		if headlights != null:
			headlights.set_night(active)


func _remember_break(id: StringName) -> void:
	_broken[id] = true


func _chunk_error(path: String, _error: Error) -> void:
	_player.action_feedback.emit("Could not stream " + path.get_file().get_basename())


func _toggle_beacon(enabled: bool) -> void:
	_gps_visible = enabled
	_update_beacon(_player.global_position)


func _update_beacon(position: Vector3) -> void:
	var next: Vector3 = _navigation.arrival_hint(position)
	var distance: float = position.distance_to(next)
	_beacon.visible = _gps_visible and next.is_finite() and distance < 170.0 and distance > 7.0
	if _beacon.visible:
		_beacon.global_position = next + Vector3.UP * 3.1
		_beacon.text = "◆  %d m" % roundi(distance)
