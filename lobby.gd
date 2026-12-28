# Battle setup: both forces, the map and the starting distance.
extends Control
const Setup = preload("res://setup.gd")
const UI = preload("res://ui.gd")
const Combat = preload("res://combat.gd")
var lists := {} # side -> VBoxContainer of vehicle rows
var totals := {}
var adders := {}
var ranges := {}
var troops := {}
var leaders := {}
var arms := {}
var guns := {}
var ships := {} # side -> button for its naval support
var orbit: ColorRect # the window that button opens
var preview = preload("res://map_preview.gd").new()
var map_pick := OptionButton.new()
var map_note: Label
var theme_pick := OptionButton.new()
var balance: Label
var goal_pick := OptionButton.new()
var holder_pick := OptionButton.new()
var turn_pick := OptionButton.new()
var budget_pick := OptionButton.new()
var crater_pick := OptionButton.new()
var mine_pick := OptionButton.new()
var hide_pick := OptionButton.new()
var fort_pick := OptionButton.new()
var begin: Button
var all_maps := Setup.maps()
var all_vehicles: Array = []
var listed: Array = [] # the vehicle list as shown: names, and headings as ["Canon"]

func _ready() -> void:
	theme = UI.theme()
	list_vehicles()
	Setup.current = Setup.clean(Setup.current)
	var back := ColorRect.new()
	back.color = UI.NIGHT
	back.set_anchors_preset(PRESET_FULL_RECT)
	add_child(back)
	UI.label(self, "Set up a battle", 24, Color.WHITE, true).position = Vector2(24, 20)
	force_panel("yellow", "Your force", UI.GOLD, 24)
	force_panel("red", "Computer's force", UI.RED, 956)
	map_panel()
	var house := HBoxContainer.new() # house rules, top right
	add_child(house)
	house.position = Vector2(700, 24)
	house.size = Vector2(556, 32)
	house.alignment = BoxContainer.ALIGNMENT_END
	house.add_theme_constant_override("separation", 14)
	var flight := CheckBox.new()
	flight.text = "High flight"
	flight.button_pressed = Setup.current.house.flight
	flight.tooltip_text = "Optional rule from the book. Grav vehicles can climb to tree-top or low-altitude flight:\nfaster and over the terrain, but in plain view, and hit on the thin bottom armor from below.\nSquads can jump from them as they pass."
	flight.toggled.connect(func(on): Setup.current.house.flight = on)
	house.add_child(flight)
	var indoor := CheckBox.new()
	indoor.text = "House rule: squads can fight inside buildings"
	indoor.button_pressed = Setup.current.house.indoor
	indoor.tooltip_text = "Not in the rulebook. Enemy squads on the same floor of a building can shoot each other.\nRifles only, under the close assault rules, with the building's cover off the casualty roll.\nWithout it, people inside can only be hurt by shelling the building."
	indoor.toggled.connect(func(on): Setup.current.house.indoor = on)
	house.add_child(indoor)

	balance = UI.label(self, "", 15, UI.DIM)
	balance.position = Vector2(430, 742)
	balance.size = Vector2(600, 24)
	balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var leave := UI.button(self, "Main menu", go_back)
	leave.position = Vector2(24, 732)
	leave.size = Vector2(140, 44)
	var mix := UI.button(self, "Random forces, even points", func():
		Setup.shuffle_forces()
		refresh())
	mix.position = Vector2(180, 732)
	mix.size = Vector2(230, 44)
	var start := UI.button(self, "Start battle", start_battle, true)
	start.position = Vector2(1056, 732)
	start.size = Vector2(200, 44)
	start.add_theme_font_size_override("font_size", 18)
	begin = start
	refresh()
	start.grab_focus()

# Canon and custom vehicles, each under a heading.
func list_vehicles() -> void:
	Combat.refresh()
	all_vehicles = Setup.vehicles()
	var custom := all_vehicles.filter(func(v): return Setup.is_custom(v))
	listed = [["Canon"]] + all_vehicles.filter(func(v): return not v in custom)
	if not custom.is_empty(): listed = [["Custom"]] + custom + listed # on top: the canon list is long

# Vehicle files dropped into the folder while the game was in the background.
func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_FOCUS_IN or not is_node_ready(): return
	var before := all_vehicles.map(func(v): return Setup.describe(v))
	list_vehicles()
	if all_vehicles.map(func(v): return Setup.describe(v)) == before: return
	Setup.current = Setup.clean(Setup.current)
	refresh()

func force_panel(side: String, title: String, color: Color, x: float) -> void:
	var box := UI.panel(self, Rect2(x, 76, 300, 636))
	var head := HBoxContainer.new()
	box.add_child(head)
	UI.label(head, title, 18, color).size_flags_horizontal = SIZE_EXPAND_FILL
	totals[side] = UI.label(head, "", 15, UI.DIM)
	var line := HBoxContainer.new()
	box.add_child(line)
	UI.label(line, "Troops", 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
	troops[side] = OptionButton.new()
	for grade in Setup.MORALE: troops[side].add_item(grade)
	troops[side].tooltip_text = "A vehicle with internal damage must roll its Morale Number or less, or it withdraws.\nGreen 3, Regular 6, Elite 9, plus the Centurion's leadership while he is in command. A 10 always fails.\nElite troops shift each hit up to one column to where it hurts most.\nHits by Green troops are shifted by the defender to where they hurt least."
	troops[side].item_selected.connect(func(i): Setup.current.troops[side] = Setup.MORALE.keys()[i])
	line.add_child(troops[side])
	var lead := HBoxContainer.new()
	box.add_child(lead)
	UI.label(lead, "Leadership", 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
	leaders[side] = OptionButton.new()
	for n in Setup.TOP_LEADER + 1: leaders[side].add_item(str(n))
	leaders[side].tooltip_text = "The Centurion's Leadership Rating; 2 is average. It adds to morale.\nThe side with the higher rating can spend the difference on initiative,\nor 3 points to hold back a platoon or bring one forward."
	leaders[side].item_selected.connect(func(i): Setup.current.leaders[side] = i)
	lead.add_child(leaders[side])
	UI.button(lead, "Roll", func():
		Setup.current.leaders[side] = Setup.roll_leader()
		refresh()).tooltip_text = "Draw a random Centurion: usually 2, sometimes 1 or 3."
	var foot := HBoxContainer.new()
	box.add_child(foot)
	UI.label(foot, "Infantry carry", 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
	arms[side] = OptionButton.new()
	for kind in Setup.SQUADS: arms[side].add_item(kind)
	arms[side].tooltip_text = "Each troop carrier brings a squad.\nMissiles: four TVLGs, range 6.\nMortars: two light mortars, range 20. They ignore shields, fire over cover at targets others paint or see, and lay smoke."
	arms[side].item_selected.connect(func(i): Setup.current.squads[side] = Setup.SQUADS[i])
	foot.add_child(arms[side])
	var fire := HBoxContainer.new()
	box.add_child(fire)
	UI.label(fire, "Artillery", 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
	guns[side] = OptionButton.new()
	for n in Setup.MOST_GUNS + 1: guns[side].add_item("None" if n == 0 else "%d a turn" % n)
	guns[side].tooltip_text = "Offboard fire missions each turn, 30 Scenario Points apiece.\nYou call them in the End phase and they land a turn later.\nRounds: HAFE-I, HELL, GLAD, mines, mine clearing, craters and smoke.\nIt takes a Centurion in command to call them."
	guns[side].item_selected.connect(func(i):
		Setup.current.artillery[side] = i
		refresh())
	fire.add_child(guns[side])
	var sky := HBoxContainer.new()
	box.add_child(sky)
	UI.label(sky, "Orbital fire", 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
	ships[side] = UI.button(sky, "None", naval_window.bind(side))
	ships[side].tooltip_text = "A warship in orbit that fires its laser bays at the battlefield, and Thor satellites that drop javelins on vehicles."
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	lists[side] = VBoxContainer.new()
	lists[side].size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(lists[side])
	var tail := HBoxContainer.new()
	box.add_child(tail)
	adders[side] = UI.button(tail, "Add vehicle", add_vehicle.bind(side))
	adders[side].size_flags_horizontal = SIZE_EXPAND_FILL
	var other := "red" if side == "yellow" else "yellow"
	var copy := UI.button(tail, "Copy theirs" if side == "yellow" else "Copy yours", func():
		Setup.current[side] = Setup.current[other].duplicate()
		refresh())
	copy.size_flags_horizontal = SIZE_EXPAND_FILL

# Picking a ship, which of its bays to pay for, when it is overhead and who calls it.
func naval_window(side: String) -> void:
	if orbit != null: orbit.queue_free()
	orbit = ColorRect.new()
	orbit.color = Color(0.03, 0.05, 0.09, 0.75)
	orbit.set_anchors_preset(PRESET_FULL_RECT)
	add_child(orbit)
	var f: Dictionary = Setup.current.naval[side]
	var k := 0 if side == "yellow" else 1
	var again := func():
		refresh()
		naval_window(side)
	var box := UI.panel(orbit, Rect2(400, 100, 480, 580))
	UI.label(box, "Orbital fire: %s" % ("your side" if k == 0 else "the computer"), 20, UI.GOLD if k == 0 else UI.RED, true)
	var pick := func(text: String, items: Array, now: int, tip: String, chosen: Callable) -> OptionButton:
		var row := HBoxContainer.new()
		box.add_child(row)
		UI.label(row, text, 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
		var o := OptionButton.new()
		for item in items: o.add_item(item)
		o.select(now)
		o.custom_minimum_size.x = 270
		o.fit_to_longest_item = false
		o.clip_text = true
		o.tooltip_text = tip
		o.item_selected.connect(func(i):
			chosen.call(i)
			again.call())
		row.add_child(o)
		return o
	var names := Setup.SHIPS.keys()
	pick.call("Ship", ["None"] + names.map(func(n): return "%s, %s %s (%s)" % [n, Setup.SHIPS[n].side, Setup.SHIPS[n]["class"], "/".join(Setup.SHIPS[n].bays.map(func(b): return str(b)))]), names.find(f.ship) + 1,
		"The numbers are the damage of each laser bay.", func(i): f.ship = "None" if i == 0 else names[i - 1])
	if f.ship != "None":
		var ship: Dictionary = Setup.SHIPS[f.ship]
		var row := HBoxContainer.new()
		box.add_child(row)
		UI.label(row, "Laser bays", 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
		for i in ship.bays.size():
			var b := CheckBox.new()
			b.text = str(ship.bays[i])
			b.button_pressed = f.bays[i]
			b.tooltip_text = "One shot a turn, for %d Scenario Points a turn.\nVehicles in seven hexes take %d less 10 for each point of shield, on every side but the bottom.\nEverything else there is destroyed." % [ship.bays[i], ship.bays[i]]
			b.toggled.connect(func(on):
				f.bays[i] = on
				again.call())
			row.add_child(b)
		pick.call("Overhead from", range(1, Setup.LAST_ORBIT + 1).map(func(n): return "Turn %d" % n), f.from - 1, "The first turn you can call its fire. Shots land a turn or two later.", func(i): f.from = i + 1)
		pick.call("For", range(1, Setup.LONGEST_ORBIT + 1).map(func(n): return "%d turn%s" % [n, "" if n == 1 else "s"]), f.turns - 1, "Each bay can fire once in each of these turns.", func(i): f.turns = i + 1)
		var fit: Array = range(Setup.current[side].size()).filter(func(i): return Setup.takes_officer(Setup.current[side][i]))
		var who: OptionButton = pick.call("Fire control officer", ["None: the Centurion calls"] + fit.map(func(i): return "In vehicle %d, %s" % [i + 1, Setup.current[side][i].get_slice(" (", 0)]), fit.find(Setup.officer(Setup.current, k)) + 1,
			"He rides in a light or medium grav APC instead of its squad.\nHis lasers land next turn on 9 or less. The Centurion's take two turns and need 6 or less.\nHe is lost if the APC is destroyed, withdraws or leaves, its comms or infantry bay is hit, or its commander is down.", func(i): f.officer = -1 if i == 0 else fit[i - 1])
		who.disabled = fit.is_empty()
		if fit.is_empty(): who.tooltip_text = "Needs a light or medium grav APC in this force, such as a Lupis or Romulus."
		var barred := Setup.scenario(Setup.current)
		var m := CheckBox.new()
		m.text = "No missiles aboard" if ship.missile == "" else "Missile barrages: %d, each destroying everything within %d hexes" % [ship.salvos, Setup.BARRAGE[ship.missile][0]]
		m.button_pressed = f.missiles and not barred and ship.missile != ""
		m.disabled = barred or ship.missile == ""
		m.tooltip_text = "Only for battles without an objective: the book gives missiles no point cost." if barred else "They land a turn later than lasers."
		m.toggled.connect(func(on):
			f.missiles = on
			again.call())
		box.add_child(m)
	var t: Dictionary = Setup.current.thor[side]
	var tip := "Each mission is three javelins, one mission a turn, for 10 Scenario Points a turn.\nThe Centurion calls it, and it arrives three turns later.\nYou pick the targets as it arrives: any enemy vehicles or buildings, seen or not. Each javelin hits on 6 or less."
	pick.call("Thor satellite", ["None"] + range(1, Setup.THOR_CLUSTERS + 1).map(func(n): return "In range for %d turn%s" % [n, "" if n == 1 else "s"]), t.turns, tip, func(i): t.turns = i)
	if t.turns > 0: pick.call("Thor in range from", range(1, Setup.LAST_ORBIT + 1).map(func(n): return "Turn %d" % n), t.from - 1, "The first turn you can call a mission.", func(i): t.from = i + 1)
	var price: int = Setup.naval_cost(Setup.current, k) + Setup.THOR_POINTS * int(t.turns)
	var note := UI.label(box, "" if price == 0 else "Cost: %d Scenario Points" % price, 15, UI.GOLD)
	note.size_flags_vertical = SIZE_EXPAND_FILL
	note.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	UI.button(box, "Done", close_orbit, true).grab_focus()

func close_orbit() -> void:
	if orbit != null: orbit.queue_free()
	orbit = null

func map_panel() -> void:
	var box := UI.panel(self, Rect2(340, 76, 600, 636))
	var bar := HBoxContainer.new()
	box.add_child(bar)
	UI.label(bar, "Map", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	UI.button(bar, "Previous", step_map.bind(-1))
	for map in all_maps: map_pick.add_item(Setup.map_title(map))
	map_pick.custom_minimum_size.x = 150
	map_pick.item_selected.connect(func(i): set_map(all_maps[i]))
	bar.add_child(map_pick)
	UI.button(bar, "Next", step_map.bind(1))
	UI.button(bar, "Random", func(): set_map(all_maps.filter(func(m): return m != Setup.current.map).pick_random()))
	preview.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(preview)
	preview.picked.connect(func(c):
		Setup.current.mission.goal = "Chosen hex"
		Setup.current.mission.hex = [c.x, c.y]
		refresh())
	var scene := HBoxContainer.new()
	box.add_child(scene)
	map_note = UI.label(scene, "", 14, UI.DIM)
	map_note.size_flags_horizontal = SIZE_EXPAND_FILL
	map_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	map_note.mouse_filter = MOUSE_FILTER_STOP
	UI.label(scene, "Environment", 15)
	for name in Setup.Themes.names(): theme_pick.add_item(name)
	theme_pick.custom_minimum_size.x = 150
	theme_pick.tooltip_text = "How the map looks. It makes no difference to play."
	theme_pick.item_selected.connect(func(i):
		Setup.current.theme = Setup.Themes.names()[i]
		refresh())
	scene.add_child(theme_pick)
	var row := HBoxContainer.new()
	box.add_child(row)
	UI.label(row, "Starting distance", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	var together := ButtonGroup.new()
	for name: String in Setup.COLUMNS:
		var cols: Array = Setup.COLUMNS[name]
		var b := UI.button(row, "%s, %d hexes" % [name, cols[1] - cols[0]], func():
			Setup.current.range = name
			refresh())
		b.toggle_mode = true
		b.button_group = together
		var on := UI.flat(UI.GOLD)
		b.add_theme_stylebox_override("pressed", on)
		b.add_theme_color_override("font_pressed_color", Color.BLACK)
		ranges[name] = b
	scenario_rows(box)

func scenario_rows(box: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	UI.label(row, "Objective", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	choices(row, goal_pick, ["None, fight to the end"] + Setup.GOALS.slice(1), 152, "Click the map to put it anywhere.\nA side holds the objective while it has a unit within two hexes and the enemy has none.\nCrews on foot and withdrawing units do not count. Holding it when the battle ends is worth 75 points.",
		func(i): Setup.current.mission.goal = Setup.GOALS[i])
	choices(row, holder_pick, ["Nobody on it", "You start on it", "Red starts on it"], 156, "Starting on the objective costs 75 points. The other side comes on from its own map edge.",
		func(i): Setup.current.mission.holder = Setup.HOLDERS[i])
	var sets: Array = ["No installation"]
	for n in range(1, Setup.MOST_FORTS + 1): for kind in 4: sets.append(("Type %d" if n == 1 else str(n) + " of type %d") % (kind + 1))
	choices(row, fort_pick, sets, 146, "Defense installations for the side that starts on the objective: 100 points each.\nA bunker with a gun turret, and shields over every building in its hex and the six around it. Three squads man it.\nType 1: two 7.5/6 lasers, one 200mm.  Type 2: two 200mm, one 7.5/6 laser.\nType 3: two 200mm, Vulcan-3.  Type 4: two 200mm, Vulcan-4.",
		func(i):
			var list: Array = []
			if i > 0: for n in (i - 1) / 4 + 1: list.append((i - 1) % 4 + 1)
			Setup.current.mission.forts = list)
	row = HBoxContainer.new()
	box.add_child(row)
	choices(row, turn_pick, Setup.TURNS.map(func(n): return "%d turns" % n), 92, "The battle is scored after this many turns, or sooner if one side is finished.",
		func(i): Setup.current.mission.turns = Setup.TURNS[i])
	choices(row, budget_pick, ["Match points"] + Setup.BUDGETS.slice(1).map(func(n): return "%d points" % n), 120, "Scenario Points for each side. A squad costs 2.\nPoints you leave unspent count toward your score, one for one.\nThe book suggests 150 to 300. Matching gives both sides what the dearer force costs.",
		func(i): Setup.current.mission.budget = Setup.BUDGETS[i])
	choices(row, crater_pick, range(Setup.MOST + 1).map(func(n): return "No craters" if n == 0 else "%d crater%s" % [n, "" if n == 1 else "s"]), 118, "Vehicles that start dug in on the objective, at 5 points each.",
		func(i): Setup.current.mission.craters = i)
	choices(row, mine_pick, range(Setup.MOST_MINES + 1).map(func(n): return "No mines" if n == 0 else "%d mine%s" % [n, "" if n == 1 else "s"]), 112, "Hidden minefields, one hex each, for the side that starts on the objective: 10 points each.\nYou place yours before the first turn. Red's stay secret until you run into them.\nEngineering vehicles (Remus, Constructor) can clear a path through them.",
		func(i): Setup.current.mission.mines = i)
	choices(row, hide_pick, range(Setup.MOST + 1).map(func(n): return "None hidden" if n == 0 else "%d hidden" % n), 114, "Vehicles or squads that start hidden, for the side that starts on the objective: 5 points each.\nThey lie dug in or inside buildings within 8 hexes of it, until they move, fire or are found.\nYou place yours before the first turn. Red's stay secret.",
		func(i): Setup.current.mission.hidden = i)

func choices(row: HBoxContainer, pick: OptionButton, items: Array, width: float, tip: String, chosen: Callable) -> void:
	for item in items: pick.add_item(item)
	pick.custom_minimum_size.x = width
	pick.fit_to_longest_item = false
	pick.clip_text = true
	if width < 150: pick.add_theme_font_size_override("font_size", 13) # the crowded row
	pick.tooltip_text = tip
	pick.item_selected.connect(func(i):
		chosen.call(i)
		refresh())
	row.add_child(pick)

# Rows are rebuilt from Setup.current after every change.
func refresh() -> void:
	for side in lists:
		for old in lists[side].get_children():
			lists[side].remove_child(old)
			old.queue_free()
		var force: Array = Setup.current[side]
		for i in force.size():
			if i % 3 == 0: UI.label(lists[side], "Platoon %d%s" % [i / 3 + 1, ", Centurion in the first vehicle" if i == 0 else ""], 13, UI.DIM)
			vehicle_row(side, i)
		troops[side].select(Setup.MORALE.keys().find(Setup.current.troops[side]))
		arms[side].select(Setup.SQUADS.find(Setup.current.squads[side]))
		arms[side].disabled = Setup.squads(force) == 0
		leaders[side].select(Setup.current.leaders[side])
		guns[side].select(Setup.current.artillery[side])
		var k := 0 if side == "yellow" else 1
		var f: Dictionary = Setup.current.naval[side]
		f.officer = Setup.officer(Setup.current, k)
		var sky: Array = ([] if f.ship == "None" else [f.ship]) + ([] if Setup.current.thor[side].turns == 0 else ["Thor"])
		ships[side].text = "None" if sky.is_empty() else "%s, %d pts" % [" + ".join(sky), Setup.naval_cost(Setup.current, k) + Setup.THOR_POINTS * int(Setup.current.thor[side].turns)]
		var men: int = Setup.squads(force) - (1 if f.officer >= 0 else 0) # the naval officer takes a squad's place
		totals[side].text = "%d pts%s" % [Setup.points(force), "" if men == 0 else ", %d squad%s" % [men, "s" if men > 1 else ""]]
		adders[side].disabled = force.size() >= Setup.MOST
	theme_pick.select(Setup.Themes.names().find(Setup.current.theme))
	map_pick.select(all_maps.find(Setup.current.map))
	for name in ranges: ranges[name].set_pressed_no_signal(name == Setup.current.range)
	var mission: Dictionary = Setup.current.mission
	preview.show_battle(Setup.current)
	var on_map := Setup.goals_on(preview.ground)
	if not mission.goal in on_map: # no town or hill on this map
		mission.goal = "Center"
		preview.show_battle(Setup.current)
	map_note.text = preview.describe()
	map_note.tooltip_text = map_note.text
	var playing := Setup.scenario(Setup.current)
	goal_pick.select(Setup.GOALS.find(mission.goal))
	for i in Setup.GOALS.size(): goal_pick.set_item_disabled(i, not Setup.GOALS[i] in on_map)
	holder_pick.select(Setup.HOLDERS.find(mission.holder))
	turn_pick.select(Setup.TURNS.find(mission.turns))
	budget_pick.select(Setup.BUDGETS.find(mission.budget))
	crater_pick.select(mission.craters)
	for pick in [holder_pick, turn_pick, budget_pick]: pick.disabled = not playing
	mine_pick.select(mission.mines)
	hide_pick.select(mission.hidden)
	hide_pick.disabled = Setup.holder(Setup.current) < 0
	fort_pick.select(0 if mission.forts.is_empty() else (mission.forts.size() - 1) * 4 + mission.forts[0])
	fort_pick.disabled = Setup.holder(Setup.current) < 0
	mine_pick.disabled = Setup.holder(Setup.current) < 0
	crater_pick.disabled = Setup.holder(Setup.current) < 0
	for name in ranges: ranges[name].disabled = Setup.holder(Setup.current) >= 0
	begin.disabled = false
	balance.add_theme_color_override("font_color", UI.DIM)
	if playing:
		var limit := Setup.budget(Setup.current)
		var spent := [Setup.cost(Setup.current, 0), Setup.cost(Setup.current, 1)]
		for side in 2:
			var key := "yellow" if side == 0 else "red"
			totals[key].text = "%d of %d pts" % [spent[side], limit]
			totals[key].add_theme_color_override("font_color", UI.RED if spent[side] > limit else UI.DIM)
		if spent.max() > limit:
			begin.disabled = true
			var extra: int = (spent[0] if spent[0] > limit else spent[1]) - limit
			balance.text = "%s over the limit by %d point%s." % ["You are" if spent[0] > limit else "The computer is", extra, "" if extra == 1 else "s"]
			balance.add_theme_color_override("font_color", UI.RED)
		else: balance.text = "Unspent, counting toward the score: you %d, computer %d." % [limit - spent[0], limit - spent[1]]
		return
	for side in totals: totals[side].add_theme_color_override("font_color", UI.DIM)
	var mine := Setup.points(Setup.current.yellow)
	var theirs := Setup.points(Setup.current.red)
	balance.text = "Even on points." if mine == theirs else ("You have %d more points." % (mine - theirs) if mine > theirs else "The computer has %d more points." % (theirs - mine))

func vehicle_row(side: String, i: int) -> void:
	var row := HBoxContainer.new()
	lists[side].add_child(row)
	var pick := OptionButton.new()
	pick.size_flags_horizontal = SIZE_EXPAND_FILL
	pick.clip_text = true
	pick.fit_to_longest_item = false # or long names push the panel off the screen
	for v in listed:
		if v is Array: pick.add_separator(v[0])
		else: pick.add_item("%s (%d)%s" % [v if Setup.is_custom(v) else v.get_slice(" (", 0), Setup.facts(v).points, " ground" if Setup.facts(v).get("drive", "") == "ground" else ""])
	var now: String = Setup.current[side][i]
	pick.get_popup().add_theme_color_override("font_separator_color", UI.GOLD)
	pick.select(listed.find(now))
	pick.tooltip_text = Setup.describe(now)
	for k in listed.size(): if listed[k] is String: pick.set_item_tooltip(k, Setup.describe(listed[k]))
	pick.item_selected.connect(func(k):
		Setup.current[side][i] = listed[k]
		refresh())
	row.add_child(pick)
	var drop := UI.button(row, "Remove", func():
		Setup.current[side].remove_at(i)
		var f: Dictionary = Setup.current.naval[side]
		if f.officer == i: f.officer = -1
		elif f.officer > i: f.officer -= 1
		refresh())
	drop.add_theme_font_size_override("font_size", 13)
	drop.disabled = Setup.current[side].size() == 1

func add_vehicle(side: String) -> void:
	Setup.current[side].append(Setup.current[side].back())
	refresh()

func set_map(map: String) -> void:
	Setup.current.map = map
	refresh()

func step_map(by: int) -> void:
	set_map(all_maps[posmod(all_maps.find(Setup.current.map) + by, all_maps.size())])

func start_battle() -> void:
	if begin.disabled: return
	Setup.save()
	get_tree().change_scene_to_file("res://main.tscn")

func go_back() -> void:
	Setup.save()
	get_tree().change_scene_to_file("res://menu.tscn")

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		if orbit != null: close_orbit()
		else: go_back()
