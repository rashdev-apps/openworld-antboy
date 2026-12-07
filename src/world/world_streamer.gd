extends Node

signal chunk_attached(coordinate: Vector2i, detail: bool)
signal chunk_detached(coordinate: Vector2i)
signal chunk_load_failed(path: String, error: Error)

const CHUNK_SIZE: float = 256.0
const MAX_IN_FLIGHT: int = 2
const INSTALL_LIMIT: int = 1
const EDGE_HYSTERESIS: float = 8.0
const GODOT_44_LOAD_SETTLE_USEC: int = 2_000

class LiveChunk:
	var scene_path: String
	var node: Node3D

var _container: Node3D
var _chunks: Dictionary[Vector2i, ChunkDefinition] = {}
var _wanted: Dictionary[Vector2i, String] = {}
var _live: Dictionary[Vector2i, LiveChunk] = {}
var _in_flight: Dictionary[String, int] = {}
var _ready_scenes: Dictionary[String, PackedScene] = {}
var _failed: Dictionary[String, bool] = {}
var _priority: Array[Vector2i] = []
var _focus: Vector2i
var _detail_radius: int = 0
var _proxy_radius: int = 0
var _has_focus: bool = false
var _edge_margin: float = 0.0
var _edge_flags: int = 0
var _retain_detail: bool = false
var _retained_coordinate: Vector2i
var _load_settle_usec: int = 0
var _next_install_usec: int


func _ready() -> void:
	var version: Dictionary = Engine.get_version_info()
	# Godot 4.4 reports completion before the background task releases its load token.
	if version.get("major") == 4 and version.get("minor") == 4:
		_load_settle_usec = GODOT_44_LOAD_SETTLE_USEC


static func world_to_chunk(world_position: Vector3) -> Vector2i:
	return Vector2i(floori(world_position.x / CHUNK_SIZE), floori(world_position.z / CHUNK_SIZE))


func bind_world(
	container: Node3D, chunks: Array[ChunkDefinition], detail_radius: int = 1, proxy_radius: int = 2,
	edge_margin: float = 0.0
) -> void:
	clear_world()
	_container = container
	_detail_radius = maxi(0, detail_radius)
	_proxy_radius = maxi(_detail_radius, proxy_radius)
	_edge_margin = clampf(edge_margin, 0.0, CHUNK_SIZE * 0.5 - 1.0)
	for definition: ChunkDefinition in chunks:
		if definition != null and not definition.detail_scene.is_empty():
			_chunks[definition.coordinate] = definition


func set_focus(world_position: Vector3, retain_detail_at: Vector3 = Vector3.INF) -> void:
	if not is_instance_valid(_container) or not world_position.is_finite():
		return
	var coordinate: Vector2i = world_to_chunk(world_position)
	var flags: int = _near_edges(world_position, coordinate)
	var retained: Vector2i = coordinate
	var keep_detail: bool = false
	if retain_detail_at.is_finite():
		retained = world_to_chunk(retain_detail_at)
		keep_detail = is_detail_loaded(retained)
	if (
		_has_focus and _focus == coordinate and _edge_flags == flags
		and _retain_detail == keep_detail and (not keep_detail or _retained_coordinate == retained)
	):
		return
	_has_focus = true
	_focus = coordinate
	_edge_flags = flags
	_retain_detail = keep_detail
	_retained_coordinate = retained
	_refresh_wanted()


func is_detail_loaded(coordinate: Vector2i) -> bool:
	return _chunks.has(coordinate) and _uses_path(coordinate, _chunks[coordinate].detail_scene)


func entry_progress(coordinate: Vector2i) -> float:
	if not is_detail_loaded(coordinate):
		return 0.0
	var total: int = 0
	var ready: int = 0
	for key: Vector2i in _wanted:
		var offset: Vector2i = key - coordinate
		if absi(offset.x) + absi(offset.y) > 1:
			continue
		total += 1
		if _uses_path(key, _wanted[key]) or _failed.has(_wanted[key]):
			ready += 1
	return float(ready) / maxi(1, total)


func has_detail_failed(coordinate: Vector2i) -> bool:
	return not _chunks.has(coordinate) or _failed.has(_chunks[coordinate].detail_scene)


func get_chunk(coordinate: Vector2i) -> Node3D:
	return _live[coordinate].node if _live.has(coordinate) else null


func clear_world() -> void:
	for key: Vector2i in _live.keys():
		_detach(key)
	_container = null
	_next_install_usec = 0
	_has_focus = false
	_edge_flags = 0
	_retain_detail = false
	_chunks.clear()
	_wanted.clear()
	_priority.clear()
	_ready_scenes.clear()
	_failed.clear()


func _process(_delta: float) -> void:
	if _has_focus and not is_instance_valid(_container):
		clear_world()
	_poll_requests()
	if _has_focus:
		if Time.get_ticks_usec() >= _next_install_usec:
			_install_ready()
		_start_requests()


func _refresh_wanted() -> void:
	_wanted.clear()
	_priority.clear()
	for x: int in range(_focus.x - _proxy_radius, _focus.x + _proxy_radius + 1):
		for z: int in range(_focus.y - _proxy_radius, _focus.y + _proxy_radius + 1):
			var coordinate: Vector2i = Vector2i(x, z)
			if not _chunks.has(coordinate):
				continue
			var definition: ChunkDefinition = _chunks[coordinate]
			if _wants_detail(coordinate):
				_wanted[coordinate] = definition.detail_scene
			elif not definition.proxy_scene.is_empty():
				_wanted[coordinate] = definition.proxy_scene
	if _retain_detail:
		_wanted[_retained_coordinate] = _chunks[_retained_coordinate].detail_scene
	_priority.assign(_wanted.keys())
	_priority.sort_custom(_higher_priority)
	for coordinate: Vector2i in _live.keys():
		if not _wanted.has(coordinate):
			_detach(coordinate)
	var wanted_paths: Array[String] = _wanted.values()
	for path: String in _ready_scenes.keys():
		if path not in wanted_paths:
			_erase_ready(path)
	for path: String in _failed.keys():
		if path not in wanted_paths:
			_erase_failure(path)


func _higher_priority(first: Vector2i, second: Vector2i) -> bool:
	if _wants_detail(first) != _wants_detail(second):
		return _wants_detail(first)
	var first_distance: int = _grid_distance(first)
	var second_distance: int = _grid_distance(second)
	if first_distance != second_distance:
		return first_distance < second_distance
	if first.x != second.x:
		return first.x < second.x
	return first.y < second.y


func _grid_distance(coordinate: Vector2i) -> int:
	var offset: Vector2i = coordinate - _focus
	return maxi(absi(offset.x), absi(offset.y))


func _near_edges(world_position: Vector3, coordinate: Vector2i) -> int:
	if _edge_margin == 0.0:
		return 0
	var local_x: float = world_position.x - coordinate.x * CHUNK_SIZE
	var local_z: float = world_position.z - coordinate.y * CHUNK_SIZE
	var previous: int = _edge_flags if _has_focus and coordinate == _focus else 0
	var release_margin: float = minf(_edge_margin + EDGE_HYSTERESIS, CHUNK_SIZE * 0.5)
	var flags: int = 0
	if local_x < (_edge_margin if (previous & 1) == 0 else release_margin):
		flags |= 1
	elif CHUNK_SIZE - local_x < (_edge_margin if (previous & 2) == 0 else release_margin):
		flags |= 2
	if local_z < (_edge_margin if (previous & 4) == 0 else release_margin):
		flags |= 4
	elif CHUNK_SIZE - local_z < (_edge_margin if (previous & 8) == 0 else release_margin):
		flags |= 8
	return flags


func _wants_detail(coordinate: Vector2i) -> bool:
	if _retain_detail and coordinate == _retained_coordinate:
		return true
	var offset: Vector2i = coordinate - _focus
	var west: int = 1 if (_edge_flags & 1) != 0 else 0
	var east: int = 1 if (_edge_flags & 2) != 0 else 0
	var north: int = 1 if (_edge_flags & 4) != 0 else 0
	var south: int = 1 if (_edge_flags & 8) != 0 else 0
	return (
		offset.x >= -_detail_radius - west and offset.x <= _detail_radius + east
		and offset.y >= -_detail_radius - north and offset.y <= _detail_radius + south
	)


func _poll_requests() -> void:
	var now: int = Time.get_ticks_usec()
	for path: String in _in_flight.keys():
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		if _load_settle_usec > 0 and status == ResourceLoader.THREAD_LOAD_LOADED:
			var collect_at: int = _in_flight[path]
			if collect_at == 0:
				_in_flight[path] = now + _load_settle_usec
				continue
			if now < collect_at:
				continue
		@warning_ignore("return_value_discarded")
		_in_flight.erase(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var scene: PackedScene = ResourceLoader.load_threaded_get(path) as PackedScene
			if path in _wanted.values():
				if scene != null:
					_ready_scenes[path] = scene
				else:
					_fail(path, ERR_INVALID_DATA)
		else:
			if status == ResourceLoader.THREAD_LOAD_FAILED:
				# Consume the terminal request so the engine releases its loader token.
				var _discarded: Resource = ResourceLoader.load_threaded_get(path)
			if path in _wanted.values():
				_fail(path, ERR_CANT_OPEN)


func _install_ready() -> void:
	var installed: int = 0
	for coordinate: Vector2i in _priority:
		var path: String = _wanted[coordinate]
		if _uses_path(coordinate, path) or not _ready_scenes.has(path):
			continue
		var instance: Node = _ready_scenes[path].instantiate()
		var root: Node3D = instance as Node3D
		if root == null:
			instance.free()
			_erase_ready(path)
			_fail(path, ERR_INVALID_DATA)
			continue
		_detach(coordinate)
		var live: LiveChunk = LiveChunk.new()
		live.scene_path = path
		live.node = root
		_live[coordinate] = live
		var origin: Vector3 = Vector3(coordinate.x * CHUNK_SIZE, 0.0, coordinate.y * CHUNK_SIZE)
		var placement: Transform3D = Transform3D(Basis.IDENTITY, origin)
		root.transform = _container.global_transform.affine_inverse() * placement * root.transform
		_container.add_child(root)
		root.reset_physics_interpolation()
		chunk_attached.emit(coordinate, path == _chunks[coordinate].detail_scene)
		if OS.has_feature("mobile") and GameManager.quality == GameManager.Quality.LOW:
			_next_install_usec = Time.get_ticks_usec() + 22_000
		installed += 1
		if installed >= INSTALL_LIMIT:
			return


func _start_requests() -> void:
	for coordinate: Vector2i in _priority:
		if _in_flight.size() >= MAX_IN_FLIGHT:
			return
		var path: String = _wanted[coordinate]
		if _uses_path(coordinate, path) or _ready_scenes.has(path) or _failed.has(path) or _in_flight.has(path):
			continue
		var result: Error = ResourceLoader.load_threaded_request(path, "PackedScene")
		if result == OK:
			_in_flight[path] = 0
		else:
			_fail(path, result)


func _uses_path(coordinate: Vector2i, path: String) -> bool:
	return _live.has(coordinate) and _live[coordinate].scene_path == path


func _detach(coordinate: Vector2i) -> void:
	if not _live.has(coordinate):
		return
	var node: Node3D = _live[coordinate].node
	@warning_ignore("return_value_discarded")
	_live.erase(coordinate)
	if (
		is_instance_valid(node) and not node.is_queued_for_deletion()
		and is_instance_valid(_container) and _container.is_inside_tree()
		and not _container.is_queued_for_deletion()
	):
		_container.remove_child(node)
		node.queue_free()
	chunk_detached.emit(coordinate)


func _fail(path: String, error: Error) -> void:
	_failed[path] = true
	chunk_load_failed.emit(path, error)


func _erase_ready(path: String) -> void:
	@warning_ignore("return_value_discarded")
	_ready_scenes.erase(path)


func _erase_failure(path: String) -> void:
	@warning_ignore("return_value_discarded")
	_failed.erase(path)


func _exit_tree() -> void:
	# Finish loader tokens only on engine shutdown. Scene changes drain them in _process.
	for path: String in _in_flight:
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var _retired: Resource = ResourceLoader.load_threaded_get(path)
	_in_flight.clear()
