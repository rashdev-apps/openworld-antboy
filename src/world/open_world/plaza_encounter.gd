class_name PlazaEncounter
extends Node3D

signal respawn_requested

const OFFICER_ART: PackedScene = preload("res://assets/models/plaza_officer.glb")
const ENEMY: PackedScene = preload("res://src/npcs/plaza_enemy.tscn")
const PLAZA: Vector3 = Vector3(161.4, 0.0, 151.3)
const RAIDER_POSITIONS: Array[Vector3] = [
	Vector3(162.5, 0.15, 147.0), Vector3(170.5, 0.15, 145.5), Vector3(171.0, 0.15, 155.0)
]
const OFFICER_POSITIONS: Array[Vector3] = [
	Vector3(141.8, 0.15, 145.5), Vector3(143.9, 0.15, 143.5)
]

var _player: Antboy
var _hud: AntboyHUD
var _raiders: Array[PlazaEnemy] = []
var _officers: Array[PlazaEnemy] = []
var _ground_ready: bool
var _raiders_left: int
var _police_left: int
var _clears: int
var _leave_clock: float
var _retry: float
var _wait_for_return: bool


func bind(player: Antboy, fleet: VehicleDirector, hud: AntboyHUD) -> void:
	_player = player
	_hud = hud
	_player.defeated.connect(_on_defeated)
	_clears = SaveManager.get_profile().mission_progress.get("civic_plaza_lockdown", 0)
	for slot: int in range(RAIDER_POSITIONS.size()):
		var raider: PlazaEnemy = _create_enemy(fleet)
		raider.defeated.connect(_raider_defeated)
		_raiders.append(raider)
	for slot: int in range(OFFICER_POSITIONS.size()):
		var officer: PlazaEnemy = _create_enemy(fleet, OFFICER_ART)
		officer.defeated.connect(_officer_defeated)
		_officers.append(officer)
	WantedManager.dispatch_requested.connect(_dispatch_police)
	WantedManager.stars_changed.connect(_update_stars)
	_update_stars(0, WantedManager.stars)
	_intro()


func _create_enemy(fleet: VehicleDirector, art: PackedScene = null) -> PlazaEnemy:
	var enemy: PlazaEnemy = ENEMY.instantiate() as PlazaEnemy
	if art != null:
		enemy.art = art
	enemy.bind_player(_player, fleet)
	add_child(enemy)
	return enemy


func set_ground_ready(ready: bool) -> void:
	if ready == _ground_ready:
		return
	_ground_ready = ready
	if ready and _retry == 0.0 and _raiders_left == 0 and not _wait_for_return:
		_intro()


func _intro() -> void:
	_hud.set_objective("CIVIC PLAZA LOCKDOWN", "Approach the marked plaza")


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	if _retry > 0.0:
		_retry = maxf(0.0, _retry - delta)
		if _retry == 0.0:
			respawn_requested.emit()
		return
	if not _ground_ready or _player.health <= 0.0:
		return
	var distance: float = (_player.global_position - PLAZA).slide(Vector3.UP).length()
	if _wait_for_return and distance > 22.0:
		_wait_for_return = false
		if _raiders_left == 0:
			_hud.set_objective("CIVIC PLAZA LOCKDOWN", "Return to the plaza to replay")
	if _raiders_left == 0 and not _wait_for_return and distance < 9.5 			and absf(_player.global_position.y) < 3.5 and (_player.is_physics_processing() or _player.riding):
		_deploy_wave()
	if distance > 58.0:
		_leave_clock += delta
		if _leave_clock > 4.5 and (_raiders_left > 0 or _police_left > 0):
			_reset_wave()
			WantedManager.clear_heat()
			_hud.set_objective("CIVIC PLAZA LOCKDOWN", "Return to the plaza to retry")
	else:
		_leave_clock = 0.0


func _deploy_wave() -> void:
	_raiders_left = 3 if _clears > 0 else 2
	for index: int in _raiders_left:
		var style: PlazaEnemy.Role = PlazaEnemy.Role.SPITTER if index == 1 else PlazaEnemy.Role.BRAWLER
		_raiders[index].deploy(RAIDER_POSITIONS[index], style, _clears > 1)
	_update_objective()
	for node: Node in get_tree().get_nodes_in_group(&"civilians"):
		var civilian: Civilian = node as Civilian
		if civilian != null:
			civilian.flee_from(PLAZA)


func _raider_defeated() -> void:
	_raiders_left = maxi(0, _raiders_left - 1)
	WantedManager.report_incident(12.5, _player.global_position)
	if _raiders_left > 0:
		_update_objective()
		return
	_wait_for_return = true
	_clears += 1
	_player.restore_health()
	var profile: PlayerProfile = SaveManager.get_profile()
	profile.cash = mini(profile.cash + 150, PlayerProfile.MAX_COUNTER)
	profile.mission_progress["civic_plaza_lockdown"] = _clears
	var saved: Error = SaveManager.commit_profile(profile)
	_hud.set_objective("PLAZA SECURED", "+150 cash · Leave the plaza to replay" if saved == OK else "Leave the plaza to replay")
	_player.action_feedback.emit("Lockdown cleared")


func _update_objective() -> void:
	_hud.set_objective("CIVIC PLAZA LOCKDOWN", "%d raiders left" % _raiders_left)


func _dispatch_police(_unit: WantedManager.Unit, incident: Vector3) -> void:
	if _player == null or not _ground_ready or WantedManager.stars < 2 or _police_left != 0:
		return
	if incident.distance_to(PLAZA) > 48.0 or _player.global_position.distance_to(PLAZA) > 42.0:
		return
	_police_left = _officers.size()
	for index: int in _officers.size():
		_officers[index].deploy(OFFICER_POSITIONS[index], PlazaEnemy.Role.OFFICER, false)
	_player.action_feedback.emit("Police approaching · Break away or fight")


func _officer_defeated() -> void:
	_police_left = maxi(0, _police_left - 1)


func _update_stars(_previous: int, stars: int) -> void:
	_hud.set_wanted(stars)
	if stars == 0:
		for officer: PlazaEnemy in _officers:
			officer.deactivate()
		_police_left = 0


func _on_defeated() -> void:
	_reset_wave()
	_hud.set_external_input_blocked(true)
	_hud.set_objective("ANTBOY DOWN", "Returning to the Civic Plaza checkpoint")
	_retry = 1.25


func _reset_wave() -> void:
	for enemy: PlazaEnemy in _raiders:
		enemy.deactivate()
	for officer: PlazaEnemy in _officers:
		officer.deactivate()
	_raiders_left = 0
	_police_left = 0
	_leave_clock = 0.0
