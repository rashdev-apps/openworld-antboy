extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")
var _failed: bool

func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var world: Node3D = WORLD.instantiate() as Node3D
	add_child(world)
	var player: Antboy = world.get_node("Antboy") as Antboy
	for index: int in 1400:
		if player.is_physics_processing():
			break
		await get_tree().process_frame
	_check(player.is_physics_processing(), "Civic Plaza streams before combat")
	player.relocate_to_ground(Vector3(162, 0.18, 149.5))
	await _ticks(14)
	var foes: Array[PlazaEnemy] = _active_enemies()
	_check(foes.size() >= 2, "Approaching the marked plaza starts a brawler and spitter encounter")
	if foes.size() < 2:
		get_tree().quit(1)
		return
	var brawler: PlazaEnemy = foes[0]
	var initial_brawler: Vector3 = brawler.global_position
	await _ticks(138)
	_check(brawler.global_position.distance_to(initial_brawler) > .45, "Brawler pursues the player")
	_check(player.health < 100.0 and player.health > 0.0, "Enemies damage a stationary player")
	player.restore_health()
	player.relocate_to_ground(brawler.global_position - Vector3.FORWARD * 1.35)
	player.face_threat(brawler.global_position)
	var health_before: float = brawler.receiver.health
	player.queue_action(Antboy.Action.MELEE)
	await _ticks(17)
	_check(brawler.receiver.health < health_before, "Antboy melee damages a live enemy")
	var old_cash: int = SaveManager.get_profile().cash
	for foe: PlazaEnemy in foes:
		foe.receiver.hit(1000.0)
	await _ticks(30)
	_check(SaveManager.get_profile().cash == old_cash + 150, "Clearing the plaza pays exactly once")
	_check(WantedManager.stars >= 2 and _active_enemies().size() == 2, "Police pair arrives at two stars")
	player.receive_damage(999.0)
	await _ticks(110)
	_check(player.health == 100.0 and player.is_physics_processing(), "Defeat returns control and restores health")
	_check(player.global_position.distance_to(Vector3(153, 1.2, 161)) < 3.0, "Checkpoint respawns at Civic Plaza")
	player.relocate_to_ground(Vector3(145, 0.13, 176))
	await _ticks(7)
	player.relocate_to_ground(Vector3(162, 0.18, 149.5))
	await _ticks(16)
	_check(_active_enemies().size() == 3, "Leaving and returning starts the tougher replay")
	player.queue_action(Antboy.Action.DASH)
	await _ticks(2)
	player.receive_damage(20.0)
	_check(player.health == 100.0, "Dash grants a brief dodge window")

	world.queue_free()
	await get_tree().process_frame
	print("PLAZA COMBAT " + ("FAILED" if _failed else "PASSED"))
	get_tree().quit(1 if _failed else 0)


func _active_enemies() -> Array[PlazaEnemy]:
	var result: Array[PlazaEnemy] = []
	for node: Node in get_tree().get_nodes_in_group(&"plaza_enemies"):
		var enemy: PlazaEnemy = node as PlazaEnemy
		if enemy != null and enemy.visible and enemy.receiver.health > 0.0:
			result.append(enemy)
	return result


func _ticks(count: int) -> void:
	for index: int in count:
		await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	print(("PASS " if condition else "FAIL ") + description)
	_failed = _failed or not condition
