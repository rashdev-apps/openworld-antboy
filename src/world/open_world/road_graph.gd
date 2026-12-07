class_name WorldRoadGraph
extends RefCounted

class RoadProjection:
	var first: int = -1
	var second: int = -1
	var position: Vector3

var _graph: AStar3D = AStar3D.new()
var _points: PackedVector3Array
var _edges: PackedInt32Array


func build(points: PackedVector3Array, edges: PackedInt32Array) -> void:
	_graph.clear()
	_points = points
	_edges = PackedInt32Array()
	for index: int in points.size():
		_graph.add_point(index, points[index])
	for index: int in range(0, edges.size() - 1, 2):
		var first: int = edges[index]
		var second: int = edges[index + 1]
		if first != second and _graph.has_point(first) and _graph.has_point(second):
			_graph.connect_points(first, second)
			_edges.append(first)
			_edges.append(second)


func route(start: Vector3, end: Vector3) -> PackedVector3Array:
	var points: PackedVector3Array = PackedVector3Array()
	var from: RoadProjection = _project(start)
	var to: RoadProjection = _project(end)
	if from.first < 0 or to.first < 0:
		return points
	var start_index: int = _points.size()
	var end_index: int = start_index + 1
	_insert_projection(start_index, from)
	_insert_projection(end_index, to)
	if from.first == to.first and from.second == to.second:
		_graph.connect_points(start_index, end_index)
	var result: PackedVector3Array = _graph.get_point_path(start_index, end_index)
	_graph.remove_point(start_index)
	_graph.remove_point(end_index)
	if result.is_empty():
		return result
	points.append(start)
	for point: Vector3 in result:
		if points[points.size() - 1].distance_squared_to(point) > 0.0025:
			points.append(point)
	if points[points.size() - 1].distance_squared_to(end) > 0.0025:
		points.append(end)
	return points


func closest_road(position: Vector3) -> Vector3:
	var projection: RoadProjection = _project(position)
	return projection.position if projection.first >= 0 else Vector3.INF


func add_shortcut(path: PackedVector3Array) -> void:
	if path.size() < 2:
		return
	var from: RoadProjection = _project(path[0])
	var to: RoadProjection = _project(path[path.size() - 1])
	if from.first < 0 or to.first < 0:
		return
	var prior: int = _add_point(from.position)
	_insert_projection(prior, from)
	for point: Vector3 in path:
		var next: int = _add_point(point)
		_graph.connect_points(prior, next)
		_edges.append_array(PackedInt32Array([prior, next]))
		prior = next
	var final: int = _add_point(to.position)
	_insert_projection(final, to)
	_graph.connect_points(prior, final)
	_edges.append_array(PackedInt32Array([prior, final]))


func _add_point(point: Vector3) -> int:
	var id: int = _points.size()
	_points.append(point)
	_graph.add_point(id, point)
	return id


func _project(position: Vector3) -> RoadProjection:
	var best: RoadProjection = RoadProjection.new()
	var distance_squared: float = INF
	for index: int in range(0, _edges.size(), 2):
		var first: int = _edges[index]
		var second: int = _edges[index + 1]
		var from: Vector3 = _points[first]
		var to: Vector3 = _points[second]
		# The colony uses the same X/Z grid. Keep route anchors on the player's current level.
		var below: bool = position.y < -4.5
		if below and minf(from.y, to.y) >= -4.5:
			continue
		if not below and maxf(from.y, to.y) < -4.5:
			continue
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(position, from, to)
		var distance: float = closest.distance_squared_to(position)
		if distance < distance_squared:
			distance_squared = distance
			best.first = first
			best.second = second
			best.position = closest
	return best


func _insert_projection(id: int, projection: RoadProjection) -> void:
	_graph.add_point(id, projection.position)
	_graph.connect_points(id, projection.first)
	_graph.connect_points(id, projection.second)
