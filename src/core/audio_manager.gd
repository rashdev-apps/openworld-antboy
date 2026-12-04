extends Node3D

enum SpatialBus { ENGINES, COMBAT, AMBIENCE }

const UI_VOICES: int = 4
const SPATIAL_VOICES_PER_BUS: int = 6
const MASTER: int = 0
const SPATIAL_BUS_NAMES: Array[StringName] = [&"Engines", &"Combat", &"Ambience"]

class VoiceBank:
	var voices: Array[AudioStreamPlayer3D] = []

var _ui_voices: Array[AudioStreamPlayer] = []
var _spatial_banks: Array[VoiceBank] = []
var _mute_reasons: Dictionary[StringName, bool] = {}
var _muted_before_lock: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for index: int in range(UI_VOICES):
		var voice: AudioStreamPlayer = AudioStreamPlayer.new()
		voice.name = "UI_%d" % index
		voice.bus = &"UI"
		add_child(voice)
		_ui_voices.append(voice)
	for bus_name: StringName in SPATIAL_BUS_NAMES:
		var bank: VoiceBank = VoiceBank.new()
		for index: int in range(SPATIAL_VOICES_PER_BUS):
			var voice: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
			voice.name = "%s_%d" % [bus_name, index]
			voice.bus = bus_name
			voice.max_distance = 90.0
			voice.process_mode = Node.PROCESS_MODE_PAUSABLE
			add_child(voice)
			bank.voices.append(voice)
		_spatial_banks.append(bank)


func play_ui(stream: AudioStream, volume_db: float = 0.0) -> bool:
	if stream == null:
		return false
	for voice: AudioStreamPlayer in _ui_voices:
		if not voice.playing:
			voice.stream = stream
			voice.volume_db = volume_db
			voice.play()
			return true
	return false


func play_spatial(
	stream: AudioStream, position_in_world: Vector3, channel: SpatialBus, volume_db: float = 0.0
) -> AudioStreamPlayer3D:
	if DisplayServer.get_name() == "headless" or stream == null or not position_in_world.is_finite():
		return null
	if int(channel) < 0 or int(channel) >= _spatial_banks.size():
		return null
	for voice: AudioStreamPlayer3D in _spatial_banks[channel].voices:
		if not voice.playing:
			voice.global_position = position_in_world
			voice.reset_physics_interpolation()
			voice.stream = stream
			voice.volume_db = volume_db
			voice.play()
			return voice
	return null


func set_mute_reason(reason: StringName, enabled: bool) -> void:
	if enabled:
		if _mute_reasons.is_empty():
			_muted_before_lock = AudioServer.is_bus_mute(MASTER)
		_mute_reasons[reason] = true
		AudioServer.set_bus_mute(MASTER, true)
	elif _mute_reasons.erase(reason) and _mute_reasons.is_empty():
		AudioServer.set_bus_mute(MASTER, _muted_before_lock)
