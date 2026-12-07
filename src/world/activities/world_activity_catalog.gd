class_name WorldActivityCatalog
extends RefCounted

const D: int = WorldActivity.Rule.DRIVE
const C: int = WorldActivity.Rule.CLEAN
const A = WorldActivity.Action
const R = WorldActivity.Rule


static func build(layout: WorldLayout) -> Array[WorldActivity]:
	var entries: Array[WorldActivity] = []
	var market: Vector3 = _at(-3, 0, 128, 128)
	var market_lane: Vector3 = _at(-3, 0, 129, 194)
	var garage: Vector3 = _at(-3, 1, 128, 191)
	var orchard: Vector3 = _at(-4, 1, 128, 128)
	var farm: Vector3 = _at(-4, 2, 128, 128)
	var ridge: Vector3 = _at(-4, -1, 128, 128)
	var forest: Vector3 = _at(-5, -1, 128, 128)
	var residential: Vector3 = _at(-4, 0, 128, 128)
	var foundry: Vector3 = _at(-3, 3, 128, 128)
	var canal_cell: int = floori(layout.bounds.position.x / 256.0)
	var bridge_west: Vector3 = _at(canal_cell, 1, 229, 194)
	var bridge_east: Vector3 = _at(canal_cell, 1, 253, 194)
	var mountain: Vector3 = _at(-4, -1, 50, 43, layout.generation.terrain_elevation * 13.0 + 0.18)
	var flat_peak: Vector3 = _at(-4, -1, 5, 43)
	var tunnel: Vector3 = _at(-4, -1, 74.5, 174)
	var factory: Vector3 = _at(-3, 3, 77, 106)
	var rooftop: Vector3 = _at(-4, 0, 58, 104, 4.85)
	var oak: Vector3 = _at(-5, -1, 72, 74)
	var fuel_stop: Vector3 = _at(-3, 1, 108, 205)
	var stunt_start: Vector3 = _at(-4, 2, 147, 108)
	var stunt_landing: Vector3 = _at(-4, 2, 190, 108)
	var depot: Vector3 = _at(-3, 1, 105, 126)
	var supply: Vector3 = _at(-4, 2, 55, 218)
	var plaza: Vector3 = layout.spawn

	entries.append(_event("time_trial", "Race Against Time", market + Vector3(13, 0, 11), [
		_stop(orchard, "Drive to West Orchard"), _stop(farm, "Reach Mill Farms"),
	], D, 72, 155))
	var ridge_cut: WorldShortcut
	for shortcut: WorldShortcut in layout.shortcuts:
		if shortcut.id == "shortcut_sector_n2_1_0":
			ridge_cut = shortcut
			break
	if ridge_cut != null:
		entries.append(_event("shortcut_trial", "Shortcut Master", ridge_cut.points[0] + Vector3(0, 0, 9), [
			_stop(ridge_cut.discovery_point, "Find the route through the ridge", A.REACH, 5.8, true),
			_stop(ridge_cut.points[ridge_cut.points.size() - 1], "Join the highway via the shortcut"),
		], D | R.SHORTCUT, 24, 175))
	entries.append(_event("mountain_climb", "Mountain Climber", ridge + Vector3(-13, 0, -41), [
		_stop(flat_peak, "Approach the western slope", A.REACH, 9.0),
		_stop(mountain, "Drive onto the summit", A.PARK, 8.0),
	], D, 75, 185))
	entries.append(_event("parking", "Perfect Parking", garage + Vector3(-11, 0, 12), [
		_stop(fuel_stop, "Park inside the marked bay and stop", A.PARK, 1.75),
	], D | C, 50, 100))
	entries.append(_event("fuel", "Fuel Crisis", market_lane + Vector3(14, 0, 2), [
		_stop(garage, "Reach West Garage with the remaining fuel", A.PARK, 7.5),
	], D | R.FUEL, 90, 140))
	entries.append(_event("offroad", "Off-Road Adventure", farm + Vector3(-18, 0, 0), [
		_stop(supply, "Cross the crop lanes"), _stop(_at(-4, 2, 23, 194), "Clear the field boundary"),
		_stop(_at(-4, 2, 42, 154), "Reach the gravel exit"),
	], D, 80, 140))
	entries.append(_event("wooden_bridge", "Bridge Challenge", bridge_west + Vector3(-9, 0, 0), [
		_stop(bridge_west, "Line up with the wooden bridge", A.REACH, 3.0),
		_stop(bridge_east, "Cross the deck without dropping into the canal", A.REACH, 3.0),
	], D | C, 30, 110))
	entries.append(_event("fragile_delivery", "Delivery Driver", market_lane + Vector3(-19, 0, 2), [
		_stop(orchard, "Carry the fragile order to West Orchard", A.PARK),
	], D | C, 95, 150))
	entries.append(_event("stunt", "Stunt Master", stunt_start, [
		_stop(stunt_landing, "Jump the ramp and land on the gravel strip", A.LAND, 13.0),
	], D, 45, 200))
	entries.append(_event("traffic_escape", "Traffic Escape", plaza + Vector3(-13, 0, -20), [
		_stop(Vector3(128, 0, 255), "Follow the downtown route"),
		_stop(Vector3(128, 0, 384), "Clear the Garden junction"),
		_stop(Vector3(128, 0, 503), "Reach the end of the traffic route"),
	], D, 48, 165))

	entries.append(_event("treasure", "Hidden Treasure", orchard + Vector3(-15, 0, 22), [
		_stop(_at(-4, 1, 35, 212), "Look along the south orchard's low stone wall", A.PICKUP, 3, true),
	], 0, 0, 140))
	entries.append(_event("secret_tunnel", "Secret Tunnel", ridge + Vector3(-12, 0, 54), [
		_stop(tunnel, "Find the gap through the rock cut north of the gravel lane", A.REACH, 4.0, true),
		_stop(_at(-4, -1, 88, 151), "Leave through the far portal"),
	], 0, 0, 125))
	entries.append(_event("rooftops", "Rooftop Explorer", rooftop + Vector3(-37, -4.85, 0), [
		_stop(rooftop, "Climb the Brookside observation deck", A.REACH, 2.5),
	], 0, 0, 100))
	entries.append(_event("lost_ant", "Lost Ant", forest + Vector3(-16, 0, 9), [
		_stop(oak, "Find the missing ant northwest of the forest junction", A.RESCUE, 3.8, true),
		_stop(forest + Vector3(-16, 0, 9), "Escort the ant to the junction"),
	], 0, 0, 135))
	entries.append(_event("foundry", "Abandoned Factory", foundry + Vector3(-19, 0, -5), [
		_stop(factory, "Enter the workshop through the open south wall", A.PICKUP, 3.4, true),
		_stop(foundry + Vector3(-19, 0, -5), "Return the salvaged case to the gate"),
	], 0, 0, 150))
	entries.append(_event("mountain_find", "Mountain Explorer", ridge + Vector3(15, 0, -16), [
		_stop(mountain, "Find the high shelf on the northern ridge", A.REACH, 3.0, true),
		_stop(_at(-4, -1, 199, 218, mountain.y), "Visit the southern ridge shelf", A.REACH, 3.0, true),
	], 0, 0, 155))
	entries.append(_event("river_crossing", "River Crossing", bridge_east + Vector3(10, 0, 9), [
		_stop(bridge_east, "Approach the east end of the canal bridge"),
		_stop(bridge_west, "Cross to the west bank", A.REACH, 4.0),
	], 0, 0, 90))
	entries.append(_event("all_regions", "World Traveller", plaza + Vector3(8, 0, 15), [
		_stop(Vector3.INF, "Visit every region at your own pace", A.REGIONS),
	], 0, 0, 320))
	entries.append(_event("cave", "Hidden Cave", ridge + Vector3(-36, 0, 28), [
		_stop(tunnel + Vector3(1, 0, -5), "Look for the shaded hollow behind the rock cut", A.PICKUP, 2.8, true),
	], 0, 0, 110))
	entries.append(_event("collector", "Collector", residential + Vector3(14, 0, 26), [
		_stop(rooftop, "Collect the brass badge on the observation deck", A.PICKUP),
		_stop(orchard + Vector3(46, 0, -30), "Collect the orchard token", A.PICKUP),
		_stop(factory, "Collect the foundry relic", A.PICKUP),
	], 0, 0, 235))

	entries.append(_event("rain_trial", "Heavy Rainfall", residential + Vector3(18, 0, -13), [
		_stop(ridge, "Drive through the rain to Pine Ridge", A.PARK, 9),
	], D | R.RAIN | C, 75, 165))
	entries.append(_event("flood", "Flooded Roads", farm + Vector3(-17, 0, 19), [
		_stop(_at(-4, 2, 128, 194), "Avoid the flooded junction via the gravel lane"),
		_stop(_at(-4, 2, 207, 194), "Reach the dry side road"),
	], D | R.RAIN | R.FLOOD, 60, 145))
	entries.append(_event("night_walk", "Night Exploration", forest + Vector3(16, 0, -14), [
		_stop(oak, "Find the lookout before the flashlight battery runs down", A.PICKUP, 5.0, true),
	], R.NIGHT, 70, 135))
	entries.append(_event("food", "Food Shortage", orchard + Vector3(13, 0, -24), [
		_stop(orchard + Vector3(38, 0, -35), "Collect food from the orchard stand", A.FOOD, 3.5),
		_stop(_at(-4, 1, 58, 218), "Find the second food supply beside the rows", A.FOOD, 3.5),
	], R.HUNGER, 88, 105))
	entries.append(_event("breakdown", "Vehicle Breakdown", garage + Vector3(13, 0, -24), [
		_stop(depot, "Limp to the depot and pick up the repair kit", A.REPAIR, 5.0),
		_stop(garage, "Get the repaired vehicle back to the garage", A.PARK, 8.0),
	], D | R.BREAKDOWN, 90, 150))
	entries.append(_event("rockfall", "Falling Rocks", ridge + Vector3(25, 0, 4), [
		_stop(_at(-4, -1, 128, 72), "Pass the rockfall zone without damage"),
		_stop(_at(-4, -1, 128, 18), "Reach the north road"),
	], D | R.ROCKS | C, 45, 185))
	entries.append(_event("forest_survival", "Forest Survival", forest + Vector3(33, 0, 23), [
		_stop(_at(-5, -1, 128, 24), "Follow the roadside trees out before nightfall", A.REACH, 9.0, true),
	], R.FOREST, 75, 120))
	entries.append(_event("broken_bridge", "Broken Bridge", bridge_west + Vector3(-18, 0, 16), [
		_stop(_at(canal_cell, 1, 223, 128), "Use the north road bridge in place of the footbridge"),
		_stop(_at(canal_cell, 1, 253, 128), "Cross the road bridge"),
		_stop(bridge_east, "Reach the east end of the closed footbridge"),
	], 0, 80, 120))

	entries.append(_event("taxi", "Taxi Driver", market + Vector3(-13, 0, 18), [
		_stop(market_lane, "Stop to pick up your passenger", A.PARK, 6.5),
		_stop(residential, "Drop the passenger off in Brookside", A.PARK, 7.5),
	], D, 105, 125, true))
	entries.append(_event("delivery_agent", "Delivery Agent", market_lane + Vector3(23, 0, -12), [
		_stop(market_lane, "Pick up the takeout order", A.PICKUP, 7.0),
		_stop(residential + Vector3(0, 0, 66), "Deliver the order to the south side street", A.PARK),
	], D, 105, 130, true))
	entries.append(_event("mechanic", "Mechanic", garage + Vector3(-14, 0, 24), [
		_stop(depot, "Collect the spare part", A.PICKUP, 7.5),
		_stop(garage, "Fit the replacement part at West Garage", A.REPAIR, 7.0),
	], D, 0, 130, true))
	entries.append(_event("farmer", "Farmer", farm + Vector3(14, 0, 21), [
		_stop(supply, "Load the crop crates", A.PICKUP, 8.0),
		_stop(market_lane, "Take the harvest to the market", A.PARK, 8.0),
	], D, 130, 165, true))
	entries.append(_event("builder", "Construction Worker", garage + Vector3(26, 0, 10), [
		_stop(depot + Vector3(9, 0, 0), "Load the construction supplies", A.PICKUP, 9.0),
		_stop(farm, "Unload at the Mill Farms works", A.PARK, 8.0),
	], D | C, 125, 160, true))
	entries.append(_event("rescue_worker", "Rescue Worker", ridge + Vector3(13, 0, 19), [
		_stop(flat_peak + Vector3(-9, 0, 0), "Find the stranded hiker near the west slope", A.RESCUE, 4, true),
		_stop(ridge, "Bring the hiker to the junction"),
	], 0, 105, 150, true))
	entries.append(_event("shopkeeper", "Shopkeeper", market_lane + Vector3(38, 0, 8), [
		_stop(depot, "Pick up the shop stock", A.PICKUP, 8.0),
		_stop(market_lane, "Sell the stock at the market", A.PARK, 8.0),
	], D, 110, 155, true))
	entries.append(_event("waste", "Garbage Collector", residential + Vector3(14, 0, -18), [
		_stop(residential + Vector3(0, 0, -66), "Collect the north-side waste bags", A.PICKUP, 7.0),
		_stop(residential + Vector3(0, 0, 66), "Collect the south-side waste bags", A.PICKUP, 7.0),
		_stop(depot, "Drop everything off at the depot", A.PARK, 8.0),
	], D, 120, 150, true))
	entries.append(_event("treasure_hunter", "Treasure Hunter", foundry + Vector3(15, 0, 16), [
		_stop(factory, "Read the clue inside the old workshop", A.PICKUP, 3.5, true),
		_stop(_at(-3, 3, 33, 111), "Follow the railway west to the lost cache", A.PICKUP, 3.5, true),
	], 0, 0, 145, true))
	var business: WorldActivity = _event("business", "Business Owner", market + Vector3(22, 0, -17), [], 0, 0, 0, true)
	business.business = true
	entries.append(business)
	return entries


static func _at(x: int, z: int, local_x: float, local_z: float, height: float = 0.0) -> Vector3:
	return Vector3(x * 256.0 + local_x, height, z * 256.0 + local_z)


static func _stop(position: Vector3, hint: String, action: WorldActivity.Action = A.REACH,
		radius: float = 7.0, hidden: bool = false) -> WorldActivity.Stop:
	var stop: WorldActivity.Stop = WorldActivity.Stop.new()
	stop.position = position
	stop.hint = hint
	stop.action = action
	stop.radius = radius
	stop.hidden = hidden
	return stop


static func _event(id: String, title: String, start: Vector3, stops: Array[WorldActivity.Stop],
		rules: int, seconds: float, reward: int, job: bool = false) -> WorldActivity:
	var event: WorldActivity = WorldActivity.new()
	event.id = id
	event.title = title
	event.start = start
	event.stops = stops
	event.rules = rules
	event.seconds = seconds
	event.reward = reward
	event.job = job
	return event
