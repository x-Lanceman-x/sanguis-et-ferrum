# Vehicle construction: the rulebook's design rules, custom vehicle files and how a design is put together as a model.
# No graphics here. Custom vehicles are one file each in user://vehicles, named after the vehicle. A file holds only the
# choices made; mass, thrust and points are always worked out here, so a file cannot claim numbers it has not paid for.
extends RefCounted
const Maps = preload("res://maps.gd")
const FOLDER = "user://vehicles"
const FORMAT = 1
const BIGGEST_FILE = 65536
const SIDES = ["Front", "Right", "Left", "Stern", "Bottom", "Turret"]
const SHIELDED = ["Front", "Right", "Left", "Stern", "Bottom"]
const MOUNTS = ["Turret", "Hull 1", "Hull 2"]
const GEAR = "Engineering Attachment" # fills a place in each hull mount, so its own mount is just "Hull"
const TOP_ENGINE = 2500
const TOP_ARMOR = 100
const TOP_SHIELD = 140
const MOST_WEAPONS = 8
const MOST_BALLISTIC = 2
const MOST_CALIBER = 300
const GROUND_MASS = 100
const GROUND_SPEED = 8
const SHIELD_POWER = {0: 0, 10: 1, 20: 2, 30: 4, 40: 6, 50: 12, 60: 24, 70: 48, 80: 96, 90: 182, 100: 264, 110: 528, 120: 1056, 130: 2112, 140: 4228}
# name: [power, mass, cost]. The 1.5/2 laser is not in the rulebook's table; its figures fit the Reginus exactly.
const WEAPONS = {"1.5/1 Laser": [2, 2, 24000], "1.5/2 Laser": [4, 4, 48000], "1.5/3 Laser": [5, 5, 60000], "1.5/4 Laser": [7, 7, 83000], "1.5/5 Laser": [8, 8, 96000], "1.5/6 Laser": [10, 10, 120000],
	"3/6 Laser": [15, 15, 180000], "5/6 Laser": [19, 19, 228000], "7.5/6 Laser": [23, 23, 276000], "AP Laser": [5, 5, 60000],
	"25mm": [1, 14, 67500], "50mm": [3, 43, 216000], "100mm": [4, 47, 234000], "150mm": [5, 66, 330000], "200mm": [9, 106, 528000],
	"MDC-8": [6, 22, 168000], "MDC-10": [11, 42, 250000], "MDC-12": [12, 46, 300000],
	"SMLM 1": [0, 3, 10000], "SMLM 2": [0, 6, 20000], "TVLG 2": [0, 3, 10000], "TVLG 4": [0, 6, 20000], "TVLG 6": [0, 9, 30000], "TVLG 12": [0, 18, 60000],
	"Vulcan-1": [5, 5, 20000], "Vulcan-2": [8, 8, 30000], "Vulcan-3": [12, 12, 46000], "Vulcan-4": [15, 15, 60000],
	"GPE-1A Cannon": [18, 112, 1056000], "GPA5 Cannon": [18, 112, 1056000], GEAR: [30, 30, 150000]}
# What the model is made of. "" lets the game choose and "none" leaves the place empty.
const LOOKS = {
	"grav": {"hull": ["hull_scout", "hull_lance", "hull_medium", "hull_heavy", "hull_carrier"], "gear": ["nacelle_small", "nacelle_medium", "nacelle_large", "skid"], "engine": ["engine_single", "engine_twin", "engine_triple"]},
	"ground": {"hull": ["hull_ground_light", "hull_ground_medium", "hull_ground_heavy", "hull_ground_carrier"], "gear": ["wheel_small", "wheel_large", "track_short", "track_long", "track_wide"], "engine": ["engine_single", "engine_twin", "engine_triple", "rear_ramp"]},
	"both": {"turret": ["turret_dome", "turret_small", "turret_medium", "turret_large", "turret_missile"], "deck": ["none", "stowage", "intake", "sensor_mast", "sensor_dish"], "fin": ["none", "fin", "smoke_launcher"], "mast": ["none", "sensor_mast", "sensor_dish"]}}
# Hull outlines from art_src/make_kit.py, as [y, wb, wm, wt, z0, zm, z1], then where the launchers sit. They put hull weapons on the shoulders.
const HULLS = {
	"hull_scout": [[[.5,.05,.1,.045,.07,.1,.12],[.17,.16,.25,.12,.02,.11,.2],[-.22,.18,.28,.14,.02,.12,.22],[-.44,.12,.2,.1,.05,.12,.19]], -.14],
	"hull_lance": [[[.68,.03,.07,.03,.06,.085,.1],[.3,.12,.2,.09,.02,.1,.175],[-.2,.16,.25,.12,.02,.11,.205],[-.52,.1,.17,.08,.05,.11,.18]], -.26],
	"hull_medium": [[[.6,.09,.17,.08,.06,.1,.13],[.27,.21,.32,.17,.02,.13,.24],[-.25,.23,.35,.19,.02,.14,.27],[-.53,.17,.28,.14,.05,.15,.23]], -.24],
	"hull_heavy": [[[.66,.15,.25,.13,.06,.11,.16],[.36,.27,.4,.22,.01,.15,.29],[-.3,.3,.44,.26,.01,.17,.33],[-.6,.24,.37,.2,.04,.18,.29]], -.3],
	"hull_carrier": [[[.62,.12,.21,.1,.07,.13,.16],[.24,.24,.34,.2,.02,.17,.33],[-.48,.26,.36,.22,.02,.19,.38],[-.6,.24,.33,.2,.04,.19,.36]], -.02],
	"hull_ground_light": [[[.48,.12,.21,.1,.11,.16,.18],[.18,.14,.27,.15,.08,.18,.27],[-.3,.14,.28,.17,.08,.18,.29],[-.44,.12,.24,.14,.11,.18,.26]], -.2],
	"hull_ground_medium": [[[.6,.15,.28,.14,.13,.19,.22],[.26,.18,.36,.2,.08,.21,.32],[-.42,.18,.37,.22,.08,.21,.34],[-.55,.15,.33,.18,.12,.21,.31]], -.26],
	"hull_ground_heavy": [[[.66,.19,.35,.19,.14,.21,.26],[.34,.22,.43,.26,.08,.23,.37],[-.46,.22,.44,.28,.08,.23,.4],[-.62,.19,.39,.23,.12,.23,.36]], -.3],
	"hull_ground_carrier": [[[.6,.15,.27,.13,.13,.2,.24],[.3,.18,.35,.22,.08,.22,.4],[-.46,.18,.36,.24,.08,.23,.44],[-.56,.17,.33,.22,.12,.23,.42]], 0.0]}
const PART = {"1.5/1 Laser": "laser_15", "1.5/2 Laser": "laser_15", "1.5/3 Laser": "laser_15", "1.5/4 Laser": "laser_15", "1.5/5 Laser": "laser_15", "1.5/6 Laser": "laser_30", "3/6 Laser": "laser_30", "5/6 Laser": "laser_50", "7.5/6 Laser": "laser_75",
	"25mm": "gun_25", "50mm": "gun_50", "100mm": "gun_100", "150mm": "gun_150", "200mm": "gun_200", "AP Laser": "laser_ap"}
static var shipped := {} # the canon vehicles
static var trouble: Array = [] # custom files that could not be used, a line each

# ---- Designs

static func blank(ground := false) -> Dictionary:
	var d := {"drive": "ground" if ground else "grav", "engine": 400 if ground else 1500, "armor": {}, "shield": {}, "weapons": [], "infantry": false, "digging": not ground, "look": {}}
	for side in SIDES: d.armor[side] = 20 if ground else 40
	for side in SHIELDED: d.shield[side] = 0 if ground else 40
	for place in ["hull", "gear", "engine", "turret", "deck", "fin", "mast"]: d.look[place] = "none" if place in ["deck", "fin", "mast"] else ""
	return d

static func kind_of(name: String) -> String:
	if name.ends_with("Laser"): return "ap" if name == "AP Laser" else "laser"
	if name.ends_with("mm"): return "gauss"
	for pair in [["MDC", "mdc"], ["TVLG", "tvlg"], ["SMLM", "smlm"], ["Vulcan", "vulcan"], ["GP", "arty"]]: if name.begins_with(pair[0]): return pair[1]
	return "engineer"

# Where a weapon may go.
static func mounts_for(name: String) -> Array:
	match kind_of(name):
		"vulcan", "arty": return ["Turret"]
		"engineer": return ["Hull"]
	return MOUNTS

static func parts_for(drive: String, place: String) -> Array:
	return LOOKS[drive][place] if LOOKS[drive].has(place) else LOOKS.both[place]

static func engine_mass(rating: int, ground: bool) -> int:
	var m := 1 if rating <= 450 else (rating - 400) / 50 if rating <= 1200 else 16 + (rating - 1200) / 25
	return m * 5 if ground else m

static func part_of(n: int, share: int) -> int: # n divided by share, rounded up
	return (n + share - 1) / share

# The construction worksheet: every line as [name, power, mass, cost], and what they come to.
# Prices follow the published vehicles, which pay half the engine table's price and 1,000 a ton for the turret.
static func worksheet(d: Dictionary) -> Dictionary:
	var ground: bool = d.drive == "ground"
	var lines: Array = [["Engine, %d" % d.engine, 0, engine_mass(d.engine, ground), int(d.engine * (25 if ground else 250))]]
	var power := 0
	var mass := 0
	var price := 0
	for side in SHIELDED:
		var s: int = 0 if ground else d.shield[side]
		if s > 0:
			power += SHIELD_POWER[s]
			mass += 2
			price += s * 500
	if not ground: lines.append(["Shields", power, mass, price])
	var plates := 0
	for side in SIDES: plates += d.armor[side]
	lines.append(["Armor, %d points" % plates, 0, plates / 10, plates * 5])
	power = 0
	mass = 0
	price = 0
	var turreted := 0
	for w in d.weapons:
		var row: Array = WEAPONS[w.name]
		power += row[0]
		mass += row[1]
		price += row[2]
		if w.mount == "Turret": turreted += row[1]
	lines.append(["Weapons", power, mass, price])
	var turret := maxi(1, part_of(turreted, 20))
	lines.append(["Turret", 1, turret, turret * 1000])
	var so_far: int = lines.reduce(func(sum, l): return sum + l[2], 0) # digging cannons go by this
	lines.append(["Crew and targeting", 3, 3, 300])
	if d.infantry: lines.append(["Infantry squad", 8, 8, 800])
	if not ground:
		var all: int = lines.reduce(func(sum, l): return sum + l[2], 0)
		lines.append(["Grav drive", all, part_of(all, 100), all * 500])
	if d.digging: lines.append(["Digging cannons", part_of(so_far, 20), part_of(so_far, 10), part_of(so_far, 10) * 100])
	var out := {"lines": lines, "power": 0, "mass": 0, "cost": 0}
	for l in lines:
		out.power += l[1]
		out.mass += l[2]
		out.cost += l[3]
	out["spare"] = d.engine - out.power
	out["thrust"] = maxi(0, floori(out.spare / float(out.mass) + 0.5))
	if ground: out.thrust = mini(out.thrust, GROUND_SPEED)
	out["points"] = part_of(out.cost, 100000)
	out["places"] = d.weapons.reduce(func(sum, w): return sum + (2 if w.name == GEAR else 1), 0)
	out["type"] = class_of(d, out.mass)
	return out

# Named the way the books name theirs, going by mass.
static func class_of(d: Dictionary, mass: int) -> String:
	var ground: bool = d.drive == "ground"
	if d.weapons.any(func(w): return kind_of(w.name) == "arty"): return "Grav Artillery Vehicle"
	var weight: String = ("Light" if mass < 45 else "Medium" if mass < 85 else "Heavy") if ground else ("Light" if mass < 165 else "Medium" if mass < 310 else "Heavy")
	if d.weapons.any(func(w): return w.name == GEAR): return weight + " Grav Armored Engineer Vehicle"
	if d.infantry: return weight + (" Ground APC" if ground else " Grav Armored Personnel Carrier")
	return weight + (" Ground Tank" if ground else " Grav Tank")

# Every rule the design breaks, in words. Empty means it can be built.
static func problems(d: Dictionary) -> Array:
	var list: Array = []
	var w := worksheet(d)
	var ground: bool = d.drive == "ground"
	if w.spare < 0: list.append("Its systems need %d more power than the engine gives." % -w.spare)
	elif w.thrust < 1: list.append("There is too little power left over to move it.")
	if ground and w.mass > GROUND_MASS: list.append("Ground vehicles cannot weigh more than %d tons." % GROUND_MASS)
	if w.places > MOST_WEAPONS: list.append("It has %d weapon systems; the most is %d." % [w.places, MOST_WEAPONS])
	var count := {}
	var caliber := 0
	for gun in d.weapons:
		var kind := kind_of(gun.name)
		count[kind] = count.get(kind, 0) + 1
		if kind == "gauss": caliber += int(gun.name)
		if not gun.mount in mounts_for(gun.name): list.append("The %s cannot go in %s." % [gun.name, gun.mount])
	if count.get("gauss", 0) + count.get("mdc", 0) > MOST_BALLISTIC: list.append("No more than two Gauss cannons and mass drivers together.")
	if caliber > MOST_CALIBER: list.append("Its Gauss cannons add up to %dmm; the most is %dmm." % [caliber, MOST_CALIBER])
	for pair in [["vulcan", "Vulcan"], ["arty", "artillery gun"], ["engineer", "engineering attachment"]]:
		if count.get(pair[0], 0) > 1: list.append("Only one %s." % pair[1])
	if ground and count.has("engineer"): list.append("Only grav vehicles take the engineering attachment.")
	return list

# ---- What the game plays with

static func spec(d: Dictionary) -> Dictionary:
	var w := worksheet(d)
	var out := {"type": w.type, "mass": w.mass, "engine": d.engine, "thrust": w.thrust, "points": w.points, "cost": w.cost, "infantry": d.infantry, "digging": d.digging, "armor": d.armor.duplicate(), "shield": {}, "custom": true}
	if d.drive == "ground": out["drive"] = "ground"
	else: for side in SHIELDED: out.shield[side] = d.shield[side] / 10
	out.merge(recipe(d, w))
	return out

# Fills in whatever parts were left to the game.
static func choose_look(d: Dictionary, w := {}) -> Dictionary:
	if w.is_empty(): w = worksheet(d)
	var ground: bool = d.drive == "ground"
	var on_top: Array = d.weapons.filter(func(g): return g.mount == "Turret")
	var load: int = on_top.reduce(func(sum, g): return sum + WEAPONS[g.name][1], 0)
	var out := {"deck": "none", "fin": "none", "mast": "none"}
	if ground:
		out["hull"] = "hull_ground_carrier" if d.infantry else "hull_ground_light" if w.mass < 45 else "hull_ground_medium" if w.mass < 85 else "hull_ground_heavy"
		out["gear"] = "wheel_small" if w.mass < 40 else "wheel_large" if w.mass < 60 else "track_long" if w.mass < 90 else "track_wide"
		out["engine"] = "rear_ramp" if d.infantry else "engine_single" if d.engine < 350 else "engine_twin" if d.engine < 600 else "engine_triple"
	else:
		out["hull"] = "hull_carrier" if d.infantry else "hull_scout" if w.mass < 125 else "hull_lance" if w.mass < 180 else "hull_medium" if w.mass < 310 else "hull_heavy"
		out["gear"] = "nacelle_small" if d.engine < 1300 else "nacelle_medium" if d.engine < 2100 else "nacelle_large"
		out["engine"] = "engine_single" if d.engine < 1000 else "engine_twin" if d.engine < 2100 else "engine_triple"
	var tubes_only := not on_top.is_empty() and on_top.all(func(g): return kind_of(g.name) in ["tvlg", "smlm"])
	out["turret"] = "turret_missile" if tubes_only else "turret_dome" if load < 20 else "turret_small" if load < 60 else "turret_medium" if load < 110 else "turret_large"
	for place in out:
		var pick: String = d.look.get(place, "")
		if pick in parts_for(d.drive, place): out[place] = pick
	return out

static func size_of(name: String) -> float:
	if name.begins_with("MDC"): return {"MDC-8": 120.0, "MDC-10": 140.0, "MDC-12": 160.0}[name]
	return float(int(name)) if name.ends_with("mm") else 10.0 * float(name)

static func part(name: String) -> String:
	return PART[name] if PART.has(name) else name.to_lower().replace(" ", "_").replace("-", "_")

# A point on the hull's shoulder at this distance forward: [across, up].
static func shoulder(hull: String, y: float) -> Vector2:
	var rows: Array = HULLS[hull][0].duplicate()
	rows.sort_custom(func(p, q): return p[0] < q[0])
	var a: Array = rows[0] if y < rows[0][0] else rows[-1]
	var b := a
	for i in rows.size() - 1:
		if rows[i][0] <= y and y <= rows[i + 1][0]:
			a = rows[i]
			b = rows[i + 1]
			break
	var k: float = (y - a[0]) / (b[0] - a[0]) if b[0] > a[0] else 0.0
	return Vector2(lerpf(a[2], b[2], k) * 0.62 + lerpf(a[3], b[3], k) * 0.38, lerpf(a[5], b[5], k) * 0.45 + lerpf(a[6], b[6], k) * 0.55)

static func ranked(list: Array, rank: Callable) -> Array: # lowest first, ties left in order
	var order := range(list.size())
	order.sort_custom(func(a, b):
		var p: float = rank.call(list[a].name)
		var q: float = rank.call(list[b].name)
		return p < q if p != q else a < b)
	return order.map(func(i): return list[i])

# The kit recipe and weapon list: {"hull", "fit", "weapons"}. Every weapon gets a key of its own.
static func recipe(d: Dictionary, w := {}) -> Dictionary:
	var look := choose_look(d, w)
	var hull: String = look.hull
	var gear: String = look.gear
	var fit := {"track" if gear.begins_with("track") else "wheel" if gear.begins_with("wheel") else "lift": gear, "engine": look.engine, "turret": look.turret}
	var guns: Array = []
	var add := func(g: Dictionary, socket: String, off = null) -> void:
		var key := socket
		var n := 1
		while fit.has(key):
			n += 1
			key = "%s#%d" % [socket, n]
		fit[key] = [part(g.name), snappedf(off[0], 0.001), snappedf(off[1], 0.001), snappedf(off[2], 0.001)] if off != null else part(g.name)
		guns.append({"name": g.name, "mount": g.mount, "key": key})
	# --- turret: biggest gun in the middle, lasers on the cheeks, launchers behind them, small systems on the roof
	var on_top: Array = d.weapons.filter(func(g): return g.mount == "Turret")
	var of := func(kinds: Array) -> Array: return on_top.filter(func(g): return kind_of(g.name) in kinds)
	var shots := ranked(of.call(["gauss", "mdc", "laser"]), func(n): return -size_of(n) - (0.0 if kind_of(n) == "laser" else 100.0))
	var tubes: Array = of.call(["tvlg", "smlm"])
	var k: float = {"turret_small": 0.85, "turret_medium": 1.1, "turret_large": 1.35}.get(look.turret, 1.0)
	var middle := ["gun", "coax"]
	var cheeks := ["side_L", "side_R"]
	for g in of.call(["arty"]):
		fit["turret/gun"] = ["gun_howitzer", 0.0, 0.01, -0.03, 1.9]
		guns.append({"name": g.name, "mount": "Turret", "key": "turret/gun"})
		middle.erase("gun")
	var twin: bool = shots.size() >= 2 and shots[0].name == shots[1].name and middle.size() == 2
	var spill := 0
	for i in shots.size():
		var g: Dictionary = shots[i]
		var laser := kind_of(g.name) == "laser"
		var back = [0, -0.01, -0.07 * k] if not tubes.is_empty() else null
		if twin and i < 2 and not laser: add.call(g, "turret/gun", [(-0.05 if i == 0 else 0.05) * k, 0, 0])
		elif laser and not cheeks.is_empty() and (i > 0 or middle.size() < 2 or (twin and shots.size() == 2)): add.call(g, "turret/" + cheeks.pop_front(), back)
		elif not middle.is_empty() and not (twin and not laser): add.call(g, "turret/" + (middle.pop_front() if i == 0 or not laser else middle.pop_back()))
		else: # more guns than places: a second row over the first
			add.call(g, "turret/" + ["side_L", "side_R", "gun"][spill % 3], [0, 0.045 * (1 + spill / 3), -0.02 * k])
			spill += 1
	for i in tubes.size():
		var way := 1 if i % 2 == 0 else -1
		var socket := "turret/launch_" + ("R" if way > 0 else "L")
		var up := i / 2
		if look.turret == "turret_missile": add.call(tubes[i], socket, [0, 0.07 * up, 0] if up > 0 else null)
		else: add.call(tubes[i], socket, [way * 0.015, 0.05 + 0.075 * up, 0.07 * k])
	var small := 0
	for g in on_top:
		if kind_of(g.name) == "vulcan": add.call(g, "turret/roof_R")
		elif kind_of(g.name) == "ap":
			add.call(g, ["turret/roof_L", "turret/mast"][small % 2], [0, 0.04 * (small / 2), -0.03 * (small / 2)] if small > 1 else null)
			small += 1
	# --- hull: guns forward on the shoulder, launchers behind
	var rows: Array = HULLS[hull][0]
	var seat: float = HULLS[hull][1]
	var front: float = rows.map(func(r): return r[0]).max()
	var home := shoulder(hull, seat)
	for side in [["Hull 1", "launch_L", -1], ["Hull 2", "launch_R", 1]]:
		if d.weapons.any(func(g): return g.name == GEAR):
			var key := "front" if side[2] < 0 else "deck"
			fit[key] = "engineer_blade" if side[2] < 0 else "engineer_arm"
			guns.append({"name": GEAR, "mount": side[0], "key": key})
		var here := ranked(d.weapons.filter(func(g): return g.mount == side[0]), func(n): return {"gauss": 0, "laser": 1, "tvlg": 2, "smlm": 3}.get(kind_of(n), 4))
		var cannon := here.any(func(g): return kind_of(g.name) == "gauss")
		var racks := here.filter(func(g): return kind_of(g.name) in ["tvlg", "smlm"]).size()
		var seen := {"gauss": 0, "light": 0, "back": 0}
		for g in here:
			var kind := kind_of(g.name)
			var group := "gauss" if kind == "gauss" else "light" if kind in ["laser", "ap"] else "back"
			var before: int = seen[group]
			seen[group] += 1
			var up: float = {"gauss": 0.015, "laser": 0.02, "ap": 0.03}.get(kind, 0.05 if g.name == "TVLG 12" else 0.03)
			var y: float
			if group == "gauss":
				y = front - 0.34
				up += 0.07 * before
			elif group == "light":
				y = front - (0.2 if not cannon else 0.55 if racks > 0 and kind == "laser" else 0.62) - 0.22 * (before % 3)
				up += 0.05 * (before / 3)
			else:
				y = seat - 0.02 - 0.3 * (before % 2) + (0.14 if racks > 1 else 0.0)
				up += 0.08 * (before / 2)
			var at := shoulder(hull, y)
			add.call(g, side[1], [side[2] * (at.x - home.x), at.y - home.y + up, -(y - seat)])
	for place in ["deck", "fin", "mast"]:
		var socket: String = "turret/mast" if place == "mast" else place
		if look[place] != "none" and not fit.has(socket): fit[socket] = look[place]
	return {"hull": hull, "fit": fit, "weapons": guns}

# A design that starts from a canon vehicle.
static func from_canon(name: String) -> Dictionary:
	var s: Dictionary = canon()[name]
	var d := blank(s.get("drive", "") == "ground")
	d.engine = int(s.engine)
	d.infantry = s.infantry
	d.digging = s.digging
	for side in SIDES: d.armor[side] = int(s.armor[side])
	for side in SHIELDED: d.shield[side] = int(s.shield.get(side, 0)) * 10
	for w in s.weapons:
		if w.name == GEAR:
			if w.mount == "Hull 1": d.weapons.append({"name": GEAR, "mount": "Hull"})
		else: d.weapons.append({"name": "SMLM 2" if w.name == "SMLM 4" else w.name, "mount": w.mount}) # the construction table stops at two
	d.look.hull = s.hull
	for pair in [["gear", "lift"], ["gear", "wheel"], ["gear", "track"], ["engine", "engine"], ["turret", "turret"]]: if s.fit.has(pair[1]): d.look[pair[0]] = s.fit[pair[1]]
	for pair in [["deck", "deck"], ["fin", "fin"], ["mast", "turret/mast"]]:
		var now = s.fit.get(pair[1], "none")
		d.look[pair[0]] = now if now in LOOKS.both[pair[0]] else "none"
	return d

# ---- Files

static func canon() -> Dictionary:
	if shipped.is_empty(): shipped = JSON.parse_string(FileAccess.get_file_as_string("res://data/vehicles.json"))
	return shipped

static func path(name: String) -> String:
	return "%s/%s.json" % [FOLDER, name]

# Why a vehicle cannot have this name, or "".
static func name_trouble(name: String) -> String:
	if name == "": return "Give the vehicle a name first."
	var low := name.to_lower()
	if low in ["squad", "crew"] or low.begins_with("installation"): return "The game uses the name %s for something else." % name
	if canon().keys().any(func(c): return c.to_lower() == low or c.get_slice(" (", 0).to_lower() == low): return "%s is a canon vehicle. Give yours another name." % name
	return ""

static func to_text(d: Dictionary) -> String:
	var out := {"game": "Sanguis et Ferrum", "format": FORMAT}
	out.merge(d)
	return JSON.stringify(out, "\t", false)

# Reads a design from text someone else may have written. Returns {"design"} or {"error"}; nothing in it is trusted.
static func from_text(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary: return {"error": "it is not a vehicle file"}
	var raw: Dictionary = json.data
	if not raw.get("drive") in ["grav", "ground"] or not raw.get("armor") is Dictionary or not raw.get("weapons") is Array: return {"error": "it is not a vehicle file"}
	if not number(raw.get("format")) or int(raw.format) > FORMAT: return {"error": "it was made by a newer version of the game"}
	var d := blank(raw.drive == "ground")
	if not number(raw.get("engine")) or not int(raw.engine) in range(50, TOP_ENGINE + 1, 50): return {"error": "its engine rating is not one the rules allow"}
	d.engine = int(raw.engine)
	for side in SIDES:
		if not number(raw.armor.get(side)) or not int(raw.armor[side]) in range(0, TOP_ARMOR + 1, 10): return {"error": "its armor is not in tens up to %d" % TOP_ARMOR}
		d.armor[side] = int(raw.armor[side])
	if d.drive == "grav":
		if not raw.get("shield") is Dictionary: return {"error": "its shields are missing"}
		for side in SHIELDED:
			if not number(raw.shield.get(side)) or not SHIELD_POWER.has(int(raw.shield[side])): return {"error": "its shields are not in the table"}
			d.shield[side] = int(raw.shield[side])
	if raw.weapons.size() > MOST_WEAPONS: return {"error": "it has too many weapons"}
	for w in raw.weapons:
		if not w is Dictionary or not w.get("name") is String or not WEAPONS.has(w.name): return {"error": "it has a weapon this game does not know"}
		if not w.get("mount") in mounts_for(w.name): return {"error": "its %s is mounted where it cannot go" % w.name}
		d.weapons.append({"name": w.name, "mount": w.mount})
	d.infantry = raw.get("infantry") is bool and raw.infantry
	d.digging = raw.get("digging") is bool and raw.digging
	if raw.get("look") is Dictionary:
		for place in d.look: if raw.look.get(place) is String and raw.look[place] in parts_for(d.drive, place): d.look[place] = raw.look[place]
	var wrong := problems(d)
	return {"design": d} if wrong.is_empty() else {"error": "it breaks the construction rules. " + wrong[0]}

static func number(v) -> bool:
	return (v is int or v is float) and is_finite(v)

static func read(file: String) -> Dictionary:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null: return {"error": "it could not be opened"}
	if f.get_length() > BIGGEST_FILE: return {"error": "it is far too big to be a vehicle file"}
	return from_text(f.get_as_text())

# Every usable design in the folder, by name. The rest are listed in "trouble".
static func mine() -> Dictionary:
	var out := {}
	trouble = []
	if not DirAccess.dir_exists_absolute(FOLDER): return out
	var files := Array(DirAccess.get_files_at(FOLDER)).filter(func(f): return f.get_extension().to_lower() == "json")
	files.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	for f: String in files:
		var name := f.get_basename()
		var got := read(FOLDER.path_join(f))
		if not got.has("error") and Maps.tidy(name) != name: got = {"error": "its name should be letters, numbers and spaces, 40 at most"}
		elif not got.has("error") and name_trouble(name) != "": got = {"error": "a canon vehicle or part of the game already has that name; rename the file"}
		if got.has("error"): trouble.append("%s: %s" % [f, got.error])
		else: out[name] = got.design
	return out

static func save(name: String, d: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var f := FileAccess.open(path(name), FileAccess.WRITE)
	if f == null: return false
	f.store_string(to_text(d))
	f.close()
	return f.get_error() == OK

static func remove(name: String) -> void:
	DirAccess.remove_absolute(path(name))
