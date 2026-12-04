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

var _state: State = State.BOOT
var _quality: Quality = Quality.MEDIUM
var _pause_reasons: Dictionary[StringName, bool] = {}
var _paused_before_lock: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var profile: PlayerProfile = SaveManager.get_profile()
	set_quality(profile.graphics_quality as Quality)
	set_frame_rate_target(profile.frame_rate_target)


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
	if target in FRAME_RATE_TARGETS and Engine.max_fps != target:
		Engine.max_fps = target
		frame_rate_changed.emit(target)


func set_quality(preset: Quality) -> void:
	var viewport: Window = get_tree().root
	match preset:
		Quality.LOW:
			viewport.scaling_3d_scale = 0.7
			viewport.mesh_lod_threshold = 2.0
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		Quality.MEDIUM:
			viewport.scaling_3d_scale = 0.85
			viewport.mesh_lod_threshold = 1.25
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		Quality.HIGH:
			viewport.scaling_3d_scale = 1.0
			viewport.mesh_lod_threshold = 1.0
			viewport.msaa_3d = Viewport.MSAA_2X
		_:
			return
	_quality = preset
	quality_changed.emit(_quality)
