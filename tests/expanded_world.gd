extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")
var _failed: bool


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var world: Node3D = WORLD.instantiate() as Node3D
	add_child(world)
	var player: Antboy = world.get_node("Antboy") as Antboy
	var navigation: WorldNavigation = world.get_node("Navigation") as WorldNavigation
	var traffic: CityTraffic = world.get_node("Traffic") as CityTraffic
	for tick: int in range(1400):
		if player.is_physics_processing():
			break
		await get_tree().process_frame
	_check(player.is_physics_processing(), "Expanded world starts at Civic Plaza")
	_check(navigation.layout.chunks.size() == 56, "All 56 sectors are in the streaming manifest")
	_check(navigation.layout.surface_atlas.get_size().is_equal_approx(navigation.layout.bounds.size),
		"Expanded map atlas matches the world bounds")
	player.relocate_to_ground(Vector3(156.0, 0.18, 158.0))
	await _frames(12)
	var conversation: DistrictDialogue
	for child: Node in world.get_children():
		if child is DistrictDialogue:
			conversation = child as DistrictDialogue
			break
	_check(conversation != null, "Open world has a dialogue controller")
	if conversation != null:
		await _check_dialogue(conversation)
	await _check_traffic(traffic)
	await _check_traffic_grab(traffic, player)
	await _check_traffic_boarding(traffic, player, world.get_node("Vehicles") as VehicleDirector)
	await _check_traffic_impact(traffic, player)

	var lookout: WorldLandmark = navigation.layout.landmark(&"lookout")
	navigation.set_waypoint(lookout.arrival, player.global_position)
	_check(navigation.route_length > 1000.0, "Road graph reaches Pine Ridge from Civic Plaza")
	player.relocate_to_ground(lookout.arrival)
	var ridge: Vector2i = WorldStreamer.world_to_chunk(lookout.arrival)
	for tick: int in range(1400):
		if WorldStreamer.is_detail_loaded(ridge):
			break
		await get_tree().process_frame
	await _frames(12)
	var sector: Node3D = WorldStreamer.get_chunk(ridge)
	_check(sector != null and WorldStreamer.is_detail_loaded(ridge), "Pine Ridge loads with detail and collisions")
	_check(sector != null and sector.get_node_or_null("DistrictDressing") is ProtonScatter,
		"Pine Ridge streams its ProtonScatter dressing")
	if sector != null:
		var patch: Node = sector.get_node_or_null("DistrictDressing")
		_check(patch != null and not patch.find_children("*", "MultiMeshInstance3D", true, false).is_empty(),
			"ProtonScatter creates instanced geometry in the streamed district")
	_check(navigation.layout.generation != null and navigation.layout.shortcuts.size() >= 20,
		"Seeded district settings and hidden routes are present")
	_check_canal(player, navigation.layout)
	world.queue_free()
	await get_tree().process_frame
	print("EXPANDED WORLD ", "FAILED" if _failed else "PASSED")
	get_tree().quit(1 if _failed else 0)


func _check_dialogue(conversation: DistrictDialogue) -> void:
	var press: InputEventAction = InputEventAction.new()
	press.action = &"npc_interact"
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(4)
	@warning_ignore("unsafe_cast")
	var panel: Control = conversation.get("_screen") as Control
	_check(get_tree().paused and panel.visible, "Nearby guide opens dialogue and locks gameplay")
	@warning_ignore("unsafe_cast")
	var choices: VBoxContainer = conversation.get("_choices") as VBoxContainer
	var options: bool = choices.get_child_count() == 3
	_check(options, "Dialogue Manager returns the three Civic Plaza response choices")
	if options:
		var button: Button = choices.get_child(0) as Button
		button.pressed.emit()
		await _frames(3)
		@warning_ignore("unsafe_cast")
		var line: Label = conversation.get("_text") as Label
		_check("westbound road" in line.text, "Selecting a response resolves its branch")
		var next: Button = choices.get_child(0) as Button
		next.pressed.emit()
		await _frames(3)
		_check(not get_tree().paused and not panel.visible, "Finishing dialogue restores gameplay immediately")
	if get_tree().paused:
		conversation.call(&"_finish")


func _check_traffic(traffic: CityTraffic) -> void:
	var paint_colors: Dictionary[Color, bool] = {}
	var painted_models: Dictionary[String, bool] = {}
	var all_diffuse: bool = true
	for child: Node in traffic.get_children():
		if not child is AnimatableBody3D:
			continue
		for visual: Node in child.find_children("*", "MeshInstance3D", true, false):
			var mesh: MeshInstance3D = visual as MeshInstance3D
			for surface: int in mesh.mesh.get_surface_count():
				var source: Material = mesh.mesh.surface_get_material(surface)
				if source == null or not SurfaceMaterials.ROAD_BODY_COLORS.has(source.resource_name):
					continue
				var finish: StandardMaterial3D = mesh.get_active_material(surface) as StandardMaterial3D
				all_diffuse = all_diffuse and finish != null and finish.metallic == 0.0 and finish.specular_mode == BaseMaterial3D.SPECULAR_DISABLED
				if finish != null:
					paint_colors[finish.albedo_color] = true
					painted_models[str(child.get_meta(&"traffic_name"))] = true
	_check(all_diffuse and paint_colors.size() == 5 and painted_models.size() == 3,
		"Five paints cover the coupe, van and truck body panels without specular washout")
	var car: AnimatableBody3D
	for child: Node in traffic.get_children():
		if child is AnimatableBody3D and (child as AnimatableBody3D).visible:
			car = child as AnimatableBody3D
			break
	_check(car != null, "A road car is visible in the Civic Plaza area")
	if car == null:
		return
	var model: MeshInstance3D
	for child: Node in car.find_children("*", "MeshInstance3D", true, false):
		model = child as MeshInstance3D
		break
	var colored: bool = false
	if model != null:
		for i: int in model.mesh.get_surface_count():
			var material: StandardMaterial3D = model.get_active_material(i) as StandardMaterial3D
			colored = colored or (material != null and material.resource_name == "TrafficBody" and material.albedo_color != Color.WHITE)
	_check(colored, "Traffic uses distinct body paint instead of the generic material")
	traffic.external_collision(car, 15.0)
	await _frames(3)
	_check(not car.visible and get_tree().get_node_count_in_group(&"car_crash_effects") > 0,
		"Crash replaces the driven car with a wreck and spawns the blast")
	var blast_correct: bool = false
	for item: Node in get_tree().get_nodes_in_group(&"car_crash_effects"):
		var effect: Node3D = item as Node3D
		var fire: MeshInstance3D = effect.get_node("FireCore") as MeshInstance3D
		blast_correct = blast_correct or (fire.is_visible_in_tree() and effect.global_position.distance_to(car.global_position) < 8.0)
	_check(blast_correct, "Crash fireball appears at the actual impact location")
	await _frames(810)
	var effects_gone: bool = get_tree().get_node_count_in_group(&"car_crash_effects") == 0
	var wreck_present: bool = false
	for child: Node in traffic.get_children():
		wreck_present = wreck_present or child is RigidBody3D
	_check(effects_gone and not wreck_present, "Traffic wreck and blast clean up on schedule")


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _check_traffic_grab(traffic: CityTraffic, player: Antboy) -> void:
	for child: Node in traffic.get_children():
		var car: AnimatableBody3D = child as AnimatableBody3D
		if car == null or not car.visible:
			continue
		var beside: Vector3 = car.global_position + car.global_basis.x * 2.4
		player.relocate_to_ground(Vector3(beside.x, 0.05, beside.z))
		await _frames(5)
		player.queue_action(Antboy.Action.GRAB)
		await _frames(3)
		_check(player.powers.holding and not car.visible, "Grab also picks up moving road traffic")
		player.queue_action(Antboy.Action.GRAB)
		await _frames(3)
		_check(not player.powers.holding, "A grabbed traffic car can be thrown")
		return
	_check(false, "Road traffic is available for a pickup")


func _check_traffic_boarding(traffic: CityTraffic, player: Antboy, fleet: VehicleDirector) -> void:
	var car: AnimatableBody3D
	for entry: Node in traffic.get_children():
		if entry is AnimatableBody3D and (entry as AnimatableBody3D).visible:
			car = entry as AnimatableBody3D
			if str(car.get_meta(&"traffic_name")) != "Coupe":
				break
	_check(car != null, "An ambient vehicle is available to board")
	if car == null:
		return
	var name_before: String = str(car.get_meta(&"traffic_name"))
	var beside: Vector3 = car.global_position + car.global_basis.x * 2.6
	player.relocate_to_ground(Vector3(beside.x, 0.1, beside.z))
	await _frames(5)
	fleet.interact()
	await _frames(35)
	_check(fleet.mounted != null and fleet.mounted is RaycastCar and fleet.mounted.display_name == name_before and
		fleet.mounted.state == BaseVehicle.State.DRIVEN and not car.visible,
		"Traffic driver can take control of a road vehicle without duplicating it")
	fleet.release_for_travel()


func _check_traffic_impact(traffic: CityTraffic, player: Antboy) -> void:
	player.relocate_to_ground(Vector3(157, .08, 159))
	player.restore_health()
	player.powers.recover_energy(100)
	await _frames(55)
	var struck: bool = false
	for entry: Node in traffic.get_children():
		var car: AnimatableBody3D = entry as AnimatableBody3D
		if car == null or not car.visible:
			continue
		var ahead: Vector3 = car.global_position - car.global_basis.z * 2.63
		player.relocate_to_ground(Vector3(ahead.x, 0.02, ahead.z))
		await _frames(14)
		if player.health < 100.0:
			struck = true
			break
	_check(struck and player.powers.energy < 100.0, "A moving road car can reduce Antboy's health and energy")
	player.restore_health()
	player.vehicle_impact(Vector3.FORWARD, 17.0, true)
	_check(player.health == 0.0, "Fast heavy-vehicle impacts can defeat Antboy")
	player.restore_health()


func _check_canal(player: Antboy, layout: WorldLayout) -> void:
	var x: float = layout.bounds.position.x + 242.0
	var crossing: SurfaceContact = player.ray(Vector3(x, 1.0, 128.0), Vector3(x, -2.3, 128.0), 1)
	var water: SurfaceContact = player.ray(Vector3(x, 1.0, 151.0), Vector3(x, -2.3, 151.0), 1)
	_check(crossing != null and crossing.point.y > -0.06 and water != null and water.point.y < -1.1,
		"The canal is recessed and its road bridge has continuous physical support")


func _check(condition: bool, label: String) -> void:
	print("PASS " if condition else "FAIL ", label)
	_failed = _failed or not condition
