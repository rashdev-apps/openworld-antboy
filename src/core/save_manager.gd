extends Node

signal profile_saved(revision: int)

const PRIMARY: String = "antboy-profile.json"
const BACKUP: String = "antboy-profile.backup.json"
const MAX_SAVE_BYTES: int = 1_048_576

var _profile: PlayerProfile = PlayerProfile.new()
var _persisted: bool = false
var _write_error: Error = OK


func _ready() -> void:
	_load_profile()


func get_profile() -> PlayerProfile:
	var copy: PlayerProfile = PlayerProfile.from_json(_profile.to_json())
	copy.revision = _profile.revision
	return copy


func has_ads_removed() -> bool:
	return _profile.ads_removed


func commit_profile(candidate: PlayerProfile) -> Error:
	if _write_error != OK:
		return _write_error
	if candidate == null or candidate.revision != _profile.revision:
		return ERR_INVALID_DATA
	var next: PlayerProfile = PlayerProfile.from_json(candidate.to_json())
	var content: String = JSON.stringify(next.to_json(), "\t")
	if content.to_utf8_buffer().size() > MAX_SAVE_BYTES:
		return ERR_OUT_OF_MEMORY
	if _persisted:
		var backup_error: Error = _write_atomic(BACKUP, JSON.stringify(_profile.to_json(), "\t"))
		if backup_error != OK:
			return backup_error
	var result: Error = _write_atomic(PRIMARY, content)
	if result != OK:
		return result
	next.revision = _profile.revision + 1
	_profile = next
	_persisted = true
	profile_saved.emit(_profile.revision)
	return OK


func _load_profile() -> void:
	var primary: Dictionary = _read_json(PRIMARY)
	var version: int = _schema(primary)
	if version > PlayerProfile.VERSION:
		_write_error = ERR_UNAVAILABLE
		push_warning("A newer version of Antboy Simulator owns the saved profile.")
		return
	if version >= 1:
		_profile = PlayerProfile.from_json(primary)
		_persisted = true
		return
	var backup: Dictionary = _read_json(BACKUP)
	var backup_version: int = _schema(backup)
	if backup_version >= 1 and backup_version <= PlayerProfile.VERSION:
		_profile = PlayerProfile.from_json(backup)
		_persisted = true
		push_warning("Loaded Antboy Simulator profile from its backup.")
		return
	if FileAccess.file_exists("user://" + PRIMARY) or FileAccess.file_exists("user://" + BACKUP):
		_write_error = ERR_FILE_CORRUPT
		push_warning("The saved profile and backup could not be read. Existing files are preserved.")


func _schema(data: Dictionary) -> int:
	return PlayerProfile.bounded_int(data.get("version"), 0, PlayerProfile.MAX_COUNTER, 0)


func _read_json(filename: String) -> Dictionary:
	var file: FileAccess = FileAccess.open("user://" + filename, FileAccess.READ)
	if file == null or file.get_length() > MAX_SAVE_BYTES:
		return {}
	var parser: JSON = JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {}
	var value: Variant = parser.data
	if value is Dictionary:
		@warning_ignore("unsafe_cast")
		return value as Dictionary
	return {}


func _write_atomic(filename: String, content: String) -> Error:
	var temp: String = filename + ".tmp"
	var file: FileAccess = FileAccess.open("user://" + temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	if not file.store_string(content):
		return ERR_FILE_CANT_WRITE
	file.flush()
	var write_result: Error = file.get_error()
	file.close()
	if write_result != OK:
		return write_result
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return DirAccess.get_open_error()
	return dir.rename(temp, filename)
