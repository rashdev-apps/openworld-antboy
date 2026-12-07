extends Node

signal state_changed(previous: State, current: State)
signal quality_changed(quality: Quality)
signal frame_rate_changed(target: int)

enum State { BOOT, MENU, PLAYING, PAUSED, MISSION_SUMMARY, RESPAWNING }
enum Quality { LOW, MEDIUM, HIGH }

const FRAME_RATE_TARGETS: Array[int] = [30, 60, 90, 120]

var state: State:
	get:
		return _state
var quality: Quality:
	get:
		return _quality
var frame_rate_target: int:
	get:
		return _frame_rate_target

var _state: State = State.BOOT
var _quality: Quality = Quality.LOW
var _frame_rate_target: int = 60
var _pause_reasons: Dictionary[StringName, bool] = {}
var _paused_before_lock: bool = false
var _render_seconds: float = 0.0
var _render_frames: int = 0
var _fast_windows: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var profile: PlayerProfile = SaveManager.get_profile()
	set_quality(profile.graphics_quality as Quality)
	set_frame_rate_target(profile.frame_rate_target)
	set_process(OS.has_feature("mobile"))


func _process(delta: float) -> void:
	if _state != State.PLAYING or _quality == Quality.HIGH or get_tree().paused:
		_render_seconds = 0.0
		_render_frames = 0
		_fast_windows = 0
		return
	_render_seconds += minf(delta, 0.10)
	_render_frames += 1
	if _render_seconds < 1.6:
		return
	var milliseconds: float = _render_seconds * 1000.0 / _render_frames
	_render_seconds = 0.0
	_render_frames = 0
	var budget: float = 1000.0 / float(_frame_rate_target)
	var viewport: Window = get_tree().root
	var next: float = viewport.scaling_3d_scale
	if milliseconds > budget * 1.18:
		next = maxf(0.55, next - 0.05)
		_fast_windows = 0
	elif milliseconds <= budget * 1.04:
		_fast_windows += 1
		if _fast_windows >= 5:
			next = minf(0.65 if _quality == Quality.LOW else 0.75, next + 0.05)
			_fast_windows = 0
	else:
		_fast_windows = 0
	if not is_equal_approx(next, viewport.scaling_3d_scale):
		viewport.scaling_3d_scale = next


func set_state(next: State) -> void:
	if next == _state:
		return
	var previous: State = _state
	_state = next
	set_pause_reason(&"game_state", _state == State.PAUSED or _state == State.MISSION_SUMMARY)
	state_changed.emit(previous, _state)


func pause_game() -> void:
	if _state == State.PLAYING:
		set_state(State.PAUSED)


func resume_game() -> void:
	if _state == State.PAUSED:
		set_state(State.PLAYING)


func set_pause_reason(reason: StringName, enabled: bool) -> void:
	if enabled:
		if _pause_reasons.is_empty():
			_paused_before_lock = get_tree().paused
		_pause_reasons[reason] = true
		get_tree().paused = true
	elif _pause_reasons.erase(reason) and _pause_reasons.is_empty():
		get_tree().paused = _paused_before_lock


func set_time_scale(multiplier: float) -> void:
	if is_finite(multiplier):
		Engine.time_scale = clampf(multiplier, 0.1, 2.0)


func set_frame_rate_target(target: int) -> void:
	if target not in FRAME_RATE_TARGETS:
		return
	var refresh: float = DisplayServer.screen_get_refresh_rate()
	var synchronized: bool = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	# At native refresh, let the presentation driver pace frames without a second timer.
	Engine.max_fps = 0 if synchronized and absf(refresh - float(target)) < 1.25 else target
	if _frame_rate_target != target:
		_frame_rate_target = target
		frame_rate_changed.emit(target)


func set_quality(preset: Quality) -> void:
	var viewport: Window = get_tree().root
	match preset:
		Quality.LOW:
			viewport.scaling_3d_scale = 0.65 if OS.has_feature("mobile") else 0.78
			viewport.mesh_lod_threshold = 3.15 if OS.has_feature("mobile") else 2.25
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		Quality.MEDIUM:
			viewport.scaling_3d_scale = 0.75 if OS.has_feature("mobile") else 0.85
			viewport.mesh_lod_threshold = 2.0 if OS.has_feature("mobile") else 1.25
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		Quality.HIGH:
			viewport.scaling_3d_scale = 1.0
			viewport.mesh_lod_threshold = 1.0
			viewport.msaa_3d = Viewport.MSAA_2X
		_:
			return
	_quality = preset
	_render_seconds = 0.0
	_render_frames = 0
	_fast_windows = 0
	quality_changed.emit(_quality)
