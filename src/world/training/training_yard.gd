extends Node3D

const BAY_SCENE: String = "res://src/core/boot.tscn"

@onready var _player: Antboy = $Antboy
@onready var _hud: AntboyHUD = $HUD/Controls
@onready var _sun: DirectionalLight3D = $Sun


func _ready() -> void:
	_hud.bind(_player)
	_hud.return_requested.connect(_return_to_bay)
	_hud.reset_requested.connect(_reset)
	GameManager.quality_changed.connect(_on_quality_changed)
	_on_quality_changed(GameManager.quality)
	GameManager.set_state(GameManager.State.PLAYING)


func _physics_process(_delta: float) -> void:
	if _player.global_position.y < -8.0:
		_reset()


func _reset() -> void:
	GameManager.resume_game()
	_player.reset_player()
	for entry: Node in get_tree().get_nodes_in_group(&"antboy_throwables"):
		var prop: ThrowableProp = entry as ThrowableProp
		if prop != null:
			prop.reset_prop()
	for entry: Node in get_tree().get_nodes_in_group(&"antboy_targets"):
		var target: AntboyTarget = entry as AntboyTarget
		if target != null:
			target.restore()


func _return_to_bay() -> void:
	GameManager.resume_game()
	var result: Error = get_tree().change_scene_to_file(BAY_SCENE)
	if result != OK:
		push_error("Could not return to the inspection bay. " + error_string(result))


func _on_quality_changed(quality: GameManager.Quality) -> void:
	_sun.shadow_enabled = quality != GameManager.Quality.LOW
