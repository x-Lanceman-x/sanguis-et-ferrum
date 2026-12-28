# An infantry squad: eight men with rifles, and either TVLG missiles or two light mortars. It stands in for a vehicle's Combat
# record, so the rest of the game can shoot at it and with it. Casualties replace armor.
extends "res://combat.gd"
var full := 8 # men at full strength; a vehicle crew has three
var men := 8
var fallen := 0 # killed so far; the fifth finishes the squad
var was: Array = [] # where and how it began the turn, to tell whether it has rested
var pending := 0 # casualties waiting for the end of the fire phase
var riding := -1 # vehicle carrying it, or -1 on foot
var outside := false # riding on the hull, not in the compartment
var mode := "heavy" # the missiles or mortars, or "rifles"
var volley := 4 # missiles or mortars to fire at once
var mortars := false # a mortar squad
var tubes_used := 0 # mortars fired this turn, smoke included
var sees: Callable # sees(hex): can anyone on this side observe it? Set by the game
var others_at: Callable # every squad on foot in a hex, with its cover. Set by the game
var bailed := -1 # turn it got out of a wreck
var busy := false # painted this turn, so it cannot fire

func _init(with_mortars := false) -> void:
	mortars = with_mortars
	super("Squad")
	squad = true
	grenades = 0
	weapons = [{"name": "Rifles", "kind": "iwf", "mount": "Turret", "key": "", "range": 3, "ammo": -1},
		{"name": "TVLG", "kind": "tvlg", "mount": "Turret", "key": "", "range": 6, "ammo": 4}]
	if mortars: weapons[1] = {"name": "Mortar", "kind": "mortar", "mount": "Turret", "key": "", "range": 20, "ammo": -1}

# A vehicle crew on foot: unarmed, and under infantry rules for everything else.
func become_crew() -> void:
	crew = true
	full = 3
	men = 3
	weapons = []

# The infantry weapons template for the men still standing.
func rating() -> int:
	return 9 if men >= 8 else 7 if men >= 6 else 5 if men >= 4 else 3 if men >= 2 else 1

func rifle_shape() -> Array:
	return {9: [5,3,1], 7: [3,3,1], 5: [3,[-1,1]], 3: [3], 1: [1]}[rating()]

func missiles_left() -> int: # it takes a man to carry each one, and the last four have them
	return 0 if mortars or crew else mini(weapons[1].ammo, men)

func tubes() -> int: # three men to a mortar
	return (2 if men >= 6 else 1 if men >= 3 else 0) if mortars else 0

func heavy_text() -> String:
	if crew: return "unarmed"
	return "%d mortar%s" % [tubes(), "" if tubes() == 1 else "s"] if mortars else "%d missile%s" % [missiles_left(), "" if missiles_left() == 1 else "s"]

func crewed() -> bool: return false # no smoke grenades

# Mortars that did not fire this turn can lay smoke, under the same rules as a cannon.
func has_smoke_gun() -> bool:
	return not destroyed and riding < 0 and not busy and not withdrawing and hiding == 0 and tubes_used < tubes() and not used.has("rifles")

func smoke_gun(g, c: Vector2i) -> Dictionary:
	if not has_smoke_gun() or c == g.pos or (aimed != Vector2i.ZERO and c != aimed): return {}
	return {"name": "Mortar", "key": "tube %d" % tubes_used} if distance(g.pos, c) <= 20 and los(g, g.pos, c, g.lift()) else {}
func can_command() -> bool: return not destroyed and not crew
func can_vulcan() -> bool: return false
func can_paint() -> bool: return not destroyed and not crew and riding < 0 and not withdrawing and hiding == 0

func paint_need() -> int:
	return 9 - (full - men)

func arms(_at_squad := false) -> Array:
	return weapons

func solve_house(g, c: Vector2i) -> Dictionary:
	var sol := super(g, c)
	sol.ok = sol.direct and sol.range <= (20 if mortars else 6)
	sol.forward = true
	return sol

func fire_house(g, c: Vector2i, want: String, _part := "") -> Array[String]:
	shots = []
	incoming = []
	hurt = []
	results = []
	if destroyed: return ["The squad is gone."]
	var sol := solve_house(g, c)
	var list := plan_fire(sol, want)
	if list.is_empty(): return ["No line of sight." if not sol.direct else "Cannot fire at range %d." % sol.range]
	fired = true
	if list[0].kind == "iwf": used["rifles"] = true
	elif mortars:
		tubes_used += list.size()
		aimed = c
	var log: Array[String] = ["Range %d, location building" % sol.range]
	for w in list:
		if w.kind == "tvlg": w.ammo -= 1
		var shape: Array = MISSILE.tvlg if w.kind == "tvlg" else [3,3,1] if w.kind == "mortar" else rifle_shape()
		hit_house(g.buildings[c], w, shape, sol.energy if shield_counts(w) else sol.gun, {"tvlg": "", "mortar": "IWF 7"}.get(w.kind, "IWF %d" % rating()), log)
	return log

func solve(g, t, foe) -> Dictionary:
	if t.floor > 0 and not t.fort and not face_to_face(g, t): return solve_house(g, t.pos)
	var sol := super(g, t, foe)
	if t.floor > 0 and not t.fort: sol["indoors"] = true
	sol.ok = sol.direct and sol.range <= (20 if mortars else 6)
	# Mortars also fire over cover: at a painted vehicle, or at infantry someone can see.
	if mortars and not sol.direct and sol.range <= 20 and not withdrawing and not sol.get("wet", false) and not sol.get("hidden", false):
		sol.ok = sees.is_valid() and sees.call(t.pos) if foe.squad else sol.spotted
	sol.forward = true
	sol["moved"] = t.has_moved() or (sol.get("indoors", false) and t.floor != t.from_floor)
	if sol.range == 0 and not foe.squad and foe.fort == null and sol.below == 0: # close assault: no help from terrain or craters
		sol.gun = sol.base
		sol.cover = 0
		sol.energy = sol.gun - sol.shield
	return sol

func why_not(w: Dictionary, sol: Dictionary) -> String:
	if busy: return "painting this turn"
	if sol.get("indoors", false) and w.kind != "iwf": return "not indoors"
	if riding >= 0: return "aboard a vehicle"
	if w.kind == "tvlg" and missiles_left() == 0: return "no missiles left"
	if sol.get("wet", false): return "underwater"
	if sol.get("hidden", false): return "concealed"
	if w.kind == "mortar":
		if tubes() == 0: return "needs 3 men"
		if sol.range > 20: return "out of range (20)"
		return "" if sol.direct or sol.ok else ("needs an observer" if sol.get("squad", false) else "needs a friendly paint")
	if not sol.direct: return "no line of sight"
	return super(w, sol)

func can_shoot(sol: Dictionary) -> bool:
	return not destroyed and weapons.any(func(w): return why_not(w, sol) == "")

# One kind of weapon a turn: up to three rifle attacks, or any number of missiles or mortars.
func plan_fire(sol: Dictionary, want: String) -> Array:
	if crew: return []
	var kinds := [weapons[1], weapons[0]] if want == "heavy" else [weapons[0], weapons[1]]
	for w in kinds:
		if why_not(w, sol) != "": continue
		var count: int = mini(tubes() if mortars else missiles_left(), volley) if w.kind != "iwf" else (1 if sol.moved else 3 if sol.range == 0 and sol.get("below", 0) == 0 else 2)
		var list: Array = []
		for i in count: list.append(w)
		return list
	return []

func salvo(sol: Dictionary) -> Array:
	return plan_fire(sol, mode)

func best_mode(sol: Dictionary) -> String:
	return "heavy" if worth(sol, "heavy") >= worth(sol, "rifles") else "rifles"

func worth(sol: Dictionary, want: String) -> float:
	var list := plan_fire(sol, want)
	if list.is_empty(): return 0.0
	if sol.get("squad", false): return list.size() * chance(sol.gun) / 100.0 * average_loss("Mortar" if list[0].kind == "mortar" else "IWF %d" % rating(), sol.die_less) * 6
	var boxes_hit: int = {"tvlg": 13, "mortar": 7}.get(list[0].kind, rating())
	return list.size() * boxes_hit * chance(sol.energy if shield_counts(list[0]) else sol.gun) / 100.0

func expected(sol: Dictionary, _part := "") -> float:
	return maxf(worth(sol, "heavy"), worth(sol, "rifles"))

func fire(g, t, foe, want: String, _part := "") -> Array[String]:
	shots = []
	incoming = []
	placing = []
	results = []
	hurt = []
	shifted = 0
	if destroyed: return ["The squad is gone."]
	if fired: return ["Already fired this turn."]
	var sol := solve(g, t, foe)
	var list := plan_fire(sol, want)
	if list.is_empty(): return ["No line of sight." if not sol.direct else "Cannot fire at range %d." % sol.range]
	fired = true
	var side: String = sol.side
	if foe.fort != null: side = "installation"
	elif sol.below > 0: side = "Bottom" if belly_hit(sol.below, sol.range) else side
	elif sol.range == 0 and not foe.squad: side = weak_spot(foe)
	elif randi_range(1, 10) <= (7 if t.hull_down else 3): side = "Turret"
	var log: Array[String] = ["Range %d, location %s" % [sol.range, "infantry" if foe.squad else side]]
	var need: int = sol.energy
	if sol.range == 0 and not foe.squad and foe.fort == null and sol.below == 0 and foe.painted_by.is_empty(): # the shield of the side it picked
		var s := "Front" if side == "Turret" else side
		need = sol.gun - (0 if foe.both(s + " Shield") else foe.shield[s])
	if not shield_counts(list[0]): need = sol.gun
	if list[0].kind == "iwf": used["rifles"] = true
	elif mortars:
		tubes_used += list.size()
		aimed = t.pos
	for w in list:
		if w.kind == "tvlg": w.ammo -= 1
		var die := randi_range(1, 10)
		var hit := die == 1 or (die != 10 and die <= need)
		shots.append({"key": "", "kind": w.kind, "name": w.name, "hit": hit})
		if not hit:
			log.append("%s miss (needed %d)" % [w.name, need])
			results.append(missed(w.name, die, need))
			continue
		if foe.squad and w.kind == "mortar": # everyone on foot in the hex, friend or foe
			var down := 0
			for other in others_at.call(t.pos): down += other[0].take_loss("Mortar", other[1])
			results.append("Mortar hits the hex: %s" % casualties(down))
			log.append("Mortar HIT the hex")
			continue
		if foe.squad:
			var lost_men := foe.take_loss("IWF %d" % rating(), sol.die_less) as int
			log.append("Rifles HIT, %d down" % lost_men)
			results.append("Rifles hit: %s" % casualties(lost_men))
			continue
		var col := randi_range(1, 10) - 1
		if foe.fort != null:
			var shape: Array = MISSILE.tvlg if w.kind == "tvlg" else [3,3,1] if w.kind == "mortar" else rifle_shape()
			var where: String = foe.strike_point()
			if w.kind in MISSILE: incoming.append({"side": where, "col": col, "shape": shape, "name": called(w)})
			else:
				foe.account()
				foe.mark(where, col, shape, foe.top_row(where, col))
				results.append("%s hits the %s: %s" % [called(w), where.to_lower(), foe.account()])
				if where != "Turret": for f in foe.breached: hurt.append([f, "IWF 7" if w.kind == "mortar" else "IWF %d" % rating()])
			log.append("%s HIT %s" % [w.name, where])
			continue
		if w.kind == "tvlg":
			incoming.append({"side": side, "col": col, "shape": MISSILE.tvlg, "name": "TVLG"})
			log.append("TVLG HIT col %d" % (col + 1))
			continue
		var shape: Array = [3,3,1] if w.kind == "mortar" else rifle_shape()
		if hold_hits:
			placing.append({"side": side, "col": col, "shape": shape, "name": w.name})
			log.append("%s HIT col %d" % [w.name, col + 1])
			continue
		col = foe.shift(side, col, shape, self)
		foe.account()
		foe.mark(side, col, shape, foe.top_row(side, col))
		results.append("%s %s: %s" % [w.name, "hit" if w.name.ends_with("s") else "hits", foe.account()])
		log.append("%s HIT col %d" % [w.name, col + 1])
	return log

# In a close assault the squad picks where to hit: anywhere but the bottom.
func weak_spot(foe) -> String:
	var best := "Stern"
	var top := -INF
	for side in ["Stern", "Left", "Right", "Front", "Turret"]:
		var s: String = "Front" if side == "Turret" else side
		var odds: int = chance(12 - (0 if foe.both(s + " Shield") or not foe.painted_by.is_empty() else foe.shield[s]))
		var sum := 0.0
		for col in 10: sum += foe.harm(side, col, rifle_shape())
		if sum * odds > top:
			top = sum * odds
			best = side
	return best

func take_loss(weapon: String, die_less: int) -> int:
	var n: int = LOSSES[weapon][clampi(randi_range(1, 10) - die_less, -1, 10) + 1]
	pending += n
	return n

func apply(_g) -> Array[String]:
	var news: Array[String] = []
	if pending == 0 or destroyed: return news
	var down := mini(pending, men)
	pending = 0
	men -= down
	fallen += down
	if men == 0 or fallen >= 5:
		destroyed = true
		if _g != null: _g.hull_down = false
		news.append("wiped out" if men == 0 else "%d down, too few left to fight on" % down)
	else:
		news.append("%d down, %d left" % [down, men])
		if full - men >= 3 and riding < 0: shaken = true
	return news

func mark(_side: String, _col: int, _shape: Array, _row: int) -> int: return 0
func pound(_side: String, _points: int) -> void: pass
func remove_widowed() -> void: pass
func recover(_g) -> void: pass

func damage_report(_g) -> Array:
	var list: Array = []
	if destroyed: return [["Wiped out", "The squad is out of the game.", true]]
	if broke_on > 0: list.append(["Morale broken", "The squad runs for its own map edge. It may only fire at units that try to paint it or fired on it last turn, and cannot mount a vehicle.", true])
	if crew: list.append(["On foot", "Walks one hex a turn. It cannot fire, paint, spot or join a squad, but it can hide, enter buildings and ride in a vehicle.", false])
	elif men < full: list.append(["%d casualties" % (full - men), "Rifles now use the IWF %d template, painting needs %d or less, and it has %s to use." % [rating(), maxi(1, paint_need()), heavy_text()], true])
	return list
