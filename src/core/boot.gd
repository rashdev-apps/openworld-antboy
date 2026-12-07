extends Node3D

const FREE_ROAM: String = "res://src/world/open_world/open_world.tscn"
const TRAINING: String = "res://src/world/training/training_yard.tscn"
const BAY: String = "res://src/world/chunks/inspection_bay.tscn"
const MODELS: Array[PackedScene] = [
	preload("res://assets/models/antboy_midnight.glb"),
	preload("res://assets/models/car.glb"),
	preload("res://assets/models/tank.glb"),
	preload("res://assets/models/helicopter.glb"),
]
const DESCRIPTIONS: Array[String] = [
	"A midnight-blue suit and copper tie with a sculpted ant head.",
	"Low-slung bodywork with flared wheel arches and a wraparound canopy.",
	"Sloped armor over heavy tracks and a low-profile turret.",
	"Tandem cockpit with a swept tail and four-blade main rotor.",
]
const MODEL_NAMES: Array[String] = ["Antboy", "Street Coupe", "Battle Tank", "Attack Helicopter"]
const SUBTITLES: Array[String] = ["MIDNIGHT SUIT", "GROUND VEHICLE", "TRACKED VEHICLE", "ROTORCRAFT"]
const MODEL_YAWS: Array[float] = [-0.26, 0.09, 0.26, 0.33]
const FRAMING: Array[Vector3] = [
	Vector3(1.075, 3.83, 0.72),
	Vector3(0.72, 5.90, 1.10),
	Vector3(1.05, 8.40, 1.55),
	Vector3(1.20, 11.20, 2.00),
]
const SHADOW_SCALES: Array[float] = [0.22, 0.58, 0.82, 0.90]
const UI_SOUND: AudioStream = preload("res://assets/audio/selection.wav")

@onready var _model_pivot: Node3D = %ModelPivot
@onready var _camera: Camera3D = %InspectionCamera
@onready var _chunk_root: Node3D = %Chunks
@onready var _sun: DirectionalLight3D = %KeyLight
@onready var _contact_shadow: MeshInstance3D = %ContactShadow
@onready var _orbit_surface: Control = %OrbitSurface
@onready var _safe_content: Control = %SafeContent
@onready var _subject: Label = %Subject
@onready var _role: Label = %Role
@onready var _description: Label = %Description
@onready var _fps_label: Label = %FPS
@onready var _fps_selector: OptionButton = %FrameRate
@onready var _quality_selector: OptionButton = %Quality
@onready var _model_buttons: HBoxContainer = %ModelButtons
@onready var _pause_button: Button = %Pause
@onready var _mock_button: Button = %MockAd
@onready var _modal: Control = %Modal
@onready var _mock_complete: Button = %MockComplete
@onready var _status: Label = %Status

var _selection: int = -1
var _model: Node3D
var _main_rotor: Node3D
var _tail_rotor: Node3D
var _manual_orbit: bool = false
var _active_mock: int = 0
var _yaw: float = 0.0
var _yaw_target: float = 0.0
var _fps_refresh: float = 1.0


func _ready() -> void:
	var brand: Label = _safe_content.get_node("Brand") as Label
	var version: String = str(ProjectSettings.get_setting("application/config/version", ""))
	brand.text += "   v" + version
	_orbit_surface.gui_input.connect(_on_orbit)
	_pause_button.pressed.connect(_toggle_pause)
	var training: Button = %Training
	training.pressed.connect(_enter_training)
	var free_roam: Button = %FreeRoam
	free_roam.pressed.connect(_enter_free_roam)
	_quality_selector.item_selected.connect(_change_quality)
	_fps_selector.item_selected.connect(_change_fps)
	_mock_button.visible = AdManager.mock_enabled
	_fps_label.visible = "--show-fps" in OS.get_cmdline_user_args()
	_mock_button.pressed.connect(_request_mock)
	_mock_complete.pressed.connect(_complete_mock)
	var dismiss: Button = %MockDismiss
	dismiss.pressed.connect(_dismiss_mock)
	AdManager.mock_fullscreen_requested.connect(_show_mock)
	AdManager.mock_fullscreen_closed.connect(_hide_mock)
	AdManager.mock_reward_earned.connect(_mock_reward_received)
	GameManager.quality_changed.connect(_apply_quality)
	GameManager.state_changed.connect(_on_state_changed)
	WorldStreamer.chunk_load_failed.connect(_on_chunk_load_failed)
	TravelScreen.scene_failed.connect(_on_scene_failed)
	get_viewport().size_changed.connect(_update_safe_area)
	for label: String in ["Low", "Medium", "High"]:
		_quality_selector.add_item(label)
	for target: int in GameManager.FRAME_RATE_TARGETS:
		_fps_selector.add_item("%d FPS" % target, target)
	for index: int in range(_model_buttons.get_child_count()):
		var choice: Button = _model_buttons.get_child(index) as Button
		choice.pressed.connect(_select_model.bind(index))
	_quality_selector.select(int(GameManager.quality))
	_fps_selector.select(_fps_selector.get_item_index(GameManager.frame_rate_target))
	_apply_quality(GameManager.quality)
	_update_safe_area()
	_select_model(0)

	var bay: ChunkDefinition = ChunkDefinition.new()
	bay.detail_scene = BAY
	var manifest: Array[ChunkDefinition] = [bay]
	WorldStreamer.bind_world(_chunk_root, manifest, 0, 0)
	WorldStreamer.set_focus(Vector3.ZERO)
	GameManager.set_state(GameManager.State.PLAYING)


func _exit_tree() -> void:
	WorldStreamer.clear_world()
	if _active_mock != 0:
		AdManager.mock_fullscreen_closed.disconnect(_hide_mock)
		AdManager.close_mock(_active_mock)
	GameManager.set_state(GameManager.State.MENU)


func _process(delta: float) -> void:
	if _fps_label.visible:
		_fps_refresh -= delta
		if _fps_refresh <= 0.0:
			_fps_refresh = 0.25
			_fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if get_tree().paused:
		return
	_yaw = lerp_angle(_yaw, _yaw_target, 1.0 - exp(-delta * 12.0))
	_model_pivot.rotation.y = _yaw
	if is_instance_valid(_main_rotor) and is_instance_valid(_tail_rotor):
		_main_rotor.rotate_y(delta * 2.9)
		_tail_rotor.rotate_x(-delta * 7.0)


func _select_model(index: int) -> void:
	if _selection == index:
		return
	if is_instance_valid(_model):
		_model_pivot.remove_child(_model)
		_model.queue_free()
	_selection = index
	_contact_shadow.scale = Vector3(SHADOW_SCALES[index], 1.0, SHADOW_SCALES[index])
	_yaw = MODEL_YAWS[index]
	_yaw_target = _yaw
	_model_pivot.rotation.y = _yaw
	_model = MODELS[index].instantiate() as Node3D
	_model_pivot.add_child(_model)
	_main_rotor = _model.find_child("MainRotor", true, false) as Node3D
	_tail_rotor = _model.find_child("TailRotor", true, false) as Node3D
	_subject.text = MODEL_NAMES[index].to_upper()
	_role.text = SUBTITLES[index]
	_description.text = DESCRIPTIONS[index]
	for choice_index: int in range(_model_buttons.get_child_count()):
		var choice: Button = _model_buttons.get_child(choice_index) as Button
		choice.set_pressed_no_signal(choice_index == index)
	_frame_camera()
	if index != 0 or GameManager.state != GameManager.State.BOOT:
		var _played: bool = AudioManager.play_ui(UI_SOUND, -12.0)


func _frame_camera() -> void:
	var framing: Vector3 = FRAMING[_selection]
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = viewport_size.x / maxf(1.0, viewport_size.y)
	var narrow_adjustment: float = clampf(1.78 / aspect, 1.0, 1.24)
	var aim: Vector3 = Vector3(0.0, framing.x, 0.0)
	var elevation: float = 0.12 if _selection == 0 else 0.20
	var direction: Vector3 = Vector3(0.57, elevation, -0.81).normalized()
	_camera.position = aim + direction * framing.y * narrow_adjustment
	_camera.look_at(aim, Vector3.UP)
	_camera.h_offset = -framing.z * clampf(aspect / 1.78, 0.58, 1.18)
	_camera.reset_physics_interpolation()


func _on_orbit(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			_manual_orbit = button.pressed
	elif event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		if _manual_orbit and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and not get_tree().paused:
			_yaw_target = wrapf(_yaw_target + motion.relative.x * 0.011, -PI, PI)


func _update_safe_area() -> void:
	if OS.has_feature("mobile"):
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		var window: Rect2i = Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
		if safe.has_area() and window.has_area():
			var visible: Rect2i = safe.intersection(window)
			if visible.has_area():
				var scale_factor: Vector2 = get_viewport().get_visible_rect().size / Vector2(window.size)
				var left_top: Vector2 = Vector2(visible.position - window.position) * scale_factor
				var right_bottom: Vector2 = Vector2(visible.end - window.end) * scale_factor
				_safe_content.offset_left = left_top.x
				_safe_content.offset_top = left_top.y
				_safe_content.offset_right = right_bottom.x
				_safe_content.offset_bottom = right_bottom.y
	if _selection >= 0:
		_frame_camera()


func _toggle_pause() -> void:
	if GameManager.state == GameManager.State.PAUSED:
		GameManager.resume_game()
	else:
		GameManager.pause_game()
	var _played: bool = AudioManager.play_ui(UI_SOUND, -12.0)


func _on_state_changed(_previous: GameManager.State, current: GameManager.State) -> void:
	_pause_button.text = "Resume" if current == GameManager.State.PAUSED else "Pause"


func _change_quality(index: int) -> void:
	var profile: PlayerProfile = SaveManager.get_profile()
	profile.graphics_quality = index
	if _save_settings(profile):
		GameManager.set_quality(index as GameManager.Quality)
	else:
		_quality_selector.select(int(GameManager.quality))


func _change_fps(index: int) -> void:
	var profile: PlayerProfile = SaveManager.get_profile()
	profile.frame_rate_target = _fps_selector.get_item_id(index)
	if _save_settings(profile):
		GameManager.set_frame_rate_target(profile.frame_rate_target)
	else:
		_fps_selector.select(_fps_selector.get_item_index(GameManager.frame_rate_target))


func _save_settings(profile: PlayerProfile) -> bool:
	var result: Error = SaveManager.commit_profile(profile)
	_status.text = "" if result == OK else "Couldn’t save settings. " + error_string(result)
	return result == OK


func _apply_quality(preset: GameManager.Quality) -> void:
	_sun.shadow_enabled = preset != GameManager.Quality.LOW


func _on_chunk_load_failed(path: String, error: Error) -> void:
	_status.text = "Couldn’t load %s. %s" % [path.get_file(), error_string(error)]


func _request_mock() -> void:
	var _accepted: bool = AdManager.request_mock_reward(AdManager.Reward.REFILL)


func _show_mock(request_id: int, rewarded: bool) -> void:
	_active_mock = request_id
	_mock_complete.visible = rewarded
	_safe_content.hide()
	_modal.show()
	if rewarded:
		_mock_complete.grab_focus()


func _hide_mock(_request_id: int) -> void:
	_active_mock = 0
	_modal.hide()
	_safe_content.show()
	_mock_button.grab_focus()


func _complete_mock() -> void:
	AdManager.finish_mock_reward(_active_mock)


func _dismiss_mock() -> void:
	AdManager.close_mock(_active_mock)


func _mock_reward_received(_request_id: int, _reward: AdManager.Reward) -> void:
	_status.text = "Reward callback verified in preview."


func _enter_training() -> void:
	GameManager.resume_game()
	TravelScreen.load_scene(TRAINING, "Training yard")


func _enter_free_roam() -> void:
	GameManager.resume_game()
	TravelScreen.load_scene(FREE_ROAM, "Entering Downtown")


func _on_scene_failed(path: String, error: Error) -> void:
	_status.text = "Couldn’t open %s. %s" % [path.get_file().get_basename(), error_string(error)]
