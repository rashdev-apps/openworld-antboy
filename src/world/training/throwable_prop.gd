class_name ThrowableProp
extends RigidBody3D

@export var carry_radius: float = 0.48

var held: bool = false
var _spawn: Transform3D
var _initial_layer: int
var _initial_mask: int
var _thrown: float = 0.0


func _ready() -> void:
	_spawn = global_transform
	_initial_layer = collision_layer
	_initial_mask = collision_mask
	body_entered.connect(_on_impact)
	# The showroom GLB has its own static import collider. This scene uses the rigid-body shape.
	var visual: Node3D = $Visual
	for imported: Node in visual.find_children("*", "StaticBody3D", true, false):
		imported.get_parent().remove_child(imported)
		imported.queue_free()


func _physics_process(delta: float) -> void:
	_tick_throw(delta)
	if not held and global_position.y < -8.0:
		reset_prop()


func _tick_throw(delta: float) -> void:
	_thrown = maxf(0.0, _thrown - delta)


func can_be_lifted() -> bool:
	return not held


func pick_up() -> void:
	held = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze = true
	collision_layer = 0
	collision_mask = 0


func let_go(push: Vector3, player: Antboy) -> void:
	if not held:
		return
	held = false
	freeze = false
	collision_layer = _initial_layer
	collision_mask = _initial_mask
	add_collision_exception_with(player)
	linear_velocity = push
	angular_velocity = Vector3(0.5, 2.3, 0.75)
	_thrown = 1.8 if push.length() > 5.0 else 0.0
	_remove_ignore_after(player)


func reset_prop() -> void:
	held = false
	freeze = false
	collision_layer = _initial_layer
	collision_mask = _initial_mask
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = _spawn
	reset_physics_interpolation()
	_thrown = 0.0


func _remove_ignore_after(player: Antboy) -> void:
	await get_tree().create_timer(0.23, false, true).timeout
	if is_instance_valid(player):
		remove_collision_exception_with(player)


func _on_impact(body: Node) -> void:
	if _thrown > 0.0 and body is Node3D:
		var target: AntboyTarget = AntboyTarget.from_body(body as Node3D)
		if target != null:
			target.hit(45.0, 0.7)
			_thrown = 0.0
	if not held and body is Antboy and linear_velocity.length() > 6.5:
		var player: Antboy = body as Antboy
		var away: Vector3 = player.global_position - global_position
		var closing_speed: float = (linear_velocity - player.velocity).dot(away.normalized())
		if away.length_squared() < pow(carry_radius + 2.0, 2.0) and closing_speed > 5.0:
			_apply_player_impact.call_deferred(player, linear_velocity.limit_length(7.0))


func _apply_player_impact(player: Antboy, impulse: Vector3) -> void:
	if not is_instance_valid(player) or not player.is_inside_tree():
		return
	if global_position.distance_squared_to(player.global_position) < pow(carry_radius + 2.0, 2.0):
		player.heavy_impact(impulse)
