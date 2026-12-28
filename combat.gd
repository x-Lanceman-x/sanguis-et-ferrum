# One vehicle's armor, systems and weapons, and direct fire between two of them.
# Vehicle stats come from data/vehicles.json and the player's own designs (design.gd); weapon templates match the printed Centurion template.
extends RefCounted
const Design = preload("res://design.gd")
# Template rows are widths centred on the arrow column, or lists of columns where a row has gaps.
const HEAP = {"25mm": [1,1,1,1], "50mm": [3,1,1,1], "100mm": [3,3,1,1,1], "150mm": [5,3,3,1,1,1,1], "200mm": [5,5,3,3,1,1,1,1]}
const APDS = {"25mm": [1,3,1], "50mm": [1,3,3], "100mm": [1,3,3,5], "150mm": [1,3,3,5,3], "200mm": [1,3,5,7,5,3]}
const HAMMER = {"25mm": [1,1,3], "50mm": [1,1,1,3], "100mm": [1,1,1,1,5]} # not made for 150 and 200 mm
const SHELLS = {"HEAP": HEAP, "APDS": APDS, "Hammer Head": HAMMER}
const MDC = {"MDC-8": [5,3], "MDC-10": [5,3,1,1], "MDC-12": [5,3,3,1]}
const MISSILE = {"tvlg": [1,1,1,5,5], "smlm": [9, [-4,-2,0,2,4], [-2,0,2], 1]}
const LASER = {"1.5/1 Laser": 2, "1.5/2 Laser": 3, "1.5/3 Laser": 4, "1.5/4 Laser": 5, "1.5/5 Laser": 6, "1.5/6 Laser": 7, "3/6 Laser": 8, "5/6 Laser": 9, "7.5/6 Laser": 10} # boxes, straight down
const RANGE = {"25mm": 6, "50mm": 6, "100mm": 10, "150mm": 15, "200mm": 15}
# Men lost to a hit, by die roll less cover, from -1 to 10. From the rulebook's Infantry Damage Table; lasers use the row for their damage points.
const LOSSES = {"1.5/1 Laser": [0,0,0,0,0,0,0,1,1,1,1,1], "1.5/2 Laser": [0,0,0,0,0,0,0,1,2,2,2,2], "1.5/3 Laser": [0,0,0,0,0,0,0,1,2,2,2,2], "1.5/4 Laser": [0,0,0,0,0,0,0,1,2,2,2,2], "1.5/5 Laser": [0,0,0,0,0,0,0,1,2,2,2,2], "1.5/6 Laser": [0,0,0,0,0,0,0,1,2,2,2,2], "3/6 Laser": [0,0,0,0,0,0,0,1,2,3,3,3],
	"5/6 Laser": [0,0,0,0,0,0,1,2,2,3,3,3], "7.5/6 Laser": [0,0,0,0,0,1,2,2,2,3,3,3], "MDC-8": [0,0,0,0,0,0,0,1,2,3,3,3], "MDC-10": [0,0,0,0,0,1,2,2,2,3,3,3], "MDC-12": [0,0,0,0,0,1,2,2,2,3,3,4],
	"200mm": [0,0,0,0,1,2,3,3,3,3,4,5], "150mm": [0,0,0,0,0,1,2,3,3,3,3,4], "100mm": [0,0,0,0,0,1,2,2,2,3,3,3], "50mm": [0,0,0,0,0,0,0,1,2,2,2,2], "25mm": [0,0,0,0,0,0,0,1,2,2,2,2], "AP Laser": [0,0,1,1,1,1,2,3,4,5,6,7],
	"IWF 9": [0,0,0,0,1,2,3,4,4,4,4,4], "IWF 7": [0,0,0,0,0,1,2,3,3,3,3,4], "IWF 5": [0,0,0,0,0,0,1,2,2,3,3,3], "IWF 3": [0,0,0,0,0,0,0,1,2,2,2,2], "IWF 1": [0,0,0,0,0,0,0,0,1,1,1,1], "Mortar": [0,0,1,1,2,2,3,3,4,4,5,5],
	"HAFE-I": [0,1,2,2,3,3,4,5,6,6,7,8], "Minefield": [0,0,0,0,1,2,3,4,5,6,7,8]}
const VULCANS = {"Vulcan-1": [0,5,2,1], "Vulcan-2": [0,8,4,2,1], "Vulcan-3": [0,9,5,3,2,1], "Vulcan-4": [0,9,6,4,3,2]} # roll needed per missile, by number engaged
const SIDES = ["Front", "Right", "Left", "Stern", "Bottom", "Turret"]
const COVER = {"Light Woods": 1, "Heavy Woods": 2, "Rubble": 1, "Buildings": 2}

const HULL_DOWN = 2 # to-hit penalty against a vehicle in a crater
const SMOKE = 2 # and against one in smoke
# Installation Table: only turret weapons matter on the ground. Its 100-point shield is a factor of 10.
const FORT_SHIELD = 10
const FORT_ARMOR = 40
const FORT_BASE = {"type": "Defense installation", "mass": 0, "thrust": 1, "points": 0, "infantry": false, "digging": false, "drive": "ground", "armor": {"Front": 0, "Right": 0, "Left": 0, "Stern": 0, "Bottom": 0, "Turret": 100}, "shield": {"Front": 10, "Right": 10, "Left": 10, "Stern": 10, "Bottom": 0}, "hull": "fort_deck"}
const FORT_ARMS = {1: [["7.5/6 Laser", "turret/side_L", "laser_75"], ["7.5/6 Laser", "turret/side_R", "laser_75"], ["200mm", "turret/gun", "gun_200"]],
	2: [["200mm", "turret/gun", ["gun_200", -0.055, 0, 0]], ["200mm", "turret/gun#2", ["gun_200", 0.055, 0, 0]], ["7.5/6 Laser", "turret/side_L", "laser_75"]],
	3: [["200mm", "turret/gun", ["gun_200", -0.055, 0, 0]], ["200mm", "turret/gun#2", ["gun_200", 0.055, 0, 0]], ["Vulcan-3", "turret/roof_R", "vulcan_3"]],
	4: [["Vulcan-4", "turret/roof_R", "vulcan_4"], ["200mm", "turret/gun", ["gun_200", -0.055, 0, 0]], ["200mm", "turret/gun#2", ["gun_200", 0.055, 0, 0]]]}
static func fort_spec(kind: int) -> Dictionary:
	var out := FORT_BASE.duplicate(true)
	out["fit"] = {"turret": "turret_large"}
	out["weapons"] = []
	for w in FORT_ARMS[kind]:
		out.weapons.append({"name": w[0], "mount": "Turret", "key": w[1]})
		out.fit[w[1]] = w[2]
	out.fit["turret/mast"] = "sensor_dish"
	return out
var fort = null # the Building this turret stands on
var breached: Array = [] # floors of it where the last hit reached the people inside
const SQUAD = {"type": "Infantry squad", "mass": 0, "thrust": 0, "points": 0, "infantry": false, "digging": false, "armor": {"Front": 0, "Right": 0, "Left": 0, "Stern": 0, "Bottom": 0, "Turret": 0}, "shield": {"Front": 0, "Right": 0, "Left": 0, "Stern": 0}, "weapons": []}
static var catalog := {}
var type := ""
var spec := {}
var troops := "Regular" # Green, Regular or Elite
var hold_hits := false # hits wait in "placing" for the player to choose their column
var results: Array = [] # the last volley for the log, a line per weapon that is already settled
var placing: Array = [] # {side, col, shape, name}
var shifted := 0 # hits of the last volley moved by troop quality
var armor := {}
var shield := {}
var weapons: Array = [] # {name, kind, mount, key, range, ammo}; kind is laser, mdc, gauss, tvlg, smlm, ap, vulcan or engineer
var vulcan: Array = [] # empty without a Vulcan system
var hits := {} # armor: side -> {Vector2i(column, row): true}
# Internal boxes, laid out as on the record sheet. Stern, Left, Front and Right share one strip.
const OFFSET = {"Stern": 0, "Left": 12, "Front": 24, "Right": 36, "Turret": 0, "Bottom": 0}
const WIDTH = {"hull": 46, "Turret": 10, "Bottom": 10}
# name: [first column, last column, first row, last row]
const PARTS = {
	"hull": {"Vehicle Destroyed": [0,45,10,11], "Stern Shield A": [0,1,2,9], "Thrust -1/4": [2,3,2,9], "Thrust -1/2": [4,4,2,9], "Thrust -3/4": [5,5,2,9], "Stern Shield B": [6,7,2,9], "Infantry": [8,11,2,9],
		"Left Shield A": [12,13,3,9], "Left Vane": [14,17,3,9], "Left Shield B": [18,19,3,9], "TS&R A": [20,25,0,1], "TS&R B": [32,37,0,1],
		"Hull 1": [20,24,4,7], "Ammo 1": [20,24,8,9], "Front Shield A": [26,27,4,9], "Driver": [28,29,4,9], "Front Shield B": [30,31,4,9], "Hull 2": [33,37,4,7], "Ammo 2": [33,37,8,9],
		"Right Shield A": [38,39,3,9], "Right Vane": [40,43,3,9], "Right Shield B": [44,45,3,9]},
	"Turret": {"Comm": [1,4,3,4], "Targeting": [5,8,3,4], "Gunner": [0,1,5,9], "Turret Weapons": [2,7,5,9], "Commander": [8,9,5,9], "Vehicle Destroyed": [0,9,10,11]},
	"Bottom": {"Bottom Shield A": [0,1,0,7], "Digging": [2,3,0,7], "Helm": [4,5,0,7], "Grav Drive": [6,7,0,7], "Bottom Shield B": [8,9,0,7], "Ammo 3": [0,9,8,9], "Vehicle Destroyed": [0,9,10,11]}}
# Ground vehicles have an engine and running gear instead of a grav drive and vanes, and no shields. Layout from Legatus.
const GROUND_PARTS = {
	"hull": {"Vehicle Destroyed": [0,45,10,11], "Thrust -1/4": [0,2,0,9], "Thrust -1/2": [3,5,0,9], "Thrust -3/4": [6,7,0,9], "Infantry": [8,11,0,9], "Left Mobility": [12,19,0,9],
		"Hull 1": [20,27,0,7], "Driver": [28,29,0,7], "Hull 2": [30,37,0,7], "Ammo 1": [20,37,8,9], "Right Mobility": [38,45,0,9]},
	"Turret": {"Comm": [0,4,0,4], "Targeting": [5,9,0,4], "Gunner": [0,1,5,9], "Turret Weapons": [2,7,5,9], "Commander": [8,9,5,9], "Vehicle Destroyed": [0,9,10,11]},
	"Bottom": {"Digging": [0,2,0,7], "Helm": [3,5,0,7], "Engine": [6,9,0,7], "Ammo 3": [0,9,8,9], "Vehicle Destroyed": [0,9,10,11]}}
var layout: Dictionary = PARTS
var ground := false
var inner := {"hull": {}, "Turret": {}, "Bottom": {}}
var known := {} # part -> boxes already applied
var out := {} # crew member -> true while unconscious
var destroyed := false
var painted_by := {} # enemy vehicles that have painted this one, this turn
var fresh := {} # knocked out this turn
var crew := false # a dismounted vehicle crew, not a fighting unit
var crew_out := false # this vehicle is a wreck and its crew has had its chance to get out
var squad := false # squad.gd sets this
var veiled := false # hidden from the start: the other side does not know it is there
var hiding := 0 # squads: 1 going to ground this turn, 2 concealed
var blast := -1 # speed when its ammunition blew up, or -1
var paid := 0 # men already lost to hits on the infantry compartment
var charges := 0 # digging charges left
var grenades := 4 # smoke grenade salvoes left; the number is from Legatus
var threw := false # one salvo a turn
var used := {} # weapons fired this turn, by key
var aimed := Vector2i.ZERO # hex the direct weapons fired at this turn
var shaken := false # internal damage since the last morale check
var broke_on := 0 # turn its morale broke, 0 while it holds
var withdrawing := false # from the turn after that
var gone := false # has left the map
var attackers: Array = [] # vehicles that fired on it this turn
var past_attackers: Array = [] # and last turn
var paint_tries: Array = [] # vehicles that tried to paint it this turn
var rolls := -1 # interception rolls left; -1 means not yet declared
var need := 0
var incoming: Array = [] # my missile hits waiting on the target's Vulcan

static func vehicles() -> Dictionary:
	if catalog.is_empty():
		catalog = Design.canon().duplicate()
		var mine := Design.mine()
		for name in mine: catalog[name] = Design.spec(mine[name])
	return catalog

# Reads the custom vehicles again. Never during a battle: vehicles in play look themselves up here.
static func refresh() -> void:
	catalog = {}

static func kind_of(name: String) -> String:
	if LASER.has(name): return "laser"
	if name.begins_with("MDC"): return "mdc"
	if name.ends_with("mm"): return "gauss"
	if name.begins_with("TVLG"): return "tvlg"
	if name.begins_with("SMLM"): return "smlm"
	if name.begins_with("Vulcan"): return "vulcan"
	if name.begins_with("GP"): return "arty"
	return "ap" if name.begins_with("AP") else "engineer"

func _init(vehicle := "Liberator") -> void:
	type = vehicle
	spec = SQUAD if vehicle == "Squad" else fort_spec(int(vehicle.get_slice(" ", 1))) if vehicle.begins_with("Installation") else vehicles()[vehicle]
	for side in SIDES: armor[side] = int(spec.armor[side])
	for side in ["Front", "Right", "Left", "Stern", "Bottom"]: shield[side] = int(spec.shield.get(side, 0))
	ground = spec.get("drive", "") == "ground"
	if ground: layout = GROUND_PARTS
	if spec.digging: charges = 4
	for w in spec.weapons:
		var kind := kind_of(w.name)
		var reach: int = {"laser": 20, "mdc": 20, "arty": 20, "tvlg": 6, "smlm": 10}.get(kind, RANGE.get(w.name, 0))
		weapons.append({"name": w.name, "kind": kind, "mount": w.mount, "key": w.key, "range": 3 if kind == "ap" else reach, "ammo": int(w.name.get_slice(" ", 1)) if kind in ["tvlg", "smlm"] else -1})
		if kind == "engineer": charges = 8
		if kind == "vulcan": vulcan = VULCANS[w.name]

# Systems this vehicle does not carry count as ballistic protection.
func fitted(part: String) -> bool:
	if part == "Infantry": return spec.infantry
	if part == "Digging": return spec.digging
	if part in ["Hull 1", "Hull 2"]: return weapons.any(func(w): return w.mount == part)
	return true

static func group(side: String) -> String:
	return side if side in ["Turret", "Bottom"] else "hull"

func is_hit(side: String, x: int, y: int) -> bool:
	var rows: int = armor[side] / 10
	if y < rows: return hits.get(side, {}).has(Vector2i(x, y))
	return inner[group(side)].has(Vector2i(OFFSET[side] + x, y - rows))

func boxes(part: String) -> int:
	return known.get(part, 0)

func lost(part: String) -> bool:
	return boxes(part) > 0

func both(part: String) -> bool:
	return lost(part + " A") and lost(part + " B")

# How many boxes a system has on this vehicle's record sheet.
func size_of(part: String) -> int:
	for grp in layout:
		if layout[grp].has(part):
			var b: Array = layout[grp][part]
			return (b[1] - b[0] + 1) * (b[3] - b[2] + 1)
	return 99

func dead(part: String) -> bool: # every box gone
	return boxes(part) >= size_of(part)

static func check(target: int) -> bool:
	var die := randi_range(1, 10)
	return die == 1 or (die != 10 and die <= target)

# What is left of full thrust: so many quarters, halves rounded up. This gives the record sheet's table, which stops at 13.
static func cut_thrust(full: int, quarters: int) -> int:
	return maxi(1, (full * quarters + 2) / 4)

# Put newly marked components into effect on vehicle g.
func apply(g) -> Array[String]:
	var news: Array[String] = []
	var struck: Array = []
	for grp in layout:
		for part in layout[grp]:
			var b: Array = layout[grp][part]
			var n := 0
			for cell in inner[grp]:
				if cell.x >= b[0] and cell.x <= b[1] and cell.y >= b[2] and cell.y <= b[3]: n += 1
			if n <= known.get(part, 0) or not fitted(part): continue
			if not known.has(part): struck.append(part)
			known[part] = n
			shaken = true
			if part in ["Gunner", "Commander", "Driver"]:
				var all := size_of(part)
				if n >= all or not check(8 - n):
					out[part] = true
					fresh[part] = true
					news.append(part.to_lower() + (" killed" if n >= all else " unconscious"))
				else: news.append(part.to_lower() + " wounded, still awake")
			if part.begins_with("Ammo") and not check(7 - n):
				destroyed = true
				blast = absi(g.velocity)
				news.append("AMMUNITION EXPLODES")
	for part in struck:
		if not part in ["Gunner", "Commander", "Driver"] and not effect_of(part) in news: news.append(effect_of(part))
	if lost("Vehicle Destroyed"): destroyed = true
	if not destroyed and dead("Gunner") and dead("Commander") and dead("Driver"):
		destroyed = true
		news.append("whole crew killed")
	for t in [["Thrust -3/4", 1], ["Thrust -1/2", 2], ["Thrust -1/4", 3]]:
		if lost(t[0]):
			var now := cut_thrust(g.base_thrust, t[1])
			if g.wheeled: g.vp = maxi(0, g.vp - (g.max_thrust - now))
			g.max_thrust = now
			break
	g.no_left = lost("Left Vane")
	g.no_right = lost("Right Vane")
	g.tsr_lost = both("TS&R")
	g.driver_out = out.has("Driver") or lost("Helm")
	g.thrust = 0 if g.driver_out else mini(g.thrust, g.max_thrust)
	g.halted = lost("Left Mobility") or lost("Right Mobility")
	if g.halted or (g.wheeled and g.driver_out): g.vp = 0
	if (lost("Grav Drive") or lost("Engine") or destroyed) and not g.immobile:
		g.immobile = true
		g.end_turn(true)
	if destroyed: g.hull_down = false # the crater is free again
	return news

# A withdrawing vehicle only shoots back: at whoever tried to paint it this turn or fired on it last turn.
func may_fire_at(n: int) -> bool:
	return not withdrawing or n in past_attackers or n in paint_tries

# Damaged systems for the status card: [name, effect, whether it hurts right now].
func damage_report(g) -> Array:
	var list: Array = []
	if destroyed: list.append(["Vehicle Destroyed", "The tank is out of the game.", true])
	if broke_on > 0: list.append(["Morale broken", "%s It must leave over its own map edge as fast as is safe, and cannot paint or fire missiles indirectly. It may only fire at vehicles that try to paint it this turn or fired on it last turn." % ("Withdrawing." if withdrawing else "Finishes this turn normally, then withdraws."), true])
	if lost("Grav Drive"): list.append(["Grav Drive", "Cannot move or turn for the rest of the game. Weapons and shields still work.", true])
	if lost("Engine"): list.append(["Engine", "Cannot move or turn for the rest of the game. Weapons still work.", true])
	if lost("Left Mobility") or lost("Right Mobility"): list.append(["Mobility", "Tracks or wheels are wrecked: cannot move for the rest of the game, but can still turn.", true])
	if lost("Helm") and ground: list.append(["Helm", "Cannot move or turn for the rest of the game. Weapons still work.", true])
	elif lost("Helm"): list.append(["Helm", "No thrust, turning or grounding for the rest of the game. If moving, it drifts straight on until it hits something or leaves the map, and speeding rolls fail except on a 1.", true])
	for crew in [["Driver", size_of("Driver"), "cannot move or turn." if ground else "if moving, it drifts straight on until it hits something or leaves the map. Speeding rolls fail except on a 1."],
			["Gunner", 10, "if the commander is out too, the tank cannot fire or use its Vulcan."],
			["Commander", 10, "cannot paint or fire missiles indirectly. If the gunner is out too, the tank cannot fire at all."]]:
		var n := boxes(crew[0])
		if n == 0: continue
		if n >= crew[1]: list.append([crew[0], "Dead: " + crew[2], true])
		elif out.has(crew[0]): list.append([crew[0], "Unconscious: %s Wakes on a roll of %d or less at the end of a turn." % [crew[2], maxi(1, 8 - n)], true])
		else: list.append([crew[0], "Wounded but conscious, so no effect yet. Another hit means a new roll to stay awake.", false])
	if lost("Turret Weapons"): list.append(["Turret Weapons", "Every turret weapon, the painting laser and any Vulcan are out for the rest of the game. Hull weapons still work.", true])
	if lost("Targeting"): list.append(["Targeting", "-%d to every to-hit number, one for each box hit." % boxes("Targeting"), true])
	if lost("Comm"): list.append(["Comm", "Cannot paint, fire missiles indirectly, or benefit from targets painted by other tanks.", true])
	for n in [1, 2]:
		if lost("Hull %d" % n): list.append(["Hull %d" % n, "Destroyed: %s." % ", ".join(weapons.filter(func(w): return w.mount == "Hull %d" % n).map(func(w): return w.name)), true])
	if lost("Thrust -3/4") or lost("Thrust -1/2") or lost("Thrust -1/4"):
		list.append(["Movement" if ground else "Thrust", ("Movement points are" if ground else "Maximum thrust is") + " cut from %d to %d. Only the worst reduction counts." % [g.base_thrust, g.max_thrust], true])
	if lost("Left Vane"): list.append(["Left Vane", "Cannot turn left.", true])
	if lost("Right Vane"): list.append(["Right Vane", "Cannot turn right.", true])
	if lost("TS&R A") or lost("TS&R B"):
		list.append(["TS&R", "Both circuits are out: every speed limit is halved." if both("TS&R") else "One of two circuits hit: no effect yet. Losing both halves every speed limit.", both("TS&R")])
	for side in ["Front", "Left", "Right", "Stern"]:
		var name: String = side + " Shield"
		if lost(name + " A") or lost(name + " B"):
			list.append([name, "Both generators are out: this side's shield is 0, so lasers and missiles hit it more easily." if both(name) else "One of two generators hit: the shield still works. Losing both drops it to 0.", both(name)])
	var ammo := 0
	for n in [1, 2, 3]: ammo += boxes("Ammo %d" % n)
	if ammo > 0: list.append(["Ammo", "The ammunition survived this hit. Every further hit here risks an explosion that destroys the tank.", false])
	if lost("Bottom Shield A") or lost("Bottom Shield B"):
		list.append(["Bottom Shield", "The belly has no shield left, which helps mines and anyone shooting up at it in high flight." if both("Bottom Shield") else "One of two generators hit: the belly shield still works.", both("Bottom Shield")])
	if lost("Digging"): list.append(["Digging", "Digging cannons are out: it cannot dig craters for the rest of the game.", true])
	if lost("Infantry"): list.append(["Infantry", "%d of %d boxes hit. Every 4 kill one man riding inside, and losing them all kills the squad and closes the compartment." % [boxes("Infantry"), size_of("Infantry")], dead("Infantry")])
	return list

# End of the vehicle's turn: unconscious crew may wake.
func recover(g) -> void:
	for who in out.keys():
		if fresh.erase(who): continue
		if not dead(who) and check(8 - boxes(who)): out.erase(who)
	g.driver_out = out.has("Driver") or lost("Helm")

# Shield factor on a side right now.
func shielding(side: String) -> int:
	return 0 if both(side + " Shield") else int(shield.get(side, 0))

# Crash and grounding damage goes straight across the rows.
func pound(side: String, points: int) -> void:
	if fort != null and side != "Turret": return # its walls are the building's
	var y := 0
	while points > 0 and y < 22:
		for x in 10:
			if points > 0 and not is_hit(side, x, y):
				mark(side, x, [1], y)
				points -= 1
		y += 1
var fired := false

static func point(c: Vector2i) -> Vector2:
	return Vector2(c.x * 1.5, (c.y + (0.5 if c.x % 2 == 0 else 0.0)) * sqrt(3.0))

static func distance(a: Vector2i, b: Vector2i) -> int:
	var q := b.x - a.x
	var r := (b.y - (b.x + (b.x & 1)) / 2) - (a.y - (a.x + (a.x & 1)) / 2)
	return (absi(q) + absi(r) + absi(q + r)) / 2

static func top(g, c: Vector2i) -> int: # woods and smoke both stand one level high, buildings one a floor
	var h: Dictionary = g.hex_at(c)
	return h.elev + maxi(1 if h.terrain.ends_with("Woods") or g.smoke.has(c) else 0, g.buildings[c].standing if g.buildings.has(c) else 0)

# "up" is how far above the ground each end is: the floor a squad is on, or a building's height.
static func los(g, a: Vector2i, b: Vector2i, up_a := 0, up_b := 0) -> bool:
	if not line_clear(g, a, b, up_a, up_b, 0.001): return false
	# A line along the edge between two hexes: the defender picks which one counts, so both must be clear.
	var d := (point(b) - point(a)).abs()
	if a == b or not (d.y < 0.01 or absf(d.y - sqrt(3.0) * d.x) < 0.01): return true
	return line_clear(g, a, b, up_a, up_b, -0.001)

static func line_clear(g, a: Vector2i, b: Vector2i, up_a: int, up_b: int, nudge: float) -> bool:
	var line: Array[Vector2i] = []
	for i in range(1, 200):
		var p := point(a).lerp(point(b), i / 200.0) + Vector2(nudge, nudge)
		var best := a
		var column := roundi(p.x / 1.5)
		for x in range(column - 1, column + 2):
			var row := roundi(p.y / sqrt(3.0) - (0.5 if x % 2 == 0 else 0.0))
			for y in range(row - 1, row + 2):
				if p.distance_squared_to(point(Vector2i(x, y))) < p.distance_squared_to(point(best)):
					best = Vector2i(x, y)
		if best != a and best != b and best not in line:
			line.append(best)
	if line.is_empty(): return true
	var from: int = g.hex_at(a).elev + up_a
	var to: int = g.hex_at(b).elev + up_b
	for c in line:
		if top(g, c) > maxi(from, to): return false
	if from < to and top(g, line[0]) >= to: return false
	if from > to and top(g, line[-1]) >= from: return false
	return true

# Degrees between a vehicle's nose and a hex, 0 to 180.
static func bearing(g, c: Vector2i) -> float:
	return off_nose(g, point(c) - point(g.pos))

static func off_nose(g, way: Vector2) -> float:
	return off_nose_at(g.facing, way)

static func off_nose_at(facing: int, way: Vector2) -> float:
	if way == Vector2.ZERO: return 0.0
	return rad_to_deg(absf(Vector2.from_angle(-PI / 2 + facing * PI / 3).angle_to(way)))

# Which way one unit sees another. In a shared hex it goes by how the later one came in:
# it is still on the side it entered from, looking at the one that was there first.
static func toward(g, other) -> Vector2:
	if g.pos != other.pos: return point(other.pos) - point(g.pos)
	var late = other if other.arrived > g.arrived else g
	if late.came == Vector2i.ZERO: return Vector2.ZERO
	var inward := point(late.pos) - point(late.came)
	return -inward if late == other else inward

# The side of "target" that "by" is shooting at.
static func side_hit(target, by) -> String:
	var way := toward(target, by)
	var b := off_nose(target, way)
	if b <= 60.5: return "Front"
	if b >= 119.5: return "Stern"
	var nose := Vector2.from_angle(-PI / 2 + target.facing * PI / 3)
	return "Right" if nose.angle_to(way) > 0 else "Left"

# To-hit penalty for shooting at a vehicle where it is now: terrain, crater and smoke all add up.
static func cover_of(t) -> int:
	if t.level > 0 or t.falling: return 0 # nothing to hide behind up there
	if t.fort: return SMOKE if t.smoke.has(t.pos) else 0 # buildings get no help from terrain
	return COVER.get(t.hex_at(t.pos).terrain, 0) + (HULL_DOWN if t.hull_down else 0) + (SMOKE if t.smoke.has(t.pos) else 0)

# House rule: two squads on the same floor of the same building, close enough to fight inside it.
static func face_to_face(g, t) -> bool:
	return g.indoor_fights and g.pos == t.pos and g.floor > 0 and g.floor == t.floor and g.walks() and t.walks() and not g.fort and not t.fort and not g.wheeled and not t.wheeled

# Shooting up at a vehicle in high flight: 0 if this is not that, 1 at one just above the trees, 2 at one flying low.
# Its belly shield counts, and from below low flight every hit is on the belly too.
static func from_below(g, t) -> int:
	return t.level if t.level > g.level else 0

# Where a hit from below lands on a vehicle at tree-top height: the belly on 7 or less, range added to the die.
static func belly_hit(below: int, r: int) -> bool:
	return below == 2 or randi_range(1, 10) + r <= 7

static func base_for(r: int) -> int:
	return 12 if r <= 1 else 11 if r <= 3 else 10 if r <= 6 else 9 if r <= 10 else 8 if r <= 15 else 7

# Engineering gear sits in both hull mounts and needs both.
func engineer() -> bool:
	var kit := weapons.filter(func(w): return w.kind == "engineer")
	return not kit.is_empty() and not kit.any(broken)

func can_dig() -> bool:
	return charges > 0 and not destroyed and not lost("Digging")

func crewed() -> bool: # someone awake at the weapons
	return not destroyed and not gone and not (out.has("Gunner") and out.has("Commander"))

func can_throw() -> bool:
	return grenades > 0 and not threw and crewed()

# A Gauss cannon that did not fire this turn and can put a smoke round into this hex, or {}.
# If other direct weapons fired, it has to be the hex they fired at.
# The gravitic cannon of an artillery vehicle, or {} if it has none that works.
func big_gun() -> Dictionary:
	for w in weapons: if w.kind == "arty" and not broken(w): return w
	return {}

func gun_ready() -> bool:
	return not squad and crewed() and not big_gun().is_empty() and not used.has(big_gun().key)

# Fired straight at a hex in sight: 7 or less at any range.
func gun_need() -> int:
	return 7 - boxes("Targeting")

# Roughly what its best round would do from here, for the AI. HELL rounds need 6 hexes; closer in it has to use blast rounds.
func gun_worth(sol: Dictionary) -> float:
	if not gun_ready() or not sol.direct or sol.get("wet", false) or sol.get("hidden", false) or sol.range > 20 or sol.range < 2: return 0.0
	return (45.0 if sol.range >= 6 else 20.0) * chance(gun_need()) / 100.0

func smoke_gun(g, c: Vector2i) -> Dictionary:
	if not crewed() or withdrawing or c == g.pos: return {}
	if aimed != Vector2i.ZERO and c != aimed: return {}
	var r := distance(g.pos, c)
	for w in weapons:
		if not w.kind in ["gauss", "arty"] or broken(w) or used.has(w.key) or r > w.range: continue
		if w.mount != "Turret" and bearing(g, c) > 60.5: continue
		if los(g, g.pos, c, g.lift()): return w
	return {}

func has_smoke_gun() -> bool:
	return crewed() and not withdrawing and weapons.any(func(w): return w.kind in ["gauss", "arty"] and not broken(w) and not used.has(w.key))

# Where a hit on an installation lands, by the building rules: a floor by die roll, or above them the turret.
func strike_point() -> String:
	var level := randi_range(1, 10)
	return "Turret" if level > fort.standing else "Floor %d" % level

func top_row(side: String, col: int) -> int:
	if side.begins_with("Floor"): return 0
	var row := 0
	while is_hit(side, col, row):
		row += 1
	return row

# Damage since the last account of it, for the battle log.
var tally := {"armor": 0, "inside": 0, "parts": []}

# "14 armor, 3 internal: gunner, targeting", and start counting afresh.
func account() -> String:
	var list: Array = []
	if tally.armor > 0: list.append("%d armor" % tally.armor)
	if tally.inside > 0: list.append("%d internal%s" % [tally.inside, ": " + ", ".join(tally.parts) if not tally.parts.is_empty() else ", no system hit"])
	tally = {"armor": 0, "inside": 0, "parts": []}
	return ", ".join(list) if not list.is_empty() else "nothing left to hit there"

# Plain names for the boxes on the record sheet.
static func plain(part: String) -> String:
	if part == "Vehicle Destroyed": return "VEHICLE DESTROYED"
	if part.begins_with("Ammo"): return "AMMUNITION"
	if part.begins_with("Thrust"): return "thrust"
	if part.begins_with("TS&R"): return "TS&R"
	if part.begins_with("Hull"): return part.to_lower() + " weapons"
	return part.trim_suffix(" A").trim_suffix(" B").to_lower()

# The working system behind an internal box, or "" for ballistic protection.
func part_at(grp: String, cell: Vector2i) -> String:
	for part in layout[grp]:
		var b: Array = layout[grp][part]
		if cell.x >= b[0] and cell.x <= b[1] and cell.y >= b[2] and cell.y <= b[3] and fitted(part): return plain(part)
	return ""

# What losing a system means, for the log.
func effect_of(part: String) -> String:
	var pair := part.trim_suffix(" A").trim_suffix(" B")
	if pair != part: return ("speed limits halved" if pair == "TS&R" else pair.to_lower() + " down") if both(pair) else "%s hit (1 of 2)" % (pair if pair == "TS&R" else pair.to_lower())
	if part.begins_with("Thrust"): return "%s cut by %s" % ["movement" if ground else "thrust", part.get_slice("-", 1)]
	if part.begins_with("Hull"): return part.to_lower() + " weapons knocked out"
	if part.begins_with("Ammo"): return "ammunition hit"
	return {"Comm": "comms out", "Targeting": "targeting damaged, -%d to hit" % boxes("Targeting"), "Turret Weapons": "turret weapons knocked out", "Left Vane": "cannot turn left", "Right Vane": "cannot turn right",
		"Digging": "digging cannons out", "Helm": "helm out, cannot steer", "Grav Drive": "grav drive out, cannot move", "Engine": "engine out, cannot move", "Left Mobility": "running gear wrecked, cannot move", "Right Mobility": "running gear wrecked, cannot move",
		"Infantry": "infantry bay hit", "Vehicle Destroyed": "DESTROYED"}.get(part, part.to_lower() + " hit")

# Returns the number of new internal boxes. Internal damage can cross into a neighbouring section.
func mark(side: String, col: int, shape: Array, at_row: int) -> int:
	if side.begins_with("Floor"):
		var before: int = fort.lost.size()
		breached = fort.strike(shape, int(side.get_slice(" ", 1)))
		tally.armor += fort.lost.size() - before
		return 0
	var count := 0
	var rows: int = armor[side] / 10
	var grp := group(side)
	if not hits.has(side): hits[side] = {}
	for dy in shape.size():
		for dx in (shape[dy] if shape[dy] is Array else range(-(int(shape[dy]) / 2), int(shape[dy]) / 2 + 1)):
			var x: int = col + int(dx)
			var y := at_row + dy
			if y < rows:
				if x >= 0 and x <= 9:
					if not hits[side].has(Vector2i(x, y)): tally.armor += 1
					hits[side][Vector2i(x, y)] = true
				continue
			var cell := Vector2i(OFFSET[side] + x, y - rows)
			if cell.x >= 0 and cell.x < WIDTH[grp] and cell.y < 12 and not inner[grp].has(cell):
				inner[grp][cell] = true
				count += 1
				tally.inside += 1
				var part := part_at(grp, cell)
				if part != "" and not part in tally.parts: tally.parts.append(part)
	return count

# Elite troops may shift a hit one column either way; against Green troops the defender may.
# Each side always takes its best option.
func shift(side: String, col: int, shape: Array, by) -> int:
	if by.troops == "Regular" or side.begins_with("Floor"): return col
	var aim := 1.0 if by.troops == "Elite" else -1.0
	var best := col
	var top := aim * harm(side, col, shape)
	for c in [col - 1, col + 1]:
		if c < 0 or c > 9: continue
		var worth := aim * harm(side, c, shape)
		if worth > top:
			top = worth
			best = c
	if best != col: by.shifted += 1
	return best

# How much a hit in this column would hurt: working systems first, then depth of the hole.
func harm(side: String, col: int, shape: Array) -> float:
	var rows: int = armor[side] / 10
	var row := top_row(side, col)
	var sum := float(row)
	var grp := group(side)
	for dy in shape.size():
		var y := row + dy
		for dx in (shape[dy] if shape[dy] is Array else range(-(int(shape[dy]) / 2), int(shape[dy]) / 2 + 1)):
			var x: int = col + int(dx)
			if y < rows:
				if x >= 0 and x <= 9 and not is_hit(side, x, y): sum += 0.1
				continue
			var cell := Vector2i(OFFSET[side] + x, y - rows)
			if cell.x < 0 or cell.x >= WIDTH[grp] or cell.y >= 12 or inner[grp].has(cell): continue
			sum += 1
			for part in layout[grp]:
				var b: Array = layout[grp][part]
				if cell.x >= b[0] and cell.x <= b[1] and cell.y >= b[2] and cell.y <= b[3] and fitted(part): sum += 200 if part == "Vehicle Destroyed" else 10
	return sum

func remove_widowed() -> void:
	for side in hits:
		var rows: int = armor[side] / 10
		var open: Array[Vector2i] = []
		var held := {}
		for x in 10:
			open.append(Vector2i(x, rows - 1))
		while not open.is_empty():
			var c: Vector2i = open.pop_back()
			if c.x < 0 or c.x > 9 or c.y < 0 or c.y >= rows or held.has(c) or hits[side].has(c): continue
			held[c] = true
			for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				open.append(c + d)
		for x in 10:
			for y in rows:
				if not held.has(Vector2i(x, y)): hits[side][Vector2i(x, y)] = true

# Painting, and calling on another vehicle's paint, needs a commander and working comms.
func can_command() -> bool:
	return not destroyed and not lost("Comm") and not out.has("Commander")

func can_paint() -> bool:
	return can_command() and not withdrawing and not lost("Turret Weapons")

# To-hit solution against vehicle t: guns ignore shields, lasers and missiles do not.
func solve(g, t, foe) -> Dictionary:
	if t.floor > 0 and not t.fort and not face_to_face(g, t): return solve_house(g, t.pos) # people inside can only be reached through the building
	var r := distance(g.pos, t.pos)
	var side := side_hit(t, g)
	var base := base_for(r)
	var cover := cover_of(t)
	var damage := boxes("Targeting")
	# Damaged comms only allow the use of your own paint. Indirect fire needs someone else's.
	var painted: bool = foe.painted_by.has(self) or (not lost("Comm") and not foe.painted_by.is_empty())
	var spotted: bool = can_command() and not withdrawing and foe.painted_by.keys().any(func(p): return p != self)
	var direct: bool = r == 0 or los(g, g.pos, t.pos, g.lift(), t.lift())
	var below := from_below(g, t)
	if below == 2: side = "Bottom"
	var factor: int = 0 if painted else foe.shielding("Bottom" if below > 0 else side)
	var gun := base - cover - damage
	var sol := {"range": r, "side": side, "base": base, "cover": cover, "damage": damage, "shield": factor, "gun": gun, "energy": gun - factor, "forward": (r == 0 and foe.squad) or off_nose(g, toward(g, t)) <= 60.5,
		"painted": painted, "direct": direct, "ok": r <= 20 and (direct or spotted)}
	sol["spotted"] = spotted
	sol["below"] = below
	if g.submerged() or t.submerged():
		sol.merge({"direct": false, "ok": false, "wet": true}, true)
	if foe.squad: # neither cover nor shields spoil the aim: cover comes off the casualty roll
		sol.merge({"squad": true, "side": "infantry", "cover": 0, "shield": 0, "gun": base - damage, "energy": base - damage, "die_less": cover, "painted": false, "ok": sol.ok and direct}, true)
		if foe.hiding == 2 and r > 0: sol.merge({"direct": false, "ok": false, "hidden": true}, true)
	return sol

# To-hit solution against a building: no help from terrain, and no shields unless an installation covers it.
func solve_house(g, c: Vector2i) -> Dictionary:
	var r := distance(g.pos, c)
	var need: int = base_for(r) - boxes("Targeting")
	var direct: bool = g.buildings.has(c) and not g.submerged() and (r == 0 or los(g, g.pos, c, g.lift(), g.buildings[c].standing))
	return {"range": r, "side": "building", "base": base_for(r), "cover": 0, "damage": boxes("Targeting"), "shield": FORT_SHIELD if g.screened(c) else 0, "gun": need, "energy": need - (FORT_SHIELD if g.screened(c) else 0), "forward": r == 0 or bearing(g, c) <= 60.5,
		"painted": false, "direct": direct, "ok": direct and r <= 20, "spotted": false, "house": true, "moved": false}

# Fire at a building with everything that bears. "hurt" collects [floor index, weapon] for people inside.
var hurt: Array = []
func fire_house(g, c: Vector2i, shell: String, part := "") -> Array[String]:
	shots = []
	incoming = []
	hurt = []
	results = []
	if destroyed: return ["This vehicle is destroyed."]
	if out.has("Gunner") and out.has("Commander"): return ["No conscious gunner or commander."]
	var sol := solve_house(g, c)
	if not sol.ok: return ["No line of sight." if sol.range <= 20 else "Out of range (%d)." % sol.range]
	var list := only(salvo(sol), part)
	if list.is_empty(): return ["No weapon bears at range %d." % sol.range]
	fired = true
	var log: Array[String] = ["Range %d, location building" % sol.range]
	for w in list:
		used[w.key] = true
		if w.ammo < 0: aimed = c
		else: w.ammo -= 1
		hit_house(g.buildings[c], w, shape_of(w, shell), sol.energy if shield_counts(w) else sol.gun, w.name, log)
	return log

func hit_house(house, w: Dictionary, shape: Array, need: int, row: String, log: Array[String]) -> void:
	var die := randi_range(1, 10)
	var hit := die == 1 or (die != 10 and die <= need)
	shots.append({"key": w.key, "kind": w.kind, "name": w.name, "hit": hit})
	if not hit:
		log.append("%s miss (needed %d)" % [w.name, need])
		results.append(missed(called(w), die, need))
		return
	var level := randi_range(1, 10)
	if house.turret != null and not house.turret.destroyed and level > house.standing: # up in the turret of an installation
		var col := randi_range(0, 9)
		house.turret.account()
		house.turret.mark("Turret", col, shape, house.turret.top_row("Turret", col))
		log.append("%s HIT turret" % w.name)
		results.append("%s hits the turret: %s" % [called(w), house.turret.account()])
		return
	log.append("%s HIT floor %d" % [w.name, mini(level, house.standing)])
	var before: int = house.lost.size()
	var harmed: Array = house.strike(shape, level)
	results.append("%s hits floor %d: %d armor" % [called(w), mini(level, house.standing), house.lost.size() - before])
	for f in harmed:
		if LOSSES.has(row): hurt.append([f, row]) # missiles only wreck the building

func can_vulcan() -> bool:
	return not vulcan.is_empty() and not destroyed and not lost("Turret Weapons") and not (out.has("Gunner") and out.has("Commander"))

# Die results of 1 always hit and 10 always miss.
static func chance(need: int) -> int:
	return clampi(need, 1, 9) * 10

func broken(w: Dictionary) -> bool:
	return lost("Turret Weapons") if w.mount == "Turret" else lost(w.mount)

func arms(at_squad := false) -> Array: # weapons that can hurt a vehicle, or a squad
	return weapons.filter(func(w): return w.kind in (["laser", "mdc", "gauss", "ap"] if at_squad else ["laser", "mdc", "gauss", "tvlg", "smlm"]))

static func average_loss(weapon: String, die_less: int) -> float:
	var sum := 0
	for die in range(1, 11): sum += LOSSES[weapon][clampi(die - die_less, -1, 10) + 1]
	return sum / 10.0

func missiles_left() -> int:
	return weapons.filter(func(w): return w.ammo > 0 and not broken(w)).reduce(func(sum, w): return sum + w.ammo, 0)

# Why a weapon cannot fire on this solution, or "" if it can.
func why_not(w: Dictionary, sol: Dictionary) -> String:
	if broken(w): return "destroyed"
	if sol.get("wet", false): return "underwater"
	if sol.get("hidden", false): return "concealed"
	if sol.get("squad", false) and w.kind in MISSILE: return "not against infantry"
	if w.ammo == 0: return "no missiles left"
	if sol.range > w.range: return "out of range (%d)" % w.range
	if w.mount != "Turret" and not sol.forward: return "outside forward arc"
	if not sol.direct:
		if w.ammo < 0: return "no line of sight"
		if not sol.ok: return "needs a friendly paint"
	return ""

# Guns and missiles may go at different targets. "part" is "guns", "missiles" or "" for everything.
static func only(list: Array, part: String) -> Array:
	return list if part == "" else list.filter(func(w): return (w.kind in MISSILE) == (part == "missiles"))

func missiles_bear(sol: Dictionary) -> bool:
	return crewed() and sol.ok and only(arms(sol.get("squad", false)), "missiles").any(func(w): return why_not(w, sol) == "")

func can_shoot(sol: Dictionary) -> bool:
	return not destroyed and not (out.has("Gunner") and out.has("Commander")) and arms(sol.get("squad", false)).any(func(w): return why_not(w, sol) == "")

static func shield_counts(w: Dictionary) -> bool:
	return not w.kind in ["gauss", "mortar"]

# 150 and 200 mm guns have no Hammer Head round, so they load HEAP instead.
static func shape_of(w: Dictionary, shell: String) -> Array:
	match w.kind:
		"laser":
			var line: Array = []
			line.resize(LASER[w.name])
			line.fill(1)
			return line
		"mdc": return MDC[w.name]
		"gauss": return SHELLS[shell].get(w.name, HEAP[w.name])
	return MISSILE[w.kind]

# What fires this turn: every direct weapon that bears, plus at most one SMLM and two TVLGs,
# taken from whichever launchers have the most missiles left.
func salvo(sol: Dictionary) -> Array:
	var able := arms(sol.get("squad", false)).filter(func(w): return why_not(w, sol) == "")
	var list := able.filter(func(w): return w.ammo < 0)
	var spent := {}
	for limit in [["smlm", 1], ["tvlg", 2]]:
		for i in limit[1]:
			var best = null
			for w in able:
				if w.kind == limit[0] and w.ammo - spent.get(w.key, 0) > (0 if best == null else best.ammo - spent.get(best.key, 0)): best = w
			if best == null: break
			spent[best.key] = spent.get(best.key, 0) + 1
			list.append(best)
	return list

# Average armor boxes a salvo removes, used by the computer player.
func expected(sol: Dictionary, part := "") -> float:
	if part == "" and gun_ready(): return gun_worth(sol)
	if not can_shoot(sol): return 0.0
	var sum := 0.0
	for w in only(salvo(sol), part):
		if sol.get("squad", false): # one man counts like six boxes
			sum += average_loss(w.name, sol.die_less) * 6 * chance(sol.gun) / 100.0
			continue
		var boxes_hit := 0
		for row in shape_of(w, "HEAP"): boxes_hit += row.size() if row is Array else int(row)
		sum += boxes_hit * chance(sol.energy if shield_counts(w) else sol.gun) / 100.0
	return sum

# "TVLG 4" is a launcher; what it fires is a TVLG.
static func called(w: Dictionary) -> String:
	return w.name.get_slice(" ", 0) if w.kind in MISSILE else w.name

# An automatic miss is a 10, whatever was needed.
static func missed(weapon: String, die: int, need: int) -> String:
	return "%s misses: rolled %d, needed %d" % [weapon, die, clampi(need, 1, 9)]

static func casualties(down: int) -> String:
	return "nobody hurt" if down == 0 else "%d %s down" % [down, "man" if down == 1 else "men"]

# Fire everything that can bear from vehicle g at vehicle t (whose damage is in "foe").
var shots: Array = [] # the last volley, for the animation: {key, kind, name, hit}
func fire(g, t, foe, shell: String, part := "") -> Array[String]:
	shots = []
	incoming = []
	placing = []
	results = []
	hurt = []
	shifted = 0
	if destroyed: return ["This vehicle is destroyed."]
	if out.has("Gunner") and out.has("Commander"): return ["No conscious gunner or commander."]
	if fired: return ["Already fired this turn."]
	var sol := solve(g, t, foe)
	if sol.range > 20: return ["Out of range (%d)." % sol.range]
	if not sol.ok: return ["Under water." if sol.get("wet", false) else "Target is concealed." if sol.get("hidden", false) else "No line of sight."]
	var list := only(salvo(sol), part)
	if shell == "AP": list = list.filter(func(w): return w.kind == "ap")
	if list.is_empty(): return ["No weapon bears at range %d." % sol.range]
	var side: String = sol.side
	if sol.below > 0: side = "Bottom" if belly_hit(sol.below, sol.range) else side
	elif randi_range(1, 10) <= (7 if t.hull_down else 3): side = "Turret"
	if foe.squad: side = "infantry"
	if foe.fort != null: side = "installation"
	var log: Array[String] = ["Range %d, location %s" % [sol.range, side]]
	for w in list:
		fired = true
		used[w.key] = true
		if w.ammo < 0 and w.kind != "ap": aimed = t.pos
		if w.ammo > 0: w.ammo -= 1
		var need: int = sol.energy if shield_counts(w) else sol.gun
		var die := randi_range(1, 10)
		var hit := die == 1 or (die != 10 and die <= need)
		shots.append({"key": w.key, "kind": w.kind, "name": w.name, "hit": hit})
		if not hit:
			log.append("%s miss (%d/%d)" % [w.name, die, need])
			results.append(missed(called(w), die, need))
			continue
		if foe.squad:
			var down: int = foe.take_loss(w.name, sol.die_less)
			log.append("%s HIT, %d down" % [w.name, down])
			results.append("%s hits: %s" % [w.name, casualties(down)])
			continue
		var col := randi_range(1, 10) - 1
		var shape := shape_of(w, shell)
		if foe.fort != null:
			var where: String = foe.strike_point()
			if w.kind in MISSILE: incoming.append({"side": where, "col": col, "shape": shape, "name": called(w)})
			else:
				foe.account()
				foe.mark(where, col, shape, foe.top_row(where, col))
				results.append("%s hits the %s: %s" % [called(w), where.to_lower(), foe.account()])
				if where != "Turret": for f in foe.breached: hurt.append([f, w.name])
			log.append("%s HIT %s" % [w.name, where])
			continue
		if w.kind in MISSILE:
			incoming.append({"side": side, "col": col, "shape": shape, "name": called(w)})
			log.append("%s HIT col %d" % [w.name, col + 1])
			continue
		if hold_hits:
			placing.append({"side": side, "col": col, "shape": shape, "name": called(w)})
			log.append("%s HIT col %d" % [w.name, col + 1])
			continue
		col = foe.shift(side, col, shape, self)
		foe.account()
		var inside: int = foe.mark(side, col, shape, foe.top_row(side, col))
		results.append("%s hits: %s" % [called(w), foe.account()])
		log.append("%s HIT col %d%s" % [w.name, col + 1, ", %d internal" % inside if inside else ""])
	return log
