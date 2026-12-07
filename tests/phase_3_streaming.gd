extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")
const LAYOUT_PATH: String = "res://src/world/open_world/world_layout.tres"
const BROKEN_SECTOR_SCENE: String = "res://src/ui/world_map/world_map_hud.tscn"
const START: Vector2i = Vector2i.ZERO
const EAST_SECTOR: Vector2i = Vector2i(1, 0)
const FRAME_LIMIT: int = 1_200

var _failed: bool = false
var _world: Node3D
var _player: Antboy
var _map: WorldMapHUD
var _navigation: WorldNavigation


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = WORLD.instantiate() as Node3D
	var authored: WorldLayout = ResourceLoader.load(LAYOUT_PATH) as WorldLayout
	var fixture: WorldLayout = authored.duplicate() as WorldLayout
	var definitions: Array[ChunkDefinition] = []
	var destination: WorldLandmark = authored.landmark(&"freight")
	for source: ChunkDefinition in authored.chunks:
		var definition: ChunkDefinition = source.duplicate() as ChunkDefinition
		if definition.coordinate == WorldStreamer.world_to_chunk(destination.arrival):
			# A real PackedScene with the wrong root type exercises the install failure path.
			definition.detail_scene = BROKEN_SECTOR_SCENE
		definitions.append(definition)
	fixture.chunks = definitions
	_world.set(&"layout", fixture)
	add_child(_world)
	_player = _world.get_node("Antboy") as Antboy
	_map = _world.get_node("WorldMapHUD/Root") as WorldMapHUD
	_navigation = _world.get_node("Navigation") as WorldNavigation

	# Visits are injected into the test session so the real profile stays untouched.
	for location: WorldLandmark in fixture.landmarks:
		if String(location.id) not in _navigation.unlocked:
			_navigation.unlocked.append(String(location.id))
		if String(location.zone) not in _navigation.discovered:
			_navigation.discovered.append(String(location.zone))
	var entry_ready: bool = await _wait_for_detail(START, true)
	_check(entry_ready, "Starting sector loads")
	for _index: int in range(FRAME_LIMIT):
		if _player.is_physics_processing():
			break
		await get_tree().process_frame
	_check(_player.is_physics_processing() and WorldStreamer.entry_progress(START) >= 1.0,
		"Movement resumes after the entry sector and surrounding streets are ready")
	if entry_ready and _player.is_physics_processing():
		await get_tree().physics_frame
		_test_map_and_traffic()
		await _test_edge_hysteresis()
		await _test_failed_transfer(destination)
	_world.queue_free()
	await get_tree().process_frame
	_finish.call_deferred()


func _test_map_and_traffic() -> void:
	var traffic: Node = _world.get_node("Traffic")
	_check(traffic.get_child_count() > 10, "Free roam spawns multiple lanes of traffic")
	var aerial: Vector3 = _player.global_position + Vector3.UP * 60.0
	_navigation.set_waypoint(Vector3(384.0, 0.0, 128.0), aerial)
	_check(not _navigation.route.is_empty() and is_zero_approx(_navigation.route[0].y),
		"An airborne waypoint starts on the road layer")
	_navigation.clear_waypoint()


func _test_edge_hysteresis() -> void:
	_player.relocate_to_ground(Vector3(212.0, 0.0, 128.0))
	_check(await _wait_for_detail(EAST_SECTOR, true), "East detail loads before crossing the seam")
	var prefetched: Node3D = WorldStreamer.get_chunk(EAST_SECTOR)
	_player.relocate_to_ground(Vector3(207.0, 0.0, 128.0))
	for _index: int in range(12):
		await get_tree().process_frame
	_check(
		WorldStreamer.is_detail_loaded(EAST_SECTOR) and WorldStreamer.get_chunk(EAST_SECTOR) == prefetched,
		"Backing up across the preload line retains the existing detail scene"
	)
	_player.relocate_to_ground(Vector3(196.0, 0.0, 128.0))
	_check(await _wait_for_detail(EAST_SECTOR, false), "Moving clear of the seam restores the proxy")


func _test_failed_transfer(destination: WorldLandmark) -> void:
	_player.relocate_to_ground(Vector3(153.0, 0.38, 161.0))
	await get_tree().physics_frame
	var departure: Vector3 = _player.global_position
	var source: Node3D = WorldStreamer.get_chunk(START)
	_map.fast_travel_requested.emit(destination.id)
	_check(not _player.is_physics_processing(), "Travel suspends movement before loading")
	var simulated_failure: Vector2i = WorldStreamer.world_to_chunk(destination.arrival)
	var kept_source: bool = true
	for _index: int in range(FRAME_LIMIT):
		if _player.is_physics_processing():
			break
		kept_source = kept_source and WorldStreamer.get_chunk(START) == source
		await get_tree().process_frame
	_check(kept_source, "Departure scene stays available")
	_check(_player.is_physics_processing(), "Failed travel restores movement")
	_check(not WorldStreamer.is_detail_loaded(simulated_failure), "Unusable destination never installs")
	_check(
		_player.global_position.distance_to(departure) < 0.3 and WorldStreamer.get_chunk(START) == source,
		"Failed travel keeps Antboy and the same detail scene at the departure point"
	)


func _wait_for_detail(coordinate: Vector2i, detail: bool) -> bool:
	for _index: int in range(FRAME_LIMIT):
		if WorldStreamer.get_chunk(coordinate) != null and WorldStreamer.is_detail_loaded(coordinate) == detail:
			return true
		await get_tree().process_frame
	return false


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failed = true
		print("FAIL " + description)


func _finish() -> void:
	print("PHASE 3 STREAMING CHECKS " + ("FAILED" if _failed else "PASSED"))
	get_tree().quit(1 if _failed else 0)
