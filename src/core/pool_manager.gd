extends Node3D

signal pool_exhausted(pool_id: StringName)

class Pool:
	var available: Array[PooledActor] = []

var _pools: Dictionary[StringName, Pool] = {}
var _borrowed: Dictionary[PooledActor, StringName] = {}
var _pending_release: Dictionary[PooledActor, bool] = {}


func prewarm(pool_id: StringName, scene: PackedScene, capacity: int) -> Error:
	if pool_id.is_empty() or scene == null or capacity <= 0 or not scene.can_instantiate():
		return ERR_INVALID_PARAMETER
	if _pools.has(pool_id):
		return ERR_ALREADY_EXISTS
	var pool: Pool = Pool.new()
	for index: int in range(capacity):
		var instance: Node = scene.instantiate()
		var actor: PooledActor = instance as PooledActor
		if actor == null:
			instance.free()
			for abandoned: PooledActor in pool.available:
				abandoned.free()
			return ERR_INVALID_DATA
		pool.available.append(actor)
	_pools[pool_id] = pool
	return OK


func acquire(pool_id: StringName, spawn_transform: Transform3D) -> PooledActor:
	if not _pools.has(pool_id):
		return null
	var pool: Pool = _pools[pool_id]
	if pool.available.is_empty():
		pool_exhausted.emit(pool_id)
		return null
	var actor: PooledActor = pool.available.pop_back()
	actor.transform = global_transform.affine_inverse() * spawn_transform
	_borrowed[actor] = pool_id
	add_child(actor)
	actor.reset_physics_interpolation()
	actor.acquired.emit()
	return actor


func release(actor: PooledActor) -> void:
	if not is_instance_valid(actor) or not _borrowed.has(actor) or _pending_release.has(actor):
		return
	_pending_release[actor] = true
	_return_actor.call_deferred(actor)


func dispose_pool(pool_id: StringName) -> Error:
	if not _pools.has(pool_id):
		return ERR_DOES_NOT_EXIST
	if pool_id in _borrowed.values():
		return ERR_BUSY
	for actor: PooledActor in _pools[pool_id].available:
		actor.free()
	_pools.erase(pool_id)
	return OK


func _return_actor(actor: PooledActor) -> void:
	if not is_instance_valid(actor):
		return
	var pool_id: StringName = _borrowed[actor]
	var pool: Pool = _pools[pool_id]
	actor.released.emit()
	remove_child(actor)
	pool.available.append(actor)
	_borrowed.erase(actor)
	_pending_release.erase(actor)


func _exit_tree() -> void:
	for pool: Pool in _pools.values():
		for actor: PooledActor in pool.available:
			actor.free()
	_pools.clear()
	_borrowed.clear()
	_pending_release.clear()
