class_name WorldActivities
extends Node3D

const A = WorldActivity.Action
const R = WorldActivity.Rule
const CIVILIAN: PackedScene = preload("res://src/npcs/civilian.tscn")
const OFFER_DISTANCE: float = 12.0
const MAX_BUSINESS_LEVEL: int = 3
const INCOME_PERIOD: int = 120
const HAZARD_POSITIONS: Array[float] = [103.0, 83.0, 57.0]

var active: WorldActivity
var offers: Array[WorldActivity]
var stop_index: int
var time_left: float
var fuel: float

var _player: Antboy
var _vehicles: VehicleDirector
var _hud: AntboyHUD
var _climate: WorldClimate
var _navigation: WorldNavigation
var _offer: WorldActivity
var _car: SuspensionVehicle
var _start_hull: float
var _start_armor: float
var _start_contacts: int
var _starting_weather: WorldClimate.Weather
var _starting_hour: float
var _battery: float
var _hunger_clock: float
var _airborne: bool
var _park_clock: float
var _left_car: float
var _lamp: SpotLight3D
var _marker: Label3D
var _pickup: MeshInstance3D
var _hazards: Node3D
var _released_rocks: int
var _rescued: Civilian
var _regions: Array[String] = []
var _result_time: float
var _result: String
var _completion_pending: bool


func bind(player: Antboy, vehicles: VehicleDirector, hud: AntboyHUD,
		climate: WorldClimate, navigation: WorldNavigation) -> void:
	_player = player
	_vehicles = vehicles
	_hud = hud
	_climate = climate
	_navigation = navigation
	offers = WorldActivityCatalog.build(navigation.layout)
	for chunk: ChunkDefinition in navigation.layout.chunks:
		var region: String = String(chunk.zone_id)
		if region not in _regions:
			_regions.append(region)
	for landmark: WorldLandmark in navigation.layout.landmarks:
		var region: String = String(landmark.zone)
		if region not in _regions:
			_regions.append(region)
	for offer: WorldActivity in offers:
		_navigation.activity_offers.append(offer.start)
	_hud.world_activity_requested.connect(interact)
	_hud.world_activity_abandoned.connect(_abandon)
	_marker = Label3D.new()
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.no_depth_test = false
	_marker.pixel_size = 0.016
	_marker.outline_size = 11
	_marker.modulate = Color(1.0, 0.86, 0.49)
	_marker.visibility_range_end = 60.0
	add_child(_marker)
	_marker.hide()
	_pickup = _make_pickup()
	add_child(_pickup)
	_pickup.hide()
	_hazards = Node3D.new()
	add_child(_hazards)


func tick(position: Vector3, delta: float) -> void:
	if active == null:
		_update_offer(position, delta)
		return
	if _player.health <= 0.0:
		cancel("Activity ended")
		return
	if _completion_pending:
		_hud.set_activity_display(_result, "Save reward")
		return
	if active.seconds > 0.0:
		time_left -= delta
		if time_left <= 0.0:
			cancel("Time expired · Return to retry")
			return
	if active.rules & R.DRIVE and not _tick_driving(position, delta):
		return
	_tick_conditions(position, delta)
	if active == null:
		return
	_update_stop(position, delta)


func interact() -> void:
	if not _hud.world_input_available():
		return
	if active == null:
		if _offer == null or _offer.start.distance_squared_to(_player.global_position) > OFFER_DISTANCE * OFFER_DISTANCE:
			return
		if _offer.business:
			_manage_business()
		else:
			start(_offer)
		return
	if _completion_pending:
		_claim_reward()
		return
	var stop: WorldActivity.Stop = active.stops[stop_index]
	if _within(stop, _player.global_position):
		match stop.action:
			A.PICKUP:
				_advance()
			A.FOOD:
				_player.powers.recover_energy(52.0)
				_advance()
			A.REPAIR:
				if is_instance_valid(_car):
					_car.activity_engine_scale = 1.0
					_car.receiver.restore()
					if _car is RaycastCar:
						(_car as RaycastCar).repair_assembly()
				_advance()
			A.RESCUE:
				_spawn_rescue(stop.position)
				_advance()
			_:
				_toggle_lamp()
		return
	_toggle_lamp()


func start(offer: WorldActivity) -> bool:
	if active != null or offer.business:
		return false
	var car: SuspensionVehicle = _vehicles.mounted as SuspensionVehicle
	if offer.rules & R.DRIVE and car == null:
		_hud.vehicle_feedback("Board a road vehicle to start")
		return false
	active = offer
	_hud.show_activity_abandon(true)
	stop_index = 0
	time_left = active.seconds
	fuel = 100.0
	_battery = 27.0
	_hunger_clock = 0.0
	_park_clock = 0.0
	_left_car = 0.0
	_released_rocks = 0
	_airborne = false
	_completion_pending = false
	_car = car if offer.rules & R.DRIVE else null
	_starting_weather = _climate.weather
	_starting_hour = _climate.hour
	if _car != null:
		_start_hull = _car.receiver.health
		_start_armor = _car.receiver.armor
		_start_contacts = _car.road_contacts
	if offer.rules & R.RAIN:
		_climate.set_weather(WorldClimate.Weather.RAIN)
	if offer.rules & R.NIGHT:
		_climate.set_hour(22.25)
		_setup_lamp()
	if offer.rules & R.FOREST:
		_climate.set_hour(17.08)
	if offer.rules & R.BREAKDOWN:
		_car.activity_engine_scale = 0.38
	if offer.rules & R.FLOOD:
		_create_flood()
	if offer.id == "broken_bridge":
		_block_bridge(offer.start)
	_update_stop(_player.global_position, 0.0)
	return true


func cancel(message: String = "") -> void:
	if active == null:
		return
	if is_instance_valid(_car):
		_car.activity_engine_scale = 1.0
	if active.rules & R.RAIN:
		_climate.set_weather(_starting_weather)
	if active.rules & (R.NIGHT | R.FOREST):
		_climate.set_hour(_starting_hour)
	for hazard: Node in _hazards.get_children():
		hazard.queue_free()
	if is_instance_valid(_lamp):
		_lamp.queue_free()
		_lamp = null
	if is_instance_valid(_rescued):
		_rescued.queue_free()
		_rescued = null
	active = null
	_car = null
	_completion_pending = false
	_marker.hide()
	_pickup.hide()
	_set_goal(Vector3.INF)
	_result = message
	_result_time = 4.0 if not message.is_empty() else 0.0
	_hud.show_activity_abandon(false)
	_hud.set_activity_display(message, "")


func _abandon() -> void:
	if not _completion_pending:
		cancel("Activity left · Return to retry")


func _update_offer(position: Vector3, delta: float) -> void:
	_offer = null
	var nearest: float = 55.0 * 55.0
	for offer: WorldActivity in offers:
		var distance: float = offer.start.distance_squared_to(position)
		if distance < nearest:
			_offer = offer
			nearest = distance
	_marker.visible = _offer != null and position.y > -3.0
	if _marker.visible:
		_marker.position = _offer.start + Vector3.UP * 2.35
		_marker.text = _offer.title
	_result_time = maxf(0.0, _result_time - delta)
	if _result_time > 0.0:
		_hud.set_activity_display(_result, "")
	elif _offer != null and nearest <= OFFER_DISTANCE * OFFER_DISTANCE:
		if _offer.business:
			var profile: PlayerProfile = SaveManager.get_profile()
			var payout: int = _business_income(profile)
			var price: int = (profile.business_level + 1) * 250
			var heading: String = "Business Owner · $" + str(profile.cash)
			if payout > 0:
				_hud.set_activity_display("%s\nShop earnings $%d" % [heading, payout], "Collect earnings")
			elif profile.business_level < MAX_BUSINESS_LEVEL:
				_hud.set_activity_display("%s\n%s $%d" % [heading, "Buy the shop" if profile.business_level == 0 else "Upgrade the shop", price],
					"Buy shop" if profile.business_level == 0 else "Upgrade shop")
			else:
				_hud.set_activity_display("%s\nShop fully upgraded" % heading, "")
		else:
			_hud.set_activity_display("%s\n%s · Earn $%d" % [_offer.title, "Job" if _offer.job else "Challenge", _offer.reward],
				"Start job" if _offer.job else "Start challenge")
	else:
		_hud.set_activity_display("", "")


func _tick_driving(position: Vector3, delta: float) -> bool:
	if not is_instance_valid(_car) or _car.state == BaseVehicle.State.WRECKED:
		cancel("Vehicle wrecked · Return to retry")
		return false
	if _vehicles.mounted != _car:
		_left_car += delta
		if _left_car > 6.0:
			cancel("Vehicle abandoned · Return to retry")
			return false
	else:
		_left_car = 0.0
	if active.rules & R.CLEAN and (_car.receiver.health < _start_hull or _car.receiver.armor < _start_armor):
		cancel("Vehicle damaged · Return to retry")
		return false
	if active.id == "parking" and _car.road_contacts > _start_contacts:
		cancel("Parking contact · Return to retry")
		return false
	if active.id == "wooden_bridge" and position.y < -0.45:
		cancel("The vehicle fell off the bridge")
		return false
	if active.rules & R.FUEL:
		fuel = maxf(0.0, fuel - delta * (0.95 + absf(_car.command.throttle) * 1.05 + (0.85 if _car.command.boost else 0.0)))
		if fuel == 0.0:
			cancel("Out of fuel · Return to retry")
			return false
	if active.id == "stunt" and _car.linear_velocity.y > 1.1 and not _car.has_ground_contact():
		_airborne = true
	return true


func _tick_conditions(position: Vector3, delta: float) -> void:
	if active.rules & R.HUNGER:
		_hunger_clock += delta
		if _hunger_clock > 0.55:
			_player.powers.drain_energy(2.25)
			_hunger_clock = 0.0
			if _player.powers.energy <= 0.0:
				cancel("Energy depleted · Return to retry")
				return
	if is_instance_valid(_lamp):
		if _lamp.visible:
			_battery = maxf(0.0, _battery - delta)
			if _battery <= 0.0:
				_lamp.hide()
		_lamp.global_transform = _player.view.camera.global_transform
	if active.rules & R.FOREST and _climate.hour >= 18.6:
		cancel("Night reached the forest")
		return
	if active.rules & R.ROCKS:
		_tick_rocks(position)


func _update_stop(position: Vector3, delta: float) -> void:
	var stop: WorldActivity.Stop = active.stops[stop_index]
	var near: bool = _within(stop, position)
	var guided: bool = stop.position.is_finite() and not stop.hidden
	var marker_visible: bool = guided or (stop.position.is_finite() and position.distance_squared_to(stop.position) < 14.0 * 14.0)
	_set_goal(stop.position if guided else Vector3.INF)
	_marker.visible = marker_visible
	if marker_visible:
		_marker.position = stop.position + Vector3.UP * 1.85
		_marker.text = "Stop here" if stop.action == A.PARK else ("Collect" if stop.action == A.PICKUP else active.title)
	_pickup.visible = marker_visible and stop.action in [A.PICKUP, A.FOOD, A.REPAIR, A.RESCUE]
	if stop.action == A.RESCUE and marker_visible:
		_spawn_rescue(stop.position, false)
		_pickup.hide()
	if active.id == "taxi" and stop_index == 0 and position.distance_squared_to(stop.position) < 22.0 * 22.0:
		_spawn_rescue(stop.position + Vector3.RIGHT * 7.5, false)
	if _pickup.visible:
		_pickup.position = stop.position + Vector3.UP * 0.45
		_pickup.rotation.y += delta * 1.5
	var prompt: String = ""
	var hint: String = stop.hint
	var rider_ready: bool = _car == null or _vehicles.mounted == _car
	match stop.action:
		A.REACH:
			var escort_here: bool = not is_instance_valid(_rescued) or _rescued.global_position.distance_squared_to(position) < 36.0
			if near and rider_ready and escort_here:
				_advance()
				return
		A.PARK:
			var aligned: bool = active.id != "parking" or (_car != null and absf(_car.heading().dot(Vector3.RIGHT)) > 0.91)
			if near and aligned and rider_ready and _car != null and _car.speed_kph() < 3.0:
				_park_clock += delta
				if _park_clock >= 0.9:
					_advance()
					return
			else:
				_park_clock = 0.0
		A.LAND:
			if near and rider_ready and _airborne and _car.has_ground_contact():
				_advance()
				return
		A.REGIONS:
			var visits: int = 0
			for zone: String in _regions:
				if zone in _navigation.discovered:
					visits += 1
			hint = "Regions visited · %d/%d" % [visits, _regions.size()]
			if visits == _regions.size():
				_advance()
				return
		_:
			if near:
				prompt = "Help hiker" if stop.action == A.RESCUE else ("Repair" if stop.action == A.REPAIR else "Collect")
	if prompt.is_empty() and is_instance_valid(_lamp) and _battery > 0.0:
		prompt = "Flashlight off" if _lamp.visible else "Flashlight on"
	var status: String = "%d/%d" % [stop_index + 1, active.stops.size()]
	if active.seconds > 0.0:
		status += "     %ds" % ceili(time_left)
	if active.rules & R.FUEL:
		status += "     Fuel %d%%" % ceili(fuel)
	if is_instance_valid(_lamp):
		status += "     Light %ds" % ceili(_battery)
	if guided:
		status += "     %dm" % roundi(position.distance_to(stop.position))
	if _left_car > 0.0:
		hint = "Return to your vehicle"
	_hud.set_activity_display("%s   %s\n%s" % [active.title, status, hint], prompt)


func _advance() -> void:
	if active.id == "taxi" and stop_index == 0 and is_instance_valid(_rescued):
		_rescued.queue_free()
		_rescued = null
	stop_index += 1
	_park_clock = 0.0
	if stop_index < active.stops.size():
		return
	if active.rules & R.SHORTCUT:
		var found: bool = false
		for path: WorldShortcut in _navigation.layout.shortcuts:
			if path.id in _navigation.discovered and path.discovery_point.distance_squared_to(active.stops[0].position) < 0.25:
				found = true
				break
		if not found:
			cancel("Drive through the hidden trail to complete it")
			return
	_claim_reward()


func _claim_reward() -> void:
	var profile: PlayerProfile = SaveManager.get_profile()
	var completions: int = profile.activity_progress.get(active.id, 0)
	@warning_ignore("integer_division")
	var pay: int = active.reward if active.job or completions == 0 else maxi(1, active.reward / 3)
	profile.activity_progress[active.id] = mini(PlayerProfile.MAX_COUNTER, completions + 1)
	profile.cash = mini(PlayerProfile.MAX_COUNTER, profile.cash + pay)
	@warning_ignore("integer_division")
	profile.experience = mini(PlayerProfile.MAX_COUNTER, profile.experience + maxi(1, pay / 3))
	if SaveManager.commit_profile(profile) != OK:
		_completion_pending = true
		_result = "Reward pending · Try saving again"
		return
	cancel("%s complete · +$%d" % [active.title, pay])


func _manage_business() -> void:
	var profile: PlayerProfile = SaveManager.get_profile()
	var income: int = _business_income(profile)
	var now: int = int(Time.get_unix_time_from_system())
	if income > 0:
		profile.cash = mini(PlayerProfile.MAX_COUNTER, profile.cash + income)
		profile.business_collection_time = now
	elif profile.business_level < MAX_BUSINESS_LEVEL:
		var price: int = (profile.business_level + 1) * 250
		if profile.cash < price:
			_hud.vehicle_feedback("Need $%d to invest in the shop" % price)
			return
		profile.cash -= price
		profile.business_level += 1
		profile.business_collection_time = now
	else:
		return
	if SaveManager.commit_profile(profile) == OK:
		_result_time = 3.5
		_result = "Collected $%d" % income if income > 0 else "Shop level %d · Earns while you explore" % profile.business_level
	else:
		_hud.vehicle_feedback("Could not save the shop")


func _business_income(profile: PlayerProfile) -> int:
	if profile.business_level <= 0 or profile.business_collection_time <= 0:
		return 0
	var elapsed: int = int(Time.get_unix_time_from_system()) - profile.business_collection_time
	@warning_ignore("integer_division")
	return clampi(elapsed, 0, 28_800) / INCOME_PERIOD * 20 * profile.business_level


func _within(stop: WorldActivity.Stop, position: Vector3) -> bool:
	if not stop.position.is_finite():
		return false
	var offset: Vector3 = position - stop.position
	return absf(offset.y) < 1.9 and offset.slide(Vector3.UP).length_squared() <= stop.radius * stop.radius


func _set_goal(point: Vector3) -> void:
	if point == _navigation.activity_goal:
		return
	_navigation.activity_goal = point
	_navigation.activity_changed.emit()


func _toggle_lamp() -> void:
	if is_instance_valid(_lamp) and _battery > 0.0:
		_lamp.visible = not _lamp.visible


func _setup_lamp() -> void:
	_lamp = SpotLight3D.new()
	_lamp.light_energy = 2.4
	_lamp.spot_range = 33.0
	_lamp.spot_angle = 31.0
	_lamp.shadow_enabled = false
	add_child(_lamp)
	_lamp.hide()


func _spawn_rescue(point: Vector3, follow: bool = true) -> void:
	if is_instance_valid(_rescued):
		if follow:
			_rescued.escort_target = _player
		return
	_rescued = CIVILIAN.instantiate() as Civilian
	_rescued.position = point + Vector3.UP * 0.35
	_rescued.pace = 2.2
	if follow:
		_rescued.escort_target = _player
	_rescued.add_to_group(&"activity_rescue")
	add_child(_rescued)


func _tick_rocks(player_position: Vector3) -> void:
	if _released_rocks >= HAZARD_POSITIONS.size():
		return
	var strike: Vector3 = Vector3(-896, 0, -256.0 + HAZARD_POSITIONS[_released_rocks])
	if strike.distance_squared_to(player_position) > 20.0 * 20.0:
		return
	var rock: RigidBody3D = RigidBody3D.new()
	rock.position = strike + Vector3(8 if _released_rocks % 2 == 0 else -8, 6.5, 0)
	rock.mass = 110.0
	rock.collision_mask = 39
	rock.collision_layer = 4
	var collider: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.81
	collider.shape = sphere
	rock.add_child(collider)
	var visual: MeshInstance3D = _primitive(Vector3(1.55, 1.40, 1.4), Color("#686d64"))
	visual.rotation = Vector3(0.29, 0.67, 0.21)
	rock.add_child(visual)
	_hazards.add_child(rock)
	rock.linear_velocity = (strike - rock.global_position).slide(Vector3.UP) * 0.9
	rock.angular_velocity = Vector3(0.3, 0.2, 3.4)
	_released_rocks += 1


func _create_flood() -> void:
	var pool: MeshInstance3D = _primitive(Vector3(17, 0.12, 37), Color(0.15, 0.34, 0.39, 1.0))
	pool.position = Vector3(-896, 0.13, 653)
	_hazards.add_child(pool)
	_block_road(Vector3(-896, .44, 672), Vector3(10.5, .88, .49))
	_block_road(Vector3(-896, .44, 634), Vector3(10.5, .88, .49))


func _block_bridge(start_position: Vector3) -> void:
	_block_road(Vector3(start_position.x + 18.5, 0.52, start_position.z - 16.0), Vector3(.52, 1.04, 4.8))


func _block_road(where: Vector3, dimensions: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.position = where
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = dimensions
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	body.add_child(_primitive(dimensions, Color("#b97b39")))
	_hazards.add_child(body)


func _make_pickup() -> MeshInstance3D:
	var item: MeshInstance3D = _primitive(Vector3(.63, .45, .48), Color("#d28e42"))
	item.rotation.z = 0.11
	var lid: MeshInstance3D = _primitive(Vector3(.65, .09, .50), Color("#f3d793"))
	lid.position.y = .24
	item.add_child(lid)
	return item


func _primitive(dimensions: Vector3, color: Color) -> MeshInstance3D:
	var box: BoxMesh = BoxMesh.new()
	box.size = dimensions
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.72
	box.material = paint
	var model: MeshInstance3D = MeshInstance3D.new()
	model.mesh = box
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model
