# The battle being set up: who fights, on which map, and how far apart they start.
# The lobby fills in "current" and the game reads it. No graphics here.
extends RefCounted
const Combat = preload("res://combat.gd")
const Maps = preload("res://maps.gd")
const Themes = preload("res://themes.gd")
const SAVE = "user://last_battle.json"
const OLD_NAME = "Centurion" # what the game was called at first; its save folder has that name
const MOVED = "user://moved_from_centurion"
const MOST = 9 # vehicles per side: three platoons
const COLUMNS = {"Close": [8, 17], "Medium": [3, 16], "Far": [3, 24]} # yellow column, red column
const NO_SHIP = {"ship": "None", "bays": [true, false, false], "from": 2, "turns": 1, "missiles": false, "officer": -1}
const SHIPS = { # Naval Fire Support Damage Table: laser bays, missile class, salvos
	"Exeter": {"side": "CW", "class": "destroyer", "bays": [90, 90], "missile": "C", "salvos": 1}, "Ajax": {"side": "CW", "class": "destroyer", "bays": [90, 70], "missile": "B", "salvos": 1},
	"Valiant": {"side": "CW", "class": "frigate", "bays": [250, 190], "missile": "G", "salvos": 1}, # the book prints its class as "6"
	"Carthage": {"side": "CW", "class": "cruiser", "bays": [460, 80], "missile": "A", "salvos": 2}, "Repulse": {"side": "CW", "class": "battleship", "bays": [300, 300, 290], "missile": "E", "salvos": 3},
	"Serpens": {"side": "TOG", "class": "destroyer", "bays": [90, 90], "missile": "G", "salvos": 3}, "Fulgur": {"side": "TOG", "class": "destroyer", "bays": [140, 10], "missile": "A", "salvos": 2},
	"Bantha": {"side": "TOG", "class": "frigate", "bays": [100, 60], "missile": "", "salvos": 0}, "Syracuse": {"side": "TOG", "class": "cruiser", "bays": [560, 60], "missile": "G", "salvos": 3},
	"Shiva": {"side": "TOG", "class": "battleship", "bays": [450, 450, 55], "missile": "F", "salvos": 3}}
const BARRAGE = {"A": [3, 6, 8], "B": [3, 6, 8], "G": [3, 6, 8], "C": [6, 8, 10], "D": [6, 8, 10], "F": [6, 8, 10], "E": [12, 18, 24]} # radii: destroyed, 100 points, gravitic effect
const LAST_ORBIT = 12 # latest first turn a ship can be set to arrive
const LONGEST_ORBIT = 6
const THOR_POINTS = 10 # for each turn a mission can be called
const THOR_CLUSTERS = 9 # a satellite carries nine, and drops one a turn
const START = {"house": {"indoor": false, "flight": true}, # the house rule, off to begin with, and the optional rule for high flight
	"yellow": ["Liberator", "Liberator", "Liberator"], "red": ["Liberator", "Liberator", "Liberator"], "map": "Map1", "theme": "Grass", "range": "Medium", "troops": {"yellow": "Regular", "red": "Regular"}, "leaders": {"yellow": 2, "red": 2}, "squads": {"yellow": "Missiles", "red": "Missiles"},
	"artillery": {"yellow": 0, "red": 0}, "naval": {"yellow": NO_SHIP, "red": NO_SHIP}, "thor": {"yellow": {"from": 1, "turns": 0}, "red": {"from": 1, "turns": 0}},
	"mission": {"goal": "None", "hex": [0, 0], "holder": "Neither", "turns": 15, "budget": 0, "craters": 0, "mines": 0, "hidden": 0, "forts": []}}
const GOALS = ["None", "Center", "Hilltop", "Town", "Chosen hex"] # what is fought over
const HOLDERS = ["Neither", "You", "Computer"] # who starts on the objective
const TURNS = [6, 8, 10, 12, 15, 20, 30]
const BUDGETS = [0, 50, 75, 100, 125, 150, 200, 250, 300] # Scenario Points a side; 0 follows the dearer force
const GOAL_POINTS = 75 # for taking the objective, and the price of starting on it
const SQUAD_POINTS = 2
const CRATER_POINTS = 5
const MINE_POINTS = 10
const FORT_POINTS = 100
const MOST_FORTS = 3
const GARRISON = 3 # squads that come with each installation
const HIDE_REACH = 8 # how far from the objective units can start hidden
const MOST_MINES = 10 # hidden minefields
const MOST_GUNS = 5 # fire missions a turn
const GUN_POINTS = 30
const REACH = 2 # hexes around the objective that count as part of it
const MORALE = {"Green": 3, "Regular": 6, "Elite": 9} # plus the Centurion's Leadership Rating
const SQUADS = ["Missiles", "Mortars", "Both in turn"] # what the infantry carries
const TOP_LEADER = 7 # highest Leadership Rating; 2 is average. The Centurion rides in the first vehicle
static var current: Dictionary = START.duplicate(true)

static func map_path(map: String) -> String:
	return Maps.path(map)

# The player's own maps, then every built-in one.
static func maps() -> Array:
	return Maps.mine() + Maps.built_in()

static func map_title(map: String) -> String:
	return Maps.title(map)

# Every vehicle, lightest first.
static func vehicles() -> Array:
	var all := Combat.vehicles()
	var list := all.keys()
	list.sort_custom(func(a, b): return [all[a].points, a] < [all[b].points, b])
	return list

static func is_custom(vehicle: String) -> bool:
	return facts(vehicle).get("custom", false)

static func facts(vehicle: String) -> Dictionary:
	return Combat.vehicles().get(vehicle, {})

# Everything worth knowing about a vehicle before picking it.
static func describe(vehicle: String) -> String:
	var f := facts(vehicle)
	if f.is_empty(): return ""
	var lines := ["%s: %s%s, %d points" % [vehicle, "custom " if is_custom(vehicle) else "", f.type.to_lower(), f.points], "%s %d, %d tons%s" % ["Movement" if f.get("drive", "") == "ground" else "Thrust", f.thrust, f.mass, (", brings an infantry squad" if f.infantry else "") + ("" if f.digging else ", no digging cannons")], "", "Armor" if f.shield.is_empty() else "Armor / shield"]
	for side in Combat.SIDES: lines.append("  %s %d%s" % [side, f.armor[side], " / %d" % f.shield[side] if f.shield.has(side) else ""])
	lines.append_array(["", "Weapons"])
	for w in f.weapons: lines.append("  %s: %s" % [w.mount, w.name])
	return "\n".join(lines)

# Random forces of the present sizes: the most even of many draws.
static func shuffle_forces() -> void:
	var all := vehicles()
	var gap := INF
	var best := {}
	for i in 80:
		var draw := {}
		for side in ["yellow", "red"]: draw[side] = current[side].map(func(_v): return all.pick_random())
		var costs := [0, 1].map(func(k): return cost(current, k, draw["yellow" if k == 0 else "red"]))
		var d: int = absi(costs[0] - costs[1])
		if scenario(current) and current.mission.budget > 0: d += 3 * maxi(0, costs.max() - current.mission.budget)
		if d < gap:
			gap = d
			best = draw
	current.merge(best, true)

static func squads(list: Array) -> int:
	return list.filter(func(v): return facts(v).get("infantry", false)).size()

# The save folder is named after the game. Once, copy the player's maps and last battle over from the old one, which stays as it was.
static func bring_old_files() -> void:
	if FileAccess.file_exists(MOVED): return
	var from := OS.get_user_data_dir().get_base_dir().path_join(OLD_NAME)
	var all_well := true
	var list: Array = ["last_battle.json"]
	if DirAccess.dir_exists_absolute(from.path_join("maps")):
		for f in DirAccess.get_files_at(from.path_join("maps")): list.append("maps/" + f)
	for f: String in list:
		var to := "user://" + f
		if not FileAccess.file_exists(from.path_join(f)) or FileAccess.file_exists(to): continue
		DirAccess.make_dir_recursive_absolute(to.get_base_dir())
		if DirAccess.copy_absolute(from.path_join(f), to) != OK: all_well = false
	if all_well: FileAccess.open(MOVED, FileAccess.WRITE) # otherwise try again next time

static func points(list: Array) -> int:
	var sum := 0
	for vehicle in list: sum += int(facts(vehicle).get("points", 0))
	return sum

# ---- Scenarios: an objective, a turn limit and equal Scenario Points.
static func scenario(battle: Dictionary) -> bool:
	return battle.has("mission") and battle.mission.goal != "None"

# 0 if you start on the objective, 1 if the computer does, -1 if nobody.
static func holder(battle: Dictionary) -> int:
	return HOLDERS.find(battle.mission.holder) - 1 if scenario(battle) else -1

# What a side has spent, in Scenario Points.
static func cost(battle: Dictionary, side: int, force = null) -> int:
	var list: Array = force if force != null else battle["yellow" if side == 0 else "red"]
	var sum := points(list) + SQUAD_POINTS * (squads(list) - (1 if force == null and officer(battle, side) >= 0 else 0))
	sum += naval_cost(battle, side) + THOR_POINTS * int(thor(battle, side).turns)
	sum += GUN_POINTS * battle.get("artillery", {}).get("yellow" if side == 0 else "red", 0)
	if holder(battle) == side: sum += GOAL_POINTS + CRATER_POINTS * dug_in(battle) + CRATER_POINTS * hidden_units(battle) + MINE_POINTS * hidden_mines(battle) + FORT_POINTS * forts(battle).size()
	return sum

static func budget(battle: Dictionary) -> int:
	return battle.mission.budget if battle.mission.budget > 0 else maxi(cost(battle, 0), cost(battle, 1))

# Craters the side on the objective starts with: one to a vehicle at most.
static func dug_in(battle: Dictionary) -> int:
	var side := holder(battle)
	return 0 if side < 0 else mini(battle.mission.craters, battle["yellow" if side == 0 else "red"].size())

# Vehicles and squads that start unseen, dug in or inside buildings.
static func hidden_units(battle: Dictionary) -> int:
	var side := holder(battle)
	if side < 0: return 0
	var force: Array = battle["yellow" if side == 0 else "red"]
	return mini(int(battle.mission.get("hidden", 0)), force.size() + squads(force) - (1 if officer(battle, side) >= 0 else 0))

# Minefields the side on the objective hides before the battle.
static func hidden_mines(battle: Dictionary) -> int:
	return 0 if holder(battle) < 0 else int(battle.mission.get("mines", 0))

# ---- Naval fire support
static func fleet(battle: Dictionary, side: int) -> Dictionary:
	return battle.get("naval", {}).get("yellow" if side == 0 else "red", NO_SHIP)

# The laser bays a side has paid for.
static func bays(battle: Dictionary, side: int) -> Array:
	var f := fleet(battle, side)
	if f.ship == "None": return []
	var all: Array = SHIPS[f.ship].bays
	return range(all.size()).filter(func(i): return f.bays[i]).map(func(i): return all[i])

# Missiles have no price in the book, so they stay out of battles fought for points.
static func salvos(battle: Dictionary, side: int) -> int:
	var f := fleet(battle, side)
	return SHIPS[f.ship].salvos if f.ship != "None" and f.missiles and not scenario(battle) else 0

static func naval_cost(battle: Dictionary, side: int) -> int:
	return bays(battle, side).reduce(func(a, b): return a + b, 0) * int(fleet(battle, side).turns)

static func thor(battle: Dictionary, side: int) -> Dictionary:
	return battle.get("thor", {}).get("yellow" if side == 0 else "red", {"from": 1, "turns": 0})

# A Naval Fire Control Officer needs a light or medium grav APC, and fills its infantry space.
static func takes_officer(vehicle: String) -> bool:
	var f := facts(vehicle)
	return f.get("infantry", false) and f.type in ["Light Grav Armored Personnel Carrier", "Medium Grav Armored Personnel Carrier"]

static func officer(battle: Dictionary, side: int) -> int:
	var f := fleet(battle, side)
	var force: Array = battle["yellow" if side == 0 else "red"]
	return f.officer if f.ship != "None" and f.officer >= 0 and f.officer < force.size() and takes_officer(force[f.officer]) else -1

# ---- Defense installations, for the side on the objective
static func forts(battle: Dictionary) -> Array:
	return [] if holder(battle) < 0 else battle.mission.get("forts", [])

# Builds them into the map around the objective, one floor taller than whatever stands next to them. Returns their hexes.
static func raise_forts(ground, battle: Dictionary, heart: Vector2i) -> Array:
	var sites: Array = []
	for kind in forts(battle):
		var best := Vector2i.ZERO
		var least := INF
		for x in range(2, ground.width):
			for y in range(2, ground.height):
				var c := Vector2i(x, y)
				var far := Combat.distance(c, heart)
				if far > 5 or ground.hex_at(c).terrain == "Lake" or sites.any(func(s): return Combat.distance(s, c) < 3): continue
				var cost := far + (2.5 if not ground.hex_at(c).roads.is_empty() else 0.0) + (2.0 if not ground.hex_at(c).edges.is_empty() else 0.0) - (1.0 if ground.buildings.has(c) else 0.0)
				if cost < least:
					least = cost
					best = c
		if best == Vector2i.ZERO: continue
		var h: Dictionary = ground.hexes.get(best, {"elev": 0, "edges": [], "roads": []}).duplicate()
		var tall: int = range(6).map(func(d): return Combat.top(ground, ground.neighbor(best, d))).max() - h.elev
		h.merge({"terrain": "Buildings", "floors": clampi(tall, 1, 9), "armor": Combat.FORT_ARMOR}, true)
		ground.hexes[best] = h
		var house = ground.Building.new(h.floors, h.armor)
		house.fort_type = int(kind)
		house.side = holder(battle)
		house.gen = true
		house.launchers = int(kind)
		ground.buildings[best] = house
		sites.append(best)
	return sites

static func goals_on(ground) -> Array:
	var list := ["None", "Center"]
	var levels: Array = ground.hexes.values().map(func(h): return h.elev)
	if not levels.is_empty() and levels.max() > mini(0, levels.min()): list.append("Hilltop")
	if not ground.buildings.is_empty(): list.append("Town")
	return list + ["Chosen hex"]

# The hex at the heart of the objective, or (0, 0).
static func objective(ground, battle: Dictionary) -> Vector2i:
	var goal: String = battle.mission.goal
	if goal == "None": return Vector2i.ZERO
	if goal == "Chosen hex":
		var c := Vector2i(int(battle.mission.hex[0]), int(battle.mission.hex[1]))
		if c.x >= 1 and c.y >= 1 and c.x <= ground.width and c.y <= ground.height: return c
	var middle := Vector2i((ground.width + 1) / 2, (ground.height + 1) / 2)
	var best := middle
	var top := -INF
	for x in range(3, ground.width - 1):
		for y in range(3, ground.height - 1):
			var c := Vector2i(x, y)
			if ground.hex_at(c).terrain == "Lake": continue
			var worth := -0.1 * Combat.distance(c, middle) - 0.5 * absi(x - middle.x) # as fair to both sides as it can be
			if goal == "Hilltop": worth += 4.0 * ground.hex_at(c).elev
			elif goal == "Town": worth += 2.0 * zone(ground, c).filter(func(h): return ground.buildings.has(h)).size()
			if worth > top:
				top = worth
				best = c
	return best

static func zone(ground, heart: Vector2i) -> Array:
	var list: Array = []
	if heart == Vector2i.ZERO: return list
	for x in range(maxi(1, heart.x - REACH), mini(ground.width, heart.x + REACH) + 1):
		for y in range(maxi(1, heart.y - REACH - 1), mini(ground.height, heart.y + REACH + 1) + 1):
			if Combat.distance(heart, Vector2i(x, y)) <= REACH: list.append(Vector2i(x, y))
	return list

# Higher score over lower: 3 decisive, 2 substantial, 1.5 marginal.
static func victory(a: int, b: int) -> String:
	var high := maxi(a, b)
	var low := mini(a, b)
	if high == low: return "Draw"
	var ratio := INF if low <= 0 else high / float(low)
	return "Decisive" if ratio >= 3 else "Substantial" if ratio >= 2 else "Marginal" if ratio >= 1.5 else "Draw"

# Starting hexes, yellow then red: a column each, kept out of lakes and off each other.
static func positions(ground, battle: Dictionary, heart := Vector2i(-1, -1)) -> Array:
	var taken: Array = []
	var keeper := holder(battle)
	if heart.x < 0: heart = objective(ground, battle)
	for side in ([0, 1] if keeper != 1 else [1, 0]): # whoever holds the objective is there first
		var count: int = battle["yellow" if side == 0 else "red"].size()
		var gap := 2 if count <= 7 else 1
		for k in count:
			var column: int = COLUMNS[battle.range][side] + maxi(0, ground.width - 26) / 2
			if keeper >= 0: column = 1 if side == 0 else ground.width # the attacker comes on from its own edge
			var want := Vector2i(column, (ground.height + 1) / 2 + gap * k - gap * (count - 1) / 2) # centred on big maps
			if side == keeper: want = heart
			var best := want
			var near := INF
			for x in range(1, ground.width + 1):
				for y in range(1, ground.height + 1):
					var c := Vector2i(x, y)
					var d := Combat.distance(want, c)
					if side != keeper and heart != Vector2i.ZERO and Combat.distance(heart, c) <= REACH + 2: continue
					if d < near and c not in taken and ground.hex_at(c).terrain != "Lake" and not (ground.buildings.has(c) and ground.buildings[c].fort_type > 0):
						near = d
						best = c
			taken.append(best)
	if keeper == 1: # back to yellow first
		var reds: int = battle.red.size()
		taken = taken.slice(reds) + taken.slice(0, reds)
	return taken

# Drops anything a hand-edited or older save could get wrong.
static func clean(raw) -> Dictionary:
	var out: Dictionary = START.duplicate(true)
	if not raw is Dictionary: return out
	var known := vehicles()
	for side in ["yellow", "red"]:
		if not raw.get(side) is Array: continue
		var list: Array = raw[side].filter(func(v): return v in known).slice(0, MOST)
		if not list.is_empty(): out[side] = list
	if raw.get("map") is String and FileAccess.file_exists(map_path(raw.map)): out.map = raw.map
	if raw.get("theme") is String and raw.theme in Themes.names(): out.theme = raw.theme
	if raw.get("range") is String and COLUMNS.has(raw.range): out.range = raw.range
	if raw.get("troops") is Dictionary:
		for side in out.troops:
			if raw.troops.get(side) is String and MORALE.has(raw.troops[side]): out.troops[side] = raw.troops[side]
	if raw.get("squads") is Dictionary:
		for side in out.squads:
			if raw.squads.get(side) in SQUADS: out.squads[side] = raw.squads[side]
	if raw.get("leaders") is Dictionary:
		for side in out.leaders:
			var rating = raw.leaders.get(side)
			if rating is int or rating is float: out.leaders[side] = clampi(int(rating), 0, TOP_LEADER)
	if raw.get("house") is Dictionary:
		for rule in out.house: if raw.house.get(rule) is bool: out.house[rule] = raw.house[rule]
	if raw.get("artillery") is Dictionary:
		for side in out.artillery:
			var n = raw.artillery.get(side)
			if n is int or n is float: out.artillery[side] = clampi(int(n), 0, MOST_GUNS)
	if raw.get("naval") is Dictionary:
		for side in out.naval:
			var n = raw.naval.get(side)
			if not n is Dictionary: continue
			var f: Dictionary = out.naval[side]
			if n.get("ship") in SHIPS: f.ship = n.ship
			if n.get("bays") is Array and n.bays.size() == 3: f.bays = n.bays.map(func(b): return b is bool and b)
			for pair in [["from", 1, LAST_ORBIT], ["turns", 1, LONGEST_ORBIT], ["officer", -1, MOST - 1]]:
				var v = n.get(pair[0])
				if v is int or v is float: f[pair[0]] = clampi(int(v), pair[1], pair[2])
			f.missiles = n.get("missiles") is bool and n.missiles
			f.officer = officer(out, 0 if side == "yellow" else 1)
	if raw.get("thor") is Dictionary:
		for side in out.thor:
			var t = raw.thor.get(side)
			if not t is Dictionary: continue
			for pair in [["from", 1, LAST_ORBIT], ["turns", 0, THOR_CLUSTERS]]:
				var v = t.get(pair[0])
				if v is int or v is float: out.thor[side][pair[0]] = clampi(int(v), pair[1], pair[2])
	if raw.get("mission") is Dictionary:
		var m: Dictionary = raw.mission
		if m.get("goal") in GOALS: out.mission.goal = m.goal
		if m.get("holder") in HOLDERS: out.mission.holder = m.holder
		for pair in [["turns", TURNS], ["budget", BUDGETS], ["craters", range(MOST + 1)], ["mines", range(MOST_MINES + 1)], ["hidden", range(MOST + 1)]]:
			var n = m.get(pair[0])
			if (n is int or n is float) and int(n) in pair[1]: out.mission[pair[0]] = int(n)
		if m.get("forts") is Array: out.mission.forts = m.forts.filter(func(k): return (k is int or k is float) and int(k) in [1, 2, 3, 4]).map(func(k): return int(k)).slice(0, MOST_FORTS)
		var h = m.get("hex")
		if h is Array and h.size() == 2 and h.all(func(v): return v is int or v is float): out.mission.hex = [int(h[0]), int(h[1])]
	return out

# The rulebook's table for a randomly drawn Centurion.
static func roll_leader() -> int:
	return [1, 1, 2, 2, 2, 2, 2, 2, 3, 3].pick_random()

static func save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f != null: f.store_string(JSON.stringify(current, "\t"))

static func recall() -> void:
	current = clean(JSON.parse_string(FileAccess.get_file_as_string(SAVE)) if FileAccess.file_exists(SAVE) else null)
