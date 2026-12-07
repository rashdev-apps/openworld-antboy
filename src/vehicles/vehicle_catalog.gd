class_name VehicleCatalog
extends RefCounted

enum Kind { COUPE, TRUCK, VAN, TANK, HELICOPTER }

const NAMES: Array[String] = [
	"Scout Coupe", "Utility Truck", "Delivery Van", "Bastion Tank", "Hornet Gunship",
]
const TYPES: Array[String] = ["Sports car", "Pickup", "Cargo van", "Heavy armor", "Helicopter"]
const SCENES: Array[String] = [
	"res://src/vehicles/raycast_car.tscn", "res://src/vehicles/utility_truck.tscn",
	"res://src/vehicles/delivery_van.tscn", "res://src/vehicles/battle_tank.tscn",
	"res://src/vehicles/attack_helicopter.tscn",
]
const CLEARANCE: Array[Vector3] = [
	Vector3(2.4, 1.7, 4.9), Vector3(2.4, 2.0, 4.9), Vector3(2.4, 2.2, 4.9),
	Vector3(3.8, 2.6, 6.5), Vector3(4.3, 2.0, 8.5),
]
const RIDE_HEIGHT: Array[float] = [0.68, 0.76, 0.82, 0.91, 0.87]
