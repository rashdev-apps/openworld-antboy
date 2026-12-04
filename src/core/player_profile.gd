class_name PlayerProfile
extends RefCounted

const VERSION: int = 3
const MAX_COUNTER: int = 2_000_000_000

var upgrades: Dictionary[String, int] = {}
var unlocked_powers: Array[String] = []
var garage_vehicles: Array[String] = []
var discovered_zones: Array[String] = []
var unlocked_travel_points: Array[String] = []
var mission_progress: Dictionary[String, int] = {}
var ads_removed: bool = false
var cash: int = 0
var experience: int = 0
var graphics_quality: int = 1
var frame_rate_target: int = 60
var revision: int = 0


func to_json() -> Dictionary:
	return {
		"version": VERSION,
		"upgrades": upgrades.duplicate(),
		"unlocked_powers": unlocked_powers.duplicate(),
		"garage_vehicles": garage_vehicles.duplicate(),
		"discovered_zones": discovered_zones.duplicate(),
		"unlocked_travel_points": unlocked_travel_points.duplicate(),
		"mission_progress": mission_progress.duplicate(),
		"ads_removed": ads_removed,
		"cash": cash,
		"experience": experience,
		"graphics_quality": graphics_quality,
		"frame_rate_target": frame_rate_target,
	}


static func from_json(data: Dictionary) -> PlayerProfile:
	var profile: PlayerProfile = PlayerProfile.new()
	profile.upgrades = _read_counters(data.get("upgrades"))
	profile.unlocked_powers = _read_ids(data.get("unlocked_powers"))
	profile.garage_vehicles = _read_ids(data.get("garage_vehicles"))
	profile.discovered_zones = _read_ids(data.get("discovered_zones"))
	profile.unlocked_travel_points = _read_ids(data.get("unlocked_travel_points"))
	profile.mission_progress = _read_counters(data.get("mission_progress"))
	var saved_entitlement: Variant = data.get("ads_removed", false)
	profile.ads_removed = saved_entitlement is bool and saved_entitlement == true
	profile.cash = bounded_int(data.get("cash"), 0, MAX_COUNTER, 0)
	profile.experience = bounded_int(data.get("experience"), 0, MAX_COUNTER, 0)
	profile.graphics_quality = bounded_int(data.get("graphics_quality"), 0, 2, 1)
	var fps: int = bounded_int(data.get("frame_rate_target"), 30, 120, 60)
	if fps in [30, 60, 90, 120]:
		profile.frame_rate_target = fps
	return profile


static func bounded_int(value: Variant, lower: int, upper: int, fallback: int) -> int:
	if value is int:
		@warning_ignore("unsafe_cast")
		var number: int = value as int
		return clampi(number, lower, upper)
	if value is float:
		@warning_ignore("unsafe_cast")
		var number: float = value as float
		if is_finite(number) and floorf(number) == number:
			return int(clampf(number, float(lower), float(upper)))
	return fallback


static func _read_ids(value: Variant) -> Array[String]:
	var ids: Array[String] = []
	var seen: Dictionary[String, bool] = {}
	if value is Array:
		@warning_ignore("unsafe_cast")
		var entries: Array = value as Array
		for entry: Variant in entries:
			if entry is String:
				var id: String = str(entry)
				if not id.is_empty() and not seen.has(id):
					ids.append(id)
					seen[id] = true
	return ids


static func _read_counters(value: Variant) -> Dictionary[String, int]:
	var counters: Dictionary[String, int] = {}
	if value is Dictionary:
		@warning_ignore("unsafe_cast")
		var entries: Dictionary = value as Dictionary
		for entry: Variant in entries:
			if entry is String:
				var id: String = str(entry)
				if not id.is_empty():
					counters[id] = bounded_int(entries[id], 0, MAX_COUNTER, 0)
	return counters
