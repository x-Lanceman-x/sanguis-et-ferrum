extends Node2D
const Rules = preload("res://rules.gd")
const Combat = preload("res://combat.gd")
const UnitCamera = preload("res://unit_camera.gd")
const AI = preload("res://ai.gd")
const Squad = preload("res://squad.gd")
const R := 24.0
const MENU_BUTTON := Rect2(1204, 7, 66, 28)
const PHASES = [["init", "1 Initiative"], ["move", "2 Movement"], ["paint", "3 Paint"], ["fire", "4 Fire"], ["results", "5 End phase"]]
const Setup = preload("res://setup.gd")
const PauseMenu = preload("res://pause_menu.gd")
var names: Array = [] # Y1, Y2... is you, R1, R2... is the computer
var platoon: Array = [] # platoon number within its side, for each unit
var kinds: Array = [] # vehicle type of each tank, as named in data/vehicles.json
var yours := 3 # units 0 to yours - 1 are yellow, the rest are red; vehicles come before squads on each side
var total := 6
const UNDO = ["pos", "facing", "velocity", "grounded", "thrust", "vp", "straight", "moved", "still", "acted", "braked", "path", "level", "rose", "hull_down", "dug", "floor", "road_run", "road_bonus", "under", "shun", "came", "arrived", "gate", "lane", "clearing"]
var tanks: Array = []
var units: Array = []
var histories: Array = []
var done: Array = []
var sel := 0 # your active vehicle
var target := 3
var bombard := Vector2i.ZERO # firing at the building in this hex, not at "target"
var split := -1 # vehicle the missiles go at while the guns take "target" or "bombard", or -1
var split_hex := Vector2i.ZERO # or the building they go at
var garrison := {} # squads that man an installation -> the floor they start on
var crew_at := {} # vehicle -> the unit its crew becomes if it has to get out
static var with_crews := true # the older rule tests count on units without crews
var view := 0 # whose armor the panel shows
var g: Rules
var shell := "HEAP"
static var open := {"armor": true, "log": true, "status": true, "eye": false} # panels; kept when the game restarts
var eye_cam := UnitCamera.new() # picture-in-picture
static var big_log := false # the log in a window of its own, beside the armor panel
var log_back := 0 # lines scrolled up from the newest
var log_lines: Array = [] # wrapped to the panel: [text, color]
var log_done := 0 # entries wrapped so far
var log_wide := 0.0
var warning := "" # grounding warning awaiting confirmation
var confirm := -1 # the key that confirms it
var stuck := false # grounding can no longer be avoided
var stuck_key: Array = []
var zones: Array = [] # hover areas on the status card: [rect, title, text]
var board = preload("res://board3d.gd").new()
var mouse := Vector2(-100, -100)
var phase := "" # init, move, fire, results, over
var roll_text := ""
var round_no := 0
var first_side := 0 # lost initiative: moves and declares first
var order: Array = [] # platoons still to move this turn, in order
var group: Array = [] # the platoon moving now
var pause = PauseMenu.new()
var queue: Array = []
var step := 0 # shot being resolved
var overwatch: Array = [] # declared Opportunity Fire
var of_used: Array = [] # already made the Opportunity Fire attack
var watchers: Array = [] # still to decide about the current hex
var mover := -1
var after_hex: Callable
var after_vulcan: Callable
var mover_shot: Array = [0, 0]
var red_queue: Array = []
var red_plan := {}
var red_unit := -1
var focus := 0
var quiet: Array = [] # turns since each vehicle last fired
var orders: Array = [] # [attacker, target, shell]
var report: Array[String] = []
var morale := [6, 6] # yours, Red's, before leadership
var led := [true, true] # is the Centurion in command?
var rating := [2, 2] # Leadership Ratings
var holds := 0 # times you may still hold back or bring forward a platoon this turn
var held: Array = [] # platoons you held back
var offer := false # a platoon has just moved normally, so a held one may go now
var smoke_mode := "grenades" # or "shell"
var heart := Vector2i.ZERO # the objective, if this is a scenario
var zone: Array = [] # the hexes that count as part of it
var limit := 0 # turns, or 0 for no limit
var unspent := [0, 0] # Scenario Points each side did not use
var held_by := -1 # who holds the objective: 0 you, 1 Red, -1 nobody
var goal_paths := {} # on foot or wheels? -> the way to the objective
var battery := [0, 0] # artillery fire missions each side may call a turn
var missions: Array = [] # called and on the way: {side, kind, hex, dir, turn}
var fleets := [{}, {}] # ships in orbit: {ship, bays, from, until, salvos, radii}
var satellites := [{"from": 1, "until": 0}, {"from": 1, "until": 0}] # turns a Thor mission can be called
var javelins: Array = [] # what your arriving Thor javelins are aimed at: units, or hexes of buildings
var officer := [-1, -1] # the vehicle each Naval Fire Control Officer rides in
var on_station := [false, false]
var calling := false # End phase: clicks call in artillery instead of laying smoke
var round_kind := "HAFE-I"
var smoke_way := 0 # which way a smoke round's three hexes run
var painters: Array = [] # tried to paint this turn, so they cannot spot
var lookouts: Array = [] # Red units kept back to spot
const ROUNDS = {"HAFE-I": "blast, 7 hexes", "HELL": "melts one hex, shakes the next", "GLAD": "hunts a painted vehicle", "ADM": "lays mines", "AMA": "clears mines", "Crater": "digs a crater", "Smoke": "three hexes in a row"}
var early := false # the initiative winner has chosen to move first
var bolted := {} # your withdrawing units: [hex, facing] at the start of the turn
static var ask_shifts := true # you place the hits that Elite or Green troops let you shift
var placing := {} # the hits being placed
var portion := 0 # your platoons started in normal order this turn

func _ready() -> void:
	var battle: Dictionary = Setup.current
	var ground := Rules.new()
	ground.load_map(Setup.map_path(battle.map))
	heart = Setup.objective(ground, battle)
	var sites := Setup.raise_forts(ground, battle, heart)
	var spots := Setup.positions(ground, battle, heart)
	if Setup.scenario(battle):
		zone = Setup.zone(ground, heart)
		limit = battle.mission.turns
		unspent = [0, 1].map(func(side): return maxi(0, Setup.budget(battle) - Setup.cost(battle, side)))
	var homes: Array = [] # starting hex of each unit
	var rides: Array = [] # the vehicle each unit starts in, or -1
	for side in 2: # every carrier brings a squad, riding inside
		var force: Array = battle.yellow if side == 0 else battle.red
		var first := kinds.size()
		for i in force.size():
			names.append("%s%d" % ["Y" if side == 0 else "R", i + 1])
			kinds.append(force[i])
			platoon.append(i / 3)
			homes.append(spots[i + side * battle.yellow.size()])
			rides.append(-1)
		var count := 0
		for i in force.size():
			if not Setup.facts(force[i]).infantry: continue
			if i == Setup.officer(battle, side): # his gear fills the compartment
				officer[side] = first + i
				continue
			count += 1
			names.append("%sS%d" % ["Y" if side == 0 else "R", count])
			kinds.append("Squad")
			platoon.append(i / 3)
			homes.append(homes[first + i])
			rides.append(first + i)
		for i in force.size() if with_crews else 0: # crews wait out of sight until their vehicle is lost
			crew_at[first + i] = kinds.size()
			names.append("%sC%d" % ["Y" if side == 0 else "R", i + 1])
			kinds.append("Crew")
			platoon.append(i / 3)
			homes.append(homes[first + i])
			rides.append(-1)
		if side == Setup.holder(battle): # installations, each with three squads inside
			for k in sites.size():
				names.append("%sF%d" % ["Y" if side == 0 else "R", k + 1])
				kinds.append("Installation %d" % ground.buildings[sites[k]].fort_type)
				platoon.append(0)
				homes.append(sites[k])
				rides.append(-1)
				for i in Setup.GARRISON:
					count += 1
					garrison[kinds.size()] = 1 + i % ground.buildings[sites[k]].standing
					names.append("%sS%d" % ["Y" if side == 0 else "R", count])
					kinds.append("Squad")
					platoon.append(0)
					homes.append(sites[k])
					rides.append(-1)
		if side == 0: yours = kinds.size()
	total = kinds.size()
	target = yours
	for n in total:
		var t = AI.copy(ground)
		t.dry = false
		t.pos = homes[n]
		t.facing = 1 if n < yours else 4
		t.me = n
		t.side = 0 if n < yours else 1
		t.roster = tanks
		tanks.append(t)
		var carry: String = battle.get("squads", {}).get("yellow" if n < yours else "red", "Missiles")
		var count: int = kinds.slice(0 if n < yours else yours, n).count("Squad")
		units.append(Squad.new(carry == "Mortars" or (carry == "Both in turn" and count % 2 == 1)) if kinds[n] in ["Squad", "Crew"] else Combat.new(kinds[n]))
		if kinds[n] == "Crew":
			units[n].become_crew()
			units[n].mortars = false
			units[n].gone = true
			t.crew = true
		if units[n].squad:
			t.foot = true
			t.riding = rides[n] >= 0
			units[n].riding = rides[n]
			units[n].sees = observed.bind(0 if n < yours else 1)
			units[n].others_at = foot_at
		t.indoor_fights = battle.get("house", {}).get("indoor", false)
		t.high_flight = battle.get("house", {}).get("flight", false)
		if garrison.has(n): t.floor = garrison[n]
		if kinds[n].begins_with("Installation"):
			units[n].fort = ground.buildings[homes[n]]
			units[n].fort.turret = units[n]
			units[n].grenades = 0
			t.fort = true
			t.immobile = true
			t.floor = units[n].fort.standing + 1
		t.wheeled = units[n].ground
		t.base_thrust = int(units[n].spec.thrust)
		t.max_thrust = t.base_thrust
	# The last entry stands for "nobody we know of, so make for the objective". It is not a unit: loops stop at total.
	var ghost = AI.copy(ground)
	ghost.dry = false
	ghost.foot = true
	ghost.me = total
	tanks.append(ghost)
	units.append(Squad.new())
	units[-1].become_crew()
	units[-1].hiding = 2
	units[-1].gone = true
	for side in 2:
		var who: String = ["yellow", "red"][side]
		var grade: String = battle.get("troops", {}).get(who, "Regular")
		morale[side] = Setup.MORALE[grade]
		rating[side] = int(battle.get("leaders", {}).get(who, 2))
		for n in total:
			if (n >= yours) == (side == 1): units[n].troops = grade
	quiet = range(total).map(func(_n): return 0)
	battery = ["yellow", "red"].map(func(who): return int(battle.get("artillery", {}).get(who, 0)))
	for side in 2:
		var thor := Setup.thor(battle, side)
		satellites[side] = {"from": int(thor.from), "until": int(thor.from) + int(thor.turns) - 1}
		var f := Setup.fleet(battle, side)
		if f.ship == "None": continue
		fleets[side] = {"ship": f.ship, "bays": Setup.bays(battle, side), "from": int(f.from), "until": int(f.from) + int(f.turns) - 1, "salvos": Setup.salvos(battle, side), "radii": Setup.BARRAGE.get(Setup.SHIPS[f.ship].missile, [])}
		on_station[side] = officer[side] >= 0
	var keeper: int = Setup.holder(battle)
	for i in Setup.dug_in(battle): # the defenders' first vehicles start in craters
		var t = tanks[i + (0 if keeper == 0 else yours)]
		t.craters[t.pos] = t.craters.get(t.pos, 0) + 1
		t.hull_down = true
		t.start_turn()
	held_by = holding()
	ghost.pos = heart
	add_child(board)
	board.setup(self)
	add_child(eye_cam)
	eye_cam.setup(self)
	add_child(pause)
	pause.setup(self)
	for n in total: tanks[n].cutter = units[n].engineer()
	start_round()
	var lurking := Setup.hidden_units(battle)
	bare = g.craters.duplicate()
	if lurking > 0 and keeper == 1:
		auto_hide(1, lurking)
		settle_in(1)
		if not lairs.is_empty(): report.append("Red has %d unit%s hidden somewhere." % [lairs.size(), "" if lairs.size() == 1 else "s"])
		target = seen(1)[0] if not seen(1).is_empty() else target
	var hidden := Setup.hidden_mines(battle)
	if hidden > 0 and keeper == 1:
		bury(1, hidden)
		report.append("Red has hidden %d minefield%s somewhere." % [hidden, "" if hidden == 1 else "s"])
	elif hidden > 0:
		to_lay = hidden
		first_phase = phase
		phase = "lay"
	if lurking > 0 and keeper == 0:
		if first_phase == "": first_phase = phase
		to_hide = lurking
		phase = "hide"

# ---- Hidden units: dug in and unseen from the start, until they act or the enemy walks into them
var to_hide := 0 # still in hand
var lairs := {} # hidden unit -> where it was before, and how it was placed
var masked := {} # hex -> craters you have not seen
var bare := {} # the craters everyone knows about

# Is this a Red unit you know nothing about?
func unseen(n: int) -> bool:
	if n < yours or phase == "over": return false
	return units[n].veiled or (aboard(n) and units[units[n].riding].veiled)

# What the other side knows of: everyone on the board but hidden units.
func seen(side: int) -> Array:
	return alive(side).filter(func(n): return not units[n].veiled)

func marks(side: int) -> Array:
	return fighters(side).filter(func(n): return not units[n].veiled)

func craters_seen(c: Vector2i) -> int:
	return tanks[0].craters.get(c, 0) - (0 if phase == "over" else masked.get(c, 0))

func hideable(side: int) -> Array:
	return (range(yours) if side == 0 else range(yours, total)).filter(func(n): return present(n) and not units[n].crew and units[n].fort == null and not garrison.has(n))

# Vehicles dig into the ground; squads can also hide in buildings.
func can_hide(n: int, c: Vector2i) -> bool:
	if not on_map(c) or g.hex_at(c).terrain == "Lake" or Combat.distance(c, heart) > Setup.HIDE_REACH: return false
	if g.buildings.has(c) and (not units[n].squad or g.buildings[c].turret != null): return false
	return not fighters(1 if n < yours else 0).any(func(f): return Combat.distance(tanks[f].pos, c) <= 2)

func lie_low(n: int, c: Vector2i) -> void:
	var t = tanks[n]
	if not lairs.has(n):
		lairs[n] = {"home": t.pos, "way": t.facing, "ride": units[n].riding if units[n].squad else -1, "outside": units[n].squad and units[n].outside, "down": t.hull_down}
		to_hide -= 1
	units[n].veiled = true
	if units[n].squad:
		units[n].riding = -1
		units[n].outside = false
		t.riding = false
	t.pos = c
	t.floor = 0
	if units[n].squad and g.buildings.has(c): t.floor = mini(2, g.buildings[c].standing)
	dig_lairs()

func unhide(n: int) -> void:
	var was: Dictionary = lairs[n]
	var t = tanks[n]
	lairs.erase(n)
	to_hide += 1
	units[n].veiled = false
	if units[n].squad:
		units[n].riding = was.ride
		units[n].outside = was.outside
		t.riding = was.ride >= 0
	t.pos = was.home
	t.facing = was.way
	t.floor = 0
	t.hull_down = was.down
	dig_lairs()

# Works out afresh which hidden units need a crater of their own. One vehicle and one squad share a crater.
func dig_lairs() -> void:
	g.craters.clear()
	g.craters.merge(bare)
	for n in lairs: tanks[n].hull_down = false
	for n in lairs:
		var t = tanks[n]
		if t.floor == 0:
			if not t.crater_free(t.pos): g.craters[t.pos] = g.craters.get(t.pos, 0) + 1
			t.hull_down = true
		t.start_turn()
	sync()

# Good spots without anybody choosing: near the objective, with a view of the ways in, and apart from each other.
func auto_hide(side: int, count: int) -> void:
	var foes := fighters(1 - side)
	var list := hideable(side).filter(func(n): return not lairs.has(n))
	var rank := func(n: int) -> float: return (-100.0 if units[n].squad else units[n].spec.points as float) - (50.0 if tanks[n].hull_down else 0.0)
	list.sort_custom(func(a, b): return rank.call(a) > rank.call(b))
	var chosen := list.slice(0, count)
	for n in chosen:
		var spots: Array = []
		for x in range(maxi(1, heart.x - 6), mini(g.width, heart.x + 6) + 1):
			for y in range(maxi(1, heart.y - 6), mini(g.height, heart.y + 6) + 1):
				if Combat.distance(Vector2i(x, y), heart) <= 6 and can_hide(n, Vector2i(x, y)): spots.append(Vector2i(x, y))
		spots.shuffle()
		var guarded: bool = hideable(side).any(func(o): return o != n and in_zone(o) and not aboard(o) and (lairs.has(o) or not o in chosen)) # someone who is staying there
		var best := Vector2i.ZERO
		var top := -INF
		for c in spots.slice(0, 45):
			var foe: int = foes[0]
			for f in foes: if Combat.distance(tanks[f].pos, c) < Combat.distance(tanks[foe].pos, c): foe = f
			var up: int = mini(2, g.buildings[c].standing) if g.buildings.has(c) else 0
			var worth := randf() * 2 + (1.5 if g.hex_at(c).terrain != "Clear" else 0.0) + (3.0 if up > 0 else 0.0) - 0.4 * Combat.distance(c, heart) - 0.4 * Combat.distance(c, tanks[foe].pos)
			if not guarded and c in zone: worth += 30
			for i in 9: # how much of the approach it can cover
				var way: Vector2i = c + Vector2i(randi_range(-7, 7), randi_range(-7, 7))
				if on_map(way) and Combat.distance(way, tanks[foe].pos) <= Combat.distance(c, tanks[foe].pos) and Combat.los(g, c, way, up, 0): worth += 1
			for o in hideable(side): if o != n and not aboard(o) and Combat.distance(tanks[o].pos, c) <= 1: worth -= 4
			if worth > top:
				top = worth
				best = c
		if best == Vector2i.ZERO: continue
		lie_low(n, best)
		var near: int = foes.reduce(func(a, b): return b if Combat.distance(tanks[b].pos, best) < Combat.distance(tanks[a].pos, best) else a)
		for d in 6:
			if Combat.distance(Rules.neighbor(best, d), tanks[near].pos) < Combat.distance(Rules.neighbor(best, tanks[n].facing), tanks[near].pos): tanks[n].facing = d

# Placement is over: remember how each unit lies, to notice when it stirs.
func settle_in(side: int) -> void:
	for n in lairs:
		var t = tanks[n]
		lairs[n].merge({"pos": t.pos, "facing": t.facing, "floor": t.floor, "scars": scars(n)}, true)
		if units[n].squad: units[n].was = [t.pos, t.floor, -1, 0]
	if side == 1:
		for c in g.craters: if g.craters[c] > bare.get(c, 0): masked[c] = g.craters[c] - bare.get(c, 0)
	held_by = holding()

func scars(n: int) -> int:
	var u = units[n]
	if u.squad: return u.full - u.men + u.pending
	return u.hits.values().reduce(func(sum, h): return sum + h.size(), 0) + u.inner.values().reduce(func(sum, h): return sum + h.size(), 0)

func unveil(n: int, why := "") -> void:
	if not units[n].veiled: return
	units[n].veiled = false
	var c: Vector2i = lairs[n].get("pos", tanks[n].pos)
	if n >= yours and lairs[n].get("floor", 0) == 0: # its crater goes on the map too, and it may be shared
		if not (range(yours, total).any(func(o): return units[o].veiled and lairs[o].pos == c and lairs[o].floor == 0 and units[o].squad != units[n].squad)):
			masked[c] = maxi(0, masked.get(c, 0) - 1)
	report.append("%s is revealed at %d,%d%s" % [title(n), c.x, c.y, why])

# Has a hidden unit done anything that gives it away?
func stirred(n: int) -> bool:
	var t = tanks[n]
	var was: Dictionary = lairs[n]
	return t.pos != was.pos or t.facing != was.facing or t.floor != was.floor or t.velocity != 0 or t.path.size() > 1 or (was.floor == 0 and not t.hull_down)

# Shells and collapsing walls find hidden units by accident.
func expose_hurt() -> void:
	for n in lairs:
		if units[n].veiled and scars(n) > lairs[n].scars: unveil(n, ", hit")

# Anything that enters a hidden unit's hex finds it.
func stumble(n: int) -> void:
	for o in lairs:
		if not units[o].veiled or (o < yours) == (n < yours) or not present(o) or tanks[o].pos != tanks[n].pos: continue
		if n < yours: histories[n].clear() # no unseeing it
		unveil(o, ", found by " + names[n])

# Red's hidden units sit tight until the objective is slipping away.
func breaks_cover(n: int) -> bool:
	return units[n].withdrawing or held_by == 0 or (limit > 0 and limit - round_no <= 3 and held_by != 1)

func worth_showing(a: int, t: int) -> bool:
	return Combat.distance(tanks[a].pos, tanks[t].pos) <= 3 or units[a].expected(units[a].solve(tanks[a], tanks[t], units[t])) >= 7

func hide_click(at: Vector2) -> void:
	confirm = -1
	var mine: Array = board.tanks_at(at).filter(func(n): return n in hideable(0))
	var c := hex_under(at)
	if not mine.is_empty() and not (sel in mine and mine.size() == 1): select(mine[(mine.find(sel) + 1) % mine.size()])
	elif sel in mine: return
	elif c == Vector2i.ZERO: return
	elif not lairs.has(sel) and to_hide == 0: g.log_text = "All hidden. Backspace brings one back."
	elif not can_hide(sel, c):
		g.log_text = "Not in a lake." if g.hex_at(c).terrain == "Lake" else "Within %d hexes of the objective." % Setup.HIDE_REACH if Combat.distance(c, heart) > Setup.HIDE_REACH else "Vehicles cannot dig in among buildings." if g.buildings.has(c) else "Too close to Red."
	else: lie_low(sel, c)

func hide_key(code: int) -> void:
	var list := hideable(0)
	if code == KEY_T: select(list[(list.find(sel) + 1) % list.size()])
	elif code >= KEY_1 and code < KEY_1 + mini(9, yours) and code - KEY_1 in list: select(code - KEY_1)
	elif code == KEY_A: auto_hide(0, to_hide)
	elif code == KEY_BACKSPACE and lairs.has(sel): unhide(sel)
	elif code in [KEY_LEFT, KEY_RIGHT] and lairs.has(sel): g.facing = posmod(g.facing + (1 if code == KEY_RIGHT else -1), 6)
	elif code in [KEY_W, KEY_S] and lairs.has(sel) and g.floor > 0: g.floor = clampi(g.floor + (1 if code == KEY_W else -1), 1, mini(3, g.buildings[g.pos].standing))
	elif code == KEY_TAB: view = next_view()
	elif code in [KEY_SPACE, KEY_ENTER]:
		if to_hide > 0 and confirm != KEY_SPACE:
			confirm = KEY_SPACE
			g.log_text = "%d not hidden. Space to go on." % to_hide
			return
		confirm = -1
		g.log_text = ""
		if not lairs.is_empty(): report.append("You hide " + ", ".join(lairs.keys().map(func(n): return names[n])))
		settle_in(0)
		phase = "lay" if to_lay > 0 else first_phase

# ---- Hidden minefields, set before the first turn
var to_lay := 0 # still in hand
var first_phase := "" # what the battle goes on with afterwards

func can_bury(side: int, c: Vector2i) -> bool:
	return on_map(c) and g.hex_at(c).terrain != "Lake" and not g.buried.has(c) and not marks(1 - side).any(func(n): return Combat.distance(tanks[n].pos, c) <= 2)

# Good places without anybody choosing: spread around the objective on the enemy's side of it, roads first.
func bury(side: int, count: int) -> void:
	var foes := fighters(1 - side)
	for i in count:
		var best := Vector2i.ZERO
		var top := -INF
		for x in range(1, g.width + 1):
			for y in range(1, g.height + 1):
				var c := Vector2i(x, y)
				if not can_bury(side, c): continue
				var r := Combat.distance(c, heart)
				if r > 8: continue
				var foe: int = foes[i % foes.size()]
				var detour: int = Combat.distance(tanks[foe].pos, c) + r - Combat.distance(tanks[foe].pos, heart) # how far off its straight way in
				var worth := randf() * 6 - 2.0 * detour - 0.7 * absi(r - 4)
				if not g.hex_at(c).roads.is_empty(): worth += 3
				if g.hex_at(c).terrain != "Clear": worth -= 2
				for old in g.buried: if Combat.distance(old, c) <= 1: worth -= 4
				if worth > top:
					top = worth
					best = c
		if best != Vector2i.ZERO: g.buried[best] = side

func lay_mine(c: Vector2i) -> void:
	confirm = -1
	if g.buried.get(c, -1) == 0:
		g.buried.erase(c)
		to_lay += 1
	elif to_lay == 0: g.log_text = "All placed. Click one to move it."
	elif not can_bury(0, c): g.log_text = "Not there." if not on_map(c) or g.hex_at(c).terrain == "Lake" else "Too close to Red."
	else:
		g.buried[c] = 0
		to_lay -= 1

func lay_key(code: int) -> void:
	if code == KEY_A:
		bury(0, to_lay)
		to_lay = 0
	elif code == KEY_BACKSPACE and not g.buried.is_empty(): lay_mine(g.buried.keys().back())
	elif code == KEY_TAB: view = next_view()
	elif code in [KEY_SPACE, KEY_ENTER]:
		if to_lay > 0 and confirm != KEY_SPACE:
			confirm = KEY_SPACE
			g.log_text = "%d not placed. Space to start." % to_lay
			return
		confirm = -1
		g.log_text = ""
		report.append("You hide %d minefields" % g.buried.size() if g.buried.size() != 1 else "You hide 1 minefield")
		phase = first_phase

func _exit_tree() -> void:
	for c in tanks[0].buildings if not tanks.is_empty() else {}: tanks[0].buildings[c].turret = null
	for t in tanks: t.roster = [] # vehicles refer to each other through this list

# ---- Scenarios
# A side holds the objective while it has a unit there and the enemy has none.
# Crews on foot and units that are running do not count.
func holding() -> int:
	if zone.is_empty(): return -1
	var there := [0, 1].map(func(side): return fighters(side).any(func(n): return tanks[n].pos in zone and tanks[n].level == 0 and units[n].broke_on == 0))
	return -1 if there[0] == there[1] else 0 if there[0] else 1

# Destroyed by an explosion or a Vehicle Destroyed hit; a dead crew alone does not count. Squads count at five dead.
func scored(n: int) -> int:
	var u = units[n]
	if u.crew or not u.destroyed: return 0
	if u.squad: return Setup.SQUAD_POINTS
	return int(u.spec.points) if u.blast >= 0 or u.lost("Vehicle Destroyed") else 0

func score(side: int) -> Dictionary:
	var kills := 0
	for n in (range(yours, total) if side == 0 else range(yours)): kills += scored(n)
	var goal: int = Setup.GOAL_POINTS if held_by == side else 0
	return {"goal": goal, "kills": kills, "unspent": unspent[side], "sum": goal + kills + unspent[side]}

func verdict() -> String:
	var a: int = score(0).sum
	var b: int = score(1).sum
	var level: String = Setup.victory(a, b)
	return "Draw, %d to %d" % [a, b] if level == "Draw" else "%s %s, %d to %d" % [level, "victory" if a > b else "defeat", a, b]

# Runs at the end of every turn, once the battle's own endings have been checked.
func judge() -> void:
	if zone.is_empty(): return
	var now := holding()
	if phase == "over": # nobody is left to dispute it
		for side in 2:
			if fighters(1 - side).is_empty() and fighters(side).any(func(n): return units[n].broke_on == 0): now = side
	if now != held_by: report.append("Objective: %s" % ["contested or empty", "yours", "Red's"][now + 1])
	held_by = now
	if phase != "over" and round_no >= limit:
		phase = "over"
		report.append("Time is up.")
	if phase == "over": report.append(verdict())
	else: report.append("Score: you %d, Red %d" % [score(0).sum, score(1).sum])

# Where Red wants to be. It presses harder as time runs out.
func set_goals() -> void:
	if zone.is_empty(): return
	for n in range(yours, total):
		var t = tanks[n]
		# Artillery hangs back, unless there is nobody else to take the objective.
		var spare: bool = not units[n].big_gun().is_empty() and fighters(1).any(func(o): return units[o].big_gun().is_empty() and units[o].fort == null)
		if units[n].crew or units[n].broke_on > 0 or not present(n) or spare:
			t.goal = {}
			continue
		var walks: bool = t.walks()
		if not goal_paths.has(walks):
			var cost := {}
			var rings := {0: []}
			for c in zone:
				if walks and t.hex_at(c).terrain == "Lake": continue
				cost[c] = 0
				rings[0].append(c)
			var probe = AI.copy(t)
			probe.under = false
			goal_paths[walks] = AI.spread(probe, cost, rings)
		t.goal = goal_paths[walks]
		var pace: float = 5.0 if not walks else maxf(1, t.max_thrust) if t.wheeled else 3.0
		t.pull = 4.0 if t.goal.get(t.pos, 60) / pace >= limit - round_no - 2 else 1.2

func in_zone(n: int) -> bool:
	return tanks[n].pos in zone

func title(n: int) -> String: # "Y1 Trajan"
	return "%s %s" % [names[n], kinds[n].get_slice(" (", 0)]

# Everyone on the board. Squads aboard a vehicle are left out: they cannot act or be hit on their own.
func alive(side: int) -> Array:
	return (range(yours) if side == 0 else range(yours, total)).filter(func(n): return present(n) and not aboard(n))

# The ones that can still win the battle: a side with nothing left but crews on foot has lost.
func fighters(side: int) -> Array:
	return alive(side).filter(func(n): return not units[n].crew)

func aboard(n: int) -> bool:
	return units[n].squad and units[n].riding >= 0

# Can anyone on this side see the hex and report it?
func observed(c: Vector2i, side: int) -> bool:
	return alive(side).any(func(n): return units[n].can_command() and not units[n].veiled and units[n].hiding == 0 and not units[n].withdrawing and not tanks[n].submerged() and Combat.los(tanks[n], tanks[n].pos, c, tanks[n].lift()))

# Every squad on foot in a hex and what its cover takes off a casualty roll. Mortar bombs do not take sides.
func foot_at(c: Vector2i) -> Array:
	return range(total).filter(func(n): return units[n].squad and present(n) and not aboard(n) and tanks[n].pos == c and tanks[n].floor == 0).map(func(n): return [units[n], Combat.cover_of(tanks[n])])

# The squads riding vehicle n.
func riders(n: int) -> Array:
	return range(total).filter(func(s): return aboard(s) and units[s].riding == n and not units[s].destroyed)

# Squads go where their vehicle goes.
func sync() -> void:
	for s in total:
		if aboard(s): tanks[s].pos = tanks[units[s].riding].pos
	for n in crew_at: # crews still in their vehicles
		if not units[n].crew_out: tanks[crew_at[n]].pos = tanks[n].pos

# The vehicle this squad would board and whether it rides outside, or [-1, why not].
func ride_for(s: int) -> Array:
	var t = tanks[s]
	if units[s].hiding > 0: return [-1, "Concealed."]
	if t.floor > 0: return [-1, "Leave the building first (B)."]
	if units[s].withdrawing: return [-1, "Not while withdrawing."]
	if t.has_moved() or t.vp < t.paces(): return [-1, "Can only mount instead of moving."]
	var full := false
	for n in alive(0 if s < yours else 1):
		var v = tanks[n]
		if units[n].squad or v.pos != t.pos or v.velocity != 0 or v.has_moved() or v.submerged() or v.level > 0 or units[n].withdrawing: continue
		var on := riders(n)
		if not on.any(func(r): return not units[r].outside) and not n in officer and units[n].spec.infantry and not units[n].dead("Infantry"): return [n, false]
		if not on.any(func(r): return units[r].outside): return [n, true]
		full = true
	return [-1, "No room aboard." if full else "No stopped vehicle here."]

func mount(s: int) -> void:
	var ride := ride_for(s)
	if ride[0] < 0:
		g.log_text = ride[1]
		return
	unveil(s)
	unveil(ride[0])
	units[s].riding = ride[0]
	units[s].outside = ride[1]
	tanks[s].riding = true
	tanks[s].hull_down = false
	tanks[s].vp = 0
	done[s] = true
	report.append("%s boards %s%s" % [names[s], names[ride[0]], " (outside)" if ride[1] else ""])
	next_yellow()

# A vehicle that has finished moving at velocity 0 can let its squad off.
func can_dismount(s: int) -> bool:
	if not aboard(s): return false
	var n: int = units[s].riding
	return present(n) and tanks[n].velocity == 0 and tanks[n].level == 0 and not tanks[n].submerged() and not units[n].withdrawing and (tanks[n].hex_at(tanks[n].pos).terrain != "Lake" or not tanks[n].hex_at(tanks[n].pos).roads.is_empty())

func dismount(s: int) -> void:
	var n: int = units[s].riding
	unveil(n)
	units[s].riding = -1
	units[s].outside = false
	tanks[s].riding = false
	tanks[s].facing = tanks[n].facing
	tanks[s].hull_down = tanks[s].crater_free(tanks[s].pos)
	tanks[s].vp = 0 # no walking this turn
	report.append("%s dismounts from %s" % [names[s], names[n]])

# Bounce packs let a squad jump from a vehicle in high flight at any point of its move: to the ground, or onto a roof.
func why_no_jump(n: int, roof: bool) -> String:
	var t = tanks[n]
	if riders(n).is_empty(): return "Nobody aboard."
	if t.level == 0: return "Squads jump from tree-top or low-altitude flight."
	if units[n].withdrawing: return "Not while withdrawing."
	if roof and not g.buildings.has(t.pos): return "No building here."
	if not roof and t.hex_at(t.pos).terrain == "Lake" and t.hex_at(t.pos).roads.is_empty(): return "Not into a lake."
	return ""

func jump(n: int, roof: bool, then: Callable) -> void:
	var s: int = riders(n)[0]
	var t = tanks[s]
	unveil(n)
	units[s].riding = -1
	units[s].outside = false
	t.riding = false
	t.pos = tanks[n].pos
	t.facing = tanks[n].facing
	t.floor = g.buildings[t.pos].standing if roof else 0
	t.hull_down = false
	t.vp = 0
	t.gate = -1
	t.lane = {}
	if s < yours: done[s] = true
	else: red_queue.erase(s) # that was its move
	if n < yours: histories[n].clear() # they are not coming back up
	report.append("%s jumps from %s%s" % [names[s], names[n], " onto a roof, floor %d" % t.floor if roof else " at %d,%d" % [t.pos.x, t.pos.y]])
	t.falling = not roof # Opportunity Fire catches it in the open
	entered(s, func():
		t.falling = false
		if not roof: t.hull_down = present(s) and t.crater_free(t.pos)
		then.call())

# Red lets a squad go as it passes over somewhere useful.
func red_jump(n: int) -> bool:
	if n < yours or tanks[n].level == 0: return false
	for s in riders(n).slice(0, 1):
		var near: int = marks(0).map(func(y): return Combat.distance(tanks[y].pos, tanks[n].pos)).reduce(func(a, b): return mini(a, b), 99)
		if near > (12 if units[s].mortars else 6) and not in_zone(n): continue
		var roof: bool = g.buildings.has(tanks[n].pos) and g.buildings[tanks[n].pos].turret == null
		if why_no_jump(n, roof) != "": continue
		jump(n, roof, next_act)
		return true
	return false

# After damage to vehicle n: men in the compartment, and escapes from a wreck.
func check_riders(n: int) -> void:
	var u = units[n]
	if u.squad: return
	var hurt: int = u.boxes("Infantry") / 4
	for s in riders(n):
		var sq = units[s]
		if not sq.outside: sq.pending += 8 if u.dead("Infantry") else hurt - u.paid
		if u.destroyed and u.blast >= 0 and not Combat.check(8 - u.blast):
			sq.pending += 8
			report.append("%s is caught in the explosion" % names[s])
		apply(s)
		if not u.destroyed or sq.destroyed: continue
		sq.riding = -1
		sq.outside = false
		tanks[s].riding = false
		tanks[s].vp = 0
		sq.bailed = round_no # getting out uses up its next move
		if tanks[s].hex_at(tanks[s].pos).terrain == "Lake": tanks[s].pos = dry_land(tanks[s].pos)
		report.append("%s escapes the wreck of %s" % [names[s], names[n]])
	u.paid = hurt
	if u.destroyed and not u.crew_out:
		u.crew_out = true
		bail_out(n)

# The living crew of a wreck goes on as a small unarmed unit on foot.
func bail_out(n: int) -> void:
	if not crew_at.has(n): return
	var u = units[n]
	var left: int = 3 - ["Gunner", "Commander", "Driver"].filter(func(who): return u.dead(who)).size()
	if left == 0: return
	if u.blast >= 0 and not Combat.check(8 - u.blast):
		report.append("%s's crew dies in the explosion" % names[n])
		return
	var c: int = crew_at[n]
	units[c].men = left
	units[c].gone = false
	if u.blast >= 0: units[c].bailed = round_no # a scramble that uses up its next move too
	tanks[c].pos = dry_land(tanks[n].pos) if tanks[n].hex_at(tanks[n].pos).terrain == "Lake" else tanks[n].pos
	tanks[c].facing = tanks[n].facing
	tanks[c].path = []
	tanks[c].last_path = []
	tanks[c].vp = 0
	report.append("%s: %d crew get out (%s)" % [names[n], left, names[c]])

# Has this squad done nothing at all this turn? Then it may trade men with another one like it.
func rested(s: int) -> bool:
	var u = units[s]
	if not u.squad or u.crew or not present(s) or aboard(s) or u.broke_on > 0 or overwatch[s]: return false
	return u.was == [tanks[s].pos, tanks[s].floor, -1, 0] and u.hiding == 0 and not tanks[s].has_moved() and quiet[s] > 0 and not u.busy and u.tubes_used == 0

# The squad that could give men to this one, or -1: same hex, same floor, weakest first.
func donor(s: int) -> int:
	if phase != "results" or not rested(s) or units[s].men >= units[s].full: return -1
	var list := (range(yours) if s < yours else range(yours, total)).filter(func(o): return o != s and rested(o) and tanks[o].pos == tanks[s].pos and tanks[o].floor == tanks[s].floor)
	list.sort_custom(func(a, b): return units[a].men < units[b].men)
	return list[0] if not list.is_empty() else -1

# Fill this squad up from the other. Missiles come along, up to the four a squad can use.
func combine(s: int) -> void:
	var o := donor(s)
	if o < 0 and not units[s].squad: return
	if o < 0:
		g.log_text = "No squad here to combine with: both must stay in one hex and do nothing all turn."
		return
	var a = units[s]
	var b = units[o]
	var men := mini(a.full - a.men, b.men)
	if not a.mortars and not b.mortars:
		var tubes: int = a.missiles_left() + b.missiles_left()
		a.weapons[1].ammo = mini(4, tubes)
		b.weapons[1].ammo = tubes - a.weapons[1].ammo
	a.men += men
	a.fallen = maxi(0, a.fallen - men)
	b.men -= men
	report.append("%s takes %d men from %s" % [names[s], men, names[o]])
	if b.men == 0:
		b.gone = true
		tanks[o].hull_down = false
		report.append("%s is broken up" % names[o])

func dry_land(from: Vector2i) -> Vector2i:
	var best := from
	var near := INF
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			var d := Combat.distance(from, Vector2i(x, y))
			if d < near and g.hex_at(Vector2i(x, y)).terrain != "Lake":
				near = d
				best = Vector2i(x, y)
	return best

# Men clinging to the outside suffer whenever the vehicle is hit or crashes.
func shake_off(n: int) -> void:
	for s in riders(n):
		if units[s].outside: units[s].pending += randi_range(1, 10)

func present(n: int) -> bool: # still on the map and in one piece
	return not units[n].destroyed and not units[n].gone

# Each side's Centurion rides in its first vehicle.
func is_leader(n: int) -> bool:
	return n == 0 or n == yours

func in_command(side: int) -> bool:
	var n := side * yours
	return present(n) and units[n].can_command()

func morale_number(n: int) -> int:
	var side := 0 if n < yours else 1
	return morale[side] + leadership(side)

func leadership(side: int) -> int:
	return rating[side] if in_command(side) else 0

# Everyone with new internal damage rolls once all of it is in effect. Broken troops never rally.
func check_morale() -> void:
	for side in 2:
		if in_command(side) == led[side]: continue
		led[side] = not led[side]
		report.append("%s Centurion %s" % ["Your" if side == 0 else "Red's", "is back in command" if led[side] else "lost: leadership 0"])
	for side in 2:
		if on_station[side] == officer_up(side): continue
		on_station[side] = not on_station[side]
		report.append("%s naval fire control officer in %s is %s" % ["Your" if side == 0 else "Red's", names[officer[side]], "back on the air" if on_station[side] else "out of action"])
	for n in total:
		var u = units[n]
		var due: bool = u.shaken
		u.shaken = false
		if not due or not present(n) or u.broke_on > 0 or u.fort != null: continue # installations have nowhere to run
		var die := randi_range(1, 10)
		var need := morale_number(n)
		var holds := die == 1 or (die != 10 and die <= need)
		if not holds: u.broke_on = round_no
		report.append("%s morale %d (needs %d): %s" % [names[n], die, mini(need, 9), "holds" if holds else "BREAKS"])

# Enemies this vehicle may fire at.
func targets(n: int) -> Array:
	if tanks[n].submerged(): return []
	var list := seen(1 if n < yours else 0).filter(func(t): return units[n].may_fire_at(t) and not tanks[t].submerged() and not out_of_reach(n, t))
	if phase == "paint": list = list.filter(func(t): return not units[t].squad)
	if phase == "fire" and units[n].squad and tanks[n].floor > 0: list = list.filter(func(t): return tanks[t].floor == 0 or tanks[t].pos != tanks[n].pos or Combat.face_to_face(tanks[n], tanks[t])) # not the building it is in
	return list

# A concealed squad can only be engaged from its own hex.
func out_of_reach(n: int, t: int) -> bool:
	return units[t].hiding == 2 and tanks[t].pos != tanks[n].pos

# Enemy infantry inside a building: fire goes at the building.
func indoors(n: int) -> bool:
	return units[n].squad and tanks[n].floor > 0

# A squad out in the open, which AP lasers and rifles can hit directly.
func exposed(n: int) -> bool:
	return units[n].squad and tanks[n].floor == 0

# Buildings this unit could shell right now, nearest first.
func houses(n: int) -> Array:
	var list: Array = g.buildings.keys().filter(func(c): return can_shell(n, c))
	list.sort_custom(func(a, b): return Combat.distance(tanks[n].pos, a) < Combat.distance(tanks[n].pos, b))
	return list

func can_shell(n: int, c: Vector2i) -> bool:
	if g.buildings.has(c) and g.buildings[c].turret != null and not g.buildings[c].turret.destroyed: return false # aim at the installation itself
	if Combat.distance(tanks[n].pos, c) > 20 or (tanks[n].floor > 0 and tanks[n].pos == c) or units[n].withdrawing or units[n].hiding > 0: return false
	var sol: Dictionary = units[n].solve_house(tanks[n], c)
	return sol.ok and units[n].can_shoot(sol)

# Is there anything this squad could paint, or shoot, from here?
func squad_can(n: int, foes: Array) -> bool:
	if phase == "fire": return foes.any(func(t): return units[n].can_shoot(units[n].solve(tanks[n], tanks[t], units[t])))
	return foes.any(func(t): return paint_odds(n, t) > 0)

# To-hit number for painting, or 0 if it cannot be tried.
func paint_odds(a: int, t: int) -> int:
	var sol: Dictionary = units[a].solve(tanks[a], tanks[t], units[t])
	if not sol.direct or units[t].squad: return 0
	if units[a].squad: return maxi(1, units[a].paint_need()) if sol.range <= 6 else 0
	return maxi(1, sol.energy) if sol.range <= 20 else 0

func select(n: int) -> void:
	warning = ""
	confirm = -1
	bombard = Vector2i.ZERO
	split = -1
	split_hex = Vector2i.ZERO
	sel = n
	g = tanks[n]
	view = n
	if phase == "move" and n < yours and n in group and present(n) and not done[n] and units[n].withdrawing: bolt(n)

func start_round() -> void:
	round_no += 1
	for n in total: quiet[n] += 1
	for t in tanks:
		t.start_turn()
		t.last_path = t.path
		t.path = []
	for u in units:
		u.painted_by.clear()
		u.paint_tries = []
		u.past_attackers = u.attackers
		u.attackers = []
	for u in units:
		u.rolls = -1 # Vulcan is once per turn
		u.threw = false
		if u.squad:
			u.busy = false
			u.tubes_used = 0
			if u.hiding == 1:
				u.hiding = 2
				report.append("%s is concealed" % names[units.find(u)])
		u.used = {}
		u.aimed = Vector2i.ZERO
	overwatch = range(total).map(func(_n): return false)
	of_used = overwatch.duplicate()
	for n in total:
		if units[n].squad and units[n].bailed == round_no - 1 and units[n].bailed > 0: tanks[n].vp = 0
	histories = range(yours).map(func(_n): return [])
	done = range(yours).map(func(_n): return false)
	report.append("===== TURN %d =====" % round_no)
	for side in 2:
		var pass_by: Dictionary = satellites[side]
		if pass_by.until >= pass_by.from and round_no == pass_by.from: report.append("Your Thor satellite is in range: G in the End phase calls it" if side == 0 else "A Red Thor satellite is in range")
		if pass_by.until >= pass_by.from and round_no == pass_by.until + 1: report.append("%s Thor satellite is out of range" % ("Your" if side == 0 else "The Red"))
		if fleets[side].is_empty(): continue
		if round_no == fleets[side].from: report.append("Your %s is overhead: G in the End phase calls its fire" % fleets[0].ship if side == 0 else "A Red ship is overhead")
		if round_no == fleets[side].until + 1: report.append("%s has passed over" % ("Your " + fleets[0].ship if side == 0 else "The Red ship"))
	for n in total:
		if units[n].broke_on == 0 or units[n].withdrawing or not present(n): continue
		units[n].withdrawing = true
		unveil(n)
		units[n].hiding = 0
		tanks[n].exit_dx = -1 if n < yours else 1
		report.append("%s withdraws" % names[n])
	order = []
	group = []
	held = []
	bolted = {}
	painters = []
	calling = false
	for n in total:
		if units[n].squad: units[n].was = [tanks[n].pos, tanks[n].floor, units[n].riding, units[n].hiding]
	select(fighters(0)[0])
	if advantage() > 0: phase = "lead" # decide before the roll
	else: roll_initiative(0)

# Your lead in Leadership Rating; negative when Red's Centurion is the better one.
func advantage() -> int:
	return leadership(0) - leadership(1)

# Advantage points come off the roll. Red always spends all of its points here.
func roll_initiative(spend: int) -> void:
	var red_spend := maxi(0, -advantage())
	holds = maxi(0, advantage() - spend) / 3
	var mine := 0
	var theirs := 0
	while mine == 0 or mine - spend == theirs - red_spend:
		mine = randi_range(1, 10)
		theirs = randi_range(1, 10)
	early = false
	first_side = 1 if mine - spend < theirs - red_spend else 0 # the low roll wins and goes last
	var sum_up := func(die: int, less: int): return str(die) if less == 0 else "%d-%d=%d" % [die, less, die - less]
	roll_text = "You rolled %s, Red rolled %s: %s first" % [sum_up.call(mine, spend), sum_up.call(theirs, red_spend), "Red moves" if first_side == 1 else "you move"]
	report.append("Initiative: you %s, Red %s" % [sum_up.call(mine, spend), sum_up.call(theirs, red_spend)])
	phase = "init"

func begin_movement() -> void:
	phase = "move"
	order = movement_order()
	offer = false
	portion = 0
	next_group()

# Three vehicles to a platoon, in list order, plus the squads they brought.
func platoons(side: int) -> Array:
	var list: Array = []
	for k in 3:
		var some := (range(yours) if side == 0 else range(yours, total)).filter(func(n): return present(n) and platoon[n] == k)
		if not some.is_empty(): list.append(some)
	return list

# Sides alternate by platoon and the initiative winner moves last, unless it chose to go first. A side with two or three
# times as many platoons left moves two or three at a time.
func movement_order() -> Array:
	var start := 1 - first_side if early else first_side
	var a := platoons(start)
	var b := platoons(1 - start)
	var list: Array = []
	while not (a.is_empty() and b.is_empty()):
		var many_a := maxi(1, a.size() / maxi(1, b.size()))
		var many_b := maxi(1, b.size() / maxi(1, a.size()))
		for i in mini(many_a, a.size()): list.append(a.pop_front())
		for i in mini(many_b, b.size()): list.append(b.pop_front())
	return list

func next_group() -> void:
	if phase == "over": return
	if fighters(0).is_empty() or fighters(1).is_empty():
		finish()
		return
	held = held.filter(func(p): return p.any(present))
	if offer and not held.is_empty() and not order.is_empty():
		offer = false
		phase = "held"
		select(held[0].filter(present)[0])
		return
	while not (order.is_empty() and held.is_empty()):
		var normal := not order.is_empty()
		group = (order if normal else held).pop_front().filter(present)
		if group.is_empty(): continue
		offer = normal
		if normal and group[0] < yours: portion += 1
		if group[0] < yours: next_yellow()
		else: ai_move()
		return
	start_declare("paint")

# Nobody in the platoon moving now has done anything yet.
func untouched() -> bool:
	return not group.is_empty() and group[0] < yours and group.all(func(n): return not done[n] and histories[n].is_empty() and tanks[n].path.is_empty())

# You choose which of your platoons moves, until one of its vehicles has started.
func can_switch(n: int) -> bool:
	return phase == "move" and n >= 0 and n < yours and offer and not n in group and present(n) and untouched() and order.any(func(p): return n in p)

func switch_to(n: int) -> void:
	for i in order.size():
		if n in order[i]:
			var now: Array = order[i].filter(present)
			order[i] = group
			group = now
			next_yellow()
			if can_select(n): select(n)
			return

# Three advantage points hold a platoon back until after a later one has moved...
func can_hold() -> bool:
	return holds > 0 and offer and not order.is_empty() and untouched()

func hold() -> void:
	holds -= 1
	held.append(group)
	report.append("You hold back %s's platoon" % names[group[0]])
	offer = false
	next_group()

# ...or bring one forward to your first portion of the Movement Phase.
func next_forward() -> int:
	if holds <= 0 or portion != 1 or not offer: return -1
	var red_seen := false
	for i in order.size():
		if order[i][0] >= yours: red_seen = true
		elif red_seen: return i
	return -1

func bring_forward() -> void:
	var i := next_forward()
	if i < 0: return
	holds -= 1
	var early: Array = order.pop_at(i)
	order.push_front(early)
	report.append("%s's platoon moves early" % names[early[0]])

# Does the other side still have a platoon to move this turn?
func still_to_move(side: int) -> bool:
	return order.any(func(p): return (p[0] >= yours) == (side == 1)) or (side == 0 and not held.is_empty())

# The most battered, closest enemy.
func pick(from: int, choices: Array) -> int:
	var best := -1
	var top := -INF
	for n in choices:
		var u = units[n]
		var score: float = -3.0 * Combat.distance(tanks[from].pos, tanks[n].pos)
		for side in u.hits: score += 0.2 * u.hits[side].size()
		for grp in u.inner: score += u.inner[grp].size()
		if not u.painted_by.is_empty(): score += 40
		if u.squad: score -= 25 # vehicles are the bigger prize, unless the squad is close
		if u.squad and Combat.distance(tanks[from].pos, tanks[n].pos) <= 3: score += 30
		if tanks[n].submerged() or out_of_reach(from, n): score -= 300
		if u.withdrawing: score -= 25
		if u.crew: score -= 150
		if u.fort != null: score -= 45 # hard to hurt, and it is not going anywhere
		if Combat.los(tanks[from], tanks[from].pos, tanks[n].pos, tanks[from].lift(), tanks[n].lift()) or (phase == "fire" and units[from].solve(tanks[from], tanks[n], u).ok and Combat.distance(tanks[from].pos, tanks[n].pos) <= 6): score += 100
		if score > top:
			top = score
			best = n
	return best

# Red, and any vehicle of yours that is withdrawing, moves one tank and one hex at a time so Opportunity Fire can interrupt.
func ai_move() -> void:
	red_queue = group.filter(func(n): return not aboard(n) and units[n].hiding == 0) # squads come after the vehicles
	if red_queue.is_empty():
		next_group()
		return
	focus = pick(red_queue[0], marks(0))
	set_goals()
	for n in red_queue.filter(func(i): return units[i].veiled):
		if breaks_cover(n):
			unveil(n, ", breaking cover")
			continue
		red_queue.erase(n)
		overwatch[n] = still_to_move(0) and units[n].big_gun().is_empty()
	if group.any(func(n): return units[n].veiled and overwatch[n]): report.append("Hidden Red units are on watch")
	if red_queue.is_empty():
		next_group()
		return
	if still_to_move(0): # installations always stand watch
		for n in red_queue.filter(func(i): return units[i].fort != null and quiet[i] <= 4):
			overwatch[n] = true
			red_queue.erase(n)
			report.append("%s declares Opportunity Fire" % names[n])
	if still_to_move(0): # you have yet to move: one stationary tank with a target nearby stands watch
		for n in red_queue:
			if tanks[n].velocity == 0 and not units[n].squad and units[n].big_gun().is_empty() and not tanks[n].submerged() and not units[n].withdrawing and quiet[n] <= 4 and (zone.is_empty() or in_zone(n)) and marks(0).any(func(y): return not tanks[y].immobile and Combat.distance(tanks[n].pos, tanks[y].pos) <= 10):
				overwatch[n] = true
				red_queue.erase(n)
				report.append("%s declares Opportunity Fire" % names[n])
				break
	next_red()

func next_red() -> void:
	if phase == "over": return
	if red_queue.is_empty():
		if group[0] < yours: next_yellow()
		else: next_group()
		return
	red_unit = red_queue.pop_front()
	var t = tanks[red_unit]
	if t.fort:
		t.end_turn(false)
		next_red()
		return
	if garrison.has(red_unit) and t.floor > 0 and t.exit_dx == 0 and t.indoor_fights: # goes to meet anyone who gets in
		var intruders := marks(0).filter(func(n): return indoors(n) and tanks[n].pos == t.pos).map(func(n): return tanks[n].floor)
		if not intruders.is_empty() and not t.floor in intruders:
			intruders.sort_custom(func(a, b): return absi(a - t.floor) < absi(b - t.floor))
			t.occupy(t.floor + signi(intruders[0] - t.floor))
			report.append("%s moves to floor %d" % [names[red_unit], t.floor])
			t.end_turn(false)
			next_red()
			return
	if garrison.has(red_unit) and t.floor > 0 and t.exit_dx == 0: # stays at its post while the floors hold
		var house = g.buildings[t.pos]
		if range(t.floor).all(func(row): return house.left(row) > house.armor / 5):
			t.end_turn(false)
			next_red()
			return
	if t.under: t.dive() # nobody runs for home along the lake bed
	if units[red_unit].crew: # out of the fight: lie low for the rest of the battle
		if t.vp > 0 and t.floor == 0:
			units[red_unit].hiding = 1
			report.append("%s goes to ground" % names[red_unit])
		next_red()
		return
	if units[red_unit].squad:
		var prey := pick(red_unit, marks(1 if red_unit < yours else 0))
		var level := AI.roost(t, units[red_unit], marks(1 if red_unit < yours else 0).map(func(f): return [tanks[f], units[f]]), quiet[red_unit])
		if level >= 0 and level != t.floor:
			var was: int = t.floor
			t.occupy(level)
			report.append("%s %s" % [names[red_unit], "leaves the building" if level == 0 else "enters a building, floor %d" % level if was == 0 else "moves to floor %d" % level])
			t.end_turn(false)
			next_red()
			return
		if red_unit >= yours and wants_ambush(red_unit):
			units[red_unit].hiding = 1
			report.append("%s goes to ground" % names[red_unit])
			next_red()
			return
		red_plan = AI.march(t, tanks[prey], units[red_unit], units[prey]) if t.vp > 0 else {"gain": 0, "path": [], "brake": 0}
	elif t.adrift(): red_plan = drift_plan(t)
	elif t.wheeled: # a broken one takes the same road home as a squad
		red_plan = AI.march(t, t, units[red_unit], units[red_unit]) if units[red_unit].withdrawing else AI.drive(t, tanks[focus], units[red_unit], units[focus], quiet[red_unit] > 4)
	elif units[red_unit].withdrawing: red_plan = AI.retreat(t)
	else: red_plan = {} if units[red_unit].out.has("Driver") else AI.plan(t, tanks[focus], units[red_unit], units[focus], AI.route_to_shot(t, tanks[focus], units[red_unit], units[focus]) if quiet[red_unit] > 4 and t.goal.is_empty() else {})
	if red_plan.is_empty():
		t.end_turn(t.level == 0)
		settle()
		next_red()
		return
	if t.thrust == 0 and t.can_lift() and (quiet[red_unit] > 2 or units[red_unit].withdrawing): t.accelerate() # weak ones rise first
	if red_plan.has("climb"):
		t.shift_level(red_plan.climb)
		report.append("%s %s to %s" % [names[red_unit], "climbs" if red_plan.climb > 0 else "drops", Rules.LEVELS[t.level]])
	for i in red_plan.gain: t.accelerate()
	next_act()

func drift_plan(t) -> Dictionary:
	var steps: Array = []
	for i in t.vp + 1: steps.append("move") # never more hexes than that, bar free ones downhill
	for i in 20: steps.append("move")
	return {"gain": 0, "path": steps, "brake": 0, "drift": true}

# Over the edge of the map, with everyone aboard.
func leave_field(n: int) -> void:
	units[n].gone = true
	for s in riders(n): units[s].gone = true
	report.append("%s has left the field" % names[n])
	check_morale() # the Centurion may have gone with it

func next_act() -> void:
	var t = tanks[red_unit]
	if not units[red_unit].destroyed and not t.gone and red_jump(red_unit): return
	if t.adrift() and not red_plan.get("drift", false): red_plan = drift_plan(t) # lost its driver on the way
	while not red_plan.path.is_empty() and not t.immobile and not units[red_unit].destroyed:
		var from: Vector2i = t.pos
		AI._do(t, red_plan.path.pop_front())
		if t.gone:
			leave_field(red_unit)
			next_red()
			return
		settle()
		if t.pos != from:
			tell_cutting(red_unit)
			entered(red_unit, next_act)
			return
	if not t.immobile:
		for i in red_plan.brake: t.decelerate()
		var nest: bool = red_plan.get("nest", false) and t.velocity == 0 and t.vp == 0
		if nest and not t.crater_free(t.pos): dig(red_unit)
		if red_plan.get("drift", false): t.vp = 0 # stays in the air
		t.end_turn(nest)
		settle()
		if red_unit >= yours: red_dismount(red_unit)
	next_red()

# A Red squad in good cover with nothing to shoot yet hides and waits for vehicles to come closer.
func wants_ambush(n: int) -> bool:
	if units[n].withdrawing or units[n].mortars or tanks[n].floor > 0 or (not zone.is_empty() and not in_zone(n)) or quiet[n] > 4 or tanks[n].vp < 3 or Combat.cover_of(tanks[n]) == 0: return false
	var near: int = seen(0).filter(func(y): return not units[y].squad).map(func(y): return Combat.distance(tanks[y].pos, tanks[n].pos)).reduce(func(a, b): return mini(a, b), 99)
	return near > 3 and near <= 10 and not seen(0).any(func(y): return units[n].can_shoot(units[n].solve(tanks[n], tanks[y], units[y])))

# Red lets its infantry off once there is something within missile range to use it on.
func red_dismount(n: int) -> void:
	for s in riders(n):
		if can_dismount(s) and (in_zone(n) or marks(0).any(func(y): return Combat.distance(tanks[y].pos, tanks[n].pos) <= (15 if units[s].mortars else 6) and Combat.los(tanks[n], tanks[n].pos, tanks[y].pos, 0, tanks[y].lift()))): dismount(s)

# Blow a crater in the vehicle's own hex. It clears any smoke there.
func dig(n: int) -> String:
	var t = tanks[n]
	var why := ""
	if units[n].squad: why = "Only vehicles can dig."
	elif units[n].charges == 0 and not units[n].fitted("Digging") and units[n].spec.digging == false: why = "No digging cannons."
	elif units[n].lost("Digging"): why = "Digging cannons are out."
	elif units[n].charges == 0: why = "No digging charges left."
	elif t.immobile or t.driver_out: why = "Cannot drive into a crater."
	elif t.level > 0: why = "Come down to normal flight first."
	elif t.hex_at(t.pos).terrain == "Lake": why = "Cannot dig in a lake."
	elif t.crater_free(t.pos): why = "Free crater here already."
	if why != "": return why
	units[n].charges -= 1
	t.craters[t.pos] = t.craters.get(t.pos, 0) + 1
	t.smoke.erase(t.pos)
	t.dug = true
	report.append("%s digs a crater (%d left)" % [names[n], units[n].charges])
	return ""

# Can this tank shoot at that one right now?
func can_hit(a: int, t: int) -> bool:
	var u = units[a]
	var sol: Dictionary = u.solve(tanks[a], tanks[t], units[t])
	if not sol.direct: return false # Opportunity Fire is direct fire only
	return u.can_shoot(sol)

# A tank entered a hex: every enemy on watch that can see it gets a chance.
func entered(n: int, then: Callable) -> void:
	if not units[n].gone:
		stumble(n)
		cross_mines(n)
	mover = n
	after_hex = then
	var foes := alive(1 if n < yours else 0)
	watchers = foes.filter(func(w): return overwatch[w] and not of_used[w] and can_hit(w, n) and not (units[n].crew and w >= yours))
	if not watchers.is_empty(): unveil(n)
	next_watcher()

func next_watcher() -> void:
	while not watchers.is_empty() and not units[mover].destroyed:
		var w: int = watchers[0]
		if w < yours:
			phase = "oppfire"
			select(w)
			target = mover
			view = mover
			return
		watchers.pop_front()
		var sol: Dictionary = units[w].solve(tanks[w], tanks[mover], units[mover])
		if (worth_showing(w, mover) if units[w].veiled else sol.range <= 5 or sol.gun >= 6): # Red holds poor shots
			shoot(w, mover, next_watcher)
			return
	phase = "move"
	if fighters(0).is_empty() or fighters(1).is_empty():
		finish()
		return
	after_hex.call()

func oppfire(fire_now: bool) -> void:
	var w: int = watchers.pop_front()
	if fire_now: shoot(w, mover, next_watcher)
	else: next_watcher()

# Opportunity Fire: every bit of damage takes effect at once.
func shoot(a: int, t: int, then: Callable) -> void:
	of_used[a] = true
	unveil(a)
	if t < yours: histories[t].clear() # no undoing back out of a shot
	fire_volley(a, t, load_for(a, t), "Opp. fire ", func():
		intercept(a, t, func():
			apply(t)
			check_riders(t)
			check_morale()
			then.call()))

# What unit a loads against t: a shell type, or a squad's choice of weapon.
func load_for(a: int, t: int) -> String:
	if not units[a].squad: return shell if a < yours else "HEAP"
	return units[a].mode if a < yours else units[a].best_mode(units[a].solve(tanks[a], tanks[t], units[t]))

func fire_volley(a: int, t: int, ammo: String, prefix: String, then: Callable, part := "") -> void:
	units[a].fired = false
	units[a].hold_hits = asks(a, t)
	var log: Array = units[a].fire(tanks[a], tanks[t], units[t], ammo, part)
	var hit: bool = units[a].shots.any(func(s): return s.hit)
	var note: String = log[0]
	if not units[a].shots.is_empty(): note = "%srange %d" % ["" if units[t].squad else log[0].get_slice("location ", 1).to_lower() + ", ", Combat.distance(tanks[a].pos, tanks[t].pos)]
	board.volley(a, t, units[a].shots)
	if not units[a].shots.is_empty():
		units[t].attackers.append(a)
		quiet[a] = 0
	if hit and not units[t].squad: shake_off(t)
	report.append("%s%s%s > %s: %s" % [prefix, names[a], "" if part == "" else " " + part, names[t], note])
	detail(units[a].results)
	if units[t].fort != null: hurt_inside(units[a].hurt, tanks[t].pos)
	if not units[a].placing.is_empty(): place_hits(a, t, units[a].placing, offer_vulcan.bind(a, t, then))
	else: offer_vulcan(a, t, then)

# Indented lines under a volley: one for each weapon.
func detail(lines: Array) -> void:
	for line in lines: report.append("  " + line)

func offer_vulcan(a: int, t: int, then: Callable) -> void:
	if not units[a].incoming.is_empty() and units[t].rolls < 0 and units[t].can_vulcan():
		if t < yours: # your choice: wait for a number key
			phase = "vulcan"
			select(t)
			mover_shot = [a, t]
			after_vulcan = then
			return
		# Red covers these missiles plus one per attacker still to come, up to 3.
		set_vulcan(t, mini(mini(3, units[t].vulcan.size() - 1), units[a].incoming.size() + later_attackers(t)))
	then.call()

# Crash damage goes on the armor and takes effect at once.
func settle() -> void:
	for n in total:
		var d: Dictionary = tanks[n].damage
		if d.front + d.bottom == 0: continue
		units[n].account()
		units[n].pound("Front", d.front)
		units[n].pound("Bottom", d.bottom)
		report.append("%s %s: %s" % [names[n], "crashes into the terrain" if d.front > 0 else "grounds hard", units[n].account()])
		tanks[n].damage = {"front": 0, "bottom": 0}
		shake_off(n)
		apply(n)
		check_riders(n)
	sync()
	if phase != "over": check_morale()

func apply(n: int) -> void:
	if units[n].squad and units[n].riding >= 0: units[n].shaken = false
	for line in units[n].apply(tanks[n]):
		report.append(names[n] + ": " + line)
	tanks[n].cutter = units[n].engineer()

func end_move(ground: bool) -> void:
	var busy: bool = g.acted or g.dug or g.moved > 0 or not histories[sel].is_empty() # read before the turn is wrapped up
	if g.rose != 0: report.append("%s %s to %s" % [names[sel], "climbs" if g.rose > 0 else "drops", Rules.LEVELS[g.level]])
	g.end_turn(ground)
	if units[sel].veiled and (busy or stirred(sel)): unveil(sel)
	done[sel] = true
	settle()
	next_yellow()

func next_yellow() -> void:
	for n in group: # an installation only waits for you when there is something to watch for
		if units[n].fort != null and not still_to_move(1): done[n] = true
	for n in group: # squads aboard wait for their vehicle to stop, then may get off
		if not present(n) or done[n] or not units[n].squad: continue
		if units[n].hiding == 2: done[n] = true # cannot move until it shows itself
		elif aboard(n):
			var ride: int = units[n].riding
			if ride in group and not done[ride] and present(ride): continue
			if not can_dismount(n) or not done[ride]: done[n] = true
		elif tanks[n].vp == 0 and not tanks[n].has_moved(): done[n] = true # just out of a wreck
	var waiting := group.filter(func(n): return not done[n] and present(n) and not (aboard(n) and not done[units[n].riding]))
	var drifting := waiting.filter(func(n): return tanks[n].adrift())
	waiting = waiting.filter(func(n): return not tanks[n].adrift())
	var steady := waiting.filter(func(n): return not units[n].withdrawing)
	if steady.is_empty(): steady = waiting # broken ones go last
	if not steady.is_empty():
		select(steady[0])
		if aboard(sel): g.log_text = "M to dismount, Space to stay."
		return
	if not drifting.is_empty(): # nobody steers these
		for n in drifting: done[n] = true
		red_queue = drifting
		next_red()
		return
	next_group()

# A squad on foot can hide instead of moving. From next turn only units in its own hex can engage it.
func toggle_conceal() -> void:
	if units[sel].withdrawing: g.log_text = "Not while withdrawing."
	elif units[sel].hiding == 1:
		units[sel].hiding = 0
		done[sel] = false
		g.log_text = "Stays in the open."
	elif not units[sel].squad or aboard(sel): g.log_text = "Only squads on foot can hide."
	elif g.floor > 0: g.log_text = "Already out of sight indoors."
	elif g.has_moved() or g.vp < g.paces(): g.log_text = "Can only hide instead of moving."
	else:
		unveil(sel)
		units[sel].hiding = 1
		done[sel] = true
		report.append("%s goes to ground" % names[sel])
		next_yellow()

func reveal(n: int) -> void:
	units[n].hiding = 0
	report.append("%s shows itself" % names[n])

func toggle_watch() -> void:
	if overwatch[sel]:
		overwatch[sel] = false
		done[sel] = false
		g.log_text = "Opportunity Fire cancelled."
	elif units[sel].withdrawing: g.log_text = "Not while withdrawing."
	elif units[sel].crew: g.log_text = "A crew on foot has no weapons."
	elif not units[sel].big_gun().is_empty(): g.log_text = "Artillery cannot use Opportunity Fire."
	elif not still_to_move(1):
		g.log_text = "Red has nothing left to move."
	elif g.velocity != 0 or g.acted or g.moved > 0 or g.dug or g.rose != 0 or aboard(sel) or g.submerged():
		g.log_text = "Not after moving or digging."
	else:
		overwatch[sel] = true
		done[sel] = true
		report.append("%s declares Opportunity Fire" % names[sel])
		next_yellow()

func after_step() -> void:
	select(mover)
	if units[mover].destroyed or g.immobile:
		unveil(mover)
		done[mover] = true
		next_yellow()
	elif g.adrift(): # lost its driver on the way
		done[mover] = true
		red_queue = [mover]
		next_red()

# Painting, then fire: declarations alternate and the initiative winner declares last.
func start_declare(step: String) -> void:
	phase = step
	orders = []
	if phase == "over": return
	if phase == "paint": lookouts = spotting(1).values()
	queue = []
	var lists := [alive(1 - first_side), alive(first_side)]
	var turn := 0
	while not (lists[0].is_empty() and lists[1].is_empty()):
		if not lists[turn].is_empty(): queue.push_front(lists[turn].pop_back())
		turn = 1 - turn
	# Concealed squads choose last, so they can hold their fire until everyone else has committed.
	var hidden := queue.filter(func(n): return units[n].hiding == 2)
	queue = queue.filter(func(n): return units[n].hiding != 2) + hidden
	advance()

func advance() -> void:
	while not queue.is_empty():
		for o in orders: unveil(o[0]) # declaring gives a hidden unit away
		var n: int = queue[0]
		if units[n].crew:
			queue.pop_front()
			continue
		var foes := targets(n)
		if phase == "fire" and units[n].gun_ready() and not tanks[n].submerged(): # aims at hexes, so it needs no target
			if n >= yours:
				queue.pop_front()
				red_gun(n)
				continue
			select(n)
			if not foes.is_empty():
				var near := foes.filter(func(t): return cannot_lob(n, tanks[t].pos, "HAFE-I") == "")
				target = pick(n, near if not near.is_empty() else foes)
				if not near.is_empty(): bombard = tanks[target].pos
				view = target
			return
		if units[n].hiding > 0:
			if units[n].hiding == 1 or phase == "paint" or seen(1 if n < yours else 0).is_empty():
				queue.pop_front()
				continue
			var reach := foes.filter(func(t): return squad_can(n, [t]))
			if n < yours: # your call: show itself and fire, or stay hidden
				select(n)
				target = pick(n, reach if not reach.is_empty() else seen(1))
				units[n].volley = 4
				units[n].mode = units[n].best_mode(units[n].solve(tanks[n], tanks[target], units[target]))
				view = target
				return
			queue.pop_front()
			var prey := pick(n, reach) if not reach.is_empty() else -1
			if prey >= 0 and units[n].expected(units[n].solve(tanks[n], tanks[prey], units[prey])) >= 5:
				reveal(n)
				orders.append([n, prey, load_for(n, prey)])
			elif quiet[n] > 6 and not in_zone(n): reveal(n) # nobody is coming; go and find them
			continue
		var idle: bool = units[n].squad and (units[n].busy or not squad_can(n, foes) or (phase == "paint" and n >= yours and units[n].expected(units[n].solve(tanks[n], tanks[pick(n, foes)], units[pick(n, foes)])) > 0))
		var skip: bool = foes.is_empty() or (phase == "paint" and n in lookouts) or idle or (phase == "paint" and not units[n].can_paint()) or (phase == "fire" and of_used[n])
		if n < yours and not skip:
			select(n)
			target = pick(n, foes)
			if units[n].squad: # start on something it can reach
				var able := foes.filter(func(t): return squad_can(n, [t]))
				target = pick(n, able)
				units[n].volley = 4
				units[n].mode = units[n].best_mode(units[n].solve(tanks[n], tanks[target], units[target]))
			view = target
			return
		queue.pop_front()
		if skip or (units[n].veiled and phase == "paint"): continue
		var t := pick(n, foes.filter(func(f): return squad_can(n, [f])) if units[n].squad else foes)
		if units[n].veiled and not worth_showing(n, t): continue # lets them come closer
		var other := second_target(n, t, foes) if phase == "fire" else -1
		if other >= 0: orders.append_array([[n, t, load_for(n, t), Vector2i.ZERO, "guns"], [n, other, load_for(n, other), Vector2i.ZERO, "missiles"]])
		else: orders.append([n, t, load_for(n, t)])
	for o in orders: unveil(o[0])
	if phase == "paint": resolve_paint()
	else: resolve()

# Red sends its missiles elsewhere when they are no use against what its guns are shooting at.
func second_target(n: int, t: int, foes: Array) -> int:
	var u = units[n]
	if u.squad or u.missiles_left() == 0 or u.expected(u.solve(tanks[n], tanks[t], units[t]), "missiles") > 0: return -1
	var best := -1
	var top := 3.0
	for f in foes:
		if f == t: continue
		var worth: float = u.expected(u.solve(tanks[n], tanks[f], units[f]), "missiles")
		if worth > top:
			top = worth
			best = f
	return best

# M: the missiles go at what you are aiming at now, and the guns are free to pick something else.
func aim_missiles() -> void:
	var house := bombard != Vector2i.ZERO
	if units[sel].squad: g.log_text = "A squad fires at one target."
	elif house and split_hex == bombard or not house and split == target:
		split = -1
		split_hex = Vector2i.ZERO
		g.log_text = "Everything fires at one target."
	elif not units[sel].missiles_bear(units[sel].solve_house(g, bombard) if house else units[sel].solve(g, tanks[target], units[target])): g.log_text = "No missile can reach that."
	else:
		split = -1 if house else target
		split_hex = bombard
		g.log_text = "Missiles: %s. Now aim the guns." % ("building" if house else names[target])

# Are the missiles really going somewhere else than the guns?
func divided() -> bool:
	return split_hex != bombard if split_hex != Vector2i.ZERO else split >= 0 and (split != target or bombard != Vector2i.ZERO)

func missile_goal() -> String:
	return "building %d,%d" % [split_hex.x, split_hex.y] if split_hex != Vector2i.ZERO else names[split]

func declare(shoot: bool) -> void:
	if shoot and laying():
		if bombard == Vector2i.ZERO:
			g.log_text = "Click a hex to aim at."
			return
		var why := cannot_lob(sel, bombard, gun_round)
		if why != "":
			g.log_text = why
			return
		orders.append([queue.pop_front(), -1, gun_round, bombard, "gun"])
		report.append("%s lays its gun on %d,%d: %s" % [names[sel], bombard.x, bombard.y, gun_round])
		bombard = Vector2i.ZERO
		advance()
		return
	if shoot and phase == "fire" and divided():
		if bombard != Vector2i.ZERO and not can_shell(sel, bombard):
			g.log_text = "No shot at that building."
			return
		var a: int = queue.pop_front()
		var ammo := load_for(a, target)
		orders.append([a, -1 if bombard != Vector2i.ZERO else target, ammo, bombard, "guns"])
		orders.append([a, split, ammo, split_hex, "missiles"])
		report.append("%s: guns %s, missiles %s" % [names[a], names[target] if bombard == Vector2i.ZERO else "building", missile_goal()])
		bombard = Vector2i.ZERO
		advance()
		return
	if shoot and bombard != Vector2i.ZERO:
		var c := bombard
		if not can_shell(sel, c):
			g.log_text = "No shot at that building."
			return
		orders.append([queue.pop_front(), -1, units[sel].mode if units[sel].squad else shell, c])
		report.append("%s declares on the building at %d,%d" % [names[sel], c.x, c.y])
		bombard = Vector2i.ZERO
		advance()
		return
	if units[sel].hiding == 2 and shoot:
		if not squad_can(sel, [target]) or not target in targets(sel):
			g.log_text = "Nothing it can hit there. Space stays hidden, V shows itself."
			return
		reveal(sel)
	var n: int = queue.pop_front()
	if shoot:
		orders.append([n, target, load_for(n, target)])
		report.append("%s %s %s" % [names[n], "aims paint at" if phase == "paint" else "declares on", names[target]])
	advance()

# Painting lasers roll like a laser: range 20, needs line of sight, shields count.
func resolve_paint() -> void:
	for o in orders:
		var a: int = o[0]
		var t: int = o[1]
		var need := paint_odds(a, t)
		units[t].paint_tries.append(a)
		painters.append(a)
		if units[a].squad: units[a].busy = true
		var hit := need > 0 and Combat.check(need)
		if hit: units[t].painted_by[units[a]] = true
		report.append("%s paint on %s: %s" % [names[a], names[t], "PAINTED" if hit else "miss"])
	start_declare("fire")

# Everyone fires, then internal hits take effect together.
func resolve() -> void:
	step = 0
	# AP lasers pick off nearby infantry on their own, whatever the main weapons are doing.
	for n in total:
		var u = units[n]
		if not present(n) or u.squad or u.veiled or of_used[n] or not u.weapons.any(func(w): return w.kind == "ap" and not u.broken(w)): continue
		if orders.any(func(o): return o[0] == n and o[1] >= 0 and exposed(o[1])): continue
		var near := targets(n).filter(func(t): return exposed(t) and u.arms(true).any(func(w): return w.kind == "ap" and u.why_not(w, u.solve(tanks[n], tanks[t], units[t])) == ""))
		if near.is_empty() or not u.crewed(): continue
		near.sort_custom(func(x, y): return Combat.distance(tanks[n].pos, tanks[x].pos) < Combat.distance(tanks[n].pos, tanks[y].pos))
		orders.append([n, near[0], "AP"])
	next_shot()

func next_shot() -> void:
	if step >= orders.size():
		ordnance()
		return
	var a: int = orders[step][0]
	var t: int = orders[step][1]
	var part: String = orders[step][4] if orders[step].size() > 4 else ""
	if part == "gun":
		fire_gun(a, orders[step][2], orders[step][3])
		step += 1
		next_shot()
		return
	if t < 0 or (indoors(t) and not Combat.face_to_face(tanks[a], tanks[t])):
		shell_building(a, orders[step][3] if t < 0 else tanks[t].pos, orders[step][2], part)
		if t >= 0: units[t].attackers.append(a)
		step += 1
		next_shot()
		return
	fire_volley(a, t, orders[step][2], "", func():
		intercept(a, t, func():
			step += 1
			next_shot()), part)

# ---- On-board artillery: a gun vehicle on the map fires any round but smoke at a hex in sight, landing this turn
const GUN_ROUNDS = ["HAFE-I", "HELL", "GLAD", "ADM", "AMA", "Crater"]
var gun_round := "HAFE-I"

# Is the active unit laying an artillery gun?
func laying() -> bool:
	return phase == "fire" and sel < yours and units[sel].gun_ready()

# Why vehicle n's gun cannot put this round on hex c, or "".
func cannot_lob(n: int, c: Vector2i, kind: String) -> String:
	var r := Combat.distance(tanks[n].pos, c)
	if not on_map(c): return "Off the map."
	if tanks[n].submerged(): return "Not from under water."
	if r == 0: return "Not at its own hex."
	if r > 20: return "Out of range (20)."
	if kind == "HELL" and r < 6: return "HELL rounds need 6 hexes or more."
	if not Combat.los(tanks[n], tanks[n].pos, c, tanks[n].lift(), g.buildings[c].standing if g.buildings.has(c) else 0): return "No line of sight."
	if units[n].withdrawing and not seen(1 if n < yours else 0).any(func(t): return tanks[t].pos == c and units[n].may_fire_at(t)): return "It may only fire at units that attacked it."
	return ""

func lay_gun(c: Vector2i) -> void:
	var why := cannot_lob(sel, c, gun_round)
	g.log_text = why
	bombard = c
	for n in seen(1): if tanks[n].pos == c: view = n

# Fires in its place in the volley; what it does is worked out with the rest of the artillery.
func fire_gun(n: int, kind: String, c: Vector2i) -> void:
	var u = units[n]
	u.used[u.weapons.filter(func(w): return w.kind == "arty")[0].key] = true
	quiet[n] = 0
	for t in seen(1 if n < yours else 0): if tanks[t].pos == c: units[t].attackers.append(n)
	missions.append({"side": 0 if n < yours else 1, "kind": kind, "hex": c, "dir": 0, "turn": round_no, "gun": n, "base": u.gun_need()})
	report.append("%s fires a %s round at %d,%d, range %d" % [names[n], kind, c.x, c.y, Combat.distance(tanks[n].pos, c)])

func gun_blast(m: Dictionary, at: Vector2i) -> void:
	if not m.has("gun") or board.tanks[m.gun].dead: return
	var w: Dictionary = units[m.gun].weapons.filter(func(q): return q.kind == "arty")[0]
	board.volley(m.gun, at, [{"key": w.key, "kind": "arty", "name": w.name, "hit": true}])

# What a round would do on this hex right now, going by what this side can see. For Red.
func gun_value(n: int, kind: String, c: Vector2i) -> float:
	var sum := 0.0
	var mine := 0 if n < yours else 1
	for t in seen(0) + seen(1):
		var u = units[t]
		if u.crew or tanks[t].submerged(): continue
		var r := Combat.distance(tanks[t].pos, c)
		if (0 if t < yours else 1) == mine: # its own side, with room for scatter
			if kind in ["HAFE-I", "HELL"] and r <= 2: sum -= 90.0 if r <= 1 else 14.0
			continue
		match kind:
			"HAFE-I": if r <= 1 and tanks[t].level < 2: sum += 45.0 if not u.squad else 25.0 if tanks[t].floor == 0 else 12.0
			"HELL": if r == 0: sum += 45.0 if u.squad else ["Front", "Right", "Left", "Stern", "Front"].reduce(func(s, side): return s + 0.45 * maxi(0, 100 - 10 * u.shielding(side)), 0.0)
			"GLAD": if r == 0 and not u.squad: sum = maxf(sum, 8.0 * maxi(1, glad_need(t, "Stern", units[n].gun_need())))
	return sum * (1.0 if kind == "GLAD" else Combat.chance(units[n].gun_need()) / 100.0)

func red_gun(n: int) -> void:
	var top := 10.0
	var best := []
	var tried := {}
	for t in seen(0 if n >= yours else 1):
		for c in [tanks[t].pos] + around(tanks[t].pos):
			if tried.has(c): continue
			tried[c] = true
			if cannot_lob(n, c, "HAFE-I") != "": continue
			for kind in ["HAFE-I", "HELL", "GLAD"]:
				if kind == "HELL" and Combat.distance(tanks[n].pos, c) < 6: continue
				var worth := gun_value(n, kind, c)
				if worth > top:
					top = worth
					best = [n, -1, kind, c, "gun"]
	if best.is_empty(): return
	if units[n].veiled and top < 25: return
	orders.append(best)

func shell_building(a: int, c: Vector2i, ammo: String, part := "") -> void:
	var u = units[a]
	u.fired = false
	var log: Array = u.fire_house(tanks[a], c, ammo, part)
	if u.shots.is_empty():
		report.append("%s > building %d,%d: %s" % [names[a], c.x, c.y, log[0]])
		return
	quiet[a] = 0
	board.volley(a, c, u.shots)
	report.append("%s%s > building %d,%d: range %d" % [names[a], "" if part == "" else " " + part, c.x, c.y, Combat.distance(tanks[a].pos, c)])
	detail(u.results)
	hurt_inside(u.hurt, c)

func hurt_inside(list: Array, c: Vector2i) -> void:
	for h in list: # each of the last five boxes on a floor can cost the people there
		var there := range(total).filter(func(n): return indoors(n) and present(n) and tanks[n].pos == c and tanks[n].floor == h[0] + 1)
		if there.is_empty(): continue
		var who: int = there.pick_random()
		detail(["%s inside: %s" % [names[who], Combat.casualties(units[who].take_loss(h[1], 0))]])

# Floors come down at the end of the turn, with everyone on them.
func collapse() -> void:
	for c in g.buildings.keys():
		var house = g.buildings[c]
		if not house.damaged() or not house.settle(): continue
		for n in total:
			if not indoors(n) or not present(n) or tanks[n].pos != c or tanks[n].floor <= house.standing: continue
			units[n].men = 0
			units[n].destroyed = true
			report.append("%s dies in the collapse" % names[n])
		if house.turret != null:
			tanks[units.find(house.turret)].floor = house.standing + 1
			if not house.turret.destroyed:
				house.turret.destroyed = true
				report.append("%s: the turret comes down" % names[units.find(house.turret)])
			if house.standing == 0 and house.gen: report.append("The installation's shields fail")
		if house.standing == 0:
			g.buildings.erase(c)
			g.hex_at(c).terrain = "Rubble"
			clear_craters(c)
			report.append("Building at %d,%d falls: rubble" % [c.x, c.y])
		else: report.append("Building at %d,%d: %d floor%s left" % [c.x, c.y, house.standing, "" if house.standing == 1 else "s"])

# An enemy squad alone on the bottom floor that spends a turn doing nothing else wrecks the launchers, and the next the shields.
func capture() -> void:
	for c in g.buildings:
		var house = g.buildings[c]
		if house.fort_type == 0 or not house.gen: continue
		var there := range(total).filter(func(n): return indoors(n) and present(n) and not units[n].crew and tanks[n].pos == c and tanks[n].floor == 1)
		if there.any(func(n): return (n >= yours) == (house.side == 1)): continue
		var idle := there.filter(rested)
		if idle.is_empty(): continue
		if house.launchers > 0:
			house.launchers = 0
			report.append("%s wrecks the installation's missile launchers" % names[idle[0]])
		else:
			house.gen = false
			report.append("%s shuts down the installation's shields" % names[idle[0]])
			for side in house.turret.shield: house.turret.shield[side] = 0

func later_attackers(t: int) -> int:
	if phase == "move" or phase == "oppfire": return 0
	return orders.slice(step + 1).filter(func(o): return o[1] == t and not (o.size() > 4 and o[4] == "guns")).size()

func set_vulcan(t: int, count: int) -> void:
	units[t].rolls = count
	units[t].need = units[t].vulcan[count]
	if count > 0: detail(["%s's Vulcan engages %d, needs %d each" % [names[t], count, units[t].need]])

func intercept(a: int, t: int, done_with: Callable) -> void:
	var u = units[t]
	var landed: Array = []
	for missile in units[a].incoming:
		if u.rolls > 0 and u.can_vulcan():
			u.rolls -= 1
			var die := randi_range(1, 10)
			var down: bool = die == 1 or (die != 10 and die <= u.need)
			detail(["%s: Vulcan %s, rolled %d, needed %d" % [missile.name, "shoots it down" if down else "misses it", die, u.need]])
			if down: continue
		landed.append(missile)
	var wrap_up := func():
		if units[a].shifted > 0: report.append("%s: %d hit(s) shifted by %s" % [names[a], units[a].shifted, names[a] if units[a].troops == "Elite" else names[t]])
		done_with.call()
	if not landed.is_empty() and asks(a, t):
		place_hits(a, t, landed, wrap_up)
		return
	for hit in landed: place_auto(a, t, hit)
	wrap_up.call()

# ---- Hits by Elite troops, or by Green ones against you, may be moved one column. You choose where yours go.
func asks(a: int, t: int) -> bool:
	if not ask_shifts or units[t].squad or units[t].fort != null: return false
	return (units[a].troops == "Elite" and a < yours) or (units[a].troops == "Green" and t < yours)

func place_auto(a: int, t: int, hit: Dictionary) -> void:
	var u = units[t]
	var col: int = u.shift(hit.side, hit.col, hit.shape, units[a])
	u.account()
	u.mark(hit.side, col, hit.shape, u.top_row(hit.side, col))
	detail(["%s hits%s: %s" % [hit.name, "" if u.fort == null else " the " + hit.side.to_lower(), u.account()]])

func place_hits(a: int, t: int, list: Array, then: Callable) -> void:
	placing = {"a": a, "t": t, "list": list, "then": then, "back": phase}
	phase = "shift"
	open.armor = true
	view = t
	suggest()

# Start on the column the game would pick.
func suggest() -> void:
	var hit: Dictionary = placing.list[0]
	var by = units[placing.a]
	var count: int = by.shifted
	placing["col"] = units[placing.t].shift(hit.side, hit.col, hit.shape, by)
	by.shifted = count

func place_key(code: int) -> void:
	var hit: Dictionary = placing.list[0]
	var u = units[placing.t]
	match code:
		KEY_LEFT: placing.col = clampi(placing.col - 1, maxi(0, hit.col - 1), mini(9, hit.col + 1))
		KEY_RIGHT: placing.col = clampi(placing.col + 1, maxi(0, hit.col - 1), mini(9, hit.col + 1))
		KEY_SPACE, KEY_ENTER, KEY_F, KEY_A:
			placing.list = placing.list.slice(1)
			if placing.col != hit.col: units[placing.a].shifted += 1
			u.account()
			u.mark(hit.side, placing.col, hit.shape, u.top_row(hit.side, placing.col))
			detail(["%s hits: %s" % [hit.name, u.account()]])
			if code == KEY_A: # the game does the rest, until you change it in the Esc menu
				ask_shifts = false
				for other in placing.list: place_auto(placing.a, placing.t, other)
				placing.list = []
			if not placing.list.is_empty():
				suggest()
				return
			var next: Callable = placing.then
			phase = placing.back
			placing = {}
			next.call()

# ---- Your broken units: you steer, but they must run for home.
# Grav vehicles open up to full thrust, to 20 at most. Backspace takes that back if it is too fast to be safe.
func bolt(n: int) -> void:
	if bolted.has(n): return
	bolted[n] = [tanks[n].pos, tanks[n].facing]
	var t = tanks[n]
	if t.walks() or t.adrift(): return
	if t.under: t.dive()
	var was := snapshot()
	if t.thrust == 0 and t.velocity == 0: t.accelerate() # only lifts off
	while t.thrust > 0 and t.velocity < 20: t.accelerate()
	if snapshot() != was: histories[n].append(was)

# Can the move still be handed over? Not once dice or enemy fire have fixed part of it.
func can_hand_over() -> bool:
	return g.moved == 0 if histories[sel].is_empty() else histories[sel][0].moved == 0

func autopilot() -> void:
	if not can_hand_over():
		g.log_text = "Too late: finish this move yourself."
		return
	while not histories[sel].is_empty(): undo()
	done[sel] = true
	red_queue = [sel]
	next_red()

# Why a withdrawing unit may not stop here, or "".
func must_go_on(code: int) -> String:
	if g.immobile or g.halted or g.driver_out or not can_hand_over(): return ""
	var from: Vector2i = bolted[sel][0]
	if g.walks():
		if g.floor < g.from_floor: return ""
		var way := AI.way_out(g)
		if not way.has(from) or way.get(g.pos, 9999) < way[from]: return ""
	else:
		if not g.can_finish() or (g.velocity == 0 and g.thrust == 0): return ""
		if code == KEY_G: return "Cannot ground while withdrawing."
		if g.vp > 0: return "%d VP left: keep going." % g.vp
		if (g.pos.x - from.x) * g.exit_dx > 0 or AI.off_course(g, g.facing) < AI.off_course(g, bolted[sel][1]): return ""
	return "Head for your edge, or A: it drives."

func choose_vulcan(count: int) -> void:
	phase = "move" if step >= orders.size() else "fire"
	set_vulcan(mover_shot[1], count)
	after_vulcan.call()

# Could this tank ever hit an enemy again? Unconscious crew may still wake, so only permanent damage counts.
func could_hurt(a: int) -> bool:
	var u = units[a]
	if not present(a) or u.withdrawing or (u.dead("Gunner") and u.dead("Commander")): return false
	if sunk(units[a].riding if aboard(a) else a): return false # nor can a squad trapped inside one
	for t in fighters(1 if a < yours else 0):
		if sunk(t): continue
		if not u.big_gun().is_empty() and (can_ever_move(a) or can_ever_move(t) or cannot_lob(a, tanks[t].pos, "HAFE-I") == ""): return true
		var armed: Array = u.arms(exposed(t)).filter(func(w): return not u.broken(w) and w.ammo != 0)
		if armed.is_empty(): continue
		if can_ever_move(a) or can_ever_move(t): return true
		# Both are stuck for good, so today's positions decide it. Indirect fire needs a painter
		# with a clear view, and that tank would count as able to shoot here itself.
		var sol: Dictionary = u.solve(tanks[a], tanks[t], units[t])
		if units[a].ground and not tanks[a].immobile and not units[a].lost("Helm") and not units[a].dead("Driver"): sol.forward = true # it can still turn
		if sol.direct and armed.any(func(w): return u.why_not(w, sol) == ""): return true
	return false

# Stuck on a lake bed for good.
func sunk(n: int) -> bool:
	return tanks[n].submerged() and not can_ever_move(n)

func can_ever_move(n: int) -> bool:
	if units[n].ground and (tanks[n].immobile or tanks[n].halted or units[n].lost("Helm") or units[n].dead("Driver")): return false
	if units[n].squad or units[n].ground: return not units[n].withdrawing or AI.way_out(tanks[n]).has(tanks[n].pos)
	if tanks[n].immobile or ((tanks[n].hull_down or tanks[n].submerged()) and tanks[n].max_thrust < 2): return false
	return tanks[n].velocity != 0 or not (units[n].lost("Helm") or units[n].dead("Driver"))

func finish() -> void:
	watchers = []
	red_queue = []
	expose_hurt()
	for n in total:
		apply(n)
		check_riders(n)
	settle()
	collapse()
	expose_hurt()
	for n in lairs: if units[n].destroyed: unveil(n)
	capture()
	for n in total:
		units[n].remove_widowed()
		units[n].recover(tanks[n])
	tanks[0].smoke.clear() # last turn's smoke is gone before new smoke goes down
	smoke_rounds()
	if fighters(0).is_empty() or fighters(1).is_empty():
		phase = "over"
		report.append("Draw." if fighters(0).is_empty() and fighters(1).is_empty() else ("Red wins. " + losses(0) if fighters(0).is_empty() else "You win! " + losses(1)))
	elif (fighters(0) + fighters(1)).all(func(n): return units[n].broke_on > 0):
		phase = "over"
		report.append("Draw: both sides are withdrawing.")
	elif not range(total).any(could_hurt) and not (fighters(0) + fighters(1)).any(func(n): return units[n].withdrawing and can_ever_move(n)):
		phase = "over"
		# Stranded vehicles whose morale broke do not hold the field against ones still willing to fight.
		var steady := [0, 1].map(func(side): return fighters(side).any(func(n): return units[n].broke_on == 0 and not sunk(n)))
		if steady[0] == steady[1]: report.append("Draw: no tank can reach a shot any more.")
		else: report.append("You win: Red cannot fight on." if steady[0] else "Red wins: you cannot fight on.")
	else:
		phase = "results"
		smoke_mode = "grenades"
		var able := alive(0).filter(func(n): return units[n].can_throw())
		if not able.is_empty() and not sel in able:
			var seen := view
			select(able[0])
			view = seen # keep showing the armor you were watching
	judge()

# ---- Mines and offboard artillery

# What an engineering vehicle cut on its last step.
func tell_cutting(n: int) -> void:
	for w in tanks[n].laid:
		if is_same(w[0], g.trails): report.append("%s cuts a path through the woods at %d,%d" % [names[n], w[1].x, w[1].y])

# Just into a new hex: straying off a swept lane, finding hidden mines, sweeping them, or setting one off.
func cross_mines(n: int) -> void:
	var t = tanks[n]
	if t.strayed:
		t.strayed = false
		report.append("%s leaves the cleared path" % names[n])
		hit_mine(n)
	if t.submerged() or not t.trapped(t.pos, t.gate): return
	if t.buried.get(t.pos, -1) == 1 - t.side:
		unearth(t.pos)
		report.append("%s runs into a hidden minefield at %d,%d" % [names[n], t.pos.x, t.pos.y])
	if not t.sweeps():
		hit_mine(n)
		return
	if n < yours: histories[n].clear() # a die is rolled
	var die := randi_range(1, 10)
	report.append("%s sweeps for mines: rolled %d, needed 9%s" % [names[n], die, "" if die == 10 else ", path cleared"])
	t.clearing = die < 10
	if die == 10: hit_mine(n)

func unearth(c: Vector2i) -> void:
	if not g.mines.has(c): g.mines[c] = {}
	g.mines[c][g.buried[c]] = true
	g.buried.erase(c)

# Everything in the hex is set off or melted.
func clear_mines(c: Vector2i) -> void:
	if g.buried.has(c): report.append("Hidden mines go off at %d,%d" % [c.x, c.y])
	g.mines.erase(c)
	g.buried.erase(c)
	g.lanes.erase(c)

# Mines go for the bottom of a vehicle: 12 less its bottom shield, and TVLG damage. Squads use the casualty table.
func hit_mine(n: int) -> void:
	var u = units[n]
	board.mine_blast(n)
	if n < yours: histories[n].clear() # no undoing that
	if u.squad: report.append("%s walks into mines: %d down" % [names[n], u.take_loss("Minefield", Combat.cover_of(tanks[n]))])
	else:
		var hit: bool = Combat.check(12 - u.shielding("Bottom"))
		if not hit:
			report.append("%s sets off a mine: no harm done" % names[n])
			return
		var col := randi_range(0, 9)
		u.account()
		u.mark("Bottom", col, Combat.MISSILE.tvlg, u.top_row("Bottom", col))
		report.append("%s sets off a mine: bottom, %s" % [names[n], u.account()])
		shake_off(n)
	apply(n)
	check_riders(n)
	check_morale()

func due(side: int, turn: int) -> Array:
	return missions.filter(func(m): return m.side == side and m.turn == turn)

func calls_left(side: int) -> int:
	return battery[side] - due(side, round_no + 1).filter(func(m): return ROUNDS.has(m.kind)).size() if in_command(side) else 0

# ---- Naval fire support: a ship's laser bays, and missiles where the battle allows them
func officer_up(side: int) -> bool:
	var n: int = officer[side]
	return n >= 0 and present(n) and units[n].can_command() and not units[n].lost("Infantry") and not units[n].withdrawing

func overhead(side: int) -> bool:
	return not fleets[side].is_empty() and round_no >= fleets[side].from and round_no <= fleets[side].until and (officer_up(side) or in_command(side))

# Turns until a naval shot called now comes down. The officer is quicker than the Centurion, and lasers than missiles.
func fall_time(side: int, kind: String) -> int:
	return (1 if officer_up(side) else 2) + (1 if kind == "Missiles" else 0)

# How many more of these can be called this turn.
func left_of(side: int, kind: String) -> int:
	if ROUNDS.has(kind): return calls_left(side)
	if kind == "Thor": return 1 if round_no >= satellites[side].from and round_no <= satellites[side].until and in_command(side) and not missions.any(func(m): return m.side == side and m.kind == "Thor" and m.called == round_no) else 0
	if not overhead(side): return 0
	if kind == "Missiles": return fleets[side].salvos
	var power := int(kind.get_slice(" ", 1))
	return fleets[side].bays.count(power) - missions.filter(func(m): return m.side == side and m.kind == kind and m.get("called", 0) == round_no).size()

# Everything a side could still call, for the A key.
func arsenal(side: int) -> Array:
	var list: Array = ROUNDS.keys() if battery[side] > 0 and in_command(side) else []
	if overhead(side):
		for power in fleets[side].bays: if not "Laser %d" % power in list: list.append("Laser %d" % power)
		if fleets[side].salvos > 0: list.append("Missiles")
	if round_no >= satellites[side].from and round_no <= satellites[side].until and in_command(side): list.append("Thor")
	return list

func call_naval(side: int, kind: String, c: Vector2i) -> void:
	var up := officer_up(side)
	missions.append({"side": side, "kind": kind, "hex": c, "dir": 0, "turn": round_no + fall_time(side, kind), "called": round_no, "need": 9 if up else 6, "by": "the naval officer" if up else "the Centurion"})
	if kind == "Missiles": fleets[side].salvos -= 1

func call_round(side: int, kind: String, c: Vector2i, dir := 0) -> void:
	if left_of(side, kind) <= 0: return
	if ROUNDS.has(kind): call_in(side, kind, c, dir)
	elif kind == "Thor": # nobody picks its targets until it arrives
		missions.append({"side": side, "kind": "Thor", "hex": Vector2i(-99, -99), "dir": 0, "turn": round_no + 3, "called": round_no, "need": 6})
		if side == 0: report.append("You call a Thor mission: javelins in 3 turns")
	else: call_naval(side, kind, c)

# ---- Thor satellites: three javelins, aimed as they arrive, that seek out vehicles and buildings
func thor_due(side: int) -> bool:
	return missions.any(func(m): return m.side == side and m.kind == "Thor" and m.turn == round_no)

# Vehicles a side's javelins could go for. No line of sight is needed.
func thor_marks(side: int) -> Array:
	return (range(yours, total) if side == 0 else range(yours)).filter(func(n): return not units[n].squad and not units[n].veiled and present(n) and not tanks[n].submerged())

# The most valuable vehicles, one javelin each while there are enough to go round.
func aim_javelins(side: int, taken: Array) -> Array:
	var list := taken.duplicate()
	var foes := thor_marks(side)
	if foes.is_empty(): return list
	var worth := func(n: int) -> float:
		return units[n].spec.points + (6.0 if is_leader(n) else 0.0) - 0.05 * units[n].armor.Stern + 0.1 * units[n].hits.get("Stern", {}).size() - (8.0 if units[n].withdrawing else 0.0) - 30.0 * list.count(n)
	while list.size() < 3:
		list.append(foes.reduce(func(a, b): return b if worth.call(b) > worth.call(a) else a))
	return list

# After weapons fire: your javelins wait for targets, then everything comes down.
func ordnance() -> void:
	if thor_due(0):
		javelins = []
		for n in total: # nobody aims at what this turn's shooting has already finished
			apply(n)
			check_riders(n)
		if not thor_marks(0).is_empty() or not g.buildings.is_empty():
			confirm = -1
			phase = "thor"
			return
	barrage()
	finish()

func thor_click(at: Vector2) -> void:
	confirm = -1
	if javelins.size() >= 3:
		g.log_text = "All three aimed. Space to drop."
		return
	var here: Array = board.tanks_at(at).filter(func(n): return n in thor_marks(0))
	var c := hex_under(at)
	if not here.is_empty():
		here.sort_custom(func(a, b): return javelins.count(a) < javelins.count(b)) # a stack is worked through in turn
		javelins.append(here[0])
		view = here[0]
	elif g.buildings.has(c): javelins.append(c)
	else: g.log_text = "Click a Red vehicle or a building."

func thor_key(code: int) -> void:
	if code == KEY_A: javelins = aim_javelins(0, javelins)
	elif code == KEY_BACKSPACE and not javelins.is_empty(): javelins.pop_back()
	elif code == KEY_TAB: view = next_view()
	elif code in [KEY_SPACE, KEY_ENTER, KEY_F]:
		if javelins.size() < 3 and confirm != KEY_SPACE:
			confirm = KEY_SPACE
			g.log_text = "%d not aimed. Space: drop anyway." % (3 - javelins.size())
			return
		confirm = -1
		g.log_text = ""
		phase = "fire"
		barrage()
		finish()

func drop_javelins(side: int, marks: Array) -> void:
	report.append("%s Thor javelins arrive" % ("Your" if side == 0 else "Red's"))
	for mark in marks: javelin(mark)

# Straight down on a 6 or less, into the turret or the stern. One that misses only harms a building where it lands.
const JAVELIN = [3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3]
func javelin(mark) -> void:
	var house: bool = mark is Vector2i
	var c: Vector2i = mark if house else tanks[mark].pos
	var what: String = "building %d,%d" % [c.x, c.y] if house else names[mark]
	var die := randi_range(1, 10)
	if die > 6:
		var at := scatter(c)
		if on_map(at): board.strike("Thor", at, [])
		var struck: bool = on_map(at) and g.buildings.has(at)
		detail(["Javelin misses %s: rolled %d, needed 6, lands %s" % [what, die, "on the building at %d,%d" % [at.x, at.y] if struck else "at %d,%d" % [at.x, at.y] if on_map(at) else "off the map"]])
		if struck: javelin_house(at)
		return
	board.strike("Thor", c, [])
	if house:
		detail(["Javelin hits %s" % what])
		if g.buildings.has(c): javelin_house(c)
		return
	var u = units[mark]
	var side: String = u.strike_point() if u.fort != null else "Turret" if randi_range(1, 10) <= 3 else "Stern" # GLAD Hit Location Table
	var col := randi_range(0, 9)
	u.account()
	u.mark(side, col, JAVELIN, u.top_row(side, col))
	shake_off(mark)
	detail(["Javelin hits %s's %s: %s" % [what, side.to_lower(), u.account()]])

func javelin_house(c: Vector2i) -> void:
	var house = g.buildings[c]
	var level := randi_range(1, 10)
	var before: int = house.lost.size()
	house.strike(JAVELIN, level)
	detail(["Floor %d takes the worst of it: %d armor" % [mini(level, house.standing), house.lost.size() - before]])

# A laser bay strike: the hex and all six around it alike. Shields help; there is no gravitic shock.
func lance(at: Vector2i, power: int) -> void:
	for c in [at] + around(at):
		scorch(c, power, "is caught in the beam")

# A missile barrage: nothing survives near the middle, then a HELL round's effect, then its shock.
func salvo(at: Vector2i, radii: Array) -> void:
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			var c := Vector2i(x, y)
			var r := Combat.distance(at, c)
			if r > radii[2]: continue
			if r > radii[1]:
				rattle(c)
				continue
			if r <= radii[0]:
				for n in vehicles_at(c):
					if units[n].fort != null: units[n].destroyed = true
					else: units[n].inner["hull"][Vector2i(0, 10)] = true # Vehicle Destroyed
					report.append("  %s is annihilated" % names[n])
			else:
				for n in vehicles_at(c): drop(n)
			scorch(c, 0 if r <= radii[0] else 100, "is caught in the blast", r <= radii[0])

func call_in(side: int, kind: String, c: Vector2i, dir := 0) -> void:
	missions.append({"side": side, "kind": kind, "hex": c, "dir": dir, "turn": round_no + 1})

# Who spots for the rounds landing this turn: target hex -> unit. One hex each, and nobody who painted.
func spotting(side: int) -> Dictionary:
	var out := {}
	for m in due(side, round_no):
		if m.kind == "GLAD" or m.has("need") or m.has("gun") or out.has(m.hex): continue # ships need no spotter
		for n in alive(side):
			if units[n].veiled or n in out.values() or n in painters or not units[n].can_command() or units[n].withdrawing or units[n].hiding > 0 or tanks[n].submerged(): continue
			if Combat.los(tanks[n], tanks[n].pos, m.hex, tanks[n].lift()):
				out[m.hex] = n
				break
	return out

func scatter(c: Vector2i) -> Vector2i:
	var far := 1
	var way := randi_range(1, 10)
	while way > 6:
		far += 1
		way = randi_range(1, 10)
	for i in far: c = Rules.neighbor(c, way - 1)
	return c

# Where a round comes down: 9 or less with a spotter, 6 without, or it scatters. ZERO is off the map.
func fall_of_shot(m: Dictionary, spotters: Dictionary) -> Vector2i:
	var who := "Your" if m.side == 0 else "Red's"
	var what: String = "missile barrage" if m.kind == "Missiles" else m.kind
	var need: int = m.get("need", m.get("base", 9 if spotters.has(m.hex) else 6))
	var eyes: String = ", from " + names[m.gun] if m.has("gun") else ", called by " + m.by if m.has("by") else ", spotted by " + names[spotters[m.hex]] if need == 9 else ", unspotted"
	if Combat.check(need):
		report.append("%s %s lands on %d,%d%s" % [who, what, m.hex.x, m.hex.y, eyes])
		return m.hex
	var at := scatter(m.hex)
	report.append("%s %s scatters %s%s" % [who, what, "to %d,%d" % [at.x, at.y] if on_map(at) else "off the map", eyes])
	return at if on_map(at) else Vector2i.ZERO

func around(c: Vector2i) -> Array:
	return range(6).map(func(d): return Rules.neighbor(c, d)).filter(on_map)

# After weapons fire: everything but smoke comes down.
func barrage() -> void:
	var landing := missions.filter(func(m): return m.turn == round_no and m.kind != "Smoke")
	if landing.is_empty(): return
	for n in total: # hits from this turn's shooting take effect first
		apply(n)
		check_riders(n)
	var spotters := [spotting(0), spotting(1)]
	for m in landing:
		if m.kind == "Thor":
			var marks := javelins if m.side == 0 else aim_javelins(1, [])
			if marks.is_empty(): report.append("%s Thor javelins find no target" % ("Your" if m.side == 0 else "Red's"))
			else: drop_javelins(m.side, marks)
			continue
		if m.kind == "GLAD":
			glad(m)
			continue
		var at := fall_of_shot(m, spotters[m.side])
		if at == Vector2i.ZERO: continue
		if m.has("need"):
			board.strike(m.kind.get_slice(" ", 0), at, [at] + around(at), 1 if m.kind != "Missiles" else fleets[m.side].radii[0])
			if m.kind == "Missiles": salvo(at, fleets[m.side].radii)
			else: lance(at, int(m.kind.get_slice(" ", 1)))
			continue
		gun_blast(m, at)
		board.strike(m.kind, at, [at] + around(at), 1, m.has("gun"))
		match m.kind:
			"HAFE-I": for c in [at] + around(at): blast(c)
			"HELL": hell(at)
			"ADM":
				if not g.mines.has(at): g.mines[at] = {}
				g.mines[at][m.side] = true
				g.lanes.erase(at) # fresh mines close any cleared path
			"AMA": clear_mines(at)
			"Crater": if g.hex_at(at).terrain != "Lake": g.craters[at] = g.craters.get(at, 0) + 1
	goal_paths = {} # the ground may have changed

func smoke_rounds() -> void:
	var spotters := [spotting(0), spotting(1)]
	for m in missions.filter(func(o): return o.turn == round_no and o.kind == "Smoke"):
		var at := fall_of_shot(m, spotters[m.side])
		if at == Vector2i.ZERO: continue
		board.strike("Smoke", at, [at])
		for c in smoke_line(at, m.dir): g.smoke[c] = true
	missions = missions.filter(func(m): return m.turn > round_no)

func smoke_line(c: Vector2i, dir: int) -> Array:
	return [c, Rules.neighbor(c, dir), Rules.neighbor(c, (dir + 3) % 6)].filter(on_map)

# Woods and buildings that are flattened take their empty craters with them.
func flatten(c: Vector2i, into: String) -> void:
	g.hex_at(c).terrain = "Rubble" if into == "rubble" else "Clear"
	g.scarred[c] = into
	g.trails.erase(c)
	clear_craters(c)

# A vehicle and a squad can share a crater, so the larger number is how many are in use.
func clear_craters(c: Vector2i) -> void:
	if not g.craters.has(c): return
	var used: int = [true, false].map(func(foot): return tanks.filter(func(t): return t.hull_down and t.pos == c and t.foot == foot).size()).max()
	g.craters[c] = mini(g.craters[c], used)
	if g.craters[c] == 0: g.craters.erase(c)

func vehicles_at(c: Vector2i) -> Array:
	return range(total).filter(func(n): return not units[n].squad and present(n) and tanks[n].pos == c)

func feet_at(c: Vector2i) -> Array:
	return range(total).filter(func(n): return units[n].squad and present(n) and not aboard(n) and tanks[n].pos == c)

# HAFE-I in one hex: ten points on every facing but the bottom, ten on every floor, and casualties.
func blast(c: Vector2i) -> void:
	for n in vehicles_at(c):
		if tanks[n].level == 2: continue # too high to feel it
		units[n].account()
		for side in Combat.SIDES:
			if side != "Bottom": units[n].pound(side, 10)
		detail(["%s: %s" % [names[n], units[n].account()]])
		shake_off(n)
	for n in feet_at(c):
		if tanks[n].floor == 0: detail(["%s: %s" % [names[n], Combat.casualties(units[n].take_loss("HAFE-I", Combat.cover_of(tanks[n])))]])
	if g.buildings.has(c):
		for row in g.buildings[c].batter(10):
			for n in feet_at(c):
				if tanks[n].floor == row + 1: units[n].take_loss("HAFE-I", 0)
	if g.hex_at(c).terrain.ends_with("Woods"): flatten(c, "rubble")

# A HELL round: 100 points less the shield rating on every facing but the bottom, everything else in the hex gone.
func hell(c: Vector2i) -> void:
	for n in vehicles_at(c):
		units[n].account()
		drop(n)
	scorch(c, 100, "is caught in the fireball")
	for h in around(c): rattle(h)

# So much damage less the shields on every facing but the bottom, and nothing else in the hex survives.
# Buildings under an installation's shield only take what is over 100. "total" is the heart of a missile barrage.
func scorch(c: Vector2i, power: int, fate: String, total_loss := false) -> void:
	var safe: bool = g.buildings.has(c) and g.screened(c) and not total_loss
	for n in vehicles_at(c):
		for side in Combat.SIDES:
			if side != "Bottom": units[n].pound(side, maxi(0, power - 10 * units[n].shielding("Front" if side == "Turret" else side)))
		if power > 0: detail(["%s: %s" % [names[n], units[n].account()]])
		shake_off(n)
	var through: Array = g.buildings[c].burn(maxi(0, power - 10 * Combat.FORT_SHIELD)) if safe else []
	for n in feet_at(c):
		if safe and tanks[n].floor > 0 and not (tanks[n].floor - 1) in through: continue
		units[n].pending += 8
		report.append("%s %s" % [names[n], fate])
	clear_mines(c)
	if safe:
		clear_craters(c)
		return
	if g.buildings.has(c) and g.buildings[c].turret != null: g.buildings[c].turret.destroyed = true
	g.buildings.erase(c)
	if g.hex_at(c).terrain != "Lake": flatten(c, "glass")

# The gravitic shock next to a HELL round: 5 or less stays in the air, and trees go down.
func rattle(h: Vector2i) -> void:
	for n in vehicles_at(h):
		if tanks[n].walks() or tanks[n].grounded or Combat.check(5): continue
		report.append("%s is knocked to the ground" % names[n])
		drop(n)
	if g.hex_at(h).terrain.ends_with("Woods"): flatten(h, "rubble")

# Knocked out of the air at its present velocity.
func drop(n: int) -> void:
	var t = tanks[n]
	if t.walks() or t.grounded: return
	t.level = 0 # the book counts only its velocity here
	units[n].pound("Bottom", t.grounding_damage())
	t.velocity = 0
	t.grounded = true
	t.under = false

# A GLAD finds its own way to a vehicle painted in or next to the hex, or failing that to any enemy in it.
func glad(m: Dictionary) -> void:
	var who := "Your" if m.side == 0 else "Red's"
	var foes := range(yours, total) if m.side == 0 else range(yours)
	var here := foes.filter(func(n): return not units[n].squad and present(n) and not tanks[n].submerged() and Combat.distance(tanks[n].pos, m.hex) <= 1)
	var lit := here.filter(func(n): return units[n].painted_by.size() > 0)
	var list := lit if not lit.is_empty() else here.filter(func(n): return tanks[n].pos == m.hex)
	if list.is_empty():
		report.append("%s GLAD finds no target at %d,%d" % [who, m.hex.x, m.hex.y])
		return
	list.sort_custom(func(a, b): return units[a].spec.points * glad_need(a, "Stern") > units[b].spec.points * glad_need(b, "Stern"))
	var t: int = list[0]
	var u = units[t]
	var side := "Turret" if randi_range(1, 10) <= 3 else "Stern"
	var need := glad_need(t, side, m.get("base", 9))
	gun_blast(m, tanks[t].pos)
	board.strike("GLAD", tanks[t].pos, [], 1, m.has("gun"))
	if not Combat.check(need):
		report.append("%s GLAD > %s: miss (needed %d)" % [who, names[t], need])
		return
	if u.can_vulcan(): # it covers as many as may still be coming
		report.append("%s GLAD closes on %s" % [who, names[t]])
		if u.rolls < 0: set_vulcan(t, mini(u.vulcan.size() - 1, due(m.side, round_no).filter(func(o): return o.kind == "GLAD").size()))
		if u.rolls > 0:
			u.rolls -= 1
			if Combat.check(u.need):
				report.append("%s Vulcan stops %s GLAD" % [names[t], who.to_lower() if m.side == 0 else who])
				return
	var col := randi_range(0, 9)
	u.account()
	if u.fort != null: side = u.strike_point()
	u.mark(side, col, Combat.HEAP["150mm"], u.top_row(side, col))
	shake_off(t)
	report.append("%s GLAD > %s: hits the %s, %s" % [who, names[t], side.to_lower(), u.account()])

func glad_need(t: int, side: String, base := 9) -> int:
	var shield: int = 0 if units[t].painted_by.size() > 0 else units[t].shielding("Front" if side == "Turret" else side)
	return base - Combat.cover_of(tanks[t]) - shield

# ---- Calling it in, during the End phase
func toggle_calling() -> void:
	var list := arsenal(0)
	if calling: calling = false
	elif not list.is_empty():
		calling = true
		if not round_kind in list: round_kind = list[0]
	elif battery[0] == 0 and fleets[0].is_empty() and satellites[0].until < satellites[0].from: g.log_text = "No artillery in this battle."
	elif not in_command(0) and not officer_up(0): g.log_text = "Nobody left to call it in."
	else: g.log_text = "Nothing is overhead now."

func footprint(c: Vector2i) -> Array:
	if round_kind == "Smoke": return smoke_line(c, smoke_way)
	if round_kind == "Thor": return []
	return [c] + around(c) if round_kind in ["HAFE-I", "HELL"] or round_kind.begins_with("Laser") else [c]

func call_key(code: int) -> bool:
	match code:
		KEY_A: round_kind = arsenal(0)[(arsenal(0).find(round_kind) + 1) % arsenal(0).size()]
		KEY_LEFT: smoke_way = posmod(smoke_way - 1, 3)
		KEY_RIGHT: smoke_way = posmod(smoke_way + 1, 3)
		KEY_BACKSPACE:
			var mine := missions.filter(func(m): return m.side == 0 and m.get("called", m.turn - 1) == round_no)
			if not mine.is_empty():
				if mine.back().kind == "Missiles": fleets[0].salvos += 1
				missions.erase(mine.back())
		_: return false
	return true

# Red's ship goes for whoever is likely to sit still, and for the objective, well away from its own.
func red_naval() -> void:
	if not overhead(1): return
	var kinds_left := arsenal(1).filter(func(k): return not ROUNDS.has(k))
	kinds_left.sort_custom(func(a, b): return int(a.get_slice(" ", 1)) > int(b.get_slice(" ", 1)))
	for kind in kinds_left:
		while left_of(1, kind) > 0:
			var wait := fall_time(1, kind)
			if limit > 0 and round_no + wait > limit: return # too late to matter
			var best := Vector2i.ZERO
			var top := 12.0
			var spots := {}
			for y in marks(0):
				for c in [tanks[y].pos] + around(tanks[y].pos) + [heading(y)]: spots[c] = true
			for c in zone: spots[c] = true
			for c in spots:
				var worth := naval_worth(kind, c, wait)
				if missions.any(func(m): return m.side == 1 and m.has("need") and Combat.distance(m.hex, c) <= 2): worth *= 0.35
				if worth > top:
					top = worth
					best = c
			if best == Vector2i.ZERO: break
			call_naval(1, kind, best)

func naval_worth(kind: String, c: Vector2i, wait: int) -> float:
	var reach: int = 1 if kind != "Missiles" else fleets[1].radii[1]
	var power: int = int(kind.get_slice(" ", 1)) if kind != "Missiles" else 250
	var sum := 0.0
	for n in range(total):
		var u = units[n]
		if not present(n) or aboard(n) or u.crew or (n < yours and u.veiled): continue
		var r := mini(Combat.distance(tanks[n].pos, c), Combat.distance(heading(n), c))
		if n >= yours: # friends drift about too, and shots scatter
			if r <= reach + 2: sum -= 60.0 if r <= reach else 25.0 if r == reach + 1 else 8.0
			continue
		if r > reach: continue
		var sure: float = (0.9 if tanks[n].velocity == 0 and (tanks[n].hull_down or tanks[n].immobile or u.squad or tanks[n].pos in zone) else 0.55 if tanks[n].velocity == 0 else 0.2) / (1.0 if wait == 1 else 1.4)
		if u.squad: sum += sure * 25
		else: for side in ["Front", "Right", "Left", "Stern", "Turret"]: sum += sure * 0.3 * clampi(power - 10 * u.shielding("Front" if side == "Turret" else side), 0, 150)
	return sum

# Red picks the hex that should hurt most, going by where you are and where you are heading.
func red_calls() -> void:
	red_naval()
	if limit == 0 or round_no + 3 <= limit: call_round(1, "Thor", Vector2i.ZERO)
	while calls_left(1) > 0:
		var best := {}
		var top := 8.0
		for y in marks(0):
			var t = tanks[y]
			var c := heading(y)
			if tanks[y].submerged() and t.velocity != 0: continue
			for kind in ["HAFE-I", "HELL", "GLAD", "ADM"]:
				var worth := shell_worth(kind, c)
				if due(1, round_no + 1).any(func(m): return Combat.distance(m.hex, c) <= 1): worth *= 0.4
				if worth > top:
					top = worth
					best = {"kind": kind, "hex": c}
		if best.is_empty(): return
		call_in(1, best.kind, best.hex)

# Roughly where a unit will be next turn.
func heading(n: int) -> Vector2i:
	var c: Vector2i = tanks[n].pos
	for i in roundi(absi(tanks[n].velocity) * 0.8):
		var to := Rules.neighbor(c, tanks[n].facing if tanks[n].velocity > 0 else tanks[n].facing + 3 - (6 if tanks[n].facing >= 3 else 0))
		if on_map(to): c = to
	return c

func shell_worth(kind: String, c: Vector2i) -> float:
	var sum := 0.0
	var seen: bool = alive(1).any(func(n): return units[n].can_command() and Combat.los(tanks[n], tanks[n].pos, c, tanks[n].lift()))
	for n in range(total):
		var u = units[n]
		if not present(n) or aboard(n) or u.crew or (n < yours and u.veiled): continue
		var at := heading(n)
		var r := Combat.distance(at, c)
		var sure: float = 1.0 if tanks[n].velocity == 0 else 0.25 # it may well have moved
		if n >= yours: # keep it off friends, with room for scatter
			if r <= 2 and kind in ["HAFE-I", "HELL"]: sum -= 120.0 if r <= 1 else 30.0
			continue
		match kind:
			"HAFE-I": if r <= 1: sum += sure * (45.0 if not u.squad else 25.0 if tanks[n].floor == 0 else 12.0)
			"HELL":
				if r > 0: continue
				if u.squad: sum += sure * 45
				else: for side in ["Front", "Right", "Left", "Stern", "Front"]: sum += sure * 0.45 * (100 - 10 * u.shielding(side))
			"GLAD": if r == 0 and not u.squad: sum += sure * 5.5 * maxi(1, 9 - Combat.cover_of(tanks[n]) - u.shielding("Stern") / 2)
			"ADM": if r == 0 and tanks[n].velocity > 0 and not g.mines.has(c): sum += 13.0
	return sum * (1.0 if kind in ["GLAD", "ADM"] else 0.9 if seen else 0.65)

# ---- Smoke, laid in the End Phase. It lasts until the next End Phase.

# The three neighbouring hexes a grenade salvo covers, centred on this one, or [].
func grenade_hexes(n: int, c: Vector2i) -> Array:
	for d in 6:
		if Rules.neighbor(tanks[n].pos, d) == c:
			return [d - 1, d, d + 1].map(func(k): return Rules.neighbor(tanks[n].pos, posmod(k, 6))).filter(on_map)
	return []

func on_map(c: Vector2i) -> bool:
	return c.x >= 1 and c.y >= 1 and c.x <= g.width and c.y <= g.height

# Where a click on this hex would put smoke, or [] if it cannot.
func smoke_hexes(n: int, c: Vector2i) -> Array:
	if not on_map(c) or tanks[n].submerged(): return []
	if smoke_mode == "grenades": return grenade_hexes(n, c) if units[n].can_throw() else []
	var w: Dictionary = units[n].smoke_gun(tanks[n], c)
	return [] if w.is_empty() else smoke_line(c, smoke_way) if w.get("kind", "") == "arty" else [c]

func throw_smoke(n: int, c: Vector2i) -> void:
	unveil(n)
	units[n].grenades -= 1
	units[n].threw = true
	for h in grenade_hexes(n, c): g.smoke[h] = true
	report.append("%s lays smoke (%d left)" % [names[n], units[n].grenades])

# A smoke round rolls to hit its hex, with no terrain modifiers, and scatters on a miss.
func shoot_smoke(n: int, c: Vector2i) -> void:
	unveil(n)
	var w: Dictionary = units[n].smoke_gun(tanks[n], c)
	units[n].used[w.key] = true
	if units[n].squad: units[n].tubes_used += 1
	units[n].aimed = c
	var big: bool = w.get("kind", "") == "arty" # lays three hexes, needing 7
	var need: int = units[n].gun_need() if big else Combat.base_for(Combat.distance(tanks[n].pos, c)) - units[n].boxes("Targeting")
	var at := c if Combat.check(need) else scatter(c)
	if on_map(at): for h in (smoke_line(at, smoke_way) if big else [at]): g.smoke[h] = true
	report.append("%s %s smoke: %s" % [names[n], w.name, "on target" if at == c else ("scatters to %d,%d" % [at.x, at.y] if on_map(at) else "scatters off the map")])

func smoke_at(c: Vector2i) -> bool:
	if smoke_hexes(sel, c).is_empty(): return false
	if smoke_mode == "grenades": throw_smoke(sel, c)
	else: shoot_smoke(sel, c)
	return true

# Red screens vehicles that are running, or taking far more than they can give.
func red_smoke() -> void:
	for s in alive(1): # pull two weak squads together
		var o := donor(s)
		if o >= 0 and units[s].men >= units[o].men and (units[s].men + units[o].men <= 8 or units[o].men <= 3): combine(s)
	for n in alive(1):
		if not units[n].can_throw() or units[n].veiled or tanks[n].submerged(): continue
		var worst := -1
		var top := 0.0
		var taken := 0.0
		var given := 0.0
		for y in seen(0):
			if not Combat.los(tanks[n], tanks[n].pos, tanks[y].pos, 0, tanks[y].lift()): continue
			var hurt: float = units[y].expected(units[y].solve(tanks[y], tanks[n], units[n]))
			taken += hurt
			given = maxf(given, units[n].expected(units[n].solve(tanks[n], tanks[y], units[y])))
			if hurt > top:
				top = hurt
				worst = y
		if worst < 0 or (units[n].broke_on == 0 and (taken < 10 or taken < 2.5 * given)): continue
		var near := range(6).map(func(d): return Rules.neighbor(tanks[n].pos, d)).filter(on_map)
		near.sort_custom(func(a, b): return Combat.point(a).distance_to(Combat.point(tanks[worst].pos)) < Combat.point(b).distance_to(Combat.point(tanks[worst].pos)))
		throw_smoke(n, near[0])

func losses(side: int) -> String:
	var all := range(yours) if side == 0 else range(yours, total)
	var cars := all.filter(func(n): return not units[n].squad)
	var fled := cars.filter(func(n): return units[n].gone).size()
	var saved: int = all.filter(func(n): return units[n].crew and present(n)).reduce(func(sum, n): return sum + units[n].men, 0)
	return "%s: %d destroyed, %d withdrew%s." % ["You" if side == 0 else "Red", cars.size() - fled, fled, ", %d crew got out" % saved if saved > 0 else ""]

# Tab: the next unit that is on the board, or was.
func next_view() -> int:
	for i in range(1, total):
		var n := (view + i) % total
		if not unseen(n) and not (units[n].squad and units[n].gone): return n
	return view

# Units the number keys reach.
func numbered() -> int:
	return mini(9, range(yours).filter(func(n): return not units[n].crew).size())

func _process(_delta: float) -> void:
	queue_redraw() # labels follow the camera

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
		pause.toggle()
		return
	if pause.visible: return
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and open.log and log_area().has_point(e.position):
		scroll_log(3 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -3)
		return # not the camera's
	board.control(e)
	if e is InputEventMouseMotion:
		mouse = e.position
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		click(e.position)
	elif e is InputEventKey and e.pressed and not e.echo:
		key(e.keycode)
	queue_redraw()

# Click your tank to select it, or a red tank to target it. Repeat to step through a stack.
func panel_heads() -> Dictionary:
	return {"armor": Rect2(1054, 46, 226, 20), "log": Rect2(594, 46, 456, 20) if big_log and open.log else Rect2(1054, 480 if open.armor else 68, 226, 20),
		"status": Rect2(930, 693 if open.status else 764, 120, 20),
		"eye": eye_cam.area() if open.eye else Rect2(10, 693 if open.status else 764, 150, 20)}

# The log's text area, under its header.
func log_area() -> Rect2:
	var head: Rect2 = panel_heads().log
	var foot := 800.0 if not big_log else 690.0 if open.status else 760.0
	return Rect2(head.position.x, head.end.y, head.size.x, foot - head.end.y)

func over_panel(at: Vector2) -> bool:
	var heads := panel_heads()
	if open.log and log_area().has_point(at): return true
	for k in heads:
		if heads[k].has_point(at): return true
	if at.y < 42 or at.y > (713 if open.status else 764) and at.x < 1054: return true
	return at.x > 1054 and open.armor and at.y < 480

func toggle(panel: String) -> void:
	open[panel] = not open[panel]

func click(at: Vector2) -> void:
	if MENU_BUTTON.has_point(at):
		pause.toggle()
		return
	var heads := panel_heads()
	for k in heads:
		if heads[k].has_point(at):
			toggle(k)
			return
	if over_panel(at) or phase == "shift": return
	if phase == "thor":
		thor_click(at)
		return
	if phase == "hide":
		hide_click(at)
		return
	if phase == "lay":
		var c := hex_under(at)
		if c != Vector2i.ZERO: lay_mine(c)
		return
	if phase == "results" and calling:
		var c := hex_under(at)
		if on_map(c): call_round(0, round_kind, c, smoke_way)
		return
	if phase == "results" and smoke_at(hex_under(at)): return
	var here: Array = board.tanks_at(at)
	if laying():
		var foe := here.filter(func(n): return n >= yours)
		var c := tanks[foe[0]].pos as Vector2i if not foe.is_empty() else hex_under(at)
		if on_map(c): lay_gun(c)
		return
	if phase in ["paint", "fire"]: # clicking an enemy always retargets, even in a mixed stack
		var foes := here.filter(func(n): return n in targets(sel))
		if not foes.is_empty():
			target = foes[(foes.find(target) + 1) % foes.size()]
			view = target
			bombard = Vector2i.ZERO
			return
		var c := hex_under(at)
		if phase == "fire" and g.buildings.has(c) and here.filter(func(n): return n < yours).is_empty():
			if can_shell(sel, c): bombard = c
			else: g.log_text = "No shot at that building."
			return
	if here.is_empty(): return
	var n: int = here[(here.find(view) + 1) % here.size()]
	view = n
	if units[n].destroyed: return
	if phase == "results" and n < yours and present(n): select(n)
	elif can_switch(n): switch_to(n)
	elif phase == "move" and can_select(n): select(n)

# Your vehicles move a platoon at a time; one on watch can still change its mind.
func can_select(n: int) -> bool:
	if n < yours and n in group and aboard(n) and not done[units[n].riding]: return false
	return n in group and n < yours and present(n) and not tanks[n].adrift() and (not done[n] or overwatch[n] or units[n].hiding == 1)

# What grounding right now would do.
func grounding_text() -> String:
	var hit: int = g.grounding_damage()
	var left: int = units[sel].armor["Bottom"] - units[sel].hits.get("Bottom", {}).size()
	return "%d bottom damage%s" % [hit, " (only %d armor left!)" % left if hit > left else ""]

# Returns a warning if this key would force a grounding that is still avoidable now.
func grounding_risk(code: int) -> String:
	if g.walks(): return ""
	if code == KEY_SPACE and g.vp > 0:
		return "%s has %d VP unspent and will GROUND: %s. Space again to confirm." % [names[sel], g.vp, grounding_text()]
	if not code in [KEY_UP, KEY_LEFT, KEY_RIGHT, KEY_S] or not g.can_finish(): return ""
	var t = AI.copy(g)
	match code:
		KEY_UP: t.move()
		KEY_LEFT: t.turn(-1)
		KEY_RIGHT: t.turn(1)
		KEY_S: t.decelerate()
	if t.can_finish(): return ""
	var what: String = {KEY_UP: "Moving there", KEY_S: "Slowing before all VP is spent"}.get(code, "Turning now")
	return "%s will force %s to GROUND this turn: about %d bottom damage. Same key again to confirm." % [what, names[sel], t.grounding_damage()]

func next_shell() -> void:
	if laying():
		gun_round = GUN_ROUNDS[(GUN_ROUNDS.find(gun_round) + 1) % GUN_ROUNDS.size()]
		g.log_text = cannot_lob(sel, bombard, gun_round) if bombard != Vector2i.ZERO else ""
		return
	if units[sel].squad:
		units[sel].mode = "rifles" if units[sel].mode == "heavy" else "heavy"
		return
	var all := Combat.SHELLS.keys()
	shell = all[(all.find(shell) + 1) % all.size()]

func key(code: int) -> void:
	match code:
		KEY_F1: toggle("armor")
		KEY_F2: toggle("log")
		KEY_F3: toggle("status")
		KEY_F4: # hide everything, or bring everything back
			var show: bool = not open.values().has(true)
			for k in open: open[k] = show and k != "eye"
		KEY_P: toggle("eye")
	if code == KEY_L:
		big_log = not big_log or not open.log
		open.log = true
	if code == KEY_PAGEUP: scroll_log(12)
	if code == KEY_PAGEDOWN: scroll_log(-12)
	if code in [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_P, KEY_L, KEY_PAGEUP, KEY_PAGEDOWN]: return
	if code == KEY_R:
		get_tree().reload_current_scene()
		return
	if phase == "shift":
		place_key(code)
		return
	if phase == "hide":
		hide_key(code)
		return
	if phase == "lay":
		lay_key(code)
		return
	if phase == "thor":
		thor_key(code)
		return
	if phase == "oppfire":
		if code == KEY_A: next_shell()
		if code in [KEY_F, KEY_SPACE]: oppfire(code == KEY_F)
		return
	if phase == "lead":
		if code == KEY_SPACE: roll_initiative(advantage())
		elif code >= KEY_0 and code <= KEY_0 + advantage(): roll_initiative(code - KEY_0)
		elif code == KEY_TAB: view = next_view()
		return
	if phase == "held":
		if code in [KEY_F, KEY_SPACE]:
			phase = "move"
			if code == KEY_F:
				group = held.pop_front().filter(present)
				next_yellow()
			else: next_group()
		elif code == KEY_TAB: view = next_view()
		return
	if phase == "vulcan":
		if code >= KEY_0 and code < KEY_0 + units[sel].vulcan.size(): choose_vulcan(code - KEY_0)
		elif code == KEY_TAB: view = next_view()
		return
	if phase == "results" and code == KEY_G:
		toggle_calling()
		return
	if phase == "results" and calling and call_key(code): return
	if code == KEY_TAB: view = next_view()
	if code == KEY_A:
		if phase == "results": smoke_mode = "shell" if smoke_mode == "grenades" else "grenades"
		else: next_shell()
	if phase == "results" and code == KEY_I: # mortar squads can lay smoke too
		var list := alive(0).filter(func(s): return units[s].squad and (units[s].has_smoke_gun() or donor(s) >= 0))
		if not list.is_empty():
			select(list[(list.find(sel) + 1) % list.size()])
			smoke_mode = "shell"
	if phase == "results" and code == KEY_J: combine(sel)
	if phase == "results" and code in [KEY_LEFT, KEY_RIGHT]: smoke_way = posmod(smoke_way + (1 if code == KEY_RIGHT else -1), 3)
	if code == KEY_V and phase in ["paint", "fire", "results"] and view < yours and units[view].crew and present(view) and units[view].hiding == 2:
		reveal(view)
		return
	if phase == "results" and code >= KEY_1 and code < KEY_1 + yours and present(code - KEY_1): select(code - KEY_1)
	if phase in ["init", "results"]:
		if phase == "init" and code == KEY_1 and first_side == 1: early = not early
		if code in [KEY_SPACE, KEY_ENTER]:
			if phase == "init": begin_movement()
			else:
				red_smoke()
				red_calls()
				start_round()
	elif phase == "move":
		var n := code - KEY_1
		if can_switch(n):
			switch_to(n)
			return
		if can_select(n): select(n)
		if code == KEY_H and can_hold():
			hold()
			return
		if code == KEY_N and next_forward() >= 0:
			bring_forward()
			return
		if code == KEY_BACKSPACE:
			warning = ""
			confirm = -1
			undo()
			return
		if code == KEY_O:
			toggle_watch()
			return
		if overwatch[sel]: return
		if code == KEY_V:
			toggle_conceal()
			return
		if units[sel].hiding > 0 and code != KEY_I: return
		if code == KEY_I: # step through this platoon's squads
			var list := group.filter(func(s): return units[s].squad and can_select(s))
			if not list.is_empty(): select(list[(list.find(sel) + 1) % list.size()])
			return
		if units[sel].squad and code == KEY_M:
			if not aboard(sel): mount(sel)
			elif can_dismount(sel):
				dismount(sel)
				done[sel] = true
				next_yellow()
			return
		if aboard(sel):
			if code == KEY_SPACE:
				done[sel] = true
				next_yellow()
			return
		if units[sel].withdrawing:
			if code == KEY_A:
				autopilot()
				return
			var no := "Not while withdrawing." if code == KEY_D or (code == KEY_B and g.floor == 0) else must_go_on(code) if code in [KEY_SPACE, KEY_G] else ""
			if no != "":
				g.log_text = no
				return
		if code == KEY_K:
			if units[sel].engineer():
				g.gear = not g.gear
				g.log_text = "Engineering gear %s." % ("on" if g.gear else "off")
			else: g.log_text = "No engineering gear." if not units[sel].weapons.any(func(w): return w.kind == "engineer") else "Engineering gear is out."
			return
		if code == KEY_D:
			var was := snapshot()
			was["undig"] = [g.pos, g.smoke.has(g.pos)]
			var why := dig(sel)
			if why == "":
				histories[sel].append(was)
				why = "Crater dug: " + ("Space to dig in." if g.grounded and g.velocity == 0 and not g.acted else "G to ground in it.")
			g.log_text = why
			return
		if not g.walks() and code in [KEY_M, KEY_B]:
			var no := why_no_jump(sel, code == KEY_B)
			if no != "": g.log_text = no
			else:
				var from_above := sel
				jump(from_above, code == KEY_B, func(): select(from_above))
			return
		if code == KEY_G and g.level > 0:
			g.log_text = "Come down to normal flight first (-)."
			return
		var risk := "" if code == confirm else grounding_risk(code)
		warning = risk
		confirm = code if risk != "" else -1
		if risk != "": return
		var before := snapshot()
		var from := g.pos
		g.rolled = false
		g.log_text = ""
		match code:
			KEY_W:
				if g.foot: g.climb(1)
				elif g.wheeled: g.log_text = "No throttle: drive with Up, back up with S."
				else: g.accelerate()
			KEY_B:
				if g.foot: g.enter_or_leave()
			KEY_S:
				if g.foot: g.climb(-1)
				elif g.wheeled: g.back_up()
				else: g.decelerate()
			KEY_UP: g.move()
			KEY_LEFT: g.turn(-1)
			KEY_RIGHT: g.turn(1)
			KEY_U: g.dive()
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: g.shift_level(1)
			KEY_MINUS, KEY_KP_SUBTRACT: g.shift_level(-1)
			KEY_X: g.toggle_crater()
		if g.rolled: histories[sel].clear() # a piloting roll stands
		elif code in [KEY_W, KEY_S, KEY_B, KEY_UP, KEY_LEFT, KEY_RIGHT, KEY_U, KEY_X, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT] and snapshot() != before:
			if g.pos != from and not g.laid.is_empty(): before["uncut"] = g.laid
			histories[sel].append(before)
		if g.pos != from: tell_cutting(sel)
		settle()
		if g.gone: # over the edge
			done[sel] = true
			histories[sel].clear()
			leave_field(sel)
			next_yellow()
		elif code in [KEY_SPACE, KEY_G]: end_move(code == KEY_G)
		elif g.pos != from: entered(sel, after_step)
	elif phase in ["paint", "fire"]:
		if laying() and code in [KEY_T, KEY_B, KEY_M]:
			var red := targets(sel)
			if code == KEY_T and not red.is_empty():
				target = red[(red.find(target) + 1) % red.size()]
				lay_gun(tanks[target].pos)
			return
		if code == KEY_T:
			var red := targets(sel)
			target = red[(red.find(target) + 1) % red.size()]
			view = target
			bombard = Vector2i.ZERO
		if phase == "fire" and code == KEY_M: aim_missiles()
		if phase == "fire" and code == KEY_B:
			var list := houses(sel)
			if list.is_empty(): g.log_text = "No building in reach."
			else: bombard = list[(list.find(bombard) + 1) % list.size()]
		if phase == "fire" and units[sel].squad and code >= KEY_1 and code <= KEY_4: units[sel].volley = code - KEY_0
		if phase == "fire" and code == KEY_V and units[sel].hiding == 2:
			reveal(sel) # free to move next turn
			declare(false)
			return
		if code in [KEY_F, KEY_SPACE]: declare(code == KEY_F)

func snapshot() -> Dictionary:
	var s := {}
	for k in UNDO:
		s[k] = g.get(k).duplicate() if k == "path" else g.get(k)
	return s

func undo() -> void:
	if histories[sel].is_empty():
		g.log_text = "Nothing to undo."
		return
	var s: Dictionary = histories[sel].back()
	if s.has("undig"):
		var c: Vector2i = s.undig[0]
		if tanks.any(func(t): return t != g and t.hull_down and t.pos == c):
			g.log_text = "Crater in use: cannot undo."
			return
		g.craters[c] -= 1
		if g.craters[c] == 0: g.craters.erase(c)
		if s.undig[1]: g.smoke[c] = true
		units[sel].charges += 1
		report.append("%s takes back the crater" % names[sel])
	histories[sel].pop_back()
	if s.has("uncut"):
		g.take_up(s.uncut)
		report.append("%s takes back the path" % names[sel])
	s.erase("undig")
	s.erase("uncut")
	for k in s: g.set(k, s[k])
	g.log_text = "Undone."
	sync()

func center(c: Vector2i) -> Vector2:
	return board.screen(c)

func _draw() -> void:
	var font := ThemeDB.fallback_font
	if unseen(view): view = sel
	for n in total:
		if not present(n) or aboard(n) or unseen(n): continue
		if units[n].veiled:
			draw_string_outline(font, center(tanks[n].pos) + Vector2(-45, 34), "HIDDEN", HORIZONTAL_ALIGNMENT_CENTER, 90, 11, 4, Color.BLACK)
			draw_string(font, center(tanks[n].pos) + Vector2(-45, 34), "HIDDEN", HORIZONTAL_ALIGNMENT_CENTER, 90, 11, Color("a8e0a0"))
		if tanks[n].level > 0:
			var tag: String = ["", "TREE-TOP", "LOW ALTITUDE"][tanks[n].level]
			draw_string_outline(font, board.label_point(n) + Vector2(-50, -20), tag, HORIZONTAL_ALIGNMENT_CENTER, 100, 11, 4, Color.BLACK)
			draw_string(font, board.label_point(n) + Vector2(-50, -20), tag, HORIZONTAL_ALIGNMENT_CENTER, 100, 11, Color("9fd8ff"))
		if is_leader(n): draw_star(board.label_point(n) + Vector2(-32, 22), Color("ffd84a") if in_command(0 if n < yours else 1) else Color("8a8a8a"))
		if units[n].broke_on > 0:
			var flag := "WITHDRAWING" if units[n].withdrawing else "BROKEN"
			draw_string_outline(font, center(tanks[n].pos) + Vector2(-45, 34), flag, HORIZONTAL_ALIGNMENT_CENTER, 90, 11, 4, Color.BLACK)
			draw_string(font, center(tanks[n].pos) + Vector2(-45, 34), flag, HORIZONTAL_ALIGNMENT_CENTER, 90, 11, Color("ffb454"))
		elif units[n].hiding > 0:
			var flag := "CONCEALED" if units[n].hiding == 2 else "HIDING"
			draw_string_outline(font, center(tanks[n].pos) + Vector2(-45, 34), flag, HORIZONTAL_ALIGNMENT_CENTER, 90, 11, 4, Color.BLACK)
			draw_string(font, center(tanks[n].pos) + Vector2(-45, 34), flag, HORIZONTAL_ALIGNMENT_CENTER, 90, 11, Color("a8e0a0"))
		if overwatch[n] and not of_used[n] and not units[n].destroyed:
			draw_string(font, center(tanks[n].pos) + Vector2((n % 3 - 1) * 8 - 8, (n % 3 - 1) * 8 + 22), "OF", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	for m in missions.filter(func(o): return o.side == 0 and o.turn >= round_no and o.kind != "Thor"): # your own rounds on the way
		if m.turn == round_no and phase in ["results", "over"]: continue
		if m.kind.begins_with("Laser"): for c in around(m.hex): draw_polyline(board.outline(c), Color("ffb02e", 0.45), 1.5)
		draw_polyline(board.outline(m.hex), Color("ffb02e"), 2.5)
		var label: String = "%s, %s" % [m.kind, "this turn" if m.turn == round_no else "next turn" if m.turn == round_no + 1 else "in %d turns" % (m.turn - round_no)]
		draw_string_outline(font, center(m.hex) + Vector2(-60, 6), label, HORIZONTAL_ALIGNMENT_CENTER, 120, 12, 5, Color.BLACK)
		draw_string(font, center(m.hex) + Vector2(-60, 6), label, HORIZONTAL_ALIGNMENT_CENTER, 120, 12, Color("ffb02e"))
	if phase == "hide" and not over_panel(mouse) and on_map(hex_under(mouse)):
		draw_polyline(board.outline(hex_under(mouse)), Color("a8e0a0") if can_hide(sel, hex_under(mouse)) else Color("ff5a4e"), 3.0)
	if phase == "lay" and not over_panel(mouse) and on_map(hex_under(mouse)):
		draw_polyline(board.outline(hex_under(mouse)), Color("8fd0ff") if can_bury(0, hex_under(mouse)) or g.buried.has(hex_under(mouse)) else Color("ff5a4e"), 3.0)
	if phase == "results" and calling and not over_panel(mouse) and on_map(hex_under(mouse)):
		for c in footprint(hex_under(mouse)): draw_polyline(board.outline(c), Color("ffb02e"), 3.0)
		if round_kind == "Missiles": # how far each effect reaches
			for x in range(1, g.width + 1):
				for y in range(1, g.height + 1):
					var i: int = fleets[0].radii.find(Combat.distance(Vector2i(x, y), hex_under(mouse)))
					if i >= 0: draw_polyline(board.outline(Vector2i(x, y)), [Color("ff4438"), Color("ffb02e"), Color("8fd0ff")][i], 2.0)
	elif phase == "results" and not over_panel(mouse):
		for c in smoke_hexes(sel, hex_under(mouse)): draw_polyline(board.outline(c), Color("e8f2ff"), 3.0)
	if laying():
		var at := hex_under(mouse) if not over_panel(mouse) and on_map(hex_under(mouse)) else Vector2i.ZERO
		if at != Vector2i.ZERO and at != bombard: draw_polyline(board.outline(at), Color("ffb02e", 0.8) if cannot_lob(sel, at, gun_round) == "" else Color("9aa3b5", 0.8), 2.0)
		if bombard != Vector2i.ZERO:
			var fine := cannot_lob(sel, bombard, gun_round) == ""
			for c in ([bombard] + around(bombard) if gun_round in ["HAFE-I", "HELL"] else [bombard]): draw_polyline(board.outline(c), Color("ffb02e") if fine else Color("ff5a4e"), 3.0 if c == bombard else 1.8)
	if phase in ["paint", "fire", "oppfire"]: draw_badges(font)
	if phase == "thor":
		var aimed := {}
		for mark in javelins: aimed[mark] = aimed.get(mark, 0) + 1
		for mark in aimed:
			var c: Vector2i = mark if mark is Vector2i else tanks[mark].pos
			draw_polyline(board.outline(c), Color("8fe9ff"), 3.0)
			var tag := "JAVELIN" if aimed[mark] == 1 else "%d JAVELINS" % aimed[mark]
			var at: Vector2 = (center(c) if mark is Vector2i else board.label_point(mark)) + Vector2(-60, 30)
			draw_string_outline(font, at, tag, HORIZONTAL_ALIGNMENT_CENTER, 120, 13, 5, Color.BLACK)
			draw_string(font, at, tag, HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color("8fe9ff"))
	var coming := missions.filter(func(m): return m.side == 0 and m.kind == "Thor" and m.turn >= round_no and not (m.turn == round_no and phase in ["results", "over"])).map(func(m): return "now" if m.turn == round_no else "in %d" % (m.turn - round_no))
	if not coming.is_empty():
		draw_string_outline(font, Vector2(14, 62), "Thor: " + ", ".join(coming), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 5, Color.BLACK)
		draw_string(font, Vector2(14, 62), "Thor: " + ", ".join(coming), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("8fe9ff"))
	draw_house_badge(font)
	if heart != Vector2i.ZERO:
		var flag: String = "OBJECTIVE: " + ["nobody's", "yours", "Red's"][held_by + 1]
		var at: Vector2 = board.flag_point() + Vector2(-80, -8)
		draw_string_outline(font, at, flag, HORIZONTAL_ALIGNMENT_CENTER, 160, 13, 5, Color.BLACK)
		draw_string(font, at, flag, HORIZONTAL_ALIGNMENT_CENTER, 160, 13, side_color(held_by))
	if open.armor: draw_armor(font)
	if open.log: draw_log(font)
	var help: String = {"oppfire": "%s entered hex %d,%d: F fire (%s, A changes), Space hold" % [names[target], tanks[target].pos.x, tanks[target].pos.y, loaded()],"vulcan": "VULCAN, once per turn: 0 none, %s per missile. Attackers still to fire on %s: %d" % [", ".join(range(1, units[sel].vulcan.size()).map(func(i): return "%d (%d%%)" % [i, Combat.chance(units[sel].vulcan[i])])), names[sel], later_attackers(sel)] if phase == "vulcan" else "","paint": "PAINT %s > %s (range %d): F paint, Space skip%s, T or click to retarget" % [names[sel], names[target], Combat.distance(g.pos, tanks[target].pos), " (then it can spot for artillery)" if due(0, round_no).any(func(m): return not m.has("need")) else ""],"shift": shift_help(), "thor": "THOR JAVELINS, %d of 3 aimed: click any Red vehicle or building, more than once if you like. Backspace undo, A aims the rest for me, Space drops them" % javelins.size(), "hide": "HIDE %s: click a hex within %d of the objective. Left/Right: turn, W/S: floor, T: next unit, Backspace: undo, A: hide the rest for me, Space: done" % [names[sel], Setup.HIDE_REACH], "lay": "HIDE MINES: click hexes 3 or more from Red units, click again to remove. A: place the rest for me, Backspace: undo, Space: start", "init": "You won the roll. Space: move second. 1: move first instead" + (" (chosen: Space to start)" if early else "") if first_side == 1 else "Press Space to start movement", "lead": "LEADERSHIP: 0-%d points off your initiative roll, Space for all. Every 3 kept: delay or advance a platoon" % maxi(0, advantage()), "held": "F: move the held platoon now. Space: keep waiting", "results": smoke_help(),"move": "INSTALLATION %s: O stands watch for Opportunity Fire, Space: done. It cannot move. %s or click" % [names[sel], "1-%d" % numbered()] if g.fort else "WITHDRAW %s off your edge: %sUp, Left/Right turn, Space end, Backspace undo, A let it drive itself, %s or click" % [names[sel], "" if g.walks() else "W/S speed (set to full thrust), ", "1-%d" % numbered()] if units[sel].withdrawing and not aboard(sel) else ("MOVE %s: W/S speed, Up, Left/Right, " + ("+/- height, " + ("M jump, B jump to roof, " if g.level > 0 and not riders(sel).is_empty() else "") if g.high_flight else "") + "%s, G ground, Space end, Backspace undo, O opp. fire, I squads, %s or click") % [names[sel], ("U come up" if g.under else "U stay under water") if g.submerged() or g.was_under else ("X use the crater" if g.shun else "X stay out of the crater") if g.craters.has(g.pos) and not g.hull_down else "D dig crater" + (", K gear %s" % ("off" if g.gear else "on") if units[sel].engineer() else ""), "1-%d" % numbered()] if not g.walks() else "DRIVE %s: Up forward, Left/Right turn freely, S back up one hex instead, Space end, Backspace undo, O opp. fire, I squads, %s or click" % [names[sel], "1-%d" % numbered()] if g.wheeled else ("%s: M dismount, Space stay aboard" % names[sel] if aboard(sel) else ("INSIDE %s: W/S up or down a floor, B leave, O opp. fire, Space stay here, Backspace undo" if g.floor > 0 else "CREW %s: Left/Right face, Up walk one hex, instead: M mount, B enter a building here, V hide. Space end, Backspace undo" if units[sel].crew else "SQUAD %s: Left/Right face, Up walk (3 points), instead: M mount, B enter a building here, V hide, O opp. fire. Space end, Backspace undo") % names[sel]),
		"fire": gun_help() if laying() else split_help() if divided() else "CONCEALED %s > %s (range %d): F show itself and fire (%s), V show itself, Space stay hidden, T or click to retarget" % [names[sel], names[target], Combat.distance(g.pos, tanks[target].pos), loaded()] if units[sel].hiding == 2 else ("FIRE %s > building %d,%d (range %d): F fire (%s, A changes), Space hold, B next building, T back to units" % [names[sel], bombard.x, bombard.y, Combat.distance(g.pos, bombard), loaded()] if bombard != Vector2i.ZERO else "FIRE %s > %s%s (range %d): F fire (%s, A changes), Space hold, T or click to retarget, B buildings%s" % [names[sel], names[target], "'s building" if indoors(target) and not Combat.face_to_face(g, tanks[target]) else "", Combat.distance(g.pos, tanks[target].pos), loaded(), "" if units[sel].squad or units[sel].missiles_left() == 0 else ", M missiles stay on this one"]),
		"over": "GAME OVER: R to play again, Esc for the menu"}[phase]
	if phase == "move" and g.level > 0: help = help.replace("D dig crater, ", "").replace("G ground, ", "") # neither works up there
	draw_rect(Rect2(10, 784, 1040, 16), Color("1c2230"))
	draw_string(font, Vector2(16, 796), help + (". Tab: armor. F4: panels" if phase in ["move", "fire", "results", "vulcan", "shift"] or units[sel].squad else ". Tab: armor. F4: panels. Camera: right-drag, middle-drag, wheel, Q/E, C"), HORIZONTAL_ALIGNMENT_LEFT, 1040, 12)
	zones = []
	if open.status: draw_card(font)
	else: draw_strip(font)
	var heads := panel_heads()
	var titles := {"armor": "Armor: %s (F1)" % title(view), "log": "Battle log (F2)      L: %s, wheel: scroll" % ("small" if big_log else "large") if big_log and open.log else "Battle log (F2)  L: large", "status": "Status (F3)", "eye": "Unit camera (P)"}
	for k in heads:
		if k == "eye" and open.eye: continue # it draws its own
		draw_rect(heads[k], Color("4a5672") if heads[k].has_point(mouse) else Color("333b4d"))
		draw_string(font, heads[k].position + Vector2(8, 15), ("- " if open[k] else "+ ") + titles[k], HORIZONTAL_ALIGNMENT_LEFT, heads[k].size.x - 10, 12)
	draw_banner(font)
	draw_warning(font)
	if phase == "over" and not zone.is_empty(): draw_result(font)
	draw_tooltip(font)

# The active unit's choice of ammunition, for the help line.
func loaded() -> String:
	var u = units[sel]
	if not u.squad: return "anti-personnel" if bombard == Vector2i.ZERO and exposed(target) else shell
	if u.mode == "rifles" or (bombard == Vector2i.ZERO and ((exposed(target) and not u.mortars) or Combat.face_to_face(g, tanks[target]))): return "rifles"
	return "%d mortar(s), 1-2 sets how many" % mini(u.volley, u.tubes()) if u.mortars else "%d missile(s), 1-4 sets how many" % mini(u.volley, u.missiles_left())

func shift_help() -> String:
	if placing.is_empty(): return ""
	var hit: Dictionary = placing.list[0]
	return "PLACE HIT: %s on %s's %s, rolled column %d, now %d. Left/Right: move it one column, Space: accept, A: let the game place hits from now on" % [hit.name, names[placing.t], hit.side.to_lower(), hit.col + 1, placing.col + 1]

func gun_help() -> String:
	var what: String = {"HAFE-I": "blast, 7 hexes", "HELL": "melts one hex, range 6 or more", "GLAD": "seeks a painted vehicle there or next to it", "ADM": "lays mines", "AMA": "clears mines", "Crater": "digs a crater"}[gun_round]
	var where := "click a hex to aim" if bombard == Vector2i.ZERO else "at %d,%d (range %d), %s" % [bombard.x, bombard.y, Combat.distance(g.pos, bombard), "%d less cover and shields" % units[sel].gun_need() if gun_round == "GLAD" else "%d or less, or it scatters" % units[sel].gun_need()]
	return "ARTILLERY %s: %s, %s, %s. A: other round, T: next enemy, F fire, Space hold" % [names[sel], gun_round, what, where]

func split_help() -> String:
	return "FIRE %s: guns (%s) at %s, missiles at %s: F fire both, Space hold, T, B or click moves the guns, M moves the missiles here" % [names[sel], loaded(), names[target] if bombard == Vector2i.ZERO else "building %d,%d" % [bombard.x, bombard.y], missile_goal()]

func smoke_help() -> String:
	var u = units[sel]
	if calling and round_kind == "Thor": return "THOR MISSION: three javelins arrive in 3 turns, and you pick the targets then%s. %d left this turn. Click anywhere to call it, A other fire, Backspace undo, G done" % [" (AFTER THE LAST TURN)" if limit > 0 and round_no + 3 > limit else "", left_of(0, "Thor")]
	if calling and not ROUNDS.has(round_kind):
		var wait := fall_time(0, round_kind)
		var what := "everything within %d hexes destroyed" % fleets[0].radii[0] if round_kind == "Missiles" else "%s less shields, 7 hexes" % round_kind.get_slice(" ", 1)
		return "%s (%s): %s. %s calls, lands %s on %d or less%s. %d left. Click a hex, A other fire, Backspace undo, G done" % [round_kind.to_upper(), fleets[0].ship, what, "Officer" if officer_up(0) else "Centurion", "next turn" if wait == 1 else "in %d turns" % wait, 9 if officer_up(0) else 6, " (AFTER THE LAST TURN)" if limit > 0 and round_no + wait > limit else "", left_of(0, round_kind)]
	if calling: return "ARTILLERY, lands next turn: %s (%s). %d of %d calls left. Click a hex to call, A other round%s, Backspace takes one back, G done, Space: next turn" % [round_kind, ROUNDS[round_kind], calls_left(0), battery[0], ", Left/Right turns the line" if round_kind == "Smoke" else ""]
	if donor(sel) >= 0:
		var o := donor(sel)
		return "SQUAD %s, %d men: J takes %d from %s, which has %d. I other squads. Space: next turn" % [names[sel], u.men, mini(u.full - u.men, units[o].men), names[o], units[o].men]
	var how := "click a hex next to it for smoke grenades (%d left)" % u.grenades if u.can_throw() else ("grenades thrown this turn" if u.threw else "no smoke grenades left")
	if smoke_mode == "shell": how = ("click a hex in sight for 3 hexes of artillery smoke, Left/Right turns the line" if not u.big_gun().is_empty() else "click a hex in sight for a %s smoke round" % ("mortar" if u.squad else "cannon")) if u.has_smoke_gun() else "no unfired cannon or mortar for smoke rounds"
	return "SMOKE %s: %s. A: %s. 1-%d other vehicle, I mortar squads. Space: next turn" % [names[sel], how, "smoke rounds" if smoke_mode == "grenades" else "grenades", numbered()]

func side_color(side: int) -> Color:
	return [Color.WHITE, Color("ffe066"), Color("ff7b6b")][side + 1]

# The final reckoning of a scenario.
func draw_result(font: Font) -> void:
	var box := Rect2(clampf(eye_cam.area().end.x + 6, 300, 590) if open.eye else 300.0, 210, 460, 260)
	draw_rect(box, Color(0.08, 0.1, 0.14, 0.96))
	draw_rect(box, Color("e8c547"), false, 2.0)
	var a := score(0)
	var b := score(1)
	draw_string(font, box.position + Vector2(0, 44), verdict().get_slice(",", 0), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 26, side_color(0 if a.sum > b.sum else 1) if not verdict().begins_with("Draw") else Color.WHITE)
	var rows := [["", "You", "Red"], ["Holding the objective", a.goal, b.goal], ["Enemy units destroyed", a.kills, b.kills], ["Unspent points", a.unspent, b.unspent], ["Total", a.sum, b.sum]]
	for i in rows.size():
		var y := 84 + i * 28 + (8 if i == 4 else 0)
		if i == 4: draw_line(box.position + Vector2(40, y - 22), box.position + Vector2(box.size.x - 40, y - 22), Color("4a5672"), 1.0)
		draw_string(font, box.position + Vector2(40, y), rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("9aa3b5") if i < 4 else Color.WHITE)
		draw_string(font, box.position + Vector2(260, y), str(rows[i][1]), HORIZONTAL_ALIGNMENT_RIGHT, 60, 16, Color("ffe066"))
		draw_string(font, box.position + Vector2(350, y), str(rows[i][2]), HORIZONTAL_ALIGNMENT_RIGHT, 60, 16, Color("ff7b6b"))
	draw_string(font, box.position + Vector2(0, 240), "R: play again    Esc: menu", HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 13, Color("9aa3b5"))

func draw_star(at: Vector2, color: Color) -> void:
	for ring in [[8.0, Color.BLACK], [6.5, color]]:
		var points := PackedVector2Array()
		for i in 10: points.append(at + Vector2.from_angle(-PI / 2 + i * PI / 5) * ring[0] * (1.0 if i % 2 == 0 else 0.45))
		draw_colored_polygon(points, ring[1])

# Percent chance for guns / for lasers and missiles.
func draw_badges(font: Font) -> void:
	for n in ([target] if phase == "oppfire" else (targets(sel) if phase == "paint" else seen(1))):
		var sol: Dictionary = units[sel].solve(g, tanks[n], units[n])
		# "--" means no weapon of that kind can fire.
		var able: Array = units[sel].arms(exposed(n)).filter(func(w): return units[sel].why_not(w, sol) == "") if sol.ok else []
		var guns: String = "%d%%" % Combat.chance(sol.gun) if able.any(func(w): return not Combat.shield_counts(w)) else "--"
		var energy: String = "%d%%" % Combat.chance(sol.energy) if able.any(func(w): return Combat.shield_counts(w)) else "--"
		var text := "%s / %s" % [guns, energy] if not able.is_empty() else "no shot"
		if not able.is_empty() and (units[sel].squad or units[n].squad or sol.has("house")): text = "%d%%" % Combat.chance(sol.energy)
		if sol.get("wet", false): text = "no shot"
		if phase == "paint":
			text = "paint %d%%" % Combat.chance(paint_odds(sel, n)) if paint_odds(sel, n) > 0 else "no paint"
		elif laying():
			text = "%d%%" % Combat.chance(units[sel].gun_need() if gun_round != "GLAD" else glad_need(n, "Stern", units[sel].gun_need())) if cannot_lob(sel, tanks[n].pos, gun_round) == "" and not (gun_round == "GLAD" and units[n].squad) else "no shot"
		elif not units[sel].may_fire_at(n): text = "not allowed"
		var box := Rect2(board.label_point(n) + Vector2(-36, -30 - seen(1).filter(func(o): return o < n and tanks[o].pos == tanks[n].pos).size() * 15), Vector2(72, 15))
		draw_rect(box, Color(0, 0, 0, 0.85))
		draw_string(font, box.position + Vector2(0, 12), text, HORIZONTAL_ALIGNMENT_CENTER, 72, 12, Color("999999") if text.begins_with("no") else Color.WHITE)

# The building being aimed at.
func draw_house_badge(font: Font) -> void:
	if phase != "fire" or bombard == Vector2i.ZERO or laying(): return
	draw_polyline(board.outline(bombard), Color("ff4438"), 3.0)
	var box := Rect2(center(bombard) + Vector2(-60, -44), Vector2(120, 15))
	draw_rect(box, Color(0, 0, 0, 0.85))
	draw_string(font, box.position + Vector2(0, 12), "building %d%%" % Combat.chance(units[sel].solve_house(g, bombard).gun), HORIZONTAL_ALIGNMENT_CENTER, 120, 12)

func hex_under(at: Vector2) -> Vector2i:
	return board.pick(at)

func weapon_lines(sol: Dictionary) -> Array:
	var u = units[sel]
	return u.arms(sol.get("squad", false)).map(func(w):
		var need: int = sol.energy if Combat.shield_counts(w) else sol.gun
		var why: String = u.why_not(w, sol)
		return "%s%s: %s" % ["" if w.mount == "Turret" else w.mount + " ", w.name, why if why != "" else "roll %d or less (%d%%)" % [clampi(need, 1, 9), Combat.chance(need)]])

func draw_tooltip(font: Font) -> void:
	for z in zones:
		if z[0].has_point(mouse):
			draw_popup(font, z[1], z[2])
			return
	if over_panel(mouse): return
	var c := hex_under(mouse)
	if c == Vector2i.ZERO: return
	var h := g.hex_at(c)
	var lines: Array = ["Hex %d,%d  %s, level %d" % [c.x, c.y, h.terrain, h.elev]]
	if g.buildings.has(c):
		var house = g.buildings[c]
		lines[0] = "Hex %d,%d  Buildings, level %d" % [c.x, c.y, h.elev]
		if house.fort_type > 0: lines.append("Installation type %d: shields %s, %d missile launcher%s" % [house.fort_type, "up" if house.gen else "DOWN", house.launchers, "" if house.launchers == 1 else "s"])
		elif g.screened(c): lines.append("Shielded by an installation: lasers and missiles at -10")
		lines.append("%d floor%s, armor %d each%s" % [house.standing, "" if house.standing == 1 else "s", house.armor, " (built with %d)" % house.floors if house.standing < house.floors else ""])
		if house.damaged(): lines.append("Armor left from floor 1 up: " + ", ".join(range(house.standing).map(func(r): return str(house.left(r)))))
		if phase == "fire" and sel < yours and not laying():
			var sol: Dictionary = units[sel].solve_house(g, c)
			lines.append("Firing at the building:" if can_shell(sel, c) else "No shot at the building")
			if can_shell(sel, c): lines.append_array(weapon_lines(sol))
	if c in zone: lines.append("Objective: 75 points for whoever holds it at the end")
	if not h.roads.is_empty(): lines.append("Road: 1 VP and limit 20 along it, whatever the terrain")
	if craters_seen(c) > 0: lines.append("Craters: %d, a grounded vehicle can be hull down" % craters_seen(c) if craters_seen(c) > 1 else "Crater: a grounded vehicle here is hull down")
	if g.mines.has(c): lines.append("Mines laid by %s%s" % ["both sides" if g.mines[c].size() > 1 else "you" if g.mines[c].has(0) else "Red", ", with a cleared path" if g.lanes.has(c) else ""])
	if g.buried.get(c, -1) == 0: lines.append("Your hidden minefield: Red does not know about it")
	if g.trails.has(c): lines.append("Path cut through the woods: a road to grav vehicles that follow it")
	if g.smoke.has(c): lines.append("Smoke: blocks sight, halves the speed limit")
	var step := range(6).filter(func(d): return Rules.neighbor(g.pos, d) == c)
	if step.is_empty():
		if g.walks(): lines.append("Terrain: closed" if h.terrain == "Lake" else "Terrain: %d movement (before slope)" % maxi(Rules.FOOT_COST[h.terrain], 2 if not h.edges.is_empty() else 0))
		elif g.level > 0: lines.append("Flying over it: 1 VP, speed limit %s" % ("75" if g.level == 2 else "20, plus slopes"))
		else: lines.append("Terrain: %d VP, speed limit %d (before slope)" % [Rules.TERRAIN[h.terrain][1], Rules.TERRAIN[h.terrain][0]])
	else:
		var info := g.entry(g.pos, c, step[0])
		var rise := ", slope %+d" % info.rise if info.rise else ""
		if g.walks(): lines.append("From %s: %s%s" % [names[sel], "closed" if info.get("barred", false) else "%d movement" % info.cost, rise])
		elif info.get("barred", false): lines.append("From %s: closed under water" % names[sel])
		else: lines.append("From %s: %d VP, speed limit %d%s%s" % [names[sel], info.cost, info.limit, ", cut path" if info.get("trail", false) else ", road" if info.road else "", rise])
	var r := Combat.distance(g.pos, c)
	var seen: bool = r == 0 or Combat.los(g, g.pos, c, g.lift())
	lines.append("Range %d from %s, line of sight %s" % [r, names[sel], "clear" if seen else "BLOCKED"])
	for n in total:
		if tanks[n].pos != c or n == sel or aboard(n) or unseen(n) or (units[n].squad and (units[n].destroyed or units[n].gone)): continue
		var state := " (destroyed)" if units[n].destroyed else (" PAINTED" if not units[n].painted_by.is_empty() else "")
		if not units[n].destroyed:
			if is_leader(n): state += " Centurion"
			if n in officer and n < yours: state += " naval officer"
			if units[n].veiled: state += " HIDDEN"
			if units[n].broke_on > 0: state += " WITHDRAWING"
		if units[n].squad: lines.append("%s%s  %d men, %s%s" % [title(n), state, units[n].men, units[n].heavy_text(), ", inside, floor %d" % tanks[n].floor if tanks[n].floor > 0 else ", in foxholes" if tanks[n].hull_down else ""])
		else: lines.append("%s%s  %s" % [title(n), state, "turret, armor %d" % (100 - units[n].hits.get("Turret", {}).size()) if units[n].fort != null else "ground vehicle, %s" % ("cannot move" if tanks[n].immobile or tanks[n].halted else "%d movement" % tanks[n].max_thrust) if units[n].ground else "velocity %d%s" % [tanks[n].velocity, ", UNDERWATER" if tanks[n].submerged() else ", " + Rules.LEVELS[tanks[n].level] if tanks[n].level > 0 else ""]])
		if not units[n].squad and not riders(n).is_empty(): lines.append("Carrying " + ", ".join(riders(n).map(func(r): return names[r])))
		if not units[n].destroyed and units[n].broke_on == 0 and units[n].fort == null: lines.append("Morale: holds on %d or less" % mini(9, morale_number(n)))
		if n < yours or units[n].destroyed: continue
		if not units[sel].big_gun().is_empty(): # it aims at hexes
			var why := cannot_lob(sel, c, "HAFE-I")
			lines.append("Artillery: %d or less (%d%%)" % [units[sel].gun_need(), Combat.chance(units[sel].gun_need())] if why == "" else "No artillery shot: " + why.to_lower().trim_suffix("."))
			continue
		var sol: Dictionary = units[sel].solve(g, tanks[n], units[n])
		if not sol.ok:
			lines.append("No shot" + (": underwater" if sol.get("wet", false) else ""))
			continue
		if sol.has("house"):
			lines.append("Fire goes at the building")
			if not g.buildings.has(c) or phase != "fire": lines.append_array(weapon_lines(sol))
			continue
		if sol.get("squad", false):
			lines.append("Base %d, targeting damage -%d, casualty roll -%d" % [sol.base, sol.damage, sol.die_less])
			lines.append_array(weapon_lines(sol))
			continue
		lines.append("Hits a floor by die roll, or the turret above %d" % units[n].fort.standing if units[n].fort != null else "Hits their bottom armor" if sol.below == 2 else "Hits their bottom armor on %d or less, otherwise %s" % [7 - sol.range, sol.side.to_lower()] if sol.below == 1 and sol.range < 7 else "Hits their %s armor" % sol.side.to_lower() if sol.below == 1 else "Hits their %s armor (turret on 1-%d)" % [sol.side, 7 if tanks[n].hull_down else 3])
		lines.append("Base %d, cover -%d, targeting damage -%d" % [sol.base, sol.cover, sol.damage])
		var why: Array = []
		if tanks[n].hull_down: why.append("hull down 2")
		if g.smoke.has(c): why.append("smoke 2")
		if not why.is_empty(): lines.append("Cover includes " + ", ".join(why))
		lines.append("No shields" if units[n].ground and units[n].fort == null else "Shield -%d (%s)" % [sol.shield, "target is painted" if sol.painted else "its bottom shield, not cannons" if sol.below > 0 else "not cannons"])
		if not sol.direct: lines.append("Indirect fire: missiles only")
		lines.append_array(weapon_lines(sol))
	var size := Vector2(340, lines.size() * 16 + 10)
	var at := mouse + Vector2(18, 18)
	if at.x + size.x > 1280: at.x = mouse.x - size.x - 12
	if at.y + size.y > 800: at.y = mouse.y - size.y - 12
	draw_rect(Rect2(at, size), Color(0.08, 0.1, 0.14, 0.95))
	for i in lines.size():
		draw_string(font, at + Vector2(8, 18 + i * 16), lines[i], HORIZONTAL_ALIGNMENT_LEFT, 330, 12)

func draw_popup(font: Font, title: String, text: String) -> void:
	var size := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, 300, 13) + Vector2(20, 36)
	size.x = 320
	var at := Vector2(minf(mouse.x, 1280 - size.x - 8), mouse.y - size.y - 10)
	draw_rect(Rect2(at, size), Color(0.08, 0.1, 0.14, 0.97))
	draw_rect(Rect2(at, size), Color("ff7b6b"), false, 1.0)
	draw_string(font, at + Vector2(10, 19), title, HORIZONTAL_ALIGNMENT_LEFT, 300, 14, Color("ffe066"))
	draw_multiline_string(font, at + Vector2(10, 38), text, HORIZONTAL_ALIGNMENT_LEFT, 300, 13)

# Amber: about to cause a grounding. Red: it can no longer be avoided.
func draw_warning(font: Font) -> void:
	if phase != "move" or done[sel] or units[sel].destroyed: return
	var now := [sel, g.pos, g.facing, g.velocity, g.vp, g.straight, g.moved, g.braked, g.immobile]
	if now != stuck_key:
		stuck_key = now
		stuck = not g.can_finish()
	var text := warning
	if text == "" and stuck:
		text = "%s cannot spend its last %d VP and must GROUND: %s." % [names[sel], g.vp, grounding_text()]
		if g.velocity > 0 and g.thrust > 0: text += " Press S to slow first (10 less each)."
		if not histories[sel].is_empty(): text += " Backspace undoes."
	if text == "": return
	var box := Rect2(150, 52, 760, 46)
	draw_rect(box, Color(0.45, 0.08, 0.06, 0.93) if warning == "" else Color(0.5, 0.33, 0.02, 0.95))
	draw_rect(box, Color("ffb454"), false, 2.0)
	draw_multiline_string(font, box.position + Vector2(12, 19), text, HORIZONTAL_ALIGNMENT_CENTER, 736, 14, 2)

func draw_armor(font: Font) -> void:
	draw_rect(Rect2(1054, 66, 226, 414), Color(0.08, 0.1, 0.14, 0.85))
	var i := 0
	var u = units[view]
	if u.squad:
		for k in range(8 - u.full, 8): # one box per man; the last four carry the missiles
			var at := Vector2(1074 + (k % 4) * 50, 96 + (k / 4) * 60)
			draw_rect(Rect2(at, Vector2(40, 44)), Color("cccccc") if k >= 8 - u.men else Color("d9534f"))
			if k >= (2 if u.mortars else 4) and not u.crew: draw_string(font, at + Vector2(0, 28), "MORT" if u.mortars else "TVLG", HORIZONTAL_ALIGNMENT_CENTER, 40, 11, Color.BLACK)
		draw_string(font, Vector2(1070, 236), "%d of %d men, %s" % [u.men, u.full, u.heavy_text()], HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
		return
	if u.fort != null: # the turret, and forty boxes to a floor
		draw_string(font, Vector2(1070, 81), "Turret", HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		for x in 10:
			for y in 22:
				draw_rect(Rect2(1070 + x * 9, 86 + y * 5.7, 8, 4.7), Color("d9534f") if u.is_hit("Turret", x, y) else Color("cccccc") if y < 10 else Color("707070") if y < 20 else Color("333333"))
		for row in u.fort.floors:
			var y: float = 240 + (u.fort.floors - 1 - row) * 24
			draw_string(font, Vector2(1062, y + 9), str(row + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
			for x in 40: draw_rect(Rect2(1074 + x * 4.9, y, 4.2, 12), Color("333333") if row >= u.fort.standing else Color("d9534f") if u.fort.lost.has(Vector2i(x, row)) else Color("cccccc"))
		return
	for side in Combat.SIDES:
		var o := Vector2(1070 + (i % 2) * 105, 86 + (i / 2) * 134)
		draw_string(font, o - Vector2(0, 5), side, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var rows: int = u.armor[side] / 10
		for x in 10:
			for y in rows + 12:
				var col := Color("cccccc") if y < rows else (Color("707070") if y < rows + 10 else Color("333333"))
				if u.is_hit(side, x, y): col = Color("d9534f")
				draw_rect(Rect2(o + Vector2(x * 9, y * 5.7), Vector2(8, 4.7)), col)
		if phase == "shift" and view == placing.t and placing.list[0].side == side:
			var row: int = u.top_row(side, placing.col)
			for shape_row in placing.list[0].shape:
				for dx in (shape_row if shape_row is Array else range(-(int(shape_row) / 2), int(shape_row) / 2 + 1)):
					var x: int = placing.col + int(dx)
					if x >= 0 and x <= 9 and row < rows + 12: draw_rect(Rect2(o + Vector2(x * 9, row * 5.7), Vector2(8, 4.7)), Color("ffb02e"))
				row += 1
		i += 1

func log_rows() -> int:
	return int((log_area().size.y - 6) / log_step())

func log_step() -> float:
	return 17.0 if big_log else 15.0

func scroll_log(by: int) -> void:
	log_back = clampi(log_back + by, 0, maxi(0, log_lines.size() - log_rows()))

# Headlines take the color of whoever is acting; damage inside a vehicle stands out.
func log_color(line: String) -> Color:
	if line.begins_with("====="): return Color("9fc4ff")
	if "DESTROYED" in line or "EXPLODES" in line or "wiped out" in line: return Color("ff5a4e")
	if " internal" in line: return Color("ffb02e")
	if " misses" in line or "nobody hurt" in line: return Color("8a93a6")
	if line.begins_with("  "): return Color("e6e9ef")
	if line.begins_with("Y"): return Color("ffe99a")
	if line.begins_with("R") and line.length() > 1 and (line[1] in "SCF" or line[1].is_valid_int() or line.begins_with("Red")): return Color("ffb3aa")
	return Color.WHITE

# Breaks entries at spaces to fit the panel. Lines that carry on are set in a little.
func wrap_log(font: Font, wide: float, size: int) -> void:
	if wide != log_wide:
		log_wide = wide
		log_lines = []
		log_done = 0
	while log_done < report.size():
		var entry: String = report[log_done]
		var color := log_color(entry)
		var lead := "  " if entry.begins_with("  ") else ""
		var line := lead
		for word in entry.strip_edges().split(" "):
			var longer: String = line + ("" if line.strip_edges() == "" else " ") + word
			if line.strip_edges() != "" and font.get_string_size(longer, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > wide:
				log_lines.append([line, color])
				longer = lead + "    " + word
				if log_back > 0: log_back += 1 # stay where the reader is
			line = longer
		log_lines.append([line, color])
		if log_back > 0: log_back += 1
		log_done += 1

# The newest lines at the bottom, unless scrolled back.
func draw_log(font: Font) -> void:
	var area := log_area()
	var size := 13 if big_log else 11
	draw_rect(area, Color(0.08, 0.1, 0.14, 0.93 if big_log else 0.85))
	wrap_log(font, area.size.x - 18, size)
	scroll_log(0)
	var last := log_lines.size() - log_back
	var recent := log_lines.slice(maxi(0, last - log_rows()), last)
	for n in recent.size():
		draw_string(font, area.position + Vector2(6, 14 + n * log_step()), recent[n][0], HORIZONTAL_ALIGNMENT_LEFT, area.size.x - 10, size, recent[n][1])
	if log_lines.size() > log_rows(): # scroll bar
		var tall := maxf(16, area.size.y * log_rows() / log_lines.size())
		var top := (area.size.y - tall) * (last - log_rows()) / float(log_lines.size() - log_rows())
		draw_rect(Rect2(area.end.x - 5, area.position.y + top, 3, tall), Color("ffe066") if log_back > 0 else Color("5b6888"))

# One-line version of the status card, keeping the numbers and messages needed while moving.
func draw_strip(font: Font) -> void:
	var u = units[sel]
	if u.squad:
		draw_squad(font, Rect2(10, 764, 920, 20))
		return
	var hurt: int = u.damage_report(g).filter(func(d): return d[2]).size()
	var text := "%s   Velocity %d   VP %d   Thrust %d/%d   Missiles %d   Systems hurt: %d" % [title(sel), g.velocity, g.vp, g.thrust, g.max_thrust, u.missiles_left(), hurt]
	if u.ground: text = "%s   Movement %d of %d   Missiles %d   Systems hurt: %d" % [title(sel), g.vp, g.max_thrust, u.missiles_left(), hurt]
	draw_rect(Rect2(10, 764, 920, 20), Color("1c2230"))
	draw_string(font, Vector2(18, 779), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	draw_string(font, Vector2(520, 779), g.log_text, HORIZONTAL_ALIGNMENT_LEFT, 405, 12, Color("ffe066"))

func draw_banner(font: Font) -> void:
	draw_rect(Rect2(0, 0, 1280, 42), Color("1c2230"))
	draw_string(font, Vector2(16, 28), "SET UP" if phase in ["lay", "hide"] else "TURN %d" % round_no if limit == 0 else "TURN %d/%d" % [round_no, limit], HORIZONTAL_ALIGNMENT_LEFT, -1, 20 if limit == 0 else 17)
	for i in PHASES.size():
		var box := Rect2(120 + i * 118, 7, 112, 28)
		var on: bool = ("fire" if phase in ["vulcan", "thor"] else (("fire" if placing.back in ["fire", "vulcan"] else "move") if phase == "shift" else ("move" if phase in ["oppfire", "held"] else ("init" if phase == "lead" else phase)))) == PHASES[i][0]
		draw_rect(box, Color("e8c547") if on else Color("333b4d"))
		draw_string(font, box.position + Vector2(0, 19), PHASES[i][1], HORIZONTAL_ALIGNMENT_CENTER, 112, 14, Color.BLACK if on else Color("9aa3b5"))
	var status := ""
	match phase:
		"thor": status = "Thor javelins arriving: aim them (%d of 3)" % javelins.size()
		"hide": status = "Hide your units: %d more" % to_hide
		"lay": status = "Hide your minefields: %d to place" % to_lay
		"init": status = roll_text.get_slice(":", 0) + ": you chose to move first" if early else roll_text
		"shift": status = "%s: place the hit (%d to go)" % [names[placing.a], placing.list.size()]
		"move": status = "Your movement: %s (%d of %d done)" % [names[sel], group.filter(func(n): return done[n]).size(), group.size()] + ("" if holds == 0 else ("  H: hold back" if can_hold() else "") + ("  N: next one early" if next_forward() >= 0 else ""))
		"lead": status = "You lead by %d point(s). Spend how many?" % advantage()
		"held": status = "Move %s's held platoon now?" % names[sel]
		"paint": status = "Painting laser: %s" % names[sel]
		"fire": status = ("Aim artillery: %s" if laying() else "Declare fire for %s") % names[sel]
		"vulcan": status = "%s: %d missile(s) hit. Engage how many? (0-%d)" % [names[sel], units[mover_shot[0]].incoming.size(), units[sel].vulcan.size() - 1]
		"oppfire": status = "Opportunity Fire: %s can fire on %s" % [names[sel], names[target]]
		"results": status = "Lay smoke, I then J to combine squads, or Space" if alive(0).any(func(n): return donor(n) >= 0) else "G: call fire from orbit, smoke, or Space" if arsenal(0).any(func(k): return not ROUNDS.has(k) and left_of(0, k) > 0) else "G: call artillery (%d left), smoke, or Space" % calls_left(0) if battery[0] > 0 and calls_left(0) > 0 else "Fire resolved. Lay smoke, or Space to go on"
		"over": status = "GAME OVER: " + report.back()
	draw_string(font, Vector2(715, 27), status, HORIZONTAL_ALIGNMENT_LEFT, 480, 15, Color("ffe066"))
	draw_rect(MENU_BUTTON, Color("4a5672") if MENU_BUTTON.has_point(mouse) else Color("333b4d"))
	draw_string(font, MENU_BUTTON.position + Vector2(0, 19), "Menu", HORIZONTAL_ALIGNMENT_CENTER, MENU_BUTTON.size.x, 14)

func draw_squad(font: Font, box: Rect2) -> void:
	var u = units[sel]
	draw_rect(box, Color("1c2230"))
	var where: String = "wiped out" if u.destroyed else ("aboard %s%s" % [names[u.riding], ", outside" if u.outside else ""] if aboard(sel) else ("concealed" if u.hiding == 2 else "going to ground" if u.hiding == 1 else "inside, floor %d of %d" % [g.floor, g.buildings[g.pos].standing] if g.floor > 0 and g.buildings.has(g.pos) else "in foxholes" if g.hull_down else "on foot"))
	var line := "%s, %s   Men %d of %d   %s   Movement %d   Morale %s" % [title(sel), where, u.men, u.full, u.heavy_text().capitalize(), g.vp, "broken" if u.broke_on > 0 else str(mini(9, morale_number(sel)))]
	draw_string(font, box.position + Vector2(8, 14), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffe066"))
	if box.size.y < 40:
		draw_string(font, box.position + Vector2(600, 14), g.log_text, HORIZONTAL_ALIGNMENT_LEFT, 310, 12, Color("ffe066"))
		return
	if u.crew:
		draw_string(font, box.position + Vector2(8, 31), "Got out of a wreck. Walks one hex a turn, and cannot fire, paint or spot. It can hide, enter buildings and ride in a vehicle.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		draw_string(font, box.position + Vector2(8, 47), "Once hidden it stays hidden: click it and press V in the Fire or End phase to get it moving again.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("9aa3b5"))
		draw_string(font, box.position + Vector2(8, 63), g.log_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffe066"))
		return
	draw_string(font, box.position + Vector2(8, 31), "Each turn: rifles (range 3, IWF %d, up to 3 attacks), %s, or paint (range 6, %d or less)." % [u.rating(), "mortars (range 20, ignore shields, over cover at painted or observed targets)" if u.mortars else "missiles (range 6)", maxi(1, u.paint_need())], HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	draw_string(font, box.position + Vector2(8, 47), "More attacks if the target has not moved. In the same hex it ignores cover and picks the weakest side.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("9aa3b5"))
	draw_string(font, box.position + Vector2(8, 63), g.log_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffe066"))

# Status of your active tank. Red text marks damage.
func draw_card(font: Font) -> void:
	var u = units[sel]
	if u.squad:
		draw_squad(font, Rect2(10, 713, 1040, 70))
		return
	var bad := Color("ff7b6b")
	var dim := Color("9aa3b5")
	draw_rect(Rect2(10, 713, 1040, 70), Color("1c2230"))
	var put := func(x: float, row: int, text: String, color: Color = Color.WHITE):
		draw_string(font, Vector2(x, 727 + row * 16), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)

	var state: String = "DESTROYED" if u.destroyed else ("underwater" if g.submerged() else "hull down" if g.hull_down else ("cannot move" if g.immobile or g.halted else "ground vehicle") if u.ground else "grounded" if g.grounded else "drifting" if g.adrift() else Rules.LEVELS[g.level] if g.level > 0 else "hovering")
	if u.fort != null: state = "DESTROYED" if u.destroyed else "shields up" if u.fort.gen else "SHIELDS DOWN"
	if sel in officer: state += ", naval officer" + ("" if officer_up(0) else " out")
	put.call(18, 0, "%s, %s" % [title(sel), state], bad if u.destroyed else Color("ffe066"))
	var nerve: String = "broken" if u.broke_on > 0 else str(mini(9, morale_number(sel)))
	put.call(18, 1, "Floors %d of %d   Launchers %d" % [u.fort.standing, u.fort.floors, u.fort.launchers] if u.fort != null else "Movement left %d%s   Morale %s" % [g.vp, " +road" if g.road_run and not g.road_bonus and not g.immobile and not g.halted else "", nerve] if u.ground else "Velocity %d   VP %d   Morale %s" % [g.velocity, g.vp, nerve])
	put.call(18, 2, "Paint %s" % ("OK" if u.can_paint() else "OUT") if u.fort != null else ("Movement %d of %d   Paint %s" % [g.max_thrust, g.base_thrust, "OK" if u.can_paint() else "OUT"]) if u.ground else "Thrust %d of %d   Paint %s" % [g.thrust, g.max_thrust, "OK" if u.can_paint() else "OUT"], bad if g.max_thrust < g.base_thrust else Color.WHITE)
	put.call(18, 3, g.log_text, Color("ffe066"))

	for k in u.weapons.size(): # up to eight weapons, in two columns
		var w: Dictionary = u.weapons[k]
		var place: String = {"Turret": "T", "Hull 1": "H1", "Hull 2": "H2"}[w.mount]
		var name: String = w.name if w.ammo < 0 else "%s, %d left" % [w.name.get_slice(" ", 0), w.ammo]
		if w.kind == "engineer": name = "Engineering" + ("" if g.gear else " off")
		put.call(212 + (k / 4) * 112, k % 4, "%s %s" % [place, name], bad if u.broken(w) else (dim if w.ammo == 0 or w.kind in ["ap", "engineer"] else Color.WHITE))

	var crew := [["Gunner", 10], ["Commander", 10], ["Driver", u.size_of("Driver")]]
	for i in 3 if u.fort == null else 2:
		var who: String = crew[i][0]
		var status: String = "dead" if u.boxes(who) >= crew[i][1] else ("unconscious" if u.out.has(who) else ("wounded" if u.lost(who) else "OK"))
		put.call(440, i, "%s: %s" % ["Centurion" if i == 1 and is_leader(sel) else who, status], Color.WHITE if status == "OK" else bad)
	put.call(440, 3, "To-hit penalty: -%d" % u.boxes("Targeting"), bad if u.lost("Targeting") else Color.WHITE)

	put.call(590, 0, "Armor left" if u.ground else "Armor left / shield", dim)
	put.call(722, 0, "" if u.fort != null else "Smoke %d   Dig %d" % [u.grenades, u.charges], bad if u.lost("Digging") else Color.WHITE)
	var i := 0
	for side in Combat.SIDES if u.fort == null else ["Turret"]:
		var left: int = u.armor[side] - u.hits.get(side, {}).size()
		var shield := ""
		if u.shield.has(side) and not u.ground:
			shield = " / %d" % (0 if u.both(side + " Shield") else u.shield[side])
		put.call(590 + (i % 2) * 125, 1 + i / 2, "%s %d%s" % [side, left, shield], Color.WHITE if left == u.armor[side] else bad)
		i += 1

	put.call(850, 0, "Damaged systems (hover)", dim)
	var list: Array = u.damage_report(g)
	if list.is_empty(): put.call(850, 1, "none")
	var at := Vector2(850, 743)
	for k in list.size():
		var item: Array = list[k]
		var wide := font.get_string_size(item[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		if at.x + wide > 1046:
			at = Vector2(850, at.y + 14)
		if at.y > 772 or (at.y > 770 and k < list.size() - 1 and at.x + wide > 985): # no room: fold the rest together
			var rest := list.slice(k)
			var label := "+%d more" % rest.size()
			at = Vector2(minf(at.x, 995), minf(at.y, 771))
			draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, bad)
			zones.append([Rect2(at.x - 2, at.y - 11, 55, 14), label, "\n".join(rest.map(func(r): return "%s: %s" % [r[0], r[1]]))])
			break
		draw_string(font, at, item[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, bad if item[2] else Color("ffb454"))
		zones.append([Rect2(at.x - 2, at.y - 11, wide + 4, 14), item[0], item[1]])
		at.x += wide + 10
