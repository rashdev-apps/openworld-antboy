class_name WorldMapHUD
extends Control

signal visibility_toggled(open: bool)
signal fast_travel_requested(id: StringName)
signal weather_requested
signal time_requested
signal beacon_toggled(enabled: bool)

const MOUSE_POINTER: int = -1
const DRAG_THRESHOLD: float = 10.0

@onready var _safe: Control = $Safe
@onready var _radar_card: Control = %RadarCard
@onready var _radar: WorldMapCanvas = %Radar
@onready var _clock_label: Label = %Clock
@onready var _full: Control = %Full
@onready var _map: WorldMapCanvas = %Map
@onready var _layer: Button = %Layer
@onready var _travel: Button = %Travel
@onready var _route: Label = %Route
@onready var _destination: Label = %Destination
@onready var _discovery: Label = %Discovery
@onready var _weather: Button = %Weather
@onready var _beacon: Button = %Beacon
var _loading: bool

var map_open: bool:
	get:
		return _full.visible

var _nav: WorldNavigation
var _player: Antboy
var _points: Dictionary[int, Vector2] = {}
var _buttons: Dictionary[Button, StringName] = {}
var _press_origin: Vector2
var _panned: bool = false
var _refresh: float = 0.0
var _selected: StringName
var _show_beacon: bool = true
var _interaction_blocked: bool = false


func set_interaction_blocked(blocked: bool) -> void:
	_interaction_blocked = blocked
	_update_radar_visibility()


func _ready() -> void:
	_buttons = {
		%Close: &"close", _layer: &"layer", _travel: &"travel", %Center: &"center", %Clear: &"clear",
		%ZoomIn: &"zoom_in", %ZoomOut: &"zoom_out", _weather: &"weather", %Time: &"time", _beacon: &"beacon",
	}
	var radar_key: Label = %RadarKey
	radar_key.text = "Tap to open map" if OS.has_feature("mobile") else "Open map  ·  M"
	get_viewport().size_changed.connect(_update_safe_area)
	GameManager.state_changed.connect(_game_state_changed)
	_update_safe_area()


func bind(navigation: WorldNavigation, player: Antboy) -> void:
	_nav = navigation
	_player = player
	_radar.configure(navigation)
	_map.configure(navigation)
	_nav.route_changed.connect(_update_sidebar)
	_nav.waypoint_changed.connect(_update_sidebar)
	_nav.discoveries_changed.connect(_update_sidebar)
	_update_sidebar()


func set_loading(message: String) -> void:
	_loading = not message.is_empty()
	_update_radar_visibility()


func set_climate(hour: String, weather_name: String) -> void:
	_clock_label.text = "%s  ·  %s" % [hour, weather_name]
	_weather.text = weather_name


func open_map() -> void:
	if map_open or _interaction_blocked or _loading or _nav == null or get_tree().paused:
		return
	_points.clear()
	_panned = false
	_full.show()
	_update_radar_visibility()
	_focus_player()
	_update_sidebar()
	visibility_toggled.emit(true)


func close_map() -> void:
	if not map_open:
		return
	_full.hide()
	_update_radar_visibility()
	_points.clear()
	visibility_toggled.emit(false)


func _game_state_changed(_previous: GameManager.State, _current: GameManager.State) -> void:
	_update_radar_visibility()


func _update_radar_visibility() -> void:
	var muted: bool = _loading or _interaction_blocked or GameManager.state == GameManager.State.PAUSED
	_radar_card.visible = not map_open and not muted
	set_process(_radar_card.visible or map_open)


func _process(delta: float) -> void:
	if not is_instance_valid(_player):
		return
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.066 if map_open else 0.085
		var canvas: WorldMapCanvas = _map if map_open else _radar
		canvas.update_tracker(_player.global_position, _player.facing)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_points.clear()
		_panned = true


func _input(event: InputEvent) -> void:
	if _nav == null or _loading or _interaction_blocked or (get_tree().paused and not map_open):
		return
	if event.is_action_pressed(&"world_map"):
		if map_open:
			close_map()
		else:
			open_map()
		get_viewport().set_input_as_handled()
		return
	if map_open and event.is_action_pressed(&"ui_cancel"):
		close_map()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if _handle_touch(touch):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and map_open:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		_move_pointer(drag.index, drag.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var mouse: InputEventMouseButton = event as InputEventMouseButton
		if _handle_mouse(mouse):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and map_open and event.device != InputEvent.DEVICE_ID_EMULATION:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		_move_pointer(MOUSE_POINTER, motion.position)
		get_viewport().set_input_as_handled()


func _handle_touch(event: InputEventScreenTouch) -> bool:
	if not map_open:
		if event.pressed and not event.canceled and _radar_card.get_global_rect().has_point(event.position):
			open_map()
			return true
		return false
	if event.canceled:
		_panned = true
		_end_pointer(event.index, event.position)
	elif event.pressed:
		_begin_pointer(event.index, event.position)
	else:
		_end_pointer(event.index, event.position)
	return true


func _handle_mouse(event: InputEventMouseButton) -> bool:
	if not map_open:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _radar_card.get_global_rect().has_point(event.position):
			open_map()
			return true
		return false
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if _map.get_global_rect().has_point(event.position):
			_map.zoom_at(1.17 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.855, _local(event.position))
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin_pointer(MOUSE_POINTER, event.position)
		else:
			_end_pointer(MOUSE_POINTER, event.position)
	return true


func _begin_pointer(pointer: int, point: Vector2) -> void:
	if _points.is_empty():
		for button: Button in _buttons:
			if button.is_visible_in_tree() and button.get_global_rect().has_point(point):
				if not button.disabled:
					_activate(_buttons[button])
				return
	if not _map.get_global_rect().has_point(point) or _points.size() >= 2:
		return
	if _points.is_empty():
		_press_origin = point
		_panned = false
	else:
		_panned = true
	_points[pointer] = point


func _move_pointer(pointer: int, point: Vector2) -> void:
	if not _points.has(pointer):
		return
	var previous: Vector2 = _points[pointer]
	_points[pointer] = point
	if _points.size() == 2:
		_pinch(pointer, previous, point)
	elif _panned or _press_origin.distance_squared_to(point) >= DRAG_THRESHOLD * DRAG_THRESHOLD:
		_panned = true
		_map.pan(_local(point) - _local(previous))


func _pinch(pointer: int, previous: Vector2, point: Vector2) -> void:
	var keys: Array[int] = _points.keys()
	var other_pointer: int = keys[1] if keys[0] == pointer else keys[0]
	var other: Vector2 = _local(_points[other_pointer])
	var old_local: Vector2 = _local(previous)
	var new_local: Vector2 = _local(point)
	var before: float = maxf(2.0, other.distance_to(old_local))
	var after: float = maxf(2.0, other.distance_to(new_local))
	_map.pan((new_local - old_local) * 0.5)
	_map.zoom_at(after / before, (new_local + other) * 0.5)


func _end_pointer(pointer: int, point: Vector2) -> void:
	if not _points.erase(pointer):
		return
	var was_tap: bool = not _panned and _press_origin.distance_squared_to(point) < DRAG_THRESHOLD * DRAG_THRESHOLD
	if _points.is_empty() and was_tap and _map.get_global_rect().has_point(point):
		_place_marker(_local(point))


func _place_marker(point: Vector2) -> void:
	var item: WorldLandmark = _map.landmark_near(point)
	var target: Vector3
	var selection: StringName = &""
	if item != null:
		selection = item.id
		target = item.arrival
	else:
		var position_in_world: Vector2 = _map.canvas_to_map(point)
		if not _nav.layout.bounds.has_point(position_in_world):
			return
		target = Vector3(position_in_world.x, -10.0 if _map.underground else 0.0, position_in_world.y)
		if _map.underground:
			var nearest: Vector3 = _nav.closest_road(target)
			if not nearest.is_finite() or nearest.distance_squared_to(target) > 28.0 * 28.0:
				_discovery.text = "Choose a point along the tunnel."
				return
			target = nearest
	_selected = selection
	_map.selection = _selected
	_nav.set_waypoint(target, _player.global_position)


func _activate(action: StringName) -> void:
	match action:
		&"close":
			close_map()
		&"layer":
			_map.underground = not _map.underground
			_selected = &""
			_map.selection = _selected
			_reframe_layer()
		&"center":
			_focus_player()
		&"clear":
			_selected = &""
			_map.selection = _selected
			_nav.clear_waypoint()
		&"travel":
			var destination: StringName = _selected
			close_map()
			fast_travel_requested.emit(destination)
		&"zoom_in":
			_map.zoom_at(1.25, _map.size * 0.5)
		&"zoom_out":
			_map.zoom_at(0.8, _map.size * 0.5)
		&"weather":
			weather_requested.emit()
		&"time":
			time_requested.emit()
		&"beacon":
			_show_beacon = not _show_beacon
			_beacon.text = "Beacon on" if _show_beacon else "Beacon off"
			beacon_toggled.emit(_show_beacon)
	_update_sidebar()


func _focus_player() -> void:
	var below: bool = _player.global_position.y < -4.5
	if _map.underground != below:
		_selected = &""
		_map.selection = &""
	_map.underground = below
	_layer.text = "Tunnels" if below else "Surface"
	_map.zoom = 2.6 if below else 2.2
	_map.recenter(_player.global_position)
	_map.update_tracker(_player.global_position, _player.facing)


func _reframe_layer() -> void:
	_layer.text = "Tunnels" if _map.underground else "Surface"
	_map.fit_world()
	if _map.underground:
		var nest: WorldLandmark = _nav.layout.landmark(&"nest")
		_map.zoom = 2.6
		_map.recenter(nest.arrival if nest != null else _player.global_position)


func _update_sidebar() -> void:
	if _nav == null:
		return
	if not _nav.waypoint_active:
		_selected = &""
		_map.selection = &""
	var item: WorldLandmark = _nav.layout.landmark(_selected)
	_destination.text = item.title if item != null else ("Custom waypoint" if _nav.waypoint_active else "Place a waypoint")
	if _nav.route_length > 0.0:
		_route.text = "ROUTE  %.1f km" % (_nav.route_length / 1000.0) if _nav.route_length >= 1000.0 else "ROUTE  %d m" % int(roundf(_nav.route_length))
	elif _nav.waypoint_active:
		_route.text = "Route unavailable"
	else:
		_route.text = "Tap the map to set a route."
	var available: bool = _nav.can_travel(_selected)
	_travel.disabled = not available
	if item == null:
		_discovery.text = "%d of %d travel points unlocked" % [_nav.unlocked.size(), _nav.layout.landmarks.size()]
	else:
		_discovery.text = "Travel point unlocked" if available else "Visit this location to unlock fast travel."


func _local(point: Vector2) -> Vector2:
	return _map.get_global_transform_with_canvas().affine_inverse() * point


func _update_safe_area() -> void:
	if not OS.has_feature("mobile"):
		return
	var area: Rect2i = DisplayServer.get_display_safe_area()
	var window: Rect2i = Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	var overlap: Rect2i = area.intersection(window)
	if not overlap.has_area() or not window.has_area():
		return
	var scale_ratio: Vector2 = size / Vector2(window.size)
	var top_left: Vector2 = Vector2(overlap.position - window.position) * scale_ratio
	var bottom_right: Vector2 = Vector2(overlap.end - window.end) * scale_ratio
	_safe.offset_left = top_left.x
	_safe.offset_top = top_left.y
	_safe.offset_right = bottom_right.x
	_safe.offset_bottom = bottom_right.y
