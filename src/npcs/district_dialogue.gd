class_name DistrictDialogue
extends CanvasLayer

const CIVILIAN_SCENE: PackedScene = preload("res://src/npcs/civilian.tscn")
const PORTRAIT: Texture2D = preload("res://assets/textures/district_guide.png")
const PAUSE: StringName = &"district_dialogue"
const RESOURCE_PATH: String = "res://src/npcs/district_guides.dialogue"

var _player: Antboy
var _hud: AntboyHUD
var _map: WorldMapHUD
var _guides: Dictionary[Node3D, String] = {}
var _near: Array[Node3D] = []
var _prompt: Button
var _screen: Control
var _person: Label
var _text: Label
var _choices: VBoxContainer
var _story: DialogueResource
var _active: bool
var _loading_line: bool


func bind(player: Antboy, hud: AntboyHUD, map: WorldMapHUD) -> void:
	_player = player
	_hud = hud
	_map = map
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 32
	_story = load(RESOURCE_PATH) as DialogueResource
	_build_interface()


func register_guide(chunk: Node3D, at: Vector3, cue: String) -> void:
	var citizen: Civilian = CIVILIAN_SCENE.instantiate() as Civilian
	citizen.position = chunk.to_local(at)
	chunk.add_child(citizen)
	_guides[citizen] = cue
	citizen.tree_exiting.connect(_remove_guide.bind(citizen))
	var trigger: Area3D = Area3D.new()
	trigger.collision_layer = 0
	trigger.collision_mask = 2
	trigger.monitorable = false
	var collider: CollisionShape3D = CollisionShape3D.new()
	var reach: SphereShape3D = SphereShape3D.new()
	reach.radius = 3.7
	collider.shape = reach
	collider.position.y = 1.0
	trigger.add_child(collider)
	citizen.add_child(trigger)
	trigger.body_entered.connect(_entered.bind(citizen))
	trigger.body_exited.connect(_exited.bind(citizen))


func _entered(body: Node3D, citizen: Node3D) -> void:
	if body == _player and citizen not in _near:
		_near.append(citizen)


func _exited(body: Node3D, citizen: Node3D) -> void:
	if body == _player:
		_near.erase(citizen)


func _remove_guide(citizen: Node3D) -> void:
	_guides.erase(citizen)
	_near.erase(citizen)


func _process(_delta: float) -> void:
	if _prompt != null:
		_prompt.visible = not _active and not _near.is_empty() and _hud.world_input_available() and not _player.riding


func _input(event: InputEvent) -> void:
	if _active and event.is_action_pressed(&"ui_cancel"):
		_finish()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"npc_interact") and _prompt != null and _prompt.visible:
		_start()
		get_viewport().set_input_as_handled()


func _start() -> void:
	if _active or _story == null or not _hud.world_input_available():
		return
	var closest: Node3D
	var gap: float = INF
	for citizen: Node3D in _near:
		var distance: float = _player.global_position.distance_squared_to(citizen.global_position)
		if distance < gap:
			closest = citizen
			gap = distance
	if closest == null or _player.riding or _player.suit.ragdoll_active:
		return
	_active = true
	_prompt.hide()
	_screen.show()
	_hud.set_external_input_blocked(true)
	_map.set_interaction_blocked(true)
	_player.clear_controls()
	_player.suit.set_talking(true)
	GameManager.set_pause_reason(PAUSE, true)
	_advance(_guides[closest])


func _finish() -> void:
	if not _active:
		return
	_active = false
	_screen.hide()
	_player.suit.set_talking(false)
	_map.set_interaction_blocked(false)
	_hud.set_external_input_blocked(false)
	GameManager.set_pause_reason(PAUSE, false)


func _exit_tree() -> void:
	if _active:
		GameManager.set_pause_reason(PAUSE, false)


func _advance(cue: String) -> void:
	if not _active or _loading_line:
		return
	_loading_line = true
	var line: DialogueLine = await _story.get_next_dialogue_line(cue)
	_loading_line = false
	if not _active:
		return
	if line == null:
		_finish()
		return
	for child: Node in _choices.get_children():
		_choices.remove_child(child)
		child.queue_free()
	_person.text = line.character
	_text.text = line.text
	for entry: DialogueResponse in line.responses:
		if entry.is_allowed:
			_option(entry.text, entry.next_id)
	if _choices.get_child_count() == 0:
		_option("Continue", line.next_id)
	var first: Button = _choices.get_child(0) as Button
	first.grab_focus()


func _option(label: String, next: String) -> void:
	var button: Button = Button.new()
	button.text = label
	button.custom_minimum_size.y = 40
	button.pressed.connect(_advance.bind(next))
	_choices.add_child(button)


func _build_interface() -> void:
	var root: Control = Control.new()
	root.theme = preload("res://src/ui/inspection_theme.tres")
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prompt = Button.new()
	_prompt.text = "Talk" if OS.has_feature("mobile") else "E  Talk"
	_prompt.pressed.connect(_start)
	root.add_child(_prompt)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	_prompt.offset_left = -66.0
	_prompt.offset_right = 66.0
	_prompt.offset_top = 73.0
	_prompt.offset_bottom = 119.0
	_prompt.hide()

	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.022, 0.035, 0.051, 0.53)
	_screen = backdrop
	root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: CenterContainer = CenterContainer.new()
	backdrop.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size.x = 565.0
	center.add_child(panel)
	var pad: MarginContainer = MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(pad)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	pad.add_child(row)
	var portrait: TextureRect = TextureRect.new()
	portrait.texture = PORTRAIT
	portrait.custom_minimum_size = Vector2(100.0, 122.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(portrait)
	var copy: VBoxContainer = VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 10)
	row.add_child(copy)
	_person = Label.new()
	_person.add_theme_font_size_override("font_size", 29)
	copy.add_child(_person)
	_text = Label.new()
	_text.custom_minimum_size.x = 385.0
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_child(_text)
	_choices = VBoxContainer.new()
	copy.add_child(_choices)
	var leave: Button = Button.new()
	leave.text = "End conversation"
	leave.pressed.connect(_finish)
	copy.add_child(leave)
	_screen.hide()
