class_name WorldNavigation
extends Node

signal route_changed
signal waypoint_changed
signal discoveries_changed
signal activity_changed

const REROUTE_METERS: float = 12.0
const FAST_TRAVEL_RADIUS: float = 23.0

var layout: WorldLayout
var waypoint: Vector3
var waypoint_active: bool = false
var route: PackedVector3Array = PackedVector3Array()
var route_length: float = 0.0
var unlocked: Array[String] = []
var discovered: Array[String] = []
var activity_offers: PackedVector3Array = PackedVector3Array()
var activity_goal: Vector3 = Vector3.INF

var _graph: WorldRoadGraph = WorldRoadGraph.new()
var _last_start: Vector3 = Vector3.INF
var _profile_dirty: bool = false
var _save_delay: float = 0.0


func configure(world_layout: WorldLayout) -> void:
	layout = world_layout
	_graph.build(layout.road_points, layout.road_edges)
	var profile: PlayerProfile = SaveManager.get_profile()
	discovered = profile.discovered_zones
	unlocked = profile.unlocked_travel_points
	for shortcut: WorldShortcut in layout.shortcuts:
		if shortcut.id in discovered:
			_graph.add_shortcut(shortcut.points)


func set_waypoint(target: Vector3, origin: Vector3) -> void:
	if not target.is_finite():
		return
	var map_position: Vector2 = Vector2(target.x, target.z)
	if not layout.bounds.has_point(map_position):
		return
	waypoint = target
	waypoint_active = true
	_update_route(origin)
	waypoint_changed.emit()


func clear_waypoint() -> void:
	waypoint_active = false
	route = PackedVector3Array()
	route_length = 0.0
	_last_start = Vector3.INF
	waypoint_changed.emit()
	route_changed.emit()


func tick(player_position: Vector3, zone: StringName, delta: float) -> void:
	if waypoint_active and (
		_last_start.distance_squared_to(player_position) >= REROUTE_METERS * REROUTE_METERS
		or (_last_start.y < -4.5) != (player_position.y < -4.5)
	):
		_update_route(player_position)

	var changed: bool = false
	if not zone.is_empty() and String(zone) not in discovered:
		discovered.append(String(zone))
		changed = true
	if absf(player_position.y) < 7.0:
		for shortcut: WorldShortcut in layout.shortcuts:
			if player_position.distance_squared_to(shortcut.discovery_point) <= 45.0 and shortcut.id not in discovered:
				discovered.append(shortcut.id)
				_graph.add_shortcut(shortcut.points)
				if waypoint_active:
					_update_route(player_position)
				changed = true
	for point: WorldLandmark in layout.landmarks:
		if point.underground() == (player_position.y < -4.5) and point.arrival.distance_squared_to(player_position) <= FAST_TRAVEL_RADIUS * FAST_TRAVEL_RADIUS:
			if String(point.id) not in unlocked:
				unlocked.append(String(point.id))
				changed = true
	if changed:
		_profile_dirty = true
		discoveries_changed.emit()
	_save_delay = maxf(0.0, _save_delay - delta)
	if _profile_dirty and _save_delay == 0.0:
		save_discoveries()


func can_travel(marker_id: StringName) -> bool:
	return not marker_id.is_empty() and String(marker_id) in unlocked and layout.landmark(marker_id) != null


func closest_road(position: Vector3) -> Vector3:
	return _graph.closest_road(position)


func arrival_hint(position: Vector3) -> Vector3:
	for index: int in range(1, route.size()):
		var point: Vector3 = route[index]
		if point.distance_squared_to(position) > 18.0 * 18.0:
			return point
	if waypoint_active:
		return waypoint
	return Vector3.INF


func save_discoveries() -> void:
	if not _profile_dirty:
		return
	var profile: PlayerProfile = SaveManager.get_profile()
	for id: String in discovered:
		if id not in profile.discovered_zones:
			profile.discovered_zones.append(id)
	for id: String in unlocked:
		if id not in profile.unlocked_travel_points:
			profile.unlocked_travel_points.append(id)
	_profile_dirty = SaveManager.commit_profile(profile) != OK
	_save_delay = 4.0 if _profile_dirty else 0.65


func _update_route(origin: Vector3) -> void:
	_last_start = origin
	var route_origin: Vector3 = origin
	if origin.y >= -4.5:
		route_origin.y = 0.0
	route = _graph.route(route_origin, waypoint)
	route_length = 0.0
	for index: int in range(1, route.size()):
		route_length += route[index - 1].distance_to(route[index])
	route_changed.emit()
