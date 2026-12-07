class_name WorldMapCanvas
extends Control

const LABEL_FONT: Font = preload("res://assets/fonts/BarlowCondensed-Bold.ttf")
const ROUTE: Color = Color(0.35, 0.9, 0.98, 1.0)
const WAYPOINT: Color = Color(1.0, 0.61, 0.28, 1.0)
const PLAYER_MARKER: Color = Color(0.57, 1.0, 0.73, 1.0)

@export var radar: bool = false

var underground: bool = false
var zoom: float = 1.0
var center: Vector2
var heading: float = 0.0
var tracker: Vector3
var selection: StringName
var _nav: WorldNavigation
var _has_tracker: bool


func configure(navigation: WorldNavigation) -> void:
	_nav = navigation
	center = _nav.layout.bounds.get_center()
	_nav.route_changed.connect(queue_redraw)
	_nav.waypoint_changed.connect(queue_redraw)
	_nav.discoveries_changed.connect(queue_redraw)
	_nav.activity_changed.connect(queue_redraw)
	resized.connect(queue_redraw)
	queue_redraw()


func update_tracker(player_at: Vector3, heading_3d: Vector3) -> void:
	var flat: Vector2 = Vector2(heading_3d.x, heading_3d.z)
	var direction: float = Vector2.UP.angle_to(flat) if flat.length_squared() > 0.05 else heading
	if _has_tracker and tracker.is_equal_approx(player_at) and is_equal_approx(heading, direction):
		return
	_has_tracker = true
	tracker = player_at
	if radar:
		center = Vector2(player_at.x, player_at.z)
		underground = player_at.y < -4.5
	heading = direction
	queue_redraw()


func recenter(position_in_world: Vector3) -> void:
	center = Vector2(position_in_world.x, position_in_world.z)
	_keep_in_bounds()
	queue_redraw()


func fit_world() -> void:
	zoom = 1.0
	center = _nav.layout.bounds.get_center()
	queue_redraw()


func pan(delta: Vector2) -> void:
	center -= delta / _scale()
	_keep_in_bounds()
	queue_redraw()


func zoom_at(factor: float, anchor: Vector2) -> void:
	var before: Vector2 = canvas_to_map(anchor)
	zoom = clampf(zoom * factor, 0.85, 7.0)
	center += before - canvas_to_map(anchor)
	_keep_in_bounds()
	queue_redraw()


func canvas_to_map(point: Vector2) -> Vector2:
	var rotation: float = heading if radar else 0.0
	return center + ((point - size * 0.5) / _scale()).rotated(rotation)


func map_to_canvas(point: Vector2) -> Vector2:
	var rotation: float = -heading if radar else 0.0
	return size * 0.5 + (point - center).rotated(rotation) * _scale()


func landmark_near(point: Vector2) -> WorldLandmark:
	var nearest: WorldLandmark
	var best: float = 400.0
	for item: WorldLandmark in _nav.layout.landmarks:
		if item.underground() == underground:
			var marker: Vector2 = map_to_canvas(Vector2(item.arrival.x, item.arrival.z))
			var gap: float = marker.distance_squared_to(point)
			if gap < best:
				best = gap
				nearest = item
	return nearest


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.071, 0.105, 0.13))
	if _nav == null:
		return
	var atlas: Texture2D = _nav.layout.colony_atlas if underground else _nav.layout.surface_atlas
	var bounds: Rect2 = _nav.layout.bounds
	var rotation: float = -heading if radar else 0.0
	var projected: float = _scale()
	draw_set_transform(size * 0.5, rotation, Vector2.ONE * projected)
	draw_texture_rect(atlas, Rect2(bounds.position - center, bounds.size), false)
	draw_set_transform(Vector2.ZERO)
	if not underground:
		_draw_shortcuts()
		_draw_activities()
	_draw_route()
	_draw_landmarks()
	_draw_actor_markers()
	_draw_tracker()
	if radar:
		var north: Vector2 = Vector2.UP.rotated(-heading)
		var point: Vector2 = size * 0.5 + north * (minf(size.x, size.y) * 0.5 - 17.0)
		draw_circle(point, 10.0, Color(0.06, 0.09, 0.11, 0.86), true, -1.0, true)
		_text("N", point + Vector2(-4.0, 5.0), 14, Color.WHITE)


func _draw_shortcuts() -> void:
	for shortcut: WorldShortcut in _nav.layout.shortcuts:
		if shortcut.id not in _nav.discovered:
			continue
		for index: int in range(1, shortcut.points.size()):
			var a: Vector3 = shortcut.points[index - 1]
			var b: Vector3 = shortcut.points[index]
			draw_dashed_line(map_to_canvas(Vector2(a.x, a.z)), map_to_canvas(Vector2(b.x, b.z)),
				Color(0.97, 0.8, 0.43, 0.88), 2.0, 4.0)


func _draw_activities() -> void:
	var in_view: Rect2 = Rect2(Vector2.ZERO, size)
	for location: Vector3 in _nav.activity_offers:
		var pin: Vector2 = map_to_canvas(Vector2(location.x, location.z))
		if in_view.has_point(pin):
			draw_circle(pin, 3.1 if radar else 4.2, Color(0.99, 0.76, 0.38), false, 1.5, true)
	var goal: Vector3 = _nav.activity_goal
	if goal.is_finite():
		var pin: Vector2 = map_to_canvas(Vector2(goal.x, goal.z))
		_diamond(pin, 6.0, Color(1.0, 0.72, 0.28))


func _draw_route() -> void:
	var points: PackedVector3Array = _nav.route
	for index: int in range(1, points.size()):
		var a: Vector3 = points[index - 1]
		var b: Vector3 = points[index]
		if (a.y < -4.5) != underground and (b.y < -4.5) != underground:
			continue
		var from: Vector2 = map_to_canvas(Vector2(a.x, a.z))
		var to: Vector2 = map_to_canvas(Vector2(b.x, b.z))
		draw_line(from, to, Color(0.23, 0.76, 0.9, 0.28), 9.5, true)
		draw_line(from, to, ROUTE, 3.0, true)
	if _nav.waypoint_active and (_nav.waypoint.y < -4.5) == underground:
		var target: Vector2 = map_to_canvas(Vector2(_nav.waypoint.x, _nav.waypoint.z))
		var frame: Rect2 = _inset_frame(15.0)
		if radar and not frame.has_point(target):
			var bearing: Vector2 = (target - frame.get_center()).normalized()
			var radius: Vector2 = frame.size * 0.5
			var reach: float = minf(radius.x / maxf(0.001, absf(bearing.x)), radius.y / maxf(0.001, absf(bearing.y)))
			target = frame.get_center() + bearing * reach
		_diamond(target, 7.0, WAYPOINT)


func _draw_landmarks() -> void:
	for item: WorldLandmark in _nav.layout.landmarks:
		if item.underground() != underground:
			continue
		var marker: Vector2 = map_to_canvas(Vector2(item.arrival.x, item.arrival.z))
		var active: bool = _nav.can_travel(item.id)
		var shade: Color = item.accent if active else Color(0.61, 0.64, 0.61)
		if Rect2(Vector2.ZERO, size).grow(18.0).has_point(marker):
			draw_circle(marker, 8.5, Color(0.09, 0.15, 0.18, 0.91), true, -1.0, true)
			draw_arc(marker, 7.5, 0.0, TAU, 18, shade, 2.0, true)
			if active:
				draw_circle(marker, 2.6, shade, true, -1.0, true)
			if selection == item.id and not radar:
				draw_arc(marker, 12.5, 0.0, TAU, 22, WAYPOINT, 2.0, true)
		if not radar:
			var anchor: Vector2 = map_to_canvas(item.label_position)
			_text(item.zone_title, anchor, 23 if underground else 21, item.accent)
			if zoom >= 1.7:
				_text(item.title, marker + Vector2(11.0, 8.0), 16, shade)


func _draw_actor_markers() -> void:
	var player_point: Vector2 = Vector2.INF
	if _has_tracker and (tracker.y < -4.5) == underground:
		player_point = map_to_canvas(Vector2(tracker.x, tracker.z))
	for entry: Node in get_tree().get_nodes_in_group(&"world_map_markers"):
		var marker: WorldMapMarker = entry as WorldMapMarker
		if marker == null:
			continue
		var position_3d: Vector3 = marker.global_position
		if (position_3d.y < -4.5) != underground:
			continue
		var point: Vector2 = map_to_canvas(Vector2(position_3d.x, position_3d.z))
		if not Rect2(Vector2.ZERO, size).grow(12.0).has_point(point):
			continue
		match marker.kind:
			WorldMapMarker.Kind.MISSION:
				_diamond(point, 6.0, Color(1.0, 0.85, 0.45))
			WorldMapMarker.Kind.ENEMY:
				draw_circle(point, 4.6, Color(0.99, 0.31, 0.26), true, -1.0, true)
			WorldMapMarker.Kind.TANK:
				draw_rect(Rect2(point - Vector2(6.0, 4.0), Vector2(12.0, 8.0)), Color(0.98, 0.42, 0.28))
				draw_line(point, point + Vector2(0, -8), Color.WHITE, 2.0, true)
			WorldMapMarker.Kind.HELICOPTER:
				draw_line(point - Vector2(7, 0), point + Vector2(7, 0), Color(0.96, 0.45, 0.32), 2.6, true)
				draw_line(point - Vector2(0, 6), point + Vector2(0, 6), Color(0.96, 0.45, 0.32), 2.6, true)
				draw_circle(point, 2.6, Color.WHITE, true, -1.0, true)
			WorldMapMarker.Kind.POLICE:
				draw_rect(Rect2(point - Vector2.ONE * 4.0, Vector2.ONE * 8.0), Color(0.35, 0.67, 1.0))
		if not radar and zoom >= 2.2 and not marker.marker_name.is_empty() and point.distance_squared_to(player_point) > 3800.0:
			_text(marker.marker_name, point + Vector2(9, -6), 14, Color.WHITE)


func _draw_tracker() -> void:
	if not _has_tracker or (tracker.y < -4.5) != underground:
		return
	var point: Vector2 = map_to_canvas(Vector2(tracker.x, tracker.z))
	var direction: float = 0.0 if radar else heading
	if not radar:
		var frame: Rect2 = _inset_frame(21.0)
		if not frame.has_point(point):
			var outward: Vector2 = point - frame.get_center()
			var radius: Vector2 = frame.size * 0.5
			var edge: float = minf(radius.x / maxf(0.001, absf(outward.x)), radius.y / maxf(0.001, absf(outward.y)))
			point = frame.get_center() + outward * edge
			direction = Vector2.UP.angle_to(outward)
	draw_circle(point, 9.0 if radar else 13.0, Color(0.05, 0.10, 0.12, 0.97), true, -1.0, true)
	if not radar:
		draw_arc(point, 12.0, 0.0, TAU, 24, PLAYER_MARKER, 2.0, true)
	var arrow: PackedVector2Array = PackedVector2Array()
	for corner: Vector2 in [Vector2(0, -8), Vector2(5, 5), Vector2(0, 2), Vector2(-5, 5)]:
		arrow.append(point + corner.rotated(direction))
	draw_colored_polygon(arrow, PLAYER_MARKER)
	if not radar:
		var label_x: float = -39.0 if point.x > size.x - 64.0 else 17.0
		_text("You", point + Vector2(label_x, 6.0), 18, PLAYER_MARKER)


func _inset_frame(padding: float) -> Rect2:
	var inset: float = clampf(minf(size.x, size.y) * 0.5 - 0.5, 0.0, padding)
	return Rect2(Vector2.ZERO, size).grow(-inset)


func _diamond(point: Vector2, radius: float, shade: Color) -> void:
	var corners: PackedVector2Array = PackedVector2Array([
		point + Vector2(0.0, -radius), point + Vector2(radius, 0.0),
		point + Vector2(0.0, radius), point + Vector2(-radius, 0.0),
	])
	draw_colored_polygon(corners, shade)
	draw_circle(point, radius * 0.28, Color(0.14, 0.18, 0.21), true, -1.0, true)


func _text(content: String, position_px: Vector2, font_size: int, tint: Color) -> void:
	draw_string_outline(LABEL_FONT, position_px, content, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0.055, 0.09, 0.11, 0.85))
	draw_string(LABEL_FONT, position_px, content, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)


func _scale() -> float:
	if radar:
		return maxf(0.1, minf(size.x, size.y) / 233.0)
	if _nav == null:
		return 1.0
	var bounds: Vector2 = _nav.layout.bounds.size
	return maxf(0.01, minf(size.x / bounds.x, size.y / bounds.y) * 0.92 * zoom)


func _keep_in_bounds() -> void:
	var bounds: Rect2 = _nav.layout.bounds
	center = center.clamp(bounds.position, bounds.end)
