extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")
var _failed: bool
var _world: Node3D
var _player: Antboy
var _vehicles: VehicleDirector
var _activities: WorldActivities
var _nav: WorldNavigation


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = WORLD.instantiate() as Node3D
	add_child(_world)
	_player = _world.get_node("Antboy") as Antboy
	_vehicles = _world.get_node("Vehicles") as VehicleDirector
	_activities = _world.get_node("Activities") as WorldActivities
	_nav = _world.get_node("Navigation") as WorldNavigation
	await _ticks(60)
	_check(_activities.offers.size() == 38, "All 38 optional challenges and jobs are registered")
	await _check_map()
	await _check_foot_activity()
	await _check_survival()
	await _check_vehicle_activity()
	_check_business()
	_world.queue_free()
	await get_tree().process_frame
	print("OPTIONAL ACTIVITIES ", "FAILED" if _failed else "PASSED")
	get_tree().quit(1 if _failed else 0)


func _check_map() -> void:
	var map: WorldMapHUD = _world.get_node("WorldMapHUD/Root") as WorldMapHUD
	var full: WorldMapCanvas = map.get_node("%Map") as WorldMapCanvas
	map.open_map()
	full.underground = true
	map.call(&"_activate", &"center")
	_check(not full.underground and full.tracker.distance_to(_player.global_position) < 2.0,
		"My location uses the player's surface layer and live position")
	map.close_map()
	var route: WorldShortcut = _nav.layout.shortcuts[0]
	_check(route.id not in _nav.discovered, "Hidden route starts undiscovered")
	_nav.tick(route.discovery_point, &"ridge", 1.0)
	_check(route.id in _nav.discovered and route.id in SaveManager.get_profile().discovered_zones,
		"Finding a shortcut updates the map and persists its discovery")
	_nav.set_waypoint(route.points[route.points.size() - 1], route.points[0])
	_check(_nav.route_length > 0.0 and _nav.route_length < 400.0, "Discovered route connects to the public road graph")


func _check_foot_activity() -> void:
	var treasure: WorldActivity = _offer("treasure")
	var before: int = SaveManager.get_profile().cash
	_player.relocate_to_ground(treasure.start)
	for index: int in 200:
		if WorldStreamer.is_detail_loaded(WorldStreamer.world_to_chunk(treasure.start)):
			break
		await get_tree().process_frame
	await _ticks(14)
	_press_activity()
	_check(_activities.active == treasure and not _nav.activity_goal.is_finite(), "HUD starts a hidden treasure challenge without exposing the cache")
	var cache: WorldActivity.Stop = treasure.stops[0]
	_player.relocate_to_ground(cache.position)
	await _ticks(14)
	_press_activity()
	var profile: PlayerProfile = SaveManager.get_profile()
	_check(_activities.active == null and profile.cash == before + treasure.reward and profile.activity_progress.has("treasure"),
		"Collecting a cache pays once and saves the completion")
	_check(not _activities.start(_offer("time_trial")), "Vehicle challenge requires a road vehicle")


func _press_activity() -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.physical_keycode = KEY_H
		event.pressed = pressed
		get_viewport().push_input(event)


func _check_survival() -> void:
	var climate: WorldClimate = _world.get_node("Climate") as WorldClimate
	var daytime: float = climate.hour
	_check(_activities.start(_offer("night_walk")) and climate.night, "Night exploration starts after dark")
	_activities.tick(_player.global_position, .16)
	_activities.interact()
	var lamp: SpotLight3D
	for child: Node in _activities.get_children():
		if child is SpotLight3D:
			lamp = child as SpotLight3D
	_check(lamp != null and lamp.visible, "Night exploration has a switchable flashlight")
	_activities.tick(_player.global_position, 28.0)
	_check(lamp != null and not lamp.visible, "Flashlight turns off when its battery runs out")
	_activities.cancel()
	_check(is_equal_approx(climate.hour, daytime) and not climate.night, "Ending the activity restores the previous time")
	var food: WorldActivity = _offer("food")
	_player.relocate_to_ground(food.stops[0].position)
	_activities.start(food)
	var before: float = _player.powers.energy
	_activities.tick(_player.global_position, .6)
	var drained: float = _player.powers.energy
	_activities.interact()
	_check(drained < before and _player.powers.energy > drained and _activities.stop_index == 1,
		"Food shortage drains energy and supplies replenish it")
	_activities.cancel()


func _check_vehicle_activity() -> void:
	var car: RaycastCar = _vehicles.get_node("ScoutCoupe") as RaycastCar
	var beside: Vector3 = car.left_exit.global_position
	_player.relocate_to_ground(Vector3(beside.x, 0.12, beside.z))
	await _ticks(9)
	_vehicles.interact()
	await _ticks(32)
	_check(_vehicles.mounted == car, "Challenge test boards the coupe through the vehicle director")
	_check(_activities.start(_offer("fuel")), "Fuel Crisis starts while driving")
	_activities.tick(_player.global_position, 3.0)
	_check(_activities.fuel < 100.0 and _activities.time_left < 90.0, "Driving challenge tracks fuel and elapsed time")
	_activities.cancel()
	_check(_activities.start(_offer("breakdown")) and car.activity_engine_scale < 0.5, "Breakdown limits engine power")
	_activities.cancel()
	_check(is_equal_approx(car.activity_engine_scale, 1.0), "Leaving a breakdown restores ordinary driving")
	var climate: WorldClimate = _world.get_node("Climate") as WorldClimate
	var previous_weather: WorldClimate.Weather = climate.weather
	_check(_activities.start(_offer("rain_trial")) and climate.weather == WorldClimate.Weather.RAIN,
		"Heavy Rainfall changes weather for the drive")
	await _ticks(13)
	_check(car.surface_grip < 1.0, "Wet roads reduce grip")
	car.receiver.hit(7.0)
	_activities.tick(_player.global_position, 0.16)
	_check(_activities.active == null and climate.weather == previous_weather, "Damage fails a clean drive and restores weather")
	_vehicles.release_for_travel()


func _check_business() -> void:
	var profile: PlayerProfile = SaveManager.get_profile()
	profile.cash = 1000
	_check(SaveManager.commit_profile(profile) == OK, "Business test funds persist")
	var business: WorldActivity = _offer("business")
	_player.relocate_to_ground(business.start)
	_activities.tick(_player.global_position, 5.0)
	_activities.interact()
	profile = SaveManager.get_profile()
	_check(profile.business_level == 1 and profile.cash == 750, "Shop purchase debits the saved wallet")
	profile.business_collection_time -= 240
	_check(SaveManager.commit_profile(profile) == OK, "Shop clock survives a save reload")
	_activities.tick(_player.global_position, 5.0)
	_activities.interact()
	profile = SaveManager.get_profile()
	_check(profile.cash == 790, "Shop pays collected passive earnings")


func _offer(id: String) -> WorldActivity:
	for item: WorldActivity in _activities.offers:
		if item.id == id:
			return item
	return null


func _ticks(count: int) -> void:
	for tick: int in count:
		await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	print(("PASS " if condition else "FAIL ") + description)
	_failed = _failed or not condition
