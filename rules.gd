# Movement rules, no graphics. Terrain values from the Terrain Effects Table.
extends RefCounted
const Building = preload("res://building.gd")
const TERRAIN = {"Clear": [20, 1], "Light Woods": [8, 2], "Heavy Woods": [6, 3], "Lake": [20, 1], "Rubble": [8, 2], "Buildings": [10, 1]}
var base_thrust := 6 # undamaged
var max_thrust := 6
var no_left := false
var no_right := false
var tsr_lost := false
var driver_out := false
var immobile := false
var path: Array = [] # this turn: [hex, VP cost]
var last_path: Array = []
var rolled := false # dice were thrown, so no undo
var dry := false # AI planning
var risk := false
var width := 0
var height := 0
var hexes := {}
var pos := Vector2i(3, 8)
var facing := 1 # 0 = north, clockwise
var velocity := 0
var grounded := true
var thrust := 0
var vp := 0
var straight := 0
var moved := 0
var still := true
var acted := false
var braked := false
var damage := {"front": 0, "bottom": 0}
var log_text := ""
var exit_dx := 0 # withdrawing: may leave over its own edge, -1 west or 1 east
var gone := false # has left the map
# Shared by every vehicle on the map:
var craters := {} # hex -> number of craters
var smoke := {} # hex -> true
var buildings := {} # hex -> its Building
var mines := {} # hex -> {side that laid them: true}
var buried := {} # hex -> side whose hidden minefield is there; nobody else may know
var trails := {} # woods hex -> [[hexside, hexside], ...] cut by engineers, a road to grav vehicles
var lanes := {} # mined hex -> the same, swept clear
var scarred := {} # hex -> "rubble" or "glass": what artillery has done to it
var side := 0
var floor := 0 # squads: which floor of the building here it is on, 0 outside
var fort := false # the turret of a defense installation; floor is how high it stands
var indoor_fights := false # house rule: squads on the same floor of a building can fight
var from_floor := 0 # and where it started the turn
var road_run := false # ground vehicles: has kept to the road all turn, so far
var road_bonus := false # and has used its extra hex
var roster: Array = [] # every vehicle's Rules, to see which craters are taken
var me := -1 # its place in the roster
var hull_down := false # grounded inside a crater
var foot := false # an infantry squad: 3 movement points, no velocity
var riding := false # aboard a vehicle
var wheeled := false # tracks or wheels: max_thrust is its movement points, and it has no velocity
var halted := false # ground vehicle with wrecked tracks or wheels: can still turn
var dug := false # fired a digging charge this turn
var crew := false # a dismounted vehicle crew: one hex a turn
static var clock := 0 # counts hexes entered, to tell who came into a hex last
var came := Vector2i.ZERO # the hex it entered this one from
var arrived := 0
var goal := {} # computer units in a scenario: hex -> cost of getting from there to the objective
var pull := 0.0 # and how much that matters now
var cutter := false # an engineering vehicle with its gear working
var gear := true # and switched on
var gate := -1 # hexside it came in by
var lane := {} # following a swept lane: {"hex": where, "sides": hexsides that are safe to leave by}
var clearing := false # has swept this hex, and the lane is laid as it drives on
var strayed := false # just left a swept lane sideways
var laid: Array = [] # what the last step cut: [trails or lanes, hex, sides]
var shun := false # stays out of the crater here
var under := false # moving along under water instead of over it
var high_flight := false # optional rule: grav vehicles may leave normal flight
var level := 0 # 0 normal flight, 1 tree-top, 2 low altitude
var rose := 0 # levels climbed (or, below 0, dropped) this turn; one at most
var falling := false # a squad that has just jumped out: no cover yet
const LEVELS = ["normal flight", "tree-top flight", "low-altitude flight"]
const FALL = [0, 2, 10] # added to the velocity when something drops out of the air from there
const TOP_SPEED = 75
var was_under := false # and was already doing so when the turn began

func load_map(path: String) -> void:
	var x := XMLParser.new()
	x.open(path)
	var tag := ""
	var hex := {}
	var plain := "Clear" # the map's default terrain
	while x.read() == OK:
		if x.get_node_type() == XMLParser.NODE_ELEMENT:
			tag = x.get_node_name()
			if tag == "MapHex":
				hex = {"terrain": plain, "elev": 0, "edges": [], "roads": []}
		elif x.get_node_type() == XMLParser.NODE_TEXT:
			var t := x.get_node_data().strip_edges()
			if t == "": continue
			match tag:
				"Width": width = int(t)
				"Height": height = int(t)
				"DefaultTerrain": plain = t.capitalize()
				"Coordinate": hexes[Vector2i(int(t.get_slice(",", 0)), int(t.get_slice(",", 1)))] = hex
				"Terrain": hex.terrain = t.capitalize() # one Legatus map says "HEavy Woods"
				"Elevation": hex.elev = int(t)
				"RiverEdge": hex.edges.append(int(t) - 1) # file uses 1-6
				"RoadEdge": hex.roads.append(int(t) - 1)
				"Floors": hex["floors"] = clampi(int(t), 1, Building.MOST_FLOORS)
				"BuildingArmor": hex["armor"] = clampi(int(t), 1, Building.MOST_ARMOR)
	if plain != "Clear": # hexes the file leaves out
		for cx in range(1, width + 1):
			for cy in range(1, height + 1):
				if not hexes.has(Vector2i(cx, cy)): hexes[Vector2i(cx, cy)] = {"terrain": plain, "elev": 0, "edges": [], "roads": []}
	raise_buildings()
	start_turn()

func raise_buildings() -> void:
	buildings = {}
	for c in hexes:
		var h: Dictionary = hexes[c]
		if h.terrain != "Buildings": continue
		if not h.has("floors"): h["floors"] = 2
		if not h.has("armor"): h["armor"] = 20
		buildings[c] = Building.new(h.floors, h.armor)

func hex_at(c: Vector2i) -> Dictionary:
	return hexes.get(c, {"terrain": "Clear", "elev": 0, "edges": [], "roads": []})

static func neighbor(c: Vector2i, d: int) -> Vector2i:
	var odd := (c.x + 1) & 1 # map files count columns from 1; Legatus from 0
	var dx: int = [0, 1, 1, 0, -1, -1][d]
	var dy: int = [-1, odd - 1, odd, 1, odd, odd - 1][d]
	return c + Vector2i(dx, dy)

# For infantry and ground vehicles. No speed limits apply to them.
const FOOT_COST = {"Clear": 1, "Light Woods": 2, "Heavy Woods": 3, "Rubble": 4, "Buildings": 1} # river hexes cost at least 2; lakes and slopes of 4 or more are closed

# A grav vehicle grounded in a lake is under water: it cannot shoot or be shot at.
func submerged() -> bool:
	return under or (grounded and not walks() and hex_at(pos).terrain == "Lake")

# How far above its hex this unit is, for lines of sight. Nothing on the ground reaches low altitude.
func lift() -> int:
	return floor + [0, 1, 99][level]

# Up or down one level for a point of thrust, before moving.
func shift_level(step: int) -> void:
	var to := level + step
	if walks() or fort: log_text = "Only grav vehicles fly."
	elif not high_flight: log_text = "High flight is off for this battle."
	elif driver_out or immobile: log_text = "Cannot steer."
	elif under: log_text = "Come up from under water first."
	elif moved > 0 or acted or braked: log_text = "Change level before moving."
	elif to < 0 or to > 2: log_text = "Already at %s." % LEVELS[level]
	elif rose != 0: log_text = "One level a turn."
	elif thrust <= 0: log_text = "No thrust left."
	else:
		thrust -= 1
		level = to
		rose = step
		grounded = false
		hull_down = false
		log_text = "Now at %s." % LEVELS[level]
		if step < 0: # at once subject to the speed limit down here
			var limit: int = 20 if level == 1 or not hex_at(pos).roads.is_empty() else TERRAIN[hex_at(pos).terrain][0]
			if smoke.has(pos) and level == 0: limit = ceili(limit / 2.0)
			if tsr_lost: limit = ceili(limit / 2.0)
			if velocity < 0: limit = ceili(limit / 2.0)
			speed_check(limit)

# Thrust left after getting off the ground, out of a crater or up from a lake bed.
func start_thrust() -> int:
	if driver_out or immobile: return 0
	var toll := 0
	if hull_down or (grounded and submerged() and not under): toll = 2
	elif grounded or (was_under and not under): toll = 1
	return maxi(0, max_thrust - toll)

# Choose to move under water, or to come up. Only before doing anything else this turn.
func dive() -> void:
	if walks() or not (submerged() or was_under): log_text = "Ground in a lake first."
	elif driver_out or immobile: log_text = "Cannot steer."
	elif acted or moved > 0 or braked or thrust != start_thrust(): log_text = "Choose before using any thrust."
	elif max_thrust < 1: log_text = "Not enough thrust."
	else:
		under = not under
		thrust = start_thrust()
		log_text = "Under water: speed limit 1." if under else "Coming up."

# Nobody at the controls: a grav vehicle in flight carries straight on until it hits something.
func adrift() -> bool:
	return driver_out and not walks() and not immobile and velocity != 0

# Known enemy mines here, coming in by this hexside? Your own know you and stay quiet.
# Engineers are not put off: they sweep as they go.
func mined(c: Vector2i, by := -1) -> bool:
	return level < 2 and mines.has(c) and mines[c].has(1 - side) and not sweeps() and safe_ways(lanes, c, by).is_empty()

# The same, counting the ones nobody has told you about.
func trapped(c: Vector2i, by := -1) -> bool:
	return level < 2 and (buried.get(c, -1) == 1 - side or (mines.has(c) and mines[c].has(1 - side) and safe_ways(lanes, c, by).is_empty()))

# Engineering gear works in normal flight, with somebody at the controls.
func sweeps() -> bool:
	return cutter and gear and level == 0 and not driver_out and not under and not walks()

# Every hexside joined to this one by a path, itself included.
static func safe_ways(ways: Dictionary, c: Vector2i, by: int) -> Array:
	var list: Array = []
	for pair in ways.get(c, []):
		if by in pair: list.append_array(pair)
	return list

func lay(ways: Dictionary, out: int) -> void:
	var pair: Array = [out] if gate < 0 or gate == out else [mini(gate, out), maxi(gate, out)]
	if ways.has(pos) and pair in ways[pos]: return
	if not ways.has(pos): ways[pos] = []
	ways[pos].append(pair)
	laid.append([ways, pos, pair])

# Undo for lay().
func take_up(work: Array) -> void:
	for w in work:
		w[0][w[1]].erase(w[2])
		if w[0][w[1]].is_empty(): w[0].erase(w[1])

# Shielded by an installation in this hex or the next one?
func screened(c: Vector2i) -> bool:
	return ([c] + range(6).map(func(d): return neighbor(c, d))).any(func(h): return buildings.has(h) and buildings[h].gen)

# Takes cover in a crater unless told not to.
func nestles() -> bool:
	return not fort and not shun and crater_free(pos)

func toggle_crater() -> void:
	if craters.get(pos, 0) == 0: log_text = "No crater here."
	elif hull_down and not wheeled: log_text = "Already in it. Move to get out."
	else:
		shun = not shun
		if wheeled: hull_down = nestles()
		log_text = "Stays out of the crater." if shun else "Will use the crater."

# Movement points of a unit on foot.
func paces() -> int:
	return 1 if crew else 3

# Pays by the hex instead of building up velocity.
func walks() -> bool:
	return foot or wheeled

func has_moved() -> bool:
	return path.size() > 1

func start_turn() -> void:
	if foot:
		vp = 0 if riding else paces()
		from_floor = floor
		thrust = 0
		velocity = 0
		moved = 0
		straight = 0
		still = true
		acted = false
		return
	if wheeled:
		vp = 0 if immobile or halted or driver_out else max_thrust
		thrust = 0
		velocity = 0
		moved = 0
		straight = 0
		still = true
		acted = false
		dug = false
		road_run = not hex_at(pos).roads.is_empty()
		road_bonus = false
		return
	was_under = under
	rose = 0
	thrust = start_thrust()
	vp = 0 if immobile else absi(velocity)
	straight = 0
	moved = 0
	still = velocity == 0
	acted = false
	braked = false
	dug = false

# One vehicle and one squad to a crater.
func crater_free(c: Vector2i) -> bool:
	return craters.get(c, 0) > roster.filter(func(t): return t.hull_down and t.pos == c and t.me != me and t.foot == foot).size()

func can_lift() -> bool:
	return grounded and not walks() and velocity == 0 and not acted and not driver_out and not immobile and max_thrust >= (2 if hull_down or (submerged() and not under) else 1)

func accelerate() -> void:
	if thrust <= 0 and can_lift(): # too weak to rise and move in one turn
		grounded = false
		hull_down = false
		log_text = "Lifted off: can move next turn."
		return
	if acted or braked or thrust <= 0: return
	if velocity >= TOP_SPEED:
		log_text = "Air resistance: %d is the most." % TOP_SPEED
		return
	thrust -= 1
	velocity += 1
	vp = absi(velocity)

# ---- Squads in buildings: going in, out, or one floor up or down takes the whole move.
func occupy(level: int) -> void:
	floor = level
	hull_down = false
	acted = floor != from_floor
	vp = 0 if acted else paces()

func enter_or_leave() -> void:
	if floor > 0: occupy(0)
	elif from_floor > 0: occupy(from_floor) # changed its mind
	elif not buildings.has(pos): log_text = "No building here."
	elif has_moved() or vp < paces(): log_text = "Can only enter instead of moving."
	else:
		occupy(1)
		log_text = "On floor 1. W and S pick floor 1 to %d." % mini(3, buildings[pos].standing)

func climb(by: int) -> void:
	if floor == 0: return
	var to := floor + by
	var top: int = buildings[pos].standing
	if from_floor == 0: to = clampi(to, 1, mini(3, top)) # may enter on any of the first three floors
	else: to = clampi(to, maxi(1, from_floor - 1), mini(top, from_floor + 1))
	if to == floor: log_text = "One floor a turn." if from_floor > 0 and floor != from_floor else "No further that way."
	occupy(to)

# A ground vehicle may back up one hex instead of moving forward.
func back_up() -> void:
	if moved > 0:
		log_text = "Can only back up instead of moving forward."
		return
	move(true)
	if moved > 0: vp = 0

func decelerate() -> void:
	if thrust <= 0: return
	thrust -= 1
	velocity -= 1
	braked = true

func turn_need() -> int:
	var v := absi(velocity)
	if v == 0: return 0
	if v <= 5: return 1
	if v <= 10: return 2
	if v <= 19: return 3
	if v <= 29: return 4
	return 5

# Would turn() do anything for a grav vehicle?
func can_turn(step: int) -> bool:
	return not (driver_out or braked or immobile or (step < 0 and no_left) or (step > 0 and no_right)) and ((still and moved == 0) or straight >= turn_need())

func turn(step: int) -> void:
	if foot:
		facing = posmod(facing + step, 6)
		return
	if driver_out:
		log_text = "Nobody is steering: cannot turn."
		return
	if wheeled:
		if not immobile: facing = posmod(facing + step, 6)
		return
	if braked or immobile or (step < 0 and no_left) or (step > 0 and no_right): return
	if not (still and moved == 0) and straight < turn_need():
		log_text = "Need %d straight hex(es) before turning." % turn_need()
		return
	facing = posmod(facing + step, 6)
	straight = 0

func entry(from: Vector2i, to: Vector2i, dir: int) -> Dictionary:
	var a := hex_at(from)
	var b := hex_at(to)
	if level == 2: return {"cost": 1, "limit": TOP_SPEED, "road": false, "rise": b.elev - a.elev, "trail": false} # above everything
	var ground: String = b.terrain
	if level == 1 and not (buildings.has(to) and buildings[to].standing > 1): ground = "Clear" # over the trees and low roofs
	var paved: bool = dir in a.roads and (dir + 3) % 6 in b.roads
	var trail: bool = not walks() and level == 0 and trails.has(to) and not safe_ways(trails, to, (dir + 3) % 6).is_empty()
	var road: bool = paved or trail or (dir in a.edges and (dir + 3) % 6 in b.edges and not walks()) # rivers and cut paths are roads to grav vehicles
	var rise: int = b.elev - a.elev
	var slope := rise
	if rise < 0: slope = [0, 0, -1, -1, -2, -3][mini(-rise, 5)]
	if walks(): return {"cost": maxi(0, (1 if paved else maxi(FOOT_COST.get(b.terrain, 99), 2 if not b.edges.is_empty() else 0)) + slope), "limit": 99, "road": paved, "rise": rise, "barred": (b.terrain == "Lake" and not paved) or absi(rise) >= 4}
	if under: return {"cost": 4 + mini(slope, 5), "limit": 1, "road": false, "rise": rise, "barred": b.terrain != "Lake"}
	var limit: int = 20 if road else TERRAIN[ground][0]
	if absi(rise) >= 4: limit = mini(limit, 16)
	if smoke.has(to) and level == 0: limit = ceili(limit / 2.0)
	if tsr_lost: limit = ceili(limit / 2.0)
	if velocity < 0: limit = ceili(limit / 2.0)
	return {"cost": maxi(0, (1 if road else TERRAIN[ground][1]) + mini(slope, 5)), "limit": limit, "road": road, "rise": rise, "trail": trail}

func is_exit(c: Vector2i) -> bool:
	return (exit_dx < 0 and c.x < 1) or (exit_dx > 0 and c.x > width)

# Road Bonus: one more hex for a ground vehicle that has followed the road all turn.
func extra_hex(to: Vector2i, dir: int) -> bool:
	if not wheeled or not road_run or road_bonus or moved == 0 or immobile or halted or driver_out: return false
	if to.x < 1 or to.x > width or to.y < 1 or to.y > height: return false
	var info := entry(pos, to, dir)
	return info.road and not info.barred and info.cost > vp

func move(back := false) -> void:
	if floor > 0:
		log_text = "Leave the building first (B)."
		return
	var dir := facing if (velocity > 0 or walks()) and not back else (facing + 3) % 6
	var to := neighbor(pos, dir)
	var extra := not back and extra_hex(to, dir)
	if wheeled and vp <= 0 and not extra:
		log_text = "Cannot move: tracks or wheels are out." if halted else "Cannot move." if immobile or driver_out else "No movement points left."
	if braked or immobile or (vp <= 0 and not extra): return
	if is_exit(to) or (adrift() and (to.x < 1 or to.x > width or to.y < 1 or to.y > height)):
		if path.is_empty(): path.append([pos, 0])
		path.append([to, 1])
		pos = to
		acted = true
		vp = 0
		gone = true
		return
	if to.x < 1 or to.x > width or to.y < 1 or to.y > height:
		log_text = "Edge of map."
		return
	var info := entry(pos, to, dir)
	var cost: int = info.cost
	if info.get("barred", false) and under:
		log_text = "Closed: come up first (U)."
		if adrift():
			velocity = 0
			vp = 0
			log_text = "Runs into the shore and stops."
		return
	if info.get("barred", false):
		log_text = "%s cannot cross a lake." % ("Infantry" if foot else "Ground vehicles") if hex_at(to).terrain == "Lake" else "Too steep for %s." % ("infantry" if foot else "ground vehicles")
		return
	if cost > vp and moved > 0 and not extra and adrift(): # nobody to set it down
		vp = 0
		return
	if cost > vp and moved > 0 and not extra:
		log_text = "Not enough VP (need %d)." % cost
		return
	var limit: int = info.limit
	laid = []
	strayed = lane.get("hex", Vector2i.ZERO) == pos and mines.has(pos) and mines[pos].has(1 - side) and level < 2 and not submerged() and not dir in lane.sides
	if strayed and dry: risk = true
	if not dry: # paths follow the way in and the way out
		if sweeps() and hex_at(pos).terrain.ends_with("Woods"): lay(trails, dir)
		if clearing: lay(lanes, dir)
	clearing = false
	gate = (dir + 3) % 6
	lane = {"hex": to, "sides": safe_ways(lanes, to, gate)} if lanes.has(to) and not safe_ways(lanes, to, gate).is_empty() else {}
	if path.is_empty(): path.append([pos, 0])
	path.append([to, 0 if extra else cost])
	came = pos
	clock += 1
	arrived = clock
	shun = false
	pos = to
	hull_down = wheeled and crater_free(to) # tracks and wheels just drive in
	grounded = false
	acted = true
	moved += 1
	straight += 1
	vp = 0 if extra else maxi(0, vp - cost)
	road_run = road_run and info.road and not back
	if extra:
		road_bonus = true
		log_text = "Road Bonus: one extra hex."
	if dry and mined(to, gate): risk = true
	speed_check(limit)

# Going too fast for the terrain takes a piloting roll.
func speed_check(limit: int) -> void:
	var over := absi(velocity) - limit
	if over > 0 and dry:
		risk = true
	elif over > 0:
		var target := 5 - ceili(over / 2.0)
		rolled = true
		var roll := randi_range(1, 10)
		var safe := roll == 1 or (roll != 10 and roll <= target and not driver_out)
		log_text = "Piloting roll %d vs %d: %s" % [roll, target, "safe" if safe else "%d damage" % (over * 10)]
		if not safe:
			damage.front += ceili(over / 2.0) * 10
			damage.bottom += floori(over / 2.0) * 10
			if adrift():
				velocity = 0
				vp = 0
				log_text += ", stopped dead"

# Can the remaining VP still be spent by some mix of moves and turns? If not, the tank must ground.
func can_finish() -> bool:
	if vp <= 0 or walks() or adrift(): return true
	if braked or immobile: return false
	var need := turn_need()
	var stack := [[pos, facing, vp, mini(straight, need), moved > 0]]
	var seen := {}
	while not stack.is_empty():
		var s: Array = stack.pop_back()
		if s[2] <= 0: return true
		if seen.has(s): continue
		seen[s] = true
		var dir: int = s[1] if velocity > 0 else (s[1] + 3) % 6
		var to := neighbor(s[0], dir)
		if to.x >= 1 and to.x <= width and to.y >= 1 and to.y <= height:
			var info := entry(s[0], to, dir)
			var cost: int = info.cost
			if (cost <= s[2] or not s[4]) and not info.get("barred", false): # one hex is always allowed
				stack.append([to, s[1], maxi(0, s[2] - cost), mini(s[3] + 1, need), true])
		if not driver_out and ((still and not s[4]) or s[3] >= need):
			if not no_left: stack.append([s[0], posmod(s[1] - 1, 6), s[2], 0, s[4]])
			if not no_right: stack.append([s[0], posmod(s[1] + 1, 6), s[2], 0, s[4]])
	return false

func grounding_damage() -> int:
	var hit: int = (absi(velocity) + FALL[level]) * 10
	return hit / 2 if hex_at(pos).terrain == "Lake" else hit

func end_turn(ground: bool) -> void:
	log_text = ""
	if foot:
		hull_down = not riding and floor == 0 and nestles() # foxholes
		start_turn()
		return
	if wheeled:
		hull_down = hull_down or nestles()
		start_turn()
		return
	# A vehicle already on the ground that did nothing just stays there.
	if grounded and not acted and velocity == 0:
		under = false
		hull_down = nestles()
		start_turn()
		return
	grounded = ground or vp > 0
	if grounded:
		var hit := grounding_damage()
		damage.bottom += hit
		log_text = "Grounded: %d bottom damage." % hit
		velocity = 0
		level = 0
		under = false
	hull_down = grounded and nestles()
	start_turn()
