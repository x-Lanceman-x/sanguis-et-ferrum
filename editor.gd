# Map editor: paint terrain, heights, rivers, roads and buildings on a flat map, look at it in 3D, save it, play it.
extends Control
const Rules = preload("res://rules.gd")
const Combat = preload("res://combat.gd")
const Maps = preload("res://maps.gd")
const Setup = preload("res://setup.gd")
const Themes = preload("res://themes.gd")
const Preview = preload("res://map_preview.gd")
const Terrain = preload("res://terrain.gd")
const UI = preload("res://ui.gd")
const AREA = Rect2(232, 56, 1036, 700)
const SMALLEST = Vector2i(16, 10)
const LARGEST = Vector2i(50, 30)
const TOP = 9 # highest level
# name, shortcut, tooltip
const TOOLS = [["Clear", KEY_1, "Open ground"], ["Light Woods", KEY_2, "2 VP, limit 8, blocks sight, -1 to hit"], ["Heavy Woods", KEY_3, "3 VP, limit 6, blocks sight, -2 to hit"], ["Lake", KEY_4, "Grav vehicles only, unless a road bridges it"],
	["Rubble", KEY_5, "2 VP for grav vehicles, 4 for the rest, -1 to hit"], ["Buildings", KEY_6, "Uses the floors and armor set below. 1 VP, limit 10, blocks sight, -2 to hit"], ["Height", KEY_7, "Left button raises a level, right button lowers"], ["River", KEY_8, "Drag from hex to hex; right button removes. Drag off the map to run off the edge"],
	["Road", KEY_9, "Drag from hex to hex; right button removes. Bridges rivers and lakes"]]
static var handoff := "" # the map to reopen when coming back from a test battle
var g # Rules, for its hexes
var map_name := ""
var source := "" # file it was last saved to or opened from
var changed := false
var tool := "Light Woods"
var brush := 1
var floors := 3
var armor := 20
var look := "Grass"
var base := Vector2.ZERO # screen position of hex 0,0
var r := 20.0
var hover := Vector2i.ZERO
var stroke := 0 # mouse button held for painting
var last := Vector2i.ZERO # hex the line tools are drawing from
var touched := {} # hexes already changed by this stroke
var past: Array = [] # for undo: whole maps, as saved text sizes are small
var future: Array = []
var tools := {}
var sizes: Array = [] # brush buttons
var canvas := Control.new()
var status: Label
var name_box := LineEdit.new()
var wide := SpinBox.new()
var tall := SpinBox.new()
var floor_box := HSlider.new()
var armor_box := HSlider.new()
var floor_text: Label
var armor_text: Label
var view_button: Button
var view: SubViewportContainer
var orbit := {"focus": Vector3.ZERO, "yaw": 0.0, "pitch": 48.0, "dist": 30.0}
var cam := Camera3D.new()
var popup: Control # open list or question

func _ready() -> void:
	theme = UI.theme()
	set_anchors_preset(PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = UI.NIGHT
	back.set_anchors_preset(PRESET_FULL_RECT)
	back.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(back)
	canvas.position = AREA.position
	canvas.size = AREA.size
	canvas.clip_contents = true
	canvas.draw.connect(draw_map)
	canvas.gui_input.connect(on_canvas)
	canvas.mouse_exited.connect(func(): hover = Vector2i.ZERO; canvas.queue_redraw())
	add_child(canvas)
	top_bar()
	side_bar()
	status = UI.label(self, "", 14, UI.DIM)
	status.position = Vector2(232, 766)
	status.size = Vector2(1036, 24)
	get_window().files_dropped.connect(import)
	if handoff != "": open(handoff)
	else: start_new(26, 15)
	handoff = ""

func _exit_tree() -> void:
	if get_window().files_dropped.is_connected(import): get_window().files_dropped.disconnect(import)

# ---- Controls

func top_bar() -> void:
	var bar := HBoxContainer.new()
	bar.position = Vector2(232, 12)
	bar.size = Vector2(1036, 34)
	add_child(bar)
	UI.label(bar, "Name", 15, UI.DIM)
	name_box.custom_minimum_size.x = 210
	name_box.max_length = 40
	name_box.placeholder_text = "Name your map"
	name_box.text_changed.connect(func(_t): changed = true)
	name_box.text_submitted.connect(func(_t): name_box.release_focus())
	bar.add_child(name_box)
	UI.button(bar, "Save", save, true).tooltip_text = "Ctrl+S"
	UI.button(bar, "New", func(): unless_unsaved(ask_new))
	UI.button(bar, "Open", func(): unless_unsaved(ask_open))
	UI.button(bar, "Undo", undo).tooltip_text = "Ctrl+Z"
	UI.button(bar, "Redo", redo).tooltip_text = "Ctrl+Y"
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(gap)
	view_button = UI.button(bar, "View in 3D", toggle_view)
	view_button.tooltip_text = "Tab"
	UI.button(bar, "Play this map", play)

func side_bar() -> void:
	var box := UI.panel(self, Rect2(12, 12, 208, 776))
	box.add_theme_constant_override("separation", 5)
	UI.label(box, "Map editor", 18, Color.WHITE)
	var together := ButtonGroup.new()
	for t in TOOLS:
		var b := UI.button(box, "%s  %s" % [OS.get_keycode_string(t[1]), t[0]], pick_tool.bind(t[0]))
		b.toggle_mode = true
		b.button_group = together
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = t[2]
		b.focus_mode = FOCUS_NONE
		b.add_theme_stylebox_override("pressed", UI.flat(UI.GOLD))
		b.add_theme_color_override("font_pressed_color", Color.BLACK)
		tools[t[0]] = b
	tools[tool].set_pressed_no_signal(true)
	UI.label(box, "Brush size", 14, UI.DIM)
	var size_line := HBoxContainer.new()
	box.add_child(size_line)
	var ring := ButtonGroup.new()
	for n in [1, 2, 3]:
		var b := UI.button(size_line, str([1, 7, 19][n - 1]), set_brush.bind(n))
		sizes.append(b)
		b.toggle_mode = true
		b.button_group = ring
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.focus_mode = FOCUS_NONE
		b.tooltip_text = "Hexes painted at once ([ and ] change it)"
		b.add_theme_stylebox_override("pressed", UI.flat(UI.GOLD))
		b.add_theme_color_override("font_pressed_color", Color.BLACK)
		if n == 1: b.set_pressed_no_signal(true)
	floor_text = UI.label(box, "", 14, UI.DIM)
	slider(box, floor_box, 10, floors, func(v): floors = int(v); captions())
	armor_text = UI.label(box, "", 14, UI.DIM)
	slider(box, armor_box, 40, armor, func(v): armor = int(v); captions())
	captions()
	UI.label(box, "Map size", 14, UI.DIM)
	var size_row := HBoxContainer.new()
	box.add_child(size_row)
	for s in [[wide, SMALLEST.x, LARGEST.x], [tall, SMALLEST.y, LARGEST.y]]:
		s[0].min_value = s[1]
		s[0].max_value = s[2]
		s[0].size_flags_horizontal = SIZE_EXPAND_FILL
		size_row.add_child(s[0])
	UI.button(box, "Resize", resize_map).tooltip_text = "Adds or removes hexes on the right and bottom"
	UI.label(box, "Show as", 14, UI.DIM)
	var themes := OptionButton.new()
	for n in Themes.names(): themes.add_item(n)
	themes.tooltip_text = "Only for looking at it here. The environment is chosen for each battle."
	themes.item_selected.connect(func(i):
		look = Themes.names()[i]
		canvas.queue_redraw()
		if view != null: build_view())
	box.add_child(themes)
	var gap := Control.new()
	gap.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(gap)
	UI.button(box, "Main menu", func(): unless_unsaved(func(): get_tree().change_scene_to_file("res://menu.tscn")))

func slider(box: Control, s: HSlider, most: int, now: int, then: Callable) -> void:
	s.min_value = 1
	s.max_value = most
	s.value = now
	s.focus_mode = FOCUS_NONE
	s.value_changed.connect(then)
	box.add_child(s)

func captions() -> void:
	floor_text.text = "Building floors: %d" % floors
	armor_text.text = "Armor on each floor: %d" % armor

func pick_tool(name: String) -> void:
	tool = name
	for t in tools: tools[t].set_pressed_no_signal(t == name)
	say("%s: %s" % [name, TOOLS.filter(func(t): return t[0] == name)[0][2]])

func set_brush(n: int) -> void:
	brush = clampi(n, 1, 3)
	for i in 3: sizes[i].set_pressed_no_signal(i == brush - 1)
	canvas.queue_redraw()

func say(text: String, color := UI.DIM) -> void:
	status.text = text
	status.add_theme_color_override("font_color", color)

# ---- The map

func blank_hex(terrain := "Clear") -> Dictionary:
	var h := {"terrain": terrain, "elev": 0, "edges": [], "roads": []}
	if terrain == "Buildings": h.merge({"floors": floors, "armor": armor})
	return h

func start_new(w: int, h: int, terrain := "Clear") -> void:
	g = Rules.new()
	g.width = w
	g.height = h
	for x in range(1, w + 1):
		for y in range(1, h + 1): g.hexes[Vector2i(x, y)] = blank_hex(terrain)
	opened("", "")

func open(map: String) -> void:
	var fresh = Rules.new()
	fresh.load_map(Maps.path(map))
	if fresh.width < 1 or fresh.height < 1:
		say("Could not read that map.", UI.RED)
		if g == null: start_new(26, 15)
		return
	g = fresh
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			if not g.hexes.has(Vector2i(x, y)): g.hexes[Vector2i(x, y)] = blank_hex()
	var own := map.begins_with(Maps.MINE)
	opened(Maps.title(map) if own else Maps.tidy(Maps.title(map)) + " copy", map if own else "")
	say("Opened %s." % Maps.title(map) if own else "Opened a copy: the built-in map stays as it is.")

func opened(title: String, file: String) -> void:
	map_name = title
	name_box.text = title
	source = file
	changed = false
	past = []
	future = []
	wide.set_value_no_signal(g.width)
	tall.set_value_no_signal(g.height)
	fit()
	if view != null: build_view()

func fit() -> void:
	var f := Preview.frame(g, AREA.size)
	base = f[0]
	r = f[1]
	canvas.queue_redraw()

func snapshot() -> Dictionary:
	return {"w": g.width, "h": g.height, "hexes": g.hexes.duplicate(true)}

func remember() -> void:
	past.append(snapshot())
	if past.size() > 60: past.pop_front()
	future = []
	changed = true

func restore(s: Dictionary) -> void:
	var resized: bool = s.w != g.width or s.h != g.height
	g.width = s.w
	g.height = s.h
	g.hexes = s.hexes
	wide.set_value_no_signal(g.width)
	tall.set_value_no_signal(g.height)
	changed = true
	if resized: fit()
	canvas.queue_redraw()
	if view != null: build_view()

func undo() -> void:
	if past.is_empty(): return
	future.append(snapshot())
	restore(past.pop_back())

func redo() -> void:
	if future.is_empty(): return
	past.append(snapshot())
	restore(future.pop_back())

func resize_map() -> void:
	var w := int(wide.value)
	var h := int(tall.value)
	if w == g.width and h == g.height: return
	remember()
	g.width = w
	g.height = h
	for c in g.hexes.keys():
		if c.x > w or c.y > h: g.hexes.erase(c)
	for x in range(1, w + 1):
		for y in range(1, h + 1):
			if not g.hexes.has(Vector2i(x, y)): g.hexes[Vector2i(x, y)] = blank_hex()
	fit()
	if view != null: build_view()

func inside(c: Vector2i) -> bool:
	return c.x >= 1 and c.y >= 1 and c.x <= g.width and c.y <= g.height

func hex_near(at: Vector2) -> Vector2i:
	var p := (at - base) / r
	var best := Vector2i.ZERO
	var near := INF
	var column := roundi(p.x / 1.5)
	for x in range(column - 1, column + 2):
		var row := roundi(p.y / sqrt(3.0) - (0.5 if x % 2 == 0 else 0.0))
		for y in range(row - 1, row + 2):
			var d := p.distance_squared_to(Combat.point(Vector2i(x, y)))
			if d < near:
				near = d
				best = Vector2i(x, y)
	return best

func under_brush(c: Vector2i) -> Array:
	if tool in ["River", "Road"]: return [c] if inside(c) else []
	var list: Array = []
	for x in range(c.x - brush, c.x + brush + 1):
		for y in range(c.y - brush, c.y + brush + 1):
			if inside(Vector2i(x, y)) and Combat.distance(c, Vector2i(x, y)) < brush: list.append(Vector2i(x, y))
	return list

# One dab of the brush. "erase" is the right button.
func dab(c: Vector2i, erase: bool) -> void:
	if tool in ["River", "Road"]:
		if last != Vector2i.ZERO and last != c: draw_line_to(c, erase)
		last = c
		return
	for q in under_brush(c):
		if touched.has(q): continue
		touched[q] = true
		var h: Dictionary = g.hexes[q]
		if tool == "Height": h.elev = clampi(h.elev + (-1 if erase else 1), 0, TOP)
		else:
			h.terrain = "Clear" if erase else tool
			h.erase("floors")
			h.erase("armor")
			if h.terrain == "Buildings": h.merge({"floors": floors, "armor": armor})

# Joins neighbouring hexes along the drag, so quick strokes leave no gaps.
func draw_line_to(c: Vector2i, erase: bool) -> void:
	var key := "edges" if tool == "River" else "roads"
	var at := last
	for i in 80:
		if at == c: return
		var best := 0
		for d in 6:
			if Combat.point(Rules.neighbor(at, d)).distance_to(Combat.point(c)) < Combat.point(Rules.neighbor(at, best)).distance_to(Combat.point(c)): best = d
		var to := Rules.neighbor(at, best)
		for end in [[at, best], [to, (best + 3) % 6]]:
			if not inside(end[0]): continue
			var list: Array = g.hexes[end[0]][key]
			if erase: list.erase(end[1])
			elif not end[1] in list: list.append(end[1])
			list.sort()
		at = to

func on_canvas(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			base += e.relative
			canvas.queue_redraw()
			return
		hover = hex_near(e.position)
		if stroke != 0: dab(hover, stroke == MOUSE_BUTTON_RIGHT)
		elif inside(hover): describe_hex(hover)
		canvas.queue_redraw()
	elif e is InputEventMouseButton:
		if e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			get_viewport().gui_release_focus()
			if e.pressed and stroke == 0:
				remember()
				stroke = e.button_index
				touched = {}
				last = Vector2i.ZERO
				dab(hex_near(e.position), stroke == MOUSE_BUTTON_RIGHT)
			elif not e.pressed and e.button_index == stroke:
				stroke = 0
				if past.back().hexes == g.hexes: past.pop_back() # nothing changed
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var by := 1.12 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1 / 1.12
			by = clampf(r * by, 8, 70) / r
			base = e.position + (base - e.position) * by
			r *= by
		canvas.queue_redraw()

func describe_hex(c: Vector2i) -> void:
	var h: Dictionary = g.hexes[c]
	var text := "Hex %d,%d   %s, level %d" % [c.x, c.y, h.terrain, h.elev]
	if h.terrain == "Buildings": text += ", %d floors, armor %d" % [h.floors, h.armor]
	if not h.edges.is_empty(): text += ", river"
	if not h.roads.is_empty(): text += ", road"
	say(text + "      Left button paints, right erases, middle drags, wheel zooms, F fits the map")

func draw_map() -> void:
	canvas.draw_rect(Rect2(Vector2.ZERO, AREA.size), Color("0f141d"))
	Preview.paint(canvas, g, Themes.get_theme(look).map, base, r, true)
	if hover == Vector2i.ZERO: return
	for c in under_brush(hover):
		var ring := PackedVector2Array()
		for k in 7: ring.append(base + Combat.point(c) * r + Vector2.from_angle(k * PI / 3) * r * 0.95)
		canvas.draw_polyline(ring, Color.WHITE, 2.0)

# ---- 3D view

func toggle_view() -> void:
	if view != null:
		view.queue_free()
		view = null
		view_button.text = "View in 3D"
		say("Back to editing.")
		return
	view_button.text = "Back to editing"
	orbit = {"focus": Vector3(g.width * 0.77, 0, g.height * 0.93), "yaw": 0.0, "pitch": 48.0, "dist": 30.0 * maxf(1.0, maxf(g.width / 27.0, g.height / 15.0))}
	build_view()
	say("Drag to turn, middle-drag to move, wheel to zoom. Tab goes back to editing.")

func build_view() -> void:
	if view != null: view.queue_free()
	var T := Themes.get_theme(look)
	view = SubViewportContainer.new()
	view.position = AREA.position
	view.size = AREA.size
	view.stretch = true
	add_child(view)
	if popup != null: move_child(popup, -1)
	view.gui_input.connect(on_view)
	var port := SubViewport.new()
	port.own_world_3d = true
	port.msaa_3d = Viewport.MSAA_4X
	view.add_child(port)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(T.back)
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color(T.ambient)
	we.environment.ambient_light_energy = T.ambient_energy
	port.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(T.sun_angle[0], T.sun_angle[1], 0)
	sun.light_color = Color(T.sun)
	sun.light_energy = T.sun_energy
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80 * maxf(1.0, maxf(g.width / 27.0, g.height / 15.0))
	port.add_child(sun)
	cam = Camera3D.new()
	cam.fov = 50
	port.add_child(cam)
	g.raise_buildings()
	var land := Terrain.new()
	port.add_child(land)
	land.build(g, T)
	aim()

func aim() -> void:
	cam.position = orbit.focus + Vector3(0, sin(deg_to_rad(orbit.pitch)), cos(deg_to_rad(orbit.pitch))).rotated(Vector3.UP, orbit.yaw) * orbit.dist
	cam.look_at_from_position(cam.position, orbit.focus)

func on_view(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_MIDDLE or (e.button_mask & MOUSE_BUTTON_MASK_RIGHT and e.shift_pressed):
			orbit.focus += Vector3(-e.relative.x, 0, -e.relative.y).rotated(Vector3.UP, orbit.yaw) * orbit.dist * 0.0012
		elif e.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			orbit.yaw -= e.relative.x * 0.006
			orbit.pitch = clampf(orbit.pitch + e.relative.y * 0.3, 8, 89)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP: orbit.dist = maxf(4, orbit.dist * 0.9)
		if e.button_index == MOUSE_BUTTON_WHEEL_DOWN: orbit.dist = minf(120, orbit.dist * 1.1)
	aim()

# ---- Files

func save() -> void:
	save_then(func(): pass)

func save_then(next: Callable) -> void:
	var name := Maps.tidy(name_box.text)
	if name == "":
		say("Give the map a name first.", UI.RED)
		name_box.grab_focus()
		return
	name_box.text = name
	var file := Maps.MINE + name
	if file.to_lower() != source.to_lower() and Maps.mine().any(func(m): return m.to_lower() == file.to_lower()):
		ask("You already have a map called %s. Replace it?" % name, [["Replace", func(): store(name, next)], ["Cancel", func(): pass]])
	else: store(name, next)

func store(name: String, next: Callable) -> void:
	if not Maps.save(name, g):
		say("Could not save the map: the folder cannot be written to.", UI.RED)
		return
	map_name = name
	source = Maps.MINE + name
	changed = false
	say("Saved %s. It is now in the map list when you set up a battle." % name, UI.GOLD)
	next.call()

func play() -> void:
	save_then(func():
		Setup.recall()
		Setup.current.map = source
		handoff = source
		get_tree().change_scene_to_file("res://lobby.tscn"))

# Maps dropped onto the window are added to the player's own.
func import(files: PackedStringArray) -> void:
	for f in files:
		if f.get_extension().to_lower() != "map": continue
		unless_unsaved(func():
			var fresh = Rules.new()
			fresh.load_map(f)
			if fresh.width < 1 or fresh.width > 100 or fresh.height < 1 or fresh.height > 100:
				say("%s is not a map this game can read." % f.get_file(), UI.RED)
				return
			g = fresh
			for x in range(1, g.width + 1):
				for y in range(1, g.height + 1):
					if not g.hexes.has(Vector2i(x, y)): g.hexes[Vector2i(x, y)] = blank_hex()
			opened(Maps.tidy(f.get_file().get_basename()), "")
			changed = true
			say("Imported %s. Save it to keep it." % f.get_file()))
		return

func unless_unsaved(next: Callable) -> void:
	if not changed:
		next.call()
		return
	ask("This map has changes you have not saved.", [["Save", func(): save_then(next)], ["Discard them", func(): changed = false; next.call()], ["Cancel", func(): pass]])

# ---- Questions and lists, over everything else

func open_popup(height: float) -> VBoxContainer:
	close_popup()
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.05, 0.09, 0.75)
	shade.set_anchors_preset(PRESET_FULL_RECT)
	add_child(shade)
	popup = shade
	return UI.panel(shade, Rect2(400, 400 - height / 2, 480, height))

func close_popup() -> void:
	if popup != null: popup.queue_free()
	popup = null

func ask(question: String, answers: Array) -> void:
	var box := open_popup(150)
	var text := UI.label(box, question, 17)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD
	text.size_flags_vertical = SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	box.add_child(row)
	for a in answers:
		var b := UI.button(row, a[0], func():
			close_popup()
			a[1].call(), a == answers[0])
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		if a == answers[0]: b.grab_focus()

func ask_new() -> void:
	var box := open_popup(230)
	UI.label(box, "New map", 20)
	var row := HBoxContainer.new()
	box.add_child(row)
	var across := SpinBox.new()
	var down := SpinBox.new()
	for s in [["Width", across, SMALLEST.x, LARGEST.x, 26], ["Height", down, SMALLEST.y, LARGEST.y, 15]]:
		UI.label(row, s[0], 15, UI.DIM)
		s[1].min_value = s[2]
		s[1].max_value = s[3]
		s[1].value = s[4]
		row.add_child(s[1])
	var line := HBoxContainer.new()
	box.add_child(line)
	UI.label(line, "Covered in", 15, UI.DIM)
	var cover := OptionButton.new()
	for t in ["Clear", "Light Woods", "Heavy Woods", "Lake", "Rubble"]: cover.add_item(t)
	line.add_child(cover)
	var gap := Control.new()
	gap.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(gap)
	var ends := HBoxContainer.new()
	box.add_child(ends)
	for b in [UI.button(ends, "Create", func():
			start_new(int(across.value), int(down.value), cover.get_item_text(cover.selected))
			close_popup()
			say("New map. Pick a tool on the left and paint."), true), UI.button(ends, "Cancel", close_popup)]: b.size_flags_horizontal = SIZE_EXPAND_FILL

func ask_open() -> void:
	var box := open_popup(620)
	UI.label(box, "Open a map", 20)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	UI.label(list, "Your maps", 14, UI.GOLD)
	if Maps.mine().is_empty(): UI.label(list, "None yet. Maps you save appear here.", 14, UI.DIM)
	for map in Maps.mine():
		var row := HBoxContainer.new()
		list.add_child(row)
		var b := UI.button(row, Maps.title(map), func():
			close_popup()
			open(map))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UI.button(row, "Delete", func(): ask("Delete %s for good?" % Maps.title(map), [["Keep it", ask_open], ["Delete", func():
			Maps.remove(map)
			if source == map: source = ""
			ask_open()]]))
	UI.label(list, "Built-in maps (opens a copy)", 14, UI.GOLD)
	for map in Maps.built_in():
		var b := UI.button(list, Maps.title(map), func():
			close_popup()
			open(map))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var row := HBoxContainer.new()
	box.add_child(row)
	for b in [UI.button(row, "Show my maps folder", func():
			DirAccess.make_dir_recursive_absolute(Maps.FOLDER)
			OS.shell_open(ProjectSettings.globalize_path(Maps.FOLDER))), UI.button(row, "Cancel", close_popup)]: b.size_flags_horizontal = SIZE_EXPAND_FILL

func _input(e: InputEvent) -> void: # Tab would otherwise hop between buttons
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_TAB and popup == null:
		toggle_view()
		get_viewport().set_input_as_handled()

func _unhandled_key_input(e: InputEvent) -> void:
	if not e.pressed or e.echo: return
	if popup != null:
		if e.keycode == KEY_ESCAPE: close_popup()
		return
	if e.is_command_or_control_pressed():
		match e.keycode:
			KEY_S: save()
			KEY_Z: redo() if e.shift_pressed else undo()
			KEY_Y: redo()
		return
	match e.keycode:
		KEY_F: fit()
		KEY_ESCAPE: unless_unsaved(func(): get_tree().change_scene_to_file("res://menu.tscn"))
		KEY_BRACKETLEFT: set_brush(brush - 1)
		KEY_BRACKETRIGHT: set_brush(brush + 1)
		_:
			for t in TOOLS:
				if e.keycode == t[1]: pick_tool(t[0])
	canvas.queue_redraw()
