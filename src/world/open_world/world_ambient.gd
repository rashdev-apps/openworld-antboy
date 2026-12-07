class_name WorldAmbient
extends Node

const SOUND_PATHS: Array[String] = [
	"res://assets/audio/district_wind.ogg", "res://assets/audio/district_street.ogg",
	"res://assets/audio/district_forest.ogg",
]

var _voices: Array[AudioStreamPlayer] = []
var _district_voice: int = 0
var _underground: bool


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for path: String in SOUND_PATHS:
		var stream: AudioStreamOggVorbis = load(path) as AudioStreamOggVorbis
		if stream == null:
			continue
		stream.loop = true
		var voice: AudioStreamPlayer = AudioStreamPlayer.new()
		voice.bus = &"Ambience"
		voice.stream = stream
		voice.volume_linear = 0.0
		add_child(voice)
		voice.play()
		_voices.append(voice)


func _exit_tree() -> void:
	for voice: AudioStreamPlayer in _voices:
		if is_instance_valid(voice):
			voice.stop()
			voice.stream = null


func set_region(zone: StringName) -> void:
	_underground = zone == &"colony"
	_district_voice = 0
	if zone in [&"city", &"residential", &"market", &"industrial", &"docks"]:
		_district_voice = 1
	elif zone in [&"forest", &"orchard", &"park"]:
		_district_voice = 2


func tick(delta: float) -> void:
	var blend: float = 1.0 - exp(-delta * 1.75)
	for index: int in _voices.size():
		var voice: AudioStreamPlayer = _voices[index]
		var volume: float = 0.27 if index == _district_voice and not _underground else 0.001
		voice.volume_linear = lerpf(voice.volume_linear, volume, blend)
