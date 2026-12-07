extends CanvasLayer

signal scene_failed(path: String, error: Error)

const POINTS: PackedVector2Array = [
	Vector2(0.14, 0.71), Vector2(0.26, 0.52), Vector2(0.38, 0.63), Vector2(0.46, 0.26),
	Vector2(0.67, 0.36), Vector2(0.78, 0.25), Vector2(0.89, 0.49),
]
var _panel: Control
var _title: Label
var _status: Label
var _progress: ProgressBar
var _scene_path: String
var _phase: float
var _reveal_frames: int


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_panel = Control.new()
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.draw.connect(_draw_map)
	var holder: CenterContainer = CenterContainer.new()
	_panel.add_child(holder)
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var layout: VBoxContainer = VBoxContainer.new()
	layout.custom_minimum_size.x = 420.0
	layout.add_theme_constant_override("separation", 14)
	holder.add_child(layout)
	var brand: Label = _label("ANTBOY SIMULATOR", 20, Color("#ffbf84"))
	layout.add_child(brand)
	_title = _label("", 54, Color("#f7ece0"))
	layout.add_child(_title)
	_progress = ProgressBar.new()
	_progress.max_value = 1.0
	_progress.show_percentage = false
	_progress.custom_minimum_size.y = 7.0
	_progress.add_theme_stylebox_override("background", _bar(Color("#254454")))
	_progress.add_theme_stylebox_override("fill", _bar(Color("#f49162")))
	layout.add_child(_progress)
	_status = _label("", 17, Color("#b5ccd3"))
	layout.add_child(_status)
	_panel.hide()
	set_process(false)


func open(title: String, status: String, progress: float = 0.0) -> void:
	_title.text = title
	update_progress(status, progress)
	_reveal_frames = 0
	_panel.show()
	set_process(true)


func update_progress(status: String, progress: float) -> void:
	_status.text = status
	_progress.value = clampf(progress, 0.0, 1.0)


func finish() -> void:
	if _panel.visible and _scene_path.is_empty():
		update_progress("Ready", 1.0)
		_reveal_frames = 3


func load_scene(path: String, title: String) -> void:
	if not _scene_path.is_empty():
		return
	open(title, "Loading scene")
	var error: Error = ResourceLoader.load_threaded_request(path, "PackedScene")
	if error == OK:
		_scene_path = path
	else:
		_failed(path, error)


func _process(delta: float) -> void:
	_phase += delta
	_panel.queue_redraw()
	if _reveal_frames > 0:
		_reveal_frames -= 1
		if _reveal_frames == 0:
			_panel.hide()
			set_process(false)
	if _scene_path.is_empty():
		return
	var progress: Array = []
	var state: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(_scene_path, progress)
	if state == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		@warning_ignore("unsafe_cast")
		var loaded: float = progress[0] as float
		update_progress("Loading scene", loaded * 0.60)
		return
	var path: String = _scene_path
	_scene_path = ""
	if state == ResourceLoader.THREAD_LOAD_LOADED:
		var packed: PackedScene = ResourceLoader.load_threaded_get(path) as PackedScene
		if packed != null:
			var result: Error = get_tree().change_scene_to_packed(packed)
			if result == OK:
				call_deferred("_settle_scene", path)
				return
			_failed(path, result)
			return
	elif state == ResourceLoader.THREAD_LOAD_FAILED:
		var _retired: Resource = ResourceLoader.load_threaded_get(path)
	_failed(path, ERR_CANT_OPEN)


func _settle_scene(path: String) -> void:
	await get_tree().process_frame
	if path != "res://src/world/open_world/open_world.tscn":
		finish()


func _failed(path: String, error: Error) -> void:
	_panel.hide()
	set_process(false)
	scene_failed.emit(path, error)


func _draw_map() -> void:
	var extent: Vector2 = _panel.size
	_panel.draw_rect(Rect2(Vector2.ZERO, extent), Color("#0b1924"))
	for column: int in 21:
		var x: float = extent.x * column / 20.0
		_panel.draw_line(Vector2(x, 0), Vector2(x, extent.y), Color("#162f3d"))
	for row: int in 13:
		var y: float = extent.y * row / 12.0
		_panel.draw_line(Vector2(0, y), Vector2(extent.x, y), Color("#162f3d"))
	var route: PackedVector2Array = []
	for point: Vector2 in POINTS:
		route.append(point * extent)
	_panel.draw_polyline(route, Color("#305369"), 2.0, true)
	for index: int in route.size():
		_panel.draw_circle(route[index], 4.0, Color("#7396a7"), true, -1.0, true)
	var at: float = fposmod(_phase * 1.1, float(route.size() - 1))
	var segment: int = floori(at)
	var scout: Vector2 = route[segment].lerp(route[segment + 1], at - segment)
	_panel.draw_arc(scout, 13.0 + 5.0 * sin(_phase * 4.0), 0, TAU, 22, Color("#9f603b"), 2.0, true)
	_panel.draw_circle(scout, 5.0, Color("#ffbc7e"), true, -1.0, true)


func _label(value: String, pixels: int, tint: Color) -> Label:
	var label: Label = Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_font_override("font", preload("res://assets/fonts/BarlowCondensed-Bold.ttf"))
	return label


func _bar(tint: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = tint
	style.set_corner_radius_all(4)
	return style
