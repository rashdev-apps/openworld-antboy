class_name AntboyHUD
extends Control

signal return_requested
signal reset_requested
signal vehicle_interact_requested
signal world_activity_requested
signal world_activity_abandoned
signal vehicle_call_requested(kind: int)
signal phone_visibility_changed(open: bool)

enum VehicleAction { PRIMARY, SECONDARY, BRAKE, BOOST, GAS, REVERSE, LEFT, RIGHT, LOCK }

const NO_POINTER: int = -3
const MOUSE_LOOK: int = -1
const MOUSE_ACTION: int = -2
const PHONE_PAUSE_REASON: StringName = &"vehicle_phone"
const PAD_RADIUS: float = 70.0
const DEAD_ZONE: float = 0.15

@onready var _safe: Control = $Safe
@onready var _pause: Button = %Pause
@onready var _restart: Button = %Restart
@onready var _bay: Button = %Bay
@onready var _run: Button = %Run
@onready var _phone_button: Button = %Phone
@onready var _phone: VehiclePhone = $VehiclePhone
@onready var _guard: Button = %Guard
@onready var _grab: Button = %Grab
@onready var _energy: ProgressBar = %Energy
@onready var _state: Label = %State
@onready var _notice: Label = %Notice
@onready var _control_tip: Label = %ControlTip
@onready var _pause_overlay: Control = %PauseOverlay
@onready var _resume: Button = %Resume
@onready var _title: Label = %Title

@onready var _vehicle_use: Button = %VehicleUse
@onready var _vehicle_panel: VBoxContainer = $Safe/VehicleActions
@onready var _collective: VSlider = %Collective
@onready var _altitude_group: VBoxContainer = %AltitudeGroup
@onready var _armor: ProgressBar = %Armor
@onready var _health: ProgressBar = %Health
@onready var _objective: Label = %Objective
@onready var _objective_detail: Label = %ObjectiveDetail
@onready var _wanted: Label = %Wanted
@onready var _telemetry: Label = %Telemetry
@onready var _activity_button: Button = %Activity
@onready var _activity_label: Label = %ActivityText
@onready var _activity_abandon: Button = %ActivityAbandon

var _vehicle: BaseVehicle
var _candidate: BaseVehicle
var _vehicle_buttons: Dictionary[Button, VehicleAction] = {}
var _held_buttons: Dictionary[int, VehicleAction] = {}
var _held_foot_buttons: Dictionary[int, Button] = {}
var _collective_pointer: int = NO_POINTER
var _lock_screen: Vector2 = Vector2.INF

var _buttons: Dictionary[Button, Antboy.Action] = {}
var _player: Antboy
var _move_pointer: int = NO_POINTER
var _look_pointer: int = NO_POINTER
var _joystick: Vector2
var _knob: Vector2
var _damage_flash: float
var _notice_time: float = 0.0
var _phone_enabled: bool = false
var _external_input_blocked: bool = false


func _ready() -> void:
	_buttons = {
		%Dash: Antboy.Action.DASH, %Swarm: Antboy.Action.SWARM,
		_guard: Antboy.Action.GUARD, _grab: Antboy.Action.GRAB,
		%Melee: Antboy.Action.MELEE, %Jump: Antboy.Action.JUMP,
	}
	_vehicle_buttons = {
		%VehiclePrimary: VehicleAction.PRIMARY, %VehicleSecondary: VehicleAction.SECONDARY,
		%VehicleBrake: VehicleAction.BRAKE, %VehicleBoost: VehicleAction.BOOST,
		%VehicleGas: VehicleAction.GAS, %VehicleReverse: VehicleAction.REVERSE,
		%YawLeft: VehicleAction.LEFT, %YawRight: VehicleAction.RIGHT, %VehicleLock: VehicleAction.LOCK,
	}
	_style_action_buttons()
	_phone.dismiss_requested.connect(_close_phone)
	_phone.call_requested.connect(_call_from_phone)
	_set_foot_tip()
	get_viewport().size_changed.connect(_update_safe_area)
	GameManager.state_changed.connect(_state_changed)
	_update_safe_area()
	set_process(false)


func _style_action_buttons() -> void:
	var normal: StyleBoxFlat = _action_style(Color("#10222fe9"), Color("#648797"), 12)
	var hold: StyleBoxFlat = _action_style(Color("#235e70"), Color("#a1e8e6"), 12)
	var fight: StyleBoxFlat = _action_style(Color("#e28b58"), Color("#ffd39a"), 17)
	var fight_hold: StyleBoxFlat = _action_style(Color("#ffc78d"), Color("#ffe0b7"), 17)
	var buttons: Array[Button] = []
	buttons.assign(_buttons.keys())
	buttons.append_array([_run, _phone_button, _pause, _resume, _restart, _bay])
	buttons.append_array(_vehicle_buttons.keys())
	for button: Button in buttons:
		var primary: bool = button == %Melee or button == _resume
		button.add_theme_stylebox_override("normal", fight if primary else normal)
		button.add_theme_stylebox_override("hover", (fight_hold if primary else hold))
		button.add_theme_stylebox_override("pressed", fight_hold if primary else hold)
		if primary:
			button.add_theme_font_size_override("font_size", 26)
			for label_color: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color"]:
				button.add_theme_color_override(label_color, Color("#231814"))


func _action_style(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color("#070e1788")
	style.shadow_offset = Vector2(0.0, 2.0)
	style.shadow_size = 2
	style.content_margin_left = 11
	style.content_margin_right = 11
	return style


func bind(player: Antboy) -> void:
	_player = player
	_player.powers.guard_changed.connect(_guard_changed)
	_player.health_changed.connect(_health_changed)
	_player.action_feedback.connect(_feedback)
	_player.powers.energy_changed.connect(_energy_changed)
	_player.powers.held_changed.connect(_held_changed)
	_guard_changed(player.powers.guarding)
	_energy_changed(player.powers.energy)


func set_external_input_blocked(blocked: bool) -> void:
	_external_input_blocked = blocked
	if blocked:
		_close_phone()
		_clear_pointers()
	queue_redraw()


func world_input_available() -> bool:
	return not _external_input_blocked and not get_tree().paused


func enable_vehicle_phone() -> void:
	_phone_enabled = true
	_phone_button.show()


func _open_phone() -> void:
	if not _phone_enabled or not world_input_available() or _player.health <= 0.0:
		return
	if _vehicle != null:
		_feedback("Exit the vehicle to use the phone")
		return
	_clear_pointers()
	_phone.show()
	GameManager.set_pause_reason(PHONE_PAUSE_REASON, true)
	phone_visibility_changed.emit(true)


func _close_phone() -> void:
	if not is_instance_valid(_phone) or not _phone.visible:
		return
	_phone.hide()
	GameManager.set_pause_reason(PHONE_PAUSE_REASON, false)
	phone_visibility_changed.emit(false)


func _call_from_phone(kind: int) -> void:
	_close_phone()
	vehicle_call_requested.emit(kind)


func _exit_tree() -> void:
	if is_instance_valid(_phone) and _phone.visible:
		GameManager.set_pause_reason(PHONE_PAUSE_REASON, false)


func set_vehicle_candidate(candidate: BaseVehicle) -> void:
	if candidate == _candidate and _vehicle_use.visible == (candidate != null):
		return
	_candidate = candidate
	_vehicle_use.visible = candidate != null
	if candidate != null:
		_vehicle_use.text = ("Drive " if candidate.kind != BaseVehicle.Kind.HELICOPTER else "Fly ") + candidate.display_name


func set_traffic_candidate(vehicle_name: String) -> void:
	_candidate = null
	_vehicle_use.text = "Drive " + vehicle_name
	_vehicle_use.show()


func set_mounted_vehicle(vehicle: BaseVehicle) -> void:
	_vehicle = vehicle
	_candidate = null
	_clear_pointers()
	_lock_screen = Vector2.INF
	var mounted: bool = vehicle != null
	var foot_actions: VBoxContainer = $Safe/Actions
	foot_actions.visible = not mounted
	_vehicle_panel.visible = mounted
	_vehicle_use.visible = mounted
	_telemetry.visible = mounted
	_armor.visible = mounted
	_phone_button.visible = _phone_enabled and not mounted
	if not mounted:
		_set_foot_tip()
		_state.modulate = Color.WHITE
		_energy.tooltip_text = "Ability energy"
		_guard_changed(_player.powers.guarding)
		_energy_changed(_player.powers.energy)
		return

	_vehicle_use.text = "Exit vehicle"
	_state.show()
	_energy.tooltip_text = "Hull integrity"
	var car: bool = vehicle.kind == BaseVehicle.Kind.CAR
	var air: bool = vehicle.kind == BaseVehicle.Kind.HELICOPTER
	var primary: Button = %VehiclePrimary
	var secondary: Button = %VehicleSecondary
	primary.text = "Minigun" if air else ("Fire" if car else "Cannon")
	secondary.text = "Missiles" if air else "Coax MG"
	secondary.visible = not car
	var brake: Button = %VehicleBrake
	var boost: Button = %VehicleBoost
	var turn: HBoxContainer = %AirSteering
	brake.visible = not air
	boost.visible = car
	var pedals: HBoxContainer = %Pedals
	pedals.visible = car
	turn.visible = air
	_altitude_group.visible = air
	if OS.has_feature("mobile"):
		_control_tip.visible = air
		_control_tip.text = "Hold Lock for guided missiles"
	elif air:
		_control_tip.text = "WASD tilt · Q/E turn · Space/C altitude · G lock · F/X fire"
	elif car:
		_control_tip.text = "WASD drive · Space brake · Q nitro · F fire"
	else:
		_control_tip.text = "WASD drive · Right drag aims · Space brake · F/X fire"
	update_vehicle_status(vehicle)


func update_vehicle_status(vehicle: BaseVehicle) -> void:
	_state.text = vehicle.display_name.to_upper()
	_energy.value = 100.0 * vehicle.receiver.health / vehicle.receiver.maximum_health
	_armor.value = 100.0 * vehicle.receiver.armor / maxf(1.0, vehicle.receiver.maximum_armor)
	var status: String = "%d km/h  ·  %d%% hull" % [roundi(vehicle.speed_kph()), roundi(_energy.value)]
	var prior_lock: Vector2 = _lock_screen
	_lock_screen = Vector2.INF
	if vehicle is RaycastCar and vehicle.has_controls() and vehicle.command.boost:
		status += "    NITRO"
	if vehicle is AttackHelicopter:
		var helicopter: AttackHelicopter = vehicle as AttackHelicopter
		status += "\n%d m  ·  %s" % [
			roundi(vehicle.global_position.y), "Missiles ready" if helicopter.missile_ready else "Reloading",
		]
		var target: AntboyTarget = helicopter.locked_target
		if target != null:
			status += "    LOCKED"
			if not _player.view.camera.is_position_behind(target.aim_point()):
				_lock_screen = _player.view.camera.unproject_position(target.aim_point())
		elif helicopter.lock_progress > 0.0:
			status += "    Lock %d%%" % roundi(100.0 * helicopter.lock_progress)
	if _telemetry.text != status:
		_telemetry.text = status
	if not prior_lock.is_equal_approx(_lock_screen) and (prior_lock.is_finite() or _lock_screen.is_finite()):
		queue_redraw()


func vehicle_action_pressed(action: VehicleAction) -> bool:
	return action in _held_buttons.values()


func vehicle_collective() -> float:
	return _collective.value if _collective_pointer != NO_POINTER else 0.0


func vehicle_feedback(message: String) -> void:
	_feedback(message)


func set_activity_display(message: String, action: String) -> void:
	_activity_label.visible = not message.is_empty()
	if _activity_label.text != message:
		_activity_label.text = message
	_activity_button.visible = not action.is_empty()
	if _activity_button.text != action:
		_activity_button.text = action


func show_activity_abandon(visible_now: bool) -> void:
	_activity_abandon.visible = visible_now


func _set_foot_tip() -> void:
	_control_tip.visible = not OS.has_feature("mobile")
	_control_tip.text = "WASD to move · Shift to run · Right drag to look"


func set_location(title: String) -> void:
	_title.text = title.to_upper()


func set_world_mode() -> void:
	_restart.text = "Return to Civic Plaza"
	_health.show()


func set_objective(title: String, details: String) -> void:
	_objective.text = title
	_objective_detail.text = details
	_objective.visible = not title.is_empty()
	_objective_detail.visible = not details.is_empty()


func set_wanted(stars: int) -> void:
	_wanted.visible = stars > 0
	_wanted.text = "WANTED  %d / 5" % stars


func _health_changed(value: float) -> void:
	if value < _health.value:
		_damage_flash = 0.24
		set_process(true)
	_health.value = value
	queue_redraw()


func _process(delta: float) -> void:
	if _damage_flash > 0.0:
		_damage_flash = maxf(0.0, _damage_flash - delta)
		queue_redraw()
	if _notice_time > 0.0:
		_notice_time = maxf(0.0, _notice_time - delta)
		if _notice_time == 0.0:
			_notice.hide()
	if _notice_time == 0.0 and _damage_flash == 0.0:
		set_process(false)


func _input(event: InputEvent) -> void:
	if _external_input_blocked or not is_instance_valid(_player):
		return
	if _phone.visible:
		get_viewport().set_input_as_handled()
		_phone.receive_input(event)
		return
	if _phone_enabled and event.is_action_pressed(&"world_phone"):
		get_viewport().set_input_as_handled()
		_open_phone()
		return
	if event.is_action_pressed(&"vehicle_interact") and not get_tree().paused:
		get_viewport().set_input_as_handled()
		vehicle_interact_requested.emit()
		return
	if event is InputEventKey and _activity_button.visible and not get_tree().paused:
		var key: InputEventKey = event as InputEventKey
		if key.physical_keycode == KEY_H and key.pressed and not key.echo:
			get_viewport().set_input_as_handled()
			world_activity_requested.emit()
			return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_toggle_pause()
		return
	if event is InputEventScreenTouch:
		# A touch action can replace the current scene and detach this HUD.
		get_viewport().set_input_as_handled()
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed and not touch.canceled:
			_start_pointer(touch.position, touch.index, true)
		else:
			_end_pointer(touch.index)
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		get_viewport().set_input_as_handled()
		_drag_pointer(drag.index, drag.position, drag.relative)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var mouse: InputEventMouseButton = event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_RIGHT:
			_look_pointer = MOUSE_LOOK if mouse.pressed and not get_tree().paused else NO_POINTER
			get_viewport().set_input_as_handled()
		elif mouse.button_index == MOUSE_BUTTON_LEFT:
			if mouse.pressed:
				_start_pointer(mouse.position, MOUSE_ACTION, false)
			else:
				_end_pointer(MOUSE_ACTION)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		if _collective_pointer == MOUSE_ACTION:
			_drag_pointer(MOUSE_ACTION, motion.position, motion.relative)
		if _look_pointer == MOUSE_LOOK:
			_drag_pointer(MOUSE_LOOK, motion.position, motion.relative)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_pointers()


func _draw() -> void:
	if _damage_flash > 0.0:
		draw_rect(Rect2(Vector2(7, 7), size - Vector2(14, 14)), Color(1.0, 0.18, 0.12, _damage_flash * 2.7), false, 13.0)
	if _pause_overlay.visible:
		return
	if _reticle_visible():
		var center: Vector2 = size * 0.5
		var reticle: Color = Color(0.96, 0.82, 0.64, 0.78)
		draw_line(center + Vector2(-9, 0), center + Vector2(-3, 0), reticle, 1.5, true)
		draw_line(center + Vector2(3, 0), center + Vector2(9, 0), reticle, 1.5, true)
		draw_line(center + Vector2(0, -9), center + Vector2(0, -3), reticle, 1.5, true)
		draw_line(center + Vector2(0, 3), center + Vector2(0, 9), reticle, 1.5, true)
	if _lock_screen.is_finite():
		var locked: Color = Color(0.5, 0.94, 0.82, 1.0)
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var point: Vector2 = _lock_screen + corner * 22.0
			draw_line(point, point - Vector2(corner.x * 10.0, 0.0), locked, 2.0, true)
			draw_line(point, point - Vector2(0.0, corner.y * 10.0), locked, 2.0, true)
	var pressing: bool = _move_pointer != NO_POINTER
	if not pressing and (not OS.has_feature("mobile") or not world_input_available()):
		return
	var area: Rect2 = _safe.get_global_rect()
	var center_pad: Vector2 = _joystick if pressing else Vector2(area.position.x + 118.0, area.end.y - 136.0)
	var ring_color: Color = Color("#7194a6a8") if pressing else Color("#7596a474")
	draw_circle(center_pad, PAD_RADIUS, ring_color, true, -1, true)
	draw_circle(center_pad, PAD_RADIUS - 2.0, Color("#102531e2" if pressing else "#10253192"), true, -1, true)
	draw_circle(center_pad + (_knob if pressing else Vector2.ZERO), 24.0, Color("#a2dfd8e6" if pressing else "#a6bec18a"), true, -1, true)


func _reticle_visible() -> bool:
	return is_instance_valid(_vehicle) or (is_instance_valid(_player) and _player.powers.holding)



func _start_pointer(position_in_view: Vector2, pointer: int, touch: bool) -> void:
	if _pause_overlay.visible:
		if _resume.get_global_rect().has_point(position_in_view) or _pause.get_global_rect().has_point(position_in_view):
			_toggle_pause()
		elif _restart.get_global_rect().has_point(position_in_view):
			GameManager.resume_game()
			_clear_pointers()
			reset_requested.emit()
		elif _bay.get_global_rect().has_point(position_in_view):
			GameManager.resume_game()
			_clear_pointers()
			return_requested.emit()
		return
	if _pause.get_global_rect().has_point(position_in_view):
		_toggle_pause()
		return
	if get_tree().paused:
		return
	if _phone_button.visible and _phone_button.get_global_rect().has_point(position_in_view):
		_open_phone()
		return
	if _run.is_visible_in_tree() and _run.get_global_rect().has_point(position_in_view):
		_player.run_enabled = not _player.run_enabled
		_run.set_pressed_no_signal(_player.run_enabled)
		_run.text = "Running" if _player.run_enabled else "Run"
		return
	if _activity_button.visible and _activity_button.get_global_rect().has_point(position_in_view):
		world_activity_requested.emit()
		return
	if _activity_abandon.visible and _activity_abandon.get_global_rect().has_point(position_in_view):
		world_activity_abandoned.emit()
		return
	if _vehicle_use.visible and _vehicle_use.get_global_rect().has_point(position_in_view):
		vehicle_interact_requested.emit()
		return
	if _collective.is_visible_in_tree() and _collective.get_global_rect().has_point(position_in_view):
		if _collective_pointer == NO_POINTER:
			_collective_pointer = pointer
			_update_collective(position_in_view)
		return
	for button: Button in _vehicle_buttons:
		if button.is_visible_in_tree() and button.get_global_rect().has_point(position_in_view):
			_held_buttons[pointer] = _vehicle_buttons[button]
			button.set_pressed_no_signal(true)
			return
	for button: Button in _buttons:
		if button.is_visible_in_tree() and button.get_global_rect().has_point(position_in_view):
			_held_foot_buttons[pointer] = button
			button.set_pressed_no_signal(true)
			_player.queue_action(_buttons[button])
			return
	if not touch or not _safe.get_global_rect().has_point(position_in_view):
		return
	if position_in_view.x < size.x * 0.47:
		if _move_pointer == NO_POINTER:
			_move_pointer = pointer
			_joystick = position_in_view
			_knob = Vector2.ZERO
			queue_redraw()
	elif _look_pointer == NO_POINTER:
		_look_pointer = pointer


func _drag_pointer(pointer: int, position_in_view: Vector2, relative: Vector2) -> void:
	if get_tree().paused:
		return
	if pointer == _collective_pointer:
		_update_collective(position_in_view)
	elif pointer == _move_pointer:
		_knob = (position_in_view - _joystick).limit_length(PAD_RADIUS)
		var analog: Vector2 = _knob / PAD_RADIUS
		var magnitude: float = maxf(0.0, (analog.length() - DEAD_ZONE) / (1.0 - DEAD_ZONE))
		_player.touch_move = analog.normalized() * magnitude
		queue_redraw()
	elif pointer == _look_pointer:
		_player.orbit(relative)


func _update_collective(point: Vector2) -> void:
	var bounds: Rect2 = _collective.get_global_rect()
	var fraction: float = clampf((point.y - bounds.position.y) / maxf(1.0, bounds.size.y), 0.0, 1.0)
	_collective.value = 1.0 - fraction * 2.0


func _end_pointer(pointer: int) -> void:
	if _held_foot_buttons.has(pointer):
		_held_foot_buttons[pointer].set_pressed_no_signal(false)
		@warning_ignore("return_value_discarded")
		_held_foot_buttons.erase(pointer)
	if pointer == _collective_pointer:
		_collective_pointer = NO_POINTER
		_collective.value = 0.0
	if _held_buttons.erase(pointer):
		for button: Button in _vehicle_buttons:
			button.set_pressed_no_signal(vehicle_action_pressed(_vehicle_buttons[button]))
	if pointer == _move_pointer:
		_move_pointer = NO_POINTER
		_player.touch_move = Vector2.ZERO
		queue_redraw()
	if pointer == _look_pointer:
		_look_pointer = NO_POINTER


func _clear_pointers() -> void:
	_move_pointer = NO_POINTER
	_look_pointer = NO_POINTER
	_collective_pointer = NO_POINTER
	_held_buttons.clear()
	for button: Button in _held_foot_buttons.values():
		button.set_pressed_no_signal(false)
	_held_foot_buttons.clear()
	if is_instance_valid(_collective):
		_collective.value = 0.0
	for button: Button in _vehicle_buttons:
		if is_instance_valid(button):
			button.set_pressed_no_signal(false)
	if is_instance_valid(_player):
		_player.clear_controls()
	queue_redraw()


func _toggle_pause() -> void:
	if GameManager.state == GameManager.State.PAUSED:
		GameManager.resume_game()
	else:
		GameManager.pause_game()


func _state_changed(_previous: GameManager.State, current: GameManager.State) -> void:
	var paused: bool = current == GameManager.State.PAUSED
	_pause_overlay.visible = paused
	_pause.text = "Resume" if paused else "Pause"
	if paused:
		_clear_pointers()
	queue_redraw()


func _guard_changed(active: bool) -> void:
	if _vehicle != null:
		return
	_state.visible = active
	_state.text = "GUARD"


func _energy_changed(amount: float) -> void:
	if _vehicle == null:
		_energy.value = amount


func _held_changed(holding: bool) -> void:
	_grab.text = "Throw" if holding else "Grab"
	queue_redraw()


func _feedback(message: String) -> void:
	_notice.text = message
	_notice.show()
	_notice_time = 2.15
	set_process(true)


func _update_safe_area() -> void:
	if OS.has_feature("mobile"):
		var area: Rect2i = DisplayServer.get_display_safe_area()
		var window: Rect2i = Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
		var overlap: Rect2i = area.intersection(window)
		if overlap.has_area() and window.has_area():
			var ratio: Vector2 = size / Vector2(window.size)
			var begin: Vector2 = Vector2(overlap.position - window.position) * ratio
			var finish: Vector2 = Vector2(overlap.end - window.end) * ratio
			_safe.offset_left = begin.x
			_safe.offset_top = begin.y
			_safe.offset_right = finish.x
			_safe.offset_bottom = finish.y
	queue_redraw()
