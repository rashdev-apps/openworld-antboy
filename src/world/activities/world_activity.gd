class_name WorldActivity
extends RefCounted

enum Rule { DRIVE = 1, CLEAN = 2, FUEL = 4, RAIN = 8, NIGHT = 16, HUNGER = 32,
	BREAKDOWN = 64, ROCKS = 128, SHORTCUT = 256, FLOOD = 512, FOREST = 1024 }
enum Action { REACH, PICKUP, PARK, LAND, FOOD, REPAIR, RESCUE, REGIONS }

class Stop:
	var position: Vector3
	var hint: String
	var action: Action
	var radius: float
	var hidden: bool

var id: String
var title: String
var start: Vector3
var stops: Array[Stop]
var rules: int
var seconds: float
var reward: int
var job: bool
var business: bool
