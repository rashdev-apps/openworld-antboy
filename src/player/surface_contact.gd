class_name SurfaceContact
extends RefCounted

var point: Vector3
var normal: Vector3
var body: Node3D


static func trace(
	space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3, mask: int, ignore: Array[RID]
) -> SurfaceContact:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start, end, mask, ignore)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return null
	var collider: Variant = hit["collider"]
	if not collider is Node3D:
		return null
	var contact: SurfaceContact = SurfaceContact.new()
	@warning_ignore("unsafe_cast")
	contact.body = collider as Node3D
	@warning_ignore("unsafe_cast")
	contact.point = hit["position"] as Vector3
	@warning_ignore("unsafe_cast")
	contact.normal = hit["normal"] as Vector3
	return contact
