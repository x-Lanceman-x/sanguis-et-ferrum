# Simple opponent: tries every safe move this turn and keeps the best firing position.
extends RefCounted
const Rules = preload("res://rules.gd")
const Combat = preload("res://combat.gd")

static var fields: Array[StringName] = []
static func copy(g):
	var c = Rules.new()
	if fields.is_empty(): # looking these up is slow, and this runs thousands of times a turn
		for p in g.get_property_list():
			if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.name != "clock": fields.append(p.name)
	for name in fields: c.set(name, g.get(name))
	c.damage = g.damage.duplicate()
	c.path = g.path.duplicate()
	c.dry = true # no dice: a speeding hex only flags the plan as risky
	return c

# Weighs the damage each side could expect to do from here. "me" and "foe" are the two Combat records.
static func score(g, enemy, me, foe, sight: Dictionary, route := {}) -> float:
	var r := Combat.distance(g.pos, enemy.pos)
	if not sight.has(g.pos): sight[g.pos] = r == 0 or Combat.los(g, g.pos, enemy.pos, g.lift(), enemy.lift())
	var s := -2.0 * absi(g.velocity)
	var out: float = me.expected(quick(g, enemy, me, foe, r)) if sight[g.pos] else 0.0
	var armed: bool = me.arms(foe.squad and enemy.floor == 0).any(func(w): return w.ammo != 0 and not me.broken(w))
	if sight[g.pos] and (out > 0 or not armed): # seeing it from out of range is no better than not seeing it
		# Being outgunned never counts for more than having no shot at all, or Red would hide for good.
		s += maxf(-8, 1.6 * out - 0.8 * foe.expected(quick(enemy, g, foe, me, r))) - 1.5 * maxi(0, r - (14 if me.gun_ready() else 6))
		s += {"Front": 6, "Left": 0, "Right": 0, "Stern": -8}[Combat.side_hit(g, enemy)]
		if not g.goal.is_empty(): s -= g.pull * mini(60, g.goal.get(g.pos, 60))
		return s + 3 * Combat.cover_of(g)
	if not g.goal.is_empty(): return s - 18 - r - maxf(3, g.pull) * mini(60, g.goal.get(g.pos, 60))
	if not route.is_empty(): return s - 18 - 4.0 * route.get(g.pos, 200)
	return s - 18 - 4.0 * r # no shot: close in until one opens up, however slowly

# A firing solution without the slow line of sight check, which score() has already made.
static func quick(g, t, me, foe, r: int) -> Dictionary:
	var side := Combat.side_hit(t, g)
	if t.submerged() or g.submerged(): return {"range": r, "direct": false, "ok": false, "wet": true, "gun": 0, "energy": 0, "forward": false, "moved": false}
	if foe.squad and foe.hiding == 2 and r > 0: return {"range": r, "direct": false, "ok": false, "hidden": true, "squad": true, "gun": 0, "energy": 0, "forward": false, "moved": false}
	if t.floor > 0 and not t.fort and not (me.squad and foe.squad and Combat.face_to_face(g, t)): # shoot up the building instead
		var need: int = Combat.base_for(r) - me.boxes("Targeting")
		var wall: int = Combat.FORT_SHIELD if g.screened(t.pos) else 0
		return {"range": r, "direct": r <= 20, "ok": r <= 20, "house": true, "gun": need, "energy": need - wall, "moved": false, "forward": r == 0 or Combat.bearing(g, t.pos) <= 60.5}
	if foe.squad:
		var aim: int = Combat.base_for(r) - me.boxes("Targeting")
		return {"range": r, "direct": r <= 20, "ok": r <= 20, "squad": true, "die_less": Combat.cover_of(t), "gun": aim, "energy": aim, "moved": t.has_moved(), "forward": r == 0 or Combat.bearing(g, t.pos) <= 60.5}
	var gun: int = Combat.base_for(r) - Combat.cover_of(t) - me.boxes("Targeting")
	var below := Combat.from_below(g, t)
	return {"range": r, "direct": r <= 20, "ok": r <= 20, "gun": gun, "below": below, "energy": gun - foe.shielding("Bottom" if below > 0 else side), "moved": t.has_moved(), "forward": Combat.off_nose(g, Combat.toward(g, t)) <= 60.5}

# VP cost from every hex to the nearest one with a clear shot at the enemy, over the real terrain.
# Used when a vehicle has gone some turns without firing: it may be stuck behind a hill.
static func route_to_shot(g, enemy, me, foe) -> Dictionary:
	var reach := 0
	for w in me.arms(foe.squad and enemy.floor == 0):
		if w.ammo != 0 and not me.broken(w): reach = maxi(reach, w.range)
	if me.gun_ready(): reach = 20
	if foe.squad and foe.hiding == 2: reach = 0 # it has to walk right onto a concealed squad
	var cost := {}
	var rings := {0: []}
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			var c := Vector2i(x, y)
			var r := Combat.distance(c, enemy.pos)
			if r <= reach and (r == 0 or Combat.los(g, c, enemy.pos, g.lift(), enemy.lift())):
				if g.walks() and g.hex_at(c).terrain == "Lake": continue
				cost[c] = 0
				rings[0].append(c)
	return spread(g, cost, rings)

# Fills in the cost of reaching the starting hexes from everywhere else.
static func spread(g, cost: Dictionary, rings: Dictionary) -> Dictionary:
	var at := 0
	while at <= rings.keys().max():
		for to in rings.get(at, []):
			if cost[to] < at: continue
			for d in 6:
				var from := Rules.neighbor(to, d)
				if from.x < 1 or from.x > g.width or from.y < 1 or from.y > g.height: continue
				var info: Dictionary = g.entry(from, to, (d + 3) % 6)
				if info.get("barred", false): continue
				var total: int = at + maxi(1, info.cost) + (8 if g.mined(to, d) else 0)
				if total >= cost.get(from, 9999): continue
				cost[from] = total
				if not rings.has(total): rings[total] = []
				rings[total].append(from)
		at += 1
	return cost

# Tries staying at this height, and one level up or down where that could make sense: up to cross open country, down to fight.
static func plan(g, enemy, me, foe, route := {}) -> Dictionary:
	var best := fly(g, enemy, me, foe, route)
	if not g.high_flight or g.thrust < 1: return best
	var steps: Array = [-1] if g.level > 0 else []
	if g.level == 0 and me.big_gun().is_empty() and (Combat.distance(g.pos, enemy.pos) > 10 or not route.is_empty()): steps.append(1)
	for step in steps:
		var other = copy(g)
		other.shift_level(step)
		if other.level == g.level or other.risk: continue
		var idea := fly(other, enemy, me, foe, route)
		if not idea.is_empty() and (best.is_empty() or idea.score > best.score):
			best = idea
			best["climb"] = step
	return best

static func fly(g, enemy, me, foe, route := {}) -> Dictionary:
	var sight := {}
	var best := {}
	var top := -INF
	for gain in range(0, g.thrust + 1):
		var start = copy(g)
		for i in gain: start.accelerate()
		if absi(start.velocity) > (6 if g.level == 0 else 8): break
		if g.level > 0 and gain < g.thrust and start.velocity < 4: continue # no point in dawdling up there
		var queue := [[start, []]]
		var seen := {}
		while not queue.is_empty():
			var node: Array = queue.pop_front()
			var v = node[0]
			if v.vp == 0:
				for brake in range(0, v.thrust + 1):
					var end = copy(v)
					for i in brake: end.decelerate()
					if end.velocity < 0: break
					end.hull_down = end.level == 0 and end.velocity == 0 and end.max_thrust > 2 and (end.crater_free(end.pos) or can_dig(end, me)) # it can dig in here
					var s := score(end, enemy, me, foe, sight, route)
					if s > top:
						top = s
						best = {"gain": gain, "path": node[1], "brake": brake, "nest": end.hull_down, "score": s}
				continue
			for act in ["move", "left", "right"]:
				if act != "move" and not v.can_turn(-1 if act == "left" else 1): continue
				# In flight a fast vehicle has far more places to go, so it only looks at ways forward.
				if act != "move" and v.level > 0 and Combat.off_nose_at(posmod(v.facing + (-1 if act == "left" else 1), 6), Combat.point(enemy.pos) - Combat.point(v.pos)) > 95: continue
				var next = copy(v)
				_do(next, act)
				var key := [next.pos, next.facing, next.vp, next.straight]
				if next.risk or seen.has(key) or (next.pos == v.pos and next.facing == v.facing): continue
				seen[key] = true
				queue.append([next, node[1] + [act]])
	return best

# Forced withdrawal: the quickest reasonably safe way off the map over the home edge.
# Speeding is allowed when it beats grounding, but every expected point of damage counts against it.
static func retreat(g) -> Dictionary:
	var best := {}
	var least := INF
	for gain in range(g.thrust, -1, -1):
		if gain > 0 and g.velocity + gain > 20: continue
		var v: int = g.velocity + gain
		var t = copy(g)
		t.velocity = v
		var need: int = t.turn_need()
		var known := {} # [hex, direction] -> [cost, expected damage]
		# hex, facing, VP, straight, moved, expected damage, path
		var queue := [[g.pos, g.facing, absi(v), 0, false, 0.0, []]]
		var seen := {}
		var at := 0
		while at < queue.size():
			var s: Array = queue[at]
			at += 1
			if s[2] <= 0:
				for brake in g.thrust - gain + 1:
					if brake > 0 and v - brake < 0: break
					var cost: float = s[5] / 8.0 + away(t, s[0], s[1], v - brake)
					if cost < least:
						least = cost
						best = {"gain": gain, "path": s[6], "brake": brake}
				continue
			var dir: int = s[1] if v > 0 else (s[1] + 3) % 6
			var to := Rules.neighbor(s[0], dir)
			if t.is_exit(to):
				if s[5] / 8.0 < least:
					least = s[5] / 8.0
					best = {"gain": gain, "path": s[6] + ["move"], "brake": 0}
				continue
			var next: Array = []
			var step := hazard(t, s[0], dir, known)
			if not step.is_empty() and (step[0] <= s[2] or not s[4]):
				next.append([to, s[1], maxi(0, s[2] - step[0]), mini(s[3] + 1, need), true, s[5] + step[1], s[6] + ["move"]])
			if not g.driver_out and ((g.still and not s[4]) or s[3] >= need):
				for side in [[-1, "left", g.no_left], [1, "right", g.no_right]]:
					var f := posmod(s[1] + side[0], 6)
					if not side[2] and (off_course(t, f) < 2 or off_course(t, f) < off_course(t, s[1])):
						next.append([s[0], f, s[2], 0, s[4], s[5], s[6] + [side[1]]])
			for n in next:
				var key := [n[0], n[1], n[2], n[3], n[4]]
				if seen.get(key, INF) <= n[5]: continue
				seen[key] = n[5]
				queue.append(n)
	return best

# Turns of 60 degrees needed before it heads for the home edge.
static func off_course(g, facing: int) -> int:
	var want := [4, 5] if g.exit_dx < 0 else [1, 2]
	return want.map(func(w): return mini(posmod(facing - w, 6), posmod(w - facing, 6))).min()

# VP cost and expected speeding damage of a step, or [] off the map.
static func hazard(g, from: Vector2i, dir: int, known: Dictionary) -> Array:
	var key := [from, dir]
	if not known.has(key):
		var to := Rules.neighbor(from, dir)
		if to.x < 1 or to.x > g.width or to.y < 1 or to.y > g.height: known[key] = []
		else:
			var info: Dictionary = g.entry(from, to, dir)
			var over: int = absi(g.velocity) - info.limit
			var fail := 0.9 if g.driver_out else 1.0 - Combat.chance(5 - ceili(over / 2.0)) / 100.0
			known[key] = [info.cost, (over * 10 * fail if over > 0 else 0.0) + (13.0 if g.mined(to, (dir + 3) % 6) else 0.0)]
	return known[key]

# Rough number of further turns to get off the map from here.
static func away(g, pos: Vector2i, facing: int, v: int) -> float:
	var end = Rules.new() # just for its turning table
	end.velocity = v
	var need: int = end.turn_need()
	var columns: int = pos.x if g.exit_dx < 0 else g.width + 1 - pos.x
	var cost: float = 1 + (columns + off_course(g, facing) * (2 + 2 * need)) / (maxi(0, v) + 3.0)
	# The next few hexes are forced, so look for what is waiting there.
	var c := pos
	for i in need if v > 0 else 0:
		var to := Rules.neighbor(c, facing)
		if g.is_exit(to): break
		if to.x < 1 or to.x > g.width or to.y < 1 or to.y > g.height: return cost + v * 10 / 8.0
		cost += maxi(0, v - g.entry(c, to, facing).limit) * 0.6
		c = to
	return cost

# Every hex a squad can reach this turn: hex -> [movement points left, steps].
static func strides(g) -> Dictionary:
	if g.floor > 0: return {g.pos: [0, []]}
	var seen := {g.pos: [g.vp, [], g.wheeled and g.road_run]} # the last is whether the Road Bonus is still open
	var queue := [g.pos]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		var here: Array = seen[c]
		if here[0] <= 0 and (not here[2] or here[1].is_empty()): continue
		for d in 6:
			var to := Rules.neighbor(c, d)
			if here[0] > 0 and g.is_exit(to): return {to: [0, here[1] + ["go%d" % d]]} # off and away
			if to.x < 1 or to.x > g.width or to.y < 1 or to.y > g.height or g.mined(to, (d + 3) % 6): continue
			var info: Dictionary = g.entry(c, to, d)
			var extra: bool = here[2] and info.road and not here[1].is_empty() and info.cost > here[0]
			if info.barred or (here[0] <= 0 and not extra) or (info.cost > here[0] and c != g.pos and not extra): continue
			var left: int = maxi(0, here[0] - info.cost)
			if seen.has(to) and seen[to][0] >= left: continue
			seen[to] = [left, here[1] + ["go%d" % d], here[2] and info.road and not extra]
			queue.append(to)
	return seen

# Walking cost to the home edge from every hex that can reach it.
static func way_out(g) -> Dictionary:
	var edge := {}
	var rings := {0: []}
	for y in range(1, g.height + 1):
		var c := Vector2i(1 if g.exit_dx < 0 else g.width, y)
		if g.hex_at(c).terrain == "Lake": continue
		edge[c] = 0
		rings[0].append(c)
	return spread(g, edge, rings)

# A squad heads for the nearest place it can shoot from, liking cover; a broken one heads home.
static func march(g, enemy, me, foe) -> Dictionary:
	var field := {}
	if g.exit_dx != 0:
		field = way_out(g)
	elif not g.goal.is_empty(): field = g.goal
	else: field = route_to_shot(g, enemy, me, foe)
	var best := {"gain": 0, "path": [], "brake": 0}
	var top := -INF
	var options := strides(g)
	for c in options:
		if g.is_exit(c): return {"gain": 0, "path": options[c][1], "brake": 0}
		var s: float = -4.0 * field.get(c, 200)
		if g.exit_dx == 0:
			var end = copy(g)
			end.pos = c
			end.hull_down = end.floor == 0 and end.crater_free(c)
			if end.buildings.has(c): s += 5 # somewhere to hole up
			s += 3 * Combat.cover_of(end)
			if not g.goal.is_empty(): s += me.expected(me.solve(end, enemy, foe))
			elif field.get(c, 200) == 0: s += 10 + me.expected(me.solve(end, enemy, foe))
		s -= 0.1 * options[c][1].size()
		if s > top:
			top = s
			best.path = options[c][1]
	return best

# Ground vehicles: weigh every hex in reach, facing the enemy as squarely as the hexsides allow.
static func drive(g, enemy, me, foe, stale := false) -> Dictionary:
	var sight := {}
	var best := {"gain": 0, "path": [], "brake": 0}
	var top := -INF
	var options := strides(g)
	var reach := 0
	for w in me.arms(foe.squad and enemy.floor == 0):
		if w.ammo != 0 and not me.broken(w): reach = maxi(reach, w.range)
	if foe.squad and foe.hiding == 2: reach = 0
	for c in options: sight[c] = c == enemy.pos or Combat.los(g, c, enemy.pos, 0, enemy.lift())
	# The slow search for a way round is only needed when nothing in reach has a shot.
	var shots := options.keys().filter(func(c): return sight[c] and Combat.distance(c, enemy.pos) <= reach)
	var route := {} if not g.goal.is_empty() or (not stale and not shots.is_empty()) else route_to_shot(g, enemy, me, foe)
	for c in shots if route.is_empty() and g.goal.is_empty() else options.keys():
		var end = copy(g)
		end.pos = c
		end.hull_down = (g.hull_down and c == g.pos) or end.crater_free(c)
		if c != g.pos: # as if it had driven there
			end.came = Rules.neighbor(c, (int(options[c][1].back().substr(2)) + 3) % 6)
			end.arrived = Rules.clock + 1
		var angles := {}
		if g.immobile or g.driver_out: angles[g.facing] = 0.0
		else:
			for f in 6:
				end.facing = f
				angles[f] = Combat.off_nose(end, Combat.toward(end, enemy))
		var least: float = angles.values().min()
		for f in angles:
			if angles[f] > least + 1: continue
			end.facing = f
			var s: float = score(end, enemy, me, foe, sight, route) - 0.05 * options[c][1].size()
			if s > top:
				top = s
				best.path = options[c][1] + (["face%d" % f] if angles.size() > 1 else [])
	return best

# Which floor a Red squad wants to be on: 0 to get out, -1 to leave things as they are.
# "foes" is a list of [Rules, Combat] pairs.
static func roost(g, me, foes: Array, idle: int) -> int:
	if not g.buildings.has(g.pos): return -1
	var house = g.buildings[g.pos]
	if g.exit_dx != 0: return 0 if g.floor > 0 else -1
	for row in g.floor: # get out before it comes down
		if house.left(row) <= house.armor / 5: return 0
	if g.floor == 0 and (g.has_moved() or g.vp < g.paces() or house.left(0) <= house.armor / 3): return -1
	var worth := func(level: int) -> float:
		var t = copy(g)
		t.floor = level
		var top := 0.0
		for f in foes: top = maxf(top, me.expected(me.solve(t, f[0], f[1])))
		return top
	var now: float = worth.call(g.floor)
	var best := -1
	var most := now + 0.5
	for level in (range(1, mini(3, house.standing) + 1) if g.floor == 0 else range(maxi(1, g.floor - 1), mini(house.standing, g.floor + 1) + 1)):
		var w: float = worth.call(level)
		if g.floor == 0:
			if w == 0 and idle > 4: continue # nothing to shoot from here: go and find the enemy instead
			w += 1.5 # walls are worth having
		if level != g.floor and w > most:
			most = w
			best = level
	if g.floor > 0 and best < 0 and now == 0 and idle > 4: return 0
	return best

static func can_dig(g, me) -> bool:
	return me.can_dig() and g.max_thrust > 2 and not g.immobile and g.hex_at(g.pos).terrain != "Lake"

static func _do(g, act: String) -> void:
	if act.begins_with("face"): g.facing = int(act.substr(4))
	elif act.begins_with("go"):
		g.facing = int(act.substr(2))
		g.move()
	elif act == "move": g.move()
	else: g.turn(-1 if act == "left" else 1)
