class_name VehiclePhone
extends Control

signal call_requested(kind: int)
signal dismiss_requested

@onready var _phone: PanelContainer = %PhoneFrame
@onready var _close: Button = %Close
@onready var _list: VBoxContainer = %VehicleList

var _choices: Array[Button] = []


func _ready() -> void:
	_close.pressed.connect(dismiss_requested.emit)
	for kind: int in VehicleCatalog.NAMES.size():
		var choice: Button = Button.new()
		choice.name = "Vehicle%d" % kind
		choice.text = "%s     ·     %s" % [VehicleCatalog.NAMES[kind], VehicleCatalog.TYPES[kind]]
		choice.custom_minimum_size = Vector2(0, 49)
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if not OS.has_feature("mobile"):
			choice.tooltip_text = str(kind + 1)
		choice.pressed.connect(call_requested.emit.bind(kind))
		_list.add_child(choice)
		_choices.append(choice)


func receive_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"world_phone") or event.is_action_pressed(&"ui_cancel"):
		dismiss_requested.emit()
		return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		var choice: int = int(key.physical_keycode) - int(KEY_1)
		if key.pressed and not key.echo and choice >= 0 and choice < _choices.size():
			call_requested.emit(choice)
	elif event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed and not touch.canceled:
			_pick(touch.position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var click: InputEventMouseButton = event as InputEventMouseButton
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			_pick(click.position)


func _pick(point: Vector2) -> void:
	if _close.get_global_rect().has_point(point) or not _phone.get_global_rect().has_point(point):
		dismiss_requested.emit()
		return
	for index: int in _choices.size():
		if _choices[index].get_global_rect().has_point(point):
			call_requested.emit(index)
			return
