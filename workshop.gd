# Vehicle workshop: design a vehicle under the rulebook's construction rules and save it for the battle setup screen.
extends Control
const Design = preload("res://design.gd")
const Combat = preload("res://combat.gd")
const Maps = preload("res://maps.gd")
const UI = preload("res://ui.gd")
const Kit = preload("res://vehicle_kit.gd")
const TABLE = {"": "Automatic", "none": "None", "hull_scout": "Scout", "hull_lance": "Lance", "hull_medium": "Medium", "hull_heavy": "Heavy", "hull_carrier": "Carrier", "hull_ground_light": "Light", "hull_ground_medium": "Medium", "hull_ground_heavy": "Heavy", "hull_ground_carrier": "Carrier",
	"nacelle_small": "Small pods", "nacelle_medium": "Mid pods", "nacelle_large": "Large pods", "skid": "Skids", "wheel_small": "Small wheels", "wheel_large": "Large wheels", "track_short": "Short tracks", "track_long": "Long tracks", "track_wide": "Wide tracks",
	"engine_single": "Single", "engine_twin": "Twin", "engine_triple": "Triple", "rear_ramp": "Ramp", "turret_dome": "Dome", "turret_small": "Small", "turret_medium": "Medium", "turret_large": "Large", "turret_missile": "Missile rack",
	"stowage": "Stowage", "intake": "Air intake", "sensor_mast": "Mast", "sensor_dish": "Dish", "fin": "Fins", "smoke_launcher": "Smoke tubes"}
const PLACES = [["hull", "Hull"], ["turret", "Turret"], ["gear", "Drive"], ["engine", "Engine"], ["deck", "Deck"], ["fin", "Shoulders"], ["mast", "Turret roof"]]
const TIPS = {"laser": "%d damage, range 20. Shields work against it.", "gauss": "Range %d. Ignores shields. Two Gauss cannons or mass drivers at most, and 300mm of Gauss.", "mdc": "Range 20. Shields work against it. Two Gauss cannons or mass drivers at most.",
	"tvlg": "%d missiles, range 6.", "smlm": "%d missile(s), range 10. Can be fired over cover at painted targets.", "vulcan": "Shoots down missiles. Turret only, one to a vehicle.", "ap": "Range 3, against infantry.",
	"arty": "Fires any artillery round at a hex in sight within 20 hexes. Turret only, one to a vehicle.", "engineer": "Cuts paths through woods and mines, and carries eight digging charges. Takes a place in each side of the hull. Grav vehicles only."}
var d := {} # the design being worked on
var source := "" # name it was last saved under or opened from
var changed := false
var filling := false # controls are being set by the code, not the player
var name_box := LineEdit.new()
var drive_pick := OptionButton.new()
var engine_box := SpinBox.new()
var armor_boxes := {}
var shield_picks := {}
var squad_box := CheckBox.new()
var dig_box := CheckBox.new()
var weapon_list := VBoxContainer.new()
var weapon_note: Label
var add_pick := OptionButton.new()
var look_picks := {}
var sheet := GridContainer.new()
var facts: Label
var verdict: Label
var save_button: Button
var popup: Control
var stand := Node3D.new()
var model: Node3D
var team := "yellow"
var spin := true

func _ready() -> void:
	theme = UI.theme()
	set_anchors_preset(PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = UI.NIGHT
	back.set_anchors_preset(PRESET_FULL_RECT)
	back.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(back)
	top_bar()
	body_panel()
	view_panel()
	weapon_panel()
	facts = UI.label(self, "", 17)
	facts.position = Vector2(184, 736)
	verdict = UI.label(self, "", 14, UI.DIM)
	verdict.position = Vector2(184, 764)
	verdict.size = Vector2(1072, 22)
	verdict.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	verdict.mouse_filter = MOUSE_FILTER_STOP
	var leave := UI.button(self, "Main menu", go_back)
	leave.position = Vector2(24, 738)
	leave.size = Vector2(140, 44)
	get_window().files_dropped.connect(import)
	start_with(Design.blank(), "")

func _exit_tree() -> void:
	if get_window().files_dropped.is_connected(import): get_window().files_dropped.disconnect(import)

# ---- Controls

func top_bar() -> void:
	var bar := HBoxContainer.new()
	bar.position = Vector2(24, 14)
	bar.size = Vector2(1232, 36)
	add_child(bar)
	UI.label(bar, "Vehicle workshop", 20, Color.WHITE, true).size_flags_horizontal = SIZE_EXPAND_FILL
	UI.label(bar, "Name", 15, UI.DIM)
	name_box.custom_minimum_size.x = 230
	name_box.max_length = 40
	name_box.placeholder_text = "Name your vehicle"
	name_box.text_changed.connect(func(_t): changed = true)
	name_box.text_submitted.connect(func(_t): name_box.release_focus())
	bar.add_child(name_box)
	save_button = UI.button(bar, "Save", save, true)
	save_button.tooltip_text = "Ctrl+S"
	UI.button(bar, "New", func(): unless_unsaved(func(): start_with(Design.blank(), "")))
	UI.button(bar, "Open", func(): unless_unsaved(ask_open)).tooltip_text = "Open one of your vehicles, or start from a canon one"
	UI.button(bar, "Show folder", show_folder).tooltip_text = "Your vehicles, one file each. Send a file to a friend, or put theirs here to use it.\nYou can also drop a vehicle file onto this window."

func line(box: Control, text: String, tip := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	box.add_child(row)
	var l := UI.label(row, text, 15, UI.DIM)
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.tooltip_text = tip
	l.mouse_filter = MOUSE_FILTER_PASS
	return row

func body_panel() -> void:
	var box := UI.panel(self, Rect2(24, 64, 350, 660))
	UI.label(box, "Body", 18)
	for text in ["Grav vehicle", "Ground vehicle"]: drive_pick.add_item(text)
	drive_pick.item_selected.connect(func(i):
		var was := d
		d = Design.blank(i == 1) # shields, engines and parts differ, so those start over
		d.weapons = was.weapons.filter(func(w): return i == 0 or not w.name in [Design.GEAR, "GPE-1A Cannon", "GPA5 Cannon"])
		d.infantry = was.infantry
		touched())
	drive_pick.custom_minimum_size.x = 170
	line(box, "Type").add_child(drive_pick)
	engine_box.min_value = 50
	engine_box.max_value = Design.TOP_ENGINE
	engine_box.step = 50
	engine_box.custom_minimum_size.x = 170
	engine_box.value_changed.connect(func(v): choose(func(): d.engine = int(v)))
	line(box, "Engine rating", "The power it gives. What the systems leave over becomes thrust.\nGround engines weigh five times as much.").add_child(engine_box)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for text in ["", "Armor", "Shield"]: UI.label(grid, text, 14, UI.GOLD)
	for side in Design.SIDES:
		UI.label(grid, side, 15, UI.DIM).size_flags_horizontal = SIZE_EXPAND_FILL
		var plates := SpinBox.new()
		plates.max_value = Design.TOP_ARMOR
		plates.step = 10
		plates.custom_minimum_size.x = 100
		plates.value_changed.connect(func(v): choose(func(): d.armor[side] = int(v)))
		grid.add_child(plates)
		armor_boxes[side] = plates
		if not side in Design.SHIELDED:
			UI.label(grid, "")
			continue
		var pick := OptionButton.new()
		for s in Design.SHIELD_POWER:
			pick.add_item("None" if s == 0 else str(s))
			pick.set_item_tooltip(pick.item_count - 1, "No shield" if s == 0 else "Takes %d off the enemy's chance to hit, for %d power" % [s / 10, Design.SHIELD_POWER[s]])
		pick.custom_minimum_size.x = 100
		pick.item_selected.connect(func(i): choose(func(): d.shield[side] = Design.SHIELD_POWER.keys()[i]))
		grid.add_child(pick)
		shield_picks[side] = pick
	squad_box.text = "Carries an infantry squad"
	squad_box.tooltip_text = "Eight tons and 8 power"
	squad_box.toggled.connect(func(on): choose(func(): d.infantry = on))
	box.add_child(squad_box)
	dig_box.text = "Digging cannons"
	dig_box.tooltip_text = "Four charges that blow a crater to hide in. They weigh a tenth of the vehicle."
	dig_box.toggled.connect(func(on): choose(func(): d.digging = on))
	box.add_child(dig_box)

func view_panel() -> void:
	var box := UI.panel(self, Rect2(386, 64, 440, 660))
	var head := HBoxContainer.new()
	box.add_child(head)
	UI.label(head, "Appearance", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	UI.button(head, "Swap color", func():
		team = "red" if team == "yellow" else "yellow"
		show_model())
	var frame := SubViewportContainer.new()
	frame.stretch = true
	frame.size_flags_vertical = SIZE_EXPAND_FILL
	frame.tooltip_text = "Drag to turn it"
	frame.gui_input.connect(func(e):
		if e is InputEventMouseMotion and e.button_mask != 0:
			spin = false
			stand.rotation.y += e.relative.x * 0.01)
	box.add_child(frame)
	var port := SubViewport.new()
	port.own_world_3d = true
	port.msaa_3d = Viewport.MSAA_4X
	frame.add_child(port)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("232b3b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("a9bbd8")
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	port.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -50, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	port.add_child(sun)
	var cam := Camera3D.new()
	port.add_child(cam)
	cam.fov = 35
	cam.position = Vector3(0, 1.45, 2.75)
	cam.look_at_from_position(cam.position, Vector3(0, 0.16, 0))
	port.add_child(stand)
	stand.rotation.y = 0.75
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for place in PLACES:
		UI.label(grid, place[1], 14, UI.DIM)
		var pick := OptionButton.new()
		pick.size_flags_horizontal = SIZE_EXPAND_FILL
		pick.fit_to_longest_item = false
		pick.clip_text = true
		pick.add_theme_font_size_override("font_size", 13)
		pick.tooltip_text = "Looks only. It makes no difference to play."
		pick.item_selected.connect(func(i): choose(func(): d.look[place[0]] = pick.get_item_metadata(i)))
		grid.add_child(pick)
		look_picks[place[0]] = pick

func weapon_panel() -> void:
	var box := UI.panel(self, Rect2(838, 64, 418, 660))
	var head := HBoxContainer.new()
	box.add_child(head)
	UI.label(head, "Weapons", 18).size_flags_horizontal = SIZE_EXPAND_FILL
	weapon_note = UI.label(head, "", 14, UI.DIM)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	weapon_list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(weapon_list)
	fill_weapons(add_pick)
	add_pick.text = "Add a weapon"
	add_pick.item_selected.connect(func(i):
		var name: String = add_pick.get_item_text(i)
		d.weapons.append({"name": name, "mount": Design.mounts_for(name)[0]})
		touched())
	box.add_child(add_pick)
	UI.label(box, "Worksheet", 18)
	sheet.columns = 4
	sheet.add_theme_constant_override("h_separation", 14)
	sheet.add_theme_constant_override("v_separation", 1)
	box.add_child(sheet)

func fill_weapons(pick: OptionButton) -> void:
	for name: String in Design.WEAPONS:
		pick.add_item(name)
		var kind := Design.kind_of(name)
		var tip: String = TIPS[kind]
		if tip.contains("%d"): tip = tip % (Combat.LASER[name] if kind == "laser" else Combat.RANGE[name] if kind == "gauss" else int(name.get_slice(" ", 1)))
		var w: Array = Design.WEAPONS[name]
		pick.set_item_tooltip(pick.item_count - 1, "%s\n%d tons, %d power, %s" % [tip, w[1], w[0], money(w[2])])

static func money(n: int) -> String:
	var s := str(n)
	for i in range(s.length() - 3, 0, -3): s = s.insert(i, ",")
	return s

# ---- The design

func choose(change: Callable) -> void:
	if filling: return
	change.call()
	touched()

func touched() -> void:
	changed = true
	refresh()

func start_with(design: Dictionary, name: String) -> void:
	d = design
	source = name
	name_box.text = name
	refresh()
	changed = false

func refresh() -> void:
	filling = true
	var ground: bool = d.drive == "ground"
	drive_pick.select(1 if ground else 0)
	engine_box.value = d.engine
	for side in armor_boxes: armor_boxes[side].value = d.armor[side]
	for side in shield_picks:
		shield_picks[side].select(Design.SHIELD_POWER.keys().find(d.shield[side]))
		shield_picks[side].disabled = ground
	squad_box.button_pressed = d.infantry
	dig_box.button_pressed = d.digging
	for place in look_picks:
		var pick: OptionButton = look_picks[place]
		pick.clear()
		for part in [""] + Design.parts_for(d.drive, place):
			if part == "" and place in ["deck", "fin", "mast"]: continue # nothing is ever added there unasked
			pick.add_item(TABLE[part])
			pick.set_item_metadata(pick.item_count - 1, part)
			if part == d.look[place]: pick.select(pick.item_count - 1)
	filling = false
	for old in weapon_list.get_children() + sheet.get_children():
		old.get_parent().remove_child(old)
		old.queue_free()
	if d.weapons.is_empty(): UI.label(weapon_list, "None yet.", 14, UI.DIM)
	for i in d.weapons.size(): weapon_row(i)
	var w := Design.worksheet(d)
	weapon_note.text = "%d of %d places" % [w.places, Design.MOST_WEAPONS]
	add_pick.select(-1)
	add_pick.text = "Add a weapon"
	add_pick.disabled = w.places >= Design.MOST_WEAPONS
	for text in ["System", "Power", "Tons", "Cost"]: cell(text, UI.GOLD)
	for l in w.lines:
		cell(l[0], UI.DIM)
		for n in l.slice(1): cell(money(n), Color.WHITE)
	cell("Total", Color.WHITE)
	for n in [w.power, w.mass, w.cost]: cell(money(n), UI.GOLD)
	facts.text = "%s    %s %d    %d tons    %d points    Power %s of %s" % [w.type, "Movement" if ground else "Thrust", w.thrust, w.mass, w.points, money(w.power), money(d.engine)]
	var wrong := Design.problems(d)
	save_button.disabled = not wrong.is_empty()
	if wrong.is_empty(): say("It follows the construction rules.")
	else: say(" ".join(wrong), UI.RED)
	show_model()

func cell(text: String, color: Color) -> void:
	var l := UI.label(sheet, text, 13, color)
	if sheet.get_child_count() % 4 == 1: l.size_flags_horizontal = SIZE_EXPAND_FILL
	else: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func weapon_row(i: int) -> void:
	var w: Dictionary = d.weapons[i]
	var row := HBoxContainer.new()
	weapon_list.add_child(row)
	var pick := OptionButton.new()
	fill_weapons(pick)
	pick.size_flags_horizontal = SIZE_EXPAND_FILL
	pick.fit_to_longest_item = false
	pick.clip_text = true
	var names := Design.WEAPONS.keys()
	pick.select(names.find(w.name))
	pick.tooltip_text = pick.get_item_tooltip(pick.selected)
	pick.item_selected.connect(func(k):
		w.name = names[k]
		if not w.mount in Design.mounts_for(w.name): w.mount = Design.mounts_for(w.name)[0]
		touched())
	row.add_child(pick)
	var place := OptionButton.new()
	var allowed := Design.mounts_for(w.name)
	for m in allowed: place.add_item("Both hulls" if m == "Hull" else m)
	place.select(allowed.find(w.mount))
	place.disabled = allowed.size() == 1
	place.custom_minimum_size.x = 108
	place.tooltip_text = "Turret weapons fire all around. Hull weapons fire forward."
	place.item_selected.connect(func(k):
		w.mount = allowed[k]
		touched())
	row.add_child(place)
	UI.button(row, "Remove", func():
		d.weapons.remove_at(i)
		touched()).add_theme_font_size_override("font_size", 13)

func show_model() -> void:
	if model != null: model.queue_free()
	model = Kit.build(Design.recipe(d), team).root
	if d.drive == "grav": model.position.y = 0.06
	stand.add_child(model)

func _process(delta: float) -> void:
	if spin: stand.rotation.y += delta * 0.25

func say(text: String, color := UI.DIM) -> void:
	verdict.text = text
	verdict.tooltip_text = text
	verdict.add_theme_color_override("font_color", color)

# ---- Files

func save() -> void:
	save_then(func(): pass)

func save_then(next: Callable) -> void:
	var wrong := Design.problems(d)
	if not wrong.is_empty():
		say("It cannot be saved yet. " + " ".join(wrong), UI.RED)
		return
	var name := Maps.tidy(name_box.text)
	var trouble := Design.name_trouble(name)
	if trouble != "":
		say(trouble, UI.RED)
		name_box.grab_focus()
		return
	name_box.text = name
	if name.to_lower() != source.to_lower() and FileAccess.file_exists(Design.path(name)):
		ask("You already have a vehicle called %s. Replace it?" % name, [["Replace", func(): store(name, next)], ["Cancel", func(): pass]])
	else: store(name, next)

func store(name: String, next: Callable) -> void:
	if not Design.save(name, d):
		say("Could not save the vehicle: the folder cannot be written to.", UI.RED)
		return
	source = name
	changed = false
	Combat.refresh()
	say("Saved %s. It is now under Custom in the vehicle list when you set up a battle." % name, UI.GOLD)
	next.call()

# A vehicle file dropped on the window.
func import(files: PackedStringArray) -> void:
	for f in files:
		if f.get_extension().to_lower() != "json": continue
		unless_unsaved(func():
			var got := Design.read(f)
			if got.has("error"):
				say("Cannot use %s: %s" % [f.get_file(), got.error], UI.RED)
				return
			start_with(got.design, "")
			name_box.text = Maps.tidy(f.get_file().get_basename())
			changed = true
			say("Read %s. Save it to add it to your vehicles." % f.get_file(), UI.GOLD))
		return

func show_folder() -> void:
	DirAccess.make_dir_recursive_absolute(Design.FOLDER)
	OS.shell_open(ProjectSettings.globalize_path(Design.FOLDER))

func unless_unsaved(next: Callable) -> void:
	if not changed:
		next.call()
		return
	ask("This vehicle has changes you have not saved.", [["Save", func(): save_then(next)], ["Discard them", func():
		changed = false
		next.call()], ["Cancel", func(): pass]])

func go_back() -> void:
	unless_unsaved(func(): get_tree().change_scene_to_file("res://menu.tscn"))

# ---- Questions and lists, over everything else

func open_popup(tall: float) -> VBoxContainer:
	close_popup()
	popup = ColorRect.new()
	popup.color = Color(0.03, 0.05, 0.09, 0.75)
	popup.set_anchors_preset(PRESET_FULL_RECT)
	add_child(popup)
	return UI.panel(popup, Rect2(400, (800 - tall) / 2, 480, tall))

func close_popup() -> void:
	if popup != null: popup.queue_free()
	popup = null

func ask(text: String, answers: Array) -> void:
	var box := open_popup(150)
	var l := UI.label(box, text, 17)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	box.add_child(row)
	for i in answers.size():
		var b := UI.button(row, answers[i][0], func():
			close_popup()
			answers[i][1].call(), i == 0)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		if i == 0: b.grab_focus()

func ask_open() -> void:
	var box := open_popup(640)
	UI.label(box, "Open a vehicle", 20)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	UI.label(list, "Your vehicles", 14, UI.GOLD)
	var mine := Design.mine()
	if mine.is_empty(): UI.label(list, "None yet. Vehicles you save or put in the folder appear here.", 14, UI.DIM)
	for name: String in mine:
		var row := HBoxContainer.new()
		list.add_child(row)
		var b := UI.button(row, "%s (%d)" % [name, Design.worksheet(mine[name]).points], func():
			close_popup()
			start_with(mine[name], name))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UI.button(row, "Delete", func(): ask("Delete %s for good?" % name, [["Keep it", ask_open], ["Delete", func():
			Design.remove(name)
			Combat.refresh()
			if source == name: source = ""
			ask_open()]]))
	for text in Design.trouble:
		var l := UI.label(list, "Cannot use " + text, 13, UI.RED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.label(list, "Start from a canon vehicle", 14, UI.GOLD)
	var all := Design.canon()
	var names := all.keys()
	names.sort()
	for name: String in names:
		var b := UI.button(list, "%s (%d)" % [name, all[name].points], func():
			close_popup()
			start_with(Design.from_canon(name), "")
			if all[name].weapons.any(func(w): return w.name == "SMLM 4"): say("Its SMLM 4 is now an SMLM 2, the largest the construction rules offer.", UI.GOLD))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var foot := HBoxContainer.new()
	box.add_child(foot)
	for b in [UI.button(foot, "Show folder", show_folder), UI.button(foot, "Cancel", close_popup)]: b.size_flags_horizontal = SIZE_EXPAND_FILL

func _unhandled_key_input(e: InputEvent) -> void:
	if not e.pressed or e.echo: return
	if popup != null:
		if e.keycode == KEY_ESCAPE: close_popup()
	elif e.keycode == KEY_S and e.is_command_or_control_pressed(): save()
	elif e.keycode == KEY_ESCAPE: go_back()
