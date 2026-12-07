extends Node

const WORLD: PackedScene = preload("res://src/world/open_world/open_world.tscn")
const OUTPUT: String = "/tmp/antboy-056-render"

var _world: Node3D
var _player: Antboy
var _fleet: VehicleDirector
var _failed: bool


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Rendered checks need a graphics driver")
		get_tree().quit(2)
		return
	if "--low-quality" in OS.get_cmdline_user_args():
		GameManager.set_quality(GameManager.Quality.LOW)
		RenderingServer.directional_shadow_atlas_set_size(1024, false)
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	_world = WORLD.instantiate() as Node3D
	add_child(_world)
	_player = _world.get_node("Antboy") as Antboy
	_fleet = _world.get_node("Vehicles") as VehicleDirector
	_check(await _wait_for_stream(Vector2i.ZERO), "Civic Plaza loaded in rendered gameplay")
	await _wait_frames(8)
	await _capture("plaza")
	Input.action_press(&"move_forward")
	await _measure("Plaza on foot", 45)
	Input.action_release(&"move_forward")
	var light: WorldClimate = _world.get_node("Climate") as WorldClimate
	light.set_hour(6.7)
	await _wait_frames(9)
	await _capture("grazing-sun")
	light.set_hour(15.2)

	var car: RaycastCar = _fleet.get_node("ScoutCoupe") as RaycastCar
	var point: Vector3 = car.left_exit.global_position
	_player.relocate_to_ground(Vector3(point.x, 0.12, point.z))
	await _wait_frames(12)
	_fleet.interact()
	for index: int in 100:
		if _fleet.mounted == car and car.has_controls():
			break
		await get_tree().process_frame
	_check(_fleet.mounted == car and car.has_controls(), "Coupe can be boarded in rendered gameplay")
	Input.action_press(&"ant_dash")
	Input.action_press(&"ant_melee")
	await _measure("Coupe Nitro and fire", 42)
	await _capture("coupe")
	Input.action_release(&"ant_dash")
	Input.action_release(&"ant_melee")
	_fleet.release_for_travel()

	var district: Vector3 = Vector3(-637, 0.0, 67.0)
	_player.relocate_to_ground(district)
	_check(await _wait_for_stream(Vector2i(-3, 0)), "West Market streamed without scene reload")
	await _wait_frames(10)
	await _capture("market")
	Input.action_press(&"move_forward")
	await _measure("Market sidewalk", 45)
	Input.action_release(&"move_forward")

	var ridge: Vector3 = Vector3(-944, 0.0, -181)
	_player.relocate_to_ground(ridge)
	_player.view.orbit(Vector2(-330.0, 35.0))
	_check(await _wait_for_stream(Vector2i(-4, -1)), "Pine Ridge streamed after West Market")
	await _wait_frames(10)
	await _capture("ridge")
	await _measure("Ridge", 45)
	_world.queue_free()
	await get_tree().process_frame
	print("RENDERED WORLD ", "FAILED" if _failed else "PASSED")
	get_tree().quit(1 if _failed else 0)


func _wait_for_stream(coordinate: Vector2i) -> bool:
	for index: int in 220:
		if WorldStreamer.is_detail_loaded(coordinate) and _player.is_physics_processing():
			return true
		await get_tree().process_frame
	return false


func _measure(label: String, frames: int) -> void:
	var samples: Array[float] = []
	var prior: int = Time.get_ticks_usec()
	for frame: int in frames:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		samples.append(float(now - prior) / 1000.0)
		prior = now
	samples.sort()
	var median: float = samples[roundi(float(frames - 1) * 0.5)]
	var p95: float = samples[roundi(float(frames - 1) * 0.95)]
	var draw_calls: float = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("%s: median %.1f ms, p95 %.1f ms, peak %.1f ms, draw calls %d" % [
		label, median, p95, samples.back(), roundi(draw_calls),
	])


func _capture(stem: String) -> void:
	await get_tree().process_frame
	var frame: Image = get_viewport().get_texture().get_image()
	if frame == null or frame.is_empty():
		_check(false, "Captured " + stem)
		return
	_check(frame.save_png(OUTPUT + "/" + stem + ".png") == OK, "Captured " + stem)


func _wait_frames(count: int) -> void:
	for index: int in count:
		await get_tree().process_frame


func _check(condition: bool, description: String) -> void:
	print(("PASS " if condition else "FAIL ") + description)
	_failed = _failed or not condition
