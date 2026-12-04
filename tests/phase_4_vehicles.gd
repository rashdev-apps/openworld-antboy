extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")

var world: Node3D
var player: Antboy
var fleet: VehicleDirector
var hud: AntboyHUD
var failed: bool = false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	world = WORLD.instantiate() as Node3D
	add_child(world)
	player = world.get_node("Antboy") as Antboy
	fleet = world.get_node("Vehicles") as VehicleDirector
	hud = world.get_node("HUD/Controls") as AntboyHUD
	for index: int in range(1200):
		if player.is_physics_processing():
			break
		await get_tree().process_frame
	_check(player.is_physics_processing(), "Free roam unblocks after streaming")

	var car: RaycastCar = fleet.get_node("ScoutCoupe") as RaycastCar
	var tank: TrackedTank = fleet.get_node("BastionTank") as TrackedTank
	var air: AttackHelicopter = fleet.get_node("HornetGunship") as AttackHelicopter
	await _ticks(65)
	await _car_test(car)
	await _car_collision_test(car)
	await _car_ramp_test(car)
	await _tank_test(tank)
	await _helicopter_test(air)
	world.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(get_tree().get_nodes_in_group(&"vehicle_ordnance").is_empty(), "Leaving Free Roam returns ordnance to the pool")
	print("PHASE 4 VEHICLE CHECKS " + ("FAILED" if failed else "PASSED"))
	get_tree().quit(1 if failed else 0)


func _car_test(car: RaycastCar) -> void:
	_check(car.has_node("Visual") and car.find_child("Door_L", true, false) != null, "Custom coupe has separate door pivots")
	await _board(car, true)
	var origin: Vector3 = car.global_position
	var forward: Vector3 = car.heading()
	Input.action_press(&"move_forward")
	await _ticks(100)
	Input.action_release(&"move_forward")
	print("  Coupe acceleration: ", car.speed_kph(), " km/h, ", (car.global_position - origin).dot(forward), " m")
	_check((car.global_position - origin).dot(forward) > 7.0 and car.speed_kph() > 28.0, "Suspension coupe accelerates under throttle")
	var map: WorldMapHUD = world.get_node("WorldMapHUD/Root") as WorldMapHUD
	map.open_map()
	_check(get_tree().paused and fleet.mounted == car, "Map pauses game while keeping rider aboard")
	map.close_map()
	Input.action_press(&"ant_jump")
	await _ticks(50)
	Input.action_release(&"ant_jump")
	await _exit_car(car)
	_check(car.can_be_lifted(), "Parked car can be picked up by Giant Antboy")
	car.reset_prop()
	await _ticks(30)


func _car_collision_test(car: RaycastCar) -> void:
	await _board(car, true)
	var start: Vector3 = car.global_position
	var forward: Vector3 = car.heading()
	var wall: StaticBody3D = StaticBody3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(9.0, 2.2, 0.18)
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	wall.add_child(collider)
	world.add_child(wall)
	wall.global_position = Vector3(start.x, 1.1, start.z) + forward * 17.0
	wall.global_basis = Basis.looking_at(forward, Vector3.UP)
	var gas: Button = hud.get_node("%VehicleGas") as Button
	var reverse: Button = hud.get_node("%VehicleReverse") as Button
	var gas_position: Vector2 = gas.get_global_rect().get_center()
	_touch(gas_position, 3, true)
	await _ticks(160)
	_touch(gas_position, 3, false)
	var crash: Vector3 = car.global_position
	var distance: float = (crash - start).dot(forward)
	_check(distance > 12.0 and distance < 15.5, "Touch gas brings the coupe to the wall without crossing it")
	_check(car.global_basis.y.y > 0.8 and absf(car.linear_velocity.y) < 1.9, "Head-on collision keeps the coupe grounded")
	var reverse_position: Vector2 = reverse.get_global_rect().get_center()
	_touch(reverse_position, 4, true)
	await _ticks(86)
	_touch(reverse_position, 4, false)
	_check((car.global_position - crash).dot(forward) < -3.0, "Touch reverse backs the coupe away from the collision")
	fleet.release_for_travel()
	wall.queue_free()
	car.reset_prop()
	await _ticks(30)


func _car_ramp_test(car: RaycastCar) -> void:
	await _board(car, true)
	var start: Vector3 = car.global_position
	var forward: Vector3 = car.heading()
	var ramp: StaticBody3D = StaticBody3D.new()
	var collider: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(5.0, 0.16, 7.0)
	collider.shape = shape
	ramp.add_child(collider)
	world.add_child(ramp)
	ramp.global_position = Vector3(start.x, 0.63, start.z) + forward * 8.0
	ramp.global_basis = Basis.looking_at(forward, Vector3.UP) * Basis(Vector3.RIGHT, 0.19)
	Input.action_press(&"move_forward")
	var peak: float = 0.0
	for index: int in 97:
		await get_tree().physics_frame
		peak = maxf(peak, car.global_position.y - start.y)
	Input.action_release(&"move_forward")
	_check(peak > 0.4 and peak < 2.1 and car.global_basis.y.y > 0.78, "Suspension follows a ramp without bottoming or flipping")
	fleet.release_for_travel()
	ramp.queue_free()
	car.reset_prop()
	await _ticks(30)


func _tank_test(tank: TrackedTank) -> void:
	var npc: Node3D = Node3D.new()
	world.add_child(npc)
	_check(tank.assign_ai(npc), "Tank accepts an AI pilot")
	await _board(tank, false)
	_check(tank.pilot == player, "Player takes over an AI vehicle")
	npc.queue_free()
	var origin: Vector3 = tank.global_position
	var yaw: Vector3 = tank.heading()
	Input.action_press(&"move_right")
	await _ticks(95)
	Input.action_release(&"move_right")
	print("  Tank pivot: ", rad_to_deg(yaw.angle_to(tank.heading())), " degrees, ", origin.distance_to(tank.global_position), " m")
	_check(yaw.angle_to(tank.heading()) > 0.45 and origin.distance_to(tank.global_position) < 4.0, "Opposite track drive turns tank in place")

	# Aim and fire through the same public command used by a future AI controller.
	fleet.release_for_travel()
	tank.reset_prop()
	await _ticks(35)
	var aim: PracticeTarget = fleet.get_node("GunneryRange/TargetCenter") as PracticeTarget
	_check(tank.assign_ai(player), "Tank command works with a scripted pilot")
	tank.command.aim_point = aim.receiver.aim_point()
	await _ticks(70)
	var muzzle: Node3D = tank.find_child("MuzzleSocket", true, false) as Node3D
	print("  Cannon muzzle: ", muzzle.global_position, " dir ", -muzzle.global_basis.z, " target ", aim.global_position)
	tank.command.primary = true
	await _ticks(2)
	tank.command.primary = false
	await _ticks(50)
	print("  Cannon target hull: ", aim.receiver.health)
	_check(aim.receiver.health < 100.0, "Tank cannon projectile damages targets in its firing lane")
	tank.release_pilot()


func _helicopter_test(air: AttackHelicopter) -> void:
	await _board(air, false)
	var lift: VSlider = hud.get_node("%Collective") as VSlider
	var bounds: Rect2 = lift.get_global_rect()
	_touch(bounds.position + Vector2(bounds.size.x * 0.5, 2), 2, true)
	await _ticks(8)
	_check(hud.vehicle_collective() > 0.9, "Touch collective reports lift")
	_touch(bounds.position + Vector2(bounds.size.x * 0.5, 2), 2, false)
	_check(is_zero_approx(hud.vehicle_collective()), "Releasing collective returns to neutral")
	var initial: float = air.global_position.y
	Input.action_press(&"ant_jump")
	await _ticks(140)
	Input.action_release(&"ant_jump")
	await _ticks(120)
	var hover: float = air.global_position.y
	print("  Gunship hover: +", hover - initial, " m, vertical speed ", air.linear_velocity.y)
	_check(hover - initial > 10.0 and absf(air.linear_velocity.y) < 0.9, "Lift climbs and release stabilizes at hover altitude")
	fleet.interact()
	_check(air.state == BaseVehicle.State.DRIVEN, "Exit is blocked above a safe dismount height")
	Input.action_press(&"vehicle_descend")
	await _ticks(170)
	Input.action_release(&"vehicle_descend")
	await _ticks(38)
	await _exit_car(air)

	var target: PracticeTarget = fleet.get_node("GunneryRange/TargetEast") as PracticeTarget
	_check(air.assign_ai(player), "Gunship accepts lock-on commands")
	air.command.aim_point = target.receiver.aim_point()
	air.command.secondary = true
	await _ticks(128)
	air.command.secondary = false
	print("  Missile target hull: ", target.receiver.health)
	_check(target.receiver.health < 100.0, "Gunship acquires a target and applies missile damage")
	air.release_pilot()

	await _board(air, false)
	air.receiver.hit(80.0)
	_check(air.receiver.armor < air.receiver.maximum_armor and air.receiver.health > 0.0, "Armor absorbs part of incoming damage")
	air.receiver.hit(500.0)
	await _ticks(4)
	_check(air.state == BaseVehicle.State.WRECKED and not player.riding and player.collision_layer != 0,
		"Wreck ejects the rider and restores player collision")


func _board(vehicle: BaseVehicle, touch: bool) -> void:
	var point: Vector3 = vehicle.left_exit.global_position
	player.relocate_to_ground(Vector3(point.x, 0.12, point.z))
	await _ticks(9)
	if touch:
		var button: Button = hud.get_node("%VehicleUse") as Button
		_check(button.visible and fleet.candidate == vehicle, "Nearby car shows a context-sensitive entry prompt")
		_touch(button.get_global_rect().get_center(), 1, true)
		_touch(button.get_global_rect().get_center(), 1, false)
	else:
		var action: InputEventAction = InputEventAction.new()
		action.action = &"vehicle_interact"
		action.pressed = true
		Input.parse_input_event(action)
		action = InputEventAction.new()
		action.action = &"vehicle_interact"
		action.pressed = false
		Input.parse_input_event(action)
	await _ticks(32)
	_check(fleet.mounted == vehicle and vehicle.state == BaseVehicle.State.DRIVEN and player.riding,
		"Boards " + vehicle.display_name + " through the HUD input path")


func _exit_car(vehicle: BaseVehicle) -> void:
	fleet.interact()
	await _ticks(32)
	_check(fleet.mounted == null and vehicle.state == BaseVehicle.State.PARKED and player.is_physics_processing(),
		"Exits " + vehicle.display_name + " onto clear ground")


func _touch(point: Vector2, index: int, pressed: bool) -> void:
	var event: InputEventScreenTouch = InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _ticks(count: int) -> void:
	for index: int in range(count):
		await get_tree().physics_frame


func _check(condition: bool, title: String) -> void:
	print(("PASS " if condition else "FAIL ") + title)
	failed = failed or not condition
