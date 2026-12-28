# Picture-in-picture view from any unit, plain or through a cockpit. It only looks: nothing here changes the game.
extends Control
const UI = preload("res://ui.gd")
const Kit = preload("res://vehicle_kit.gd")
const Combat = preload("res://combat.gd")
const HEAD = 28.0
const FOV = 62.0
const SCREENS = {"ScreenL": Rect2(0, 0, 360, 255), "ScreenC": Rect2(360, 0, 450, 255), "ScreenR": Rect2(810, 0, 360, 255)} # where each cockpit screen sits on the instrument sheet
const CYAN = Color("7ff0ff")
const AMBER = Color("ffb454")
const BAD = Color("ff5a4e")
static var cockpit := true
static var large := false
var game
var chosen := -1 # -1 follows the active unit
var shown := -1 # whose eyes the picture is using
var note := "" # why there is no picture
var turn := Vector2.ZERO # looking around: yaw, pitch
var fov := FOV
var wait := 0.0
var listed := ""
var view := SubViewport.new()
var eye := Camera3D.new()
var cabin_view := SubViewport.new()
var cabin_eye := Camera3D.new()
var cabin: Node3D
var cabin_mats := {} # team -> material
var cabin_team := ""
var sheet := SubViewport.new()
var dials := Control.new()
var picture := TextureRect.new()
var tint := ColorRect.new()
var cabin_picture := TextureRect.new()
var glass := Control.new() # messages and sights, and it takes the mouse
var bar := HBoxContainer.new()
var pick := OptionButton.new()
var mode: Button
var bigger: Button

func setup(main) -> void:
	game = main
	theme = UI.theme()
	mouse_filter = MOUSE_FILTER_STOP
	mouse_entered.connect(leave_board)
	view.msaa_3d = Viewport.MSAA_2X
	view.add_child(eye)
	eye.near = 0.02
	eye.far = 260
	eye.cull_mask = 0xFFFFF & ~game.board.OVERLAY # no name tags, rings or path lines
	eye.environment = outdoors()
	build_cabin()
	sheet.size = Vector2i(1170, 255)
	sheet.disable_3d = true
	sheet.add_child(dials)
	dials.size = sheet.size
	dials.draw.connect(draw_dials)
	for v in [view, cabin_view, sheet]:
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(v)
	picture.texture = view.get_texture()
	cabin_picture.texture = cabin_view.get_texture()
	tint.color = Color(0.05, 0.32, 0.45, 0.5)
	for c in [picture, tint, cabin_picture, glass]:
		c.position = Vector2(2, HEAD)
		c.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(c)
	for t in [picture, cabin_picture]:
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_SCALE
	glass.clip_contents = true
	glass.mouse_filter = MOUSE_FILTER_STOP
	glass.mouse_entered.connect(leave_board)
	glass.gui_input.connect(look_around)
	glass.draw.connect(draw_glass)
	add_child(bar)
	bar.position = Vector2(2, 2)
	bar.add_theme_constant_override("separation", 2)
	bar.add_child(pick)
	pick.size_flags_horizontal = SIZE_EXPAND_FILL
	pick.clip_text = true
	pick.item_selected.connect(func(i):
		chosen = pick.get_item_metadata(i)
		turn = Vector2.ZERO)
	pick.get_popup().add_theme_font_size_override("font_size", 13)
	mode = UI.button(bar, "", func(): cockpit = not cockpit)
	bigger = UI.button(bar, "", func():
		large = not large
		arrange())
	var shut := UI.button(bar, "X", func(): game.toggle("eye"))
	mode.tooltip_text = "Switch between the cockpit and a plain view"
	shut.tooltip_text = "Close (P)"
	for b in [pick, mode, bigger, shut]:
		b.focus_mode = FOCUS_NONE # the keyboard stays with the game
		b.add_theme_font_size_override("font_size", 12)
		for look in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var s: StyleBoxFlat = theme.get_stylebox(look, "Button").duplicate()
			s.content_margin_top = 3
			s.content_margin_bottom = 3
			s.content_margin_left = 9
			s.content_margin_right = 9
			b.add_theme_stylebox_override(look, s)
	arrange()

func leave_board() -> void:
	game.mouse = Vector2(640, -50) # nothing on the board is under the mouse any more

func area() -> Rect2:
	var big := large
	var s := Vector2(576, 388) if big else Vector2(404, 278)
	return Rect2(Vector2(10, (690 if game.open.status else 760) - s.y), s)

func arrange() -> void:
	var a := area()
	position = a.position
	size = a.size
	bar.size = Vector2(a.size.x - 4, HEAD - 4)
	var inner := Vector2(a.size.x - 4, a.size.y - HEAD - 2)
	for c in [picture, tint, cabin_picture, glass]: c.size = inner
	bigger.text = "Smaller" if large else "Larger"
	# as sharp as the window really is
	var k := clampf(get_viewport().get_screen_transform().get_scale().x, 1.0, 2.0) if is_inside_tree() else 1.0
	for v in [view, cabin_view]:
		if v.size != Vector2i(inner * k): v.size = Vector2i(inner * k)

# A sky, haze and distance: the board's own camera looks down and needs none of them.
func outdoors() -> Environment:
	var look: Dictionary = game.board.look
	var haze := Color(look.sky).lerp(Color(look.dust), 0.18)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color(look.sky).darkened(0.35)
	sky.sky_horizon_color = haze
	sky.ground_horizon_color = haze
	sky.ground_bottom_color = Color(look.low).darkened(0.3)
	sky.sky_curve = 0.18
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(look.ambient)
	env.ambient_light_energy = look.ambient_energy
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = haze
	env.fog_depth_begin = 12
	env.fog_depth_end = 130
	env.fog_depth_curve = 1.3
	env.fog_sky_affect = 0.0
	return env

func build_cabin() -> void:
	cabin_view.own_world_3d = true
	cabin_view.transparent_bg = true
	cabin_view.msaa_3d = Viewport.MSAA_4X
	cabin_view.add_child(cabin_eye)
	cabin_eye.near = 0.02
	cabin_eye.far = 5
	var look: Dictionary = game.board.look
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(look.ambient)
	env.ambient_light_energy = 0.55
	cabin_eye.environment = env
	var sun := DirectionalLight3D.new() # daylight through the windows
	sun.rotation_degrees = Vector3(-55, 150, 0)
	sun.light_color = Color(look.sun)
	sun.light_energy = 0.75
	cabin_view.add_child(sun)
	for lamp in [[Vector3(0, 0.05, -0.25), Color("bfe9ff"), 0.45, 1.6], [Vector3(0, -0.2, -0.35), Color("5fd8ff"), 0.35, 0.8]]:
		var l := OmniLight3D.new()
		l.position = lamp[0]
		l.light_color = lamp[1]
		l.light_energy = lamp[2]
		l.omni_range = lamp[3]
		cabin_view.add_child(l)
	cabin = load("res://models/cockpit.glb").instantiate()
	cabin_view.add_child(cabin)
	for team in ["yellow", "red"]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://models/cockpit_%s.png" % team)
		m.roughness = 0.6
		m.metallic = 0.15
		cabin_mats[team] = m
	for name in SCREENS:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = sheet.get_texture()
		var r: Rect2 = SCREENS[name]
		m.uv1_scale = Vector3(r.size.x / 1170, 1, 1)
		m.uv1_offset = Vector3(r.position.x / 1170, 0, 0)
		cabin.find_child(name, true, false).material_override = m

func paint_cabin(team: String) -> void:
	if team == cabin_team: return
	cabin_team = team
	var body: MeshInstance3D = cabin.find_child("Cockpit", true, false)
	for i in body.mesh.get_surface_count():
		var kind: String = body.mesh.surface_get_material(i).resource_name
		body.set_surface_override_material(i, Kit.material(kind, team) if Kit.GLOW.has(kind) else cabin_mats[team])

# Whose eyes to use: a squad riding in a vehicle sees what the vehicle sees.
func watcher() -> int:
	var n: int = game.sel if chosen < 0 else chosen
	return game.units[n].riding if game.aboard(n) else n

func in_cockpit() -> bool:
	return cockpit and shown >= 0 and not game.units[shown].squad

func fill_list() -> void:
	var items: Array = [["Follow the active unit", -1]]
	for side in 2:
		items.append([["Your units", "Red's units"][side], null])
		for n in range(0, game.yours) if side == 0 else range(game.yours, game.total):
			var u = game.units[n]
			if game.unseen(n): continue
			if u.squad and u.crew and u.gone: continue # still in its vehicle
			var state := "  (lost)" if u.destroyed else "  (left)" if u.gone else "  (in %s)" % game.names[u.riding] if game.aboard(n) else ""
			items.append([game.title(n) + state, n])
	if str(items) == listed or pick.get_popup().visible: return
	listed = str(items)
	pick.clear()
	for i in items.size():
		if items[i][1] == null: pick.add_separator(items[i][0])
		else: pick.add_item(items[i][0])
		pick.set_item_metadata(i, items[i][1])
		if items[i][1] != null and items[i][1] == chosen: pick.select(i)

func _process(delta: float) -> void:
	if game == null: return
	visible = game.open.eye
	if not visible: return
	wait += delta
	if wait < 0.03: return # 30 pictures a second is plenty
	wait = 0.0
	refresh()

func refresh() -> void:
	arrange()
	fill_list()
	var n := watcher()
	if n != shown: turn = Vector2.ZERO
	shown = n
	var u = game.units[n]
	var foot: bool = u.squad
	mode.text = "On foot" if foot else "View: cockpit" if cockpit else "View: plain"
	mode.disabled = foot
	var v: Dictionary = game.board.tanks[n]
	note = ""
	if (foot and u.destroyed and game.board.fx_time == 0) or (not foot and v.dead): note = "SIGNAL LOST"
	elif u.gone: note = "OFF THE MAP"
	picture.visible = note == ""
	cabin_picture.visible = in_cockpit()
	tint.visible = note == "" and game.tanks[n].submerged()
	if note == "":
		place_eye(n, v)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if in_cockpit():
		paint_cabin("yellow" if n < game.yours else "red")
		cabin_eye.fov = fov
		cabin_eye.rotation = Vector3(deg_to_rad(-6) + turn.y, turn.x, 0)
		dials.queue_redraw()
		sheet.render_target_update_mode = SubViewport.UPDATE_ONCE
		cabin_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	glass.queue_redraw()

func place_eye(n: int, v: Dictionary) -> void:
	var yaw: float
	if game.units[n].squad:
		var root: Node3D = v.root
		yaw = root.global_rotation.y
		var ahead := Vector3(0, 0, -1).rotated(Vector3.UP, yaw)
		# in front of the squad, or at a window of its floor
		eye.position = root.global_position + ahead * (0.98 if game.tanks[n].floor > 0 else 0.42) + Vector3(0, 0.34, 0)
	else: # standing in the turret, which turns towards its target
		var turret: MeshInstance3D = v.turret
		var box: AABB = turret.mesh.get_aabb()
		yaw = turret.global_rotation.y
		eye.position = turret.global_transform * Vector3(0, box.end.y + 0.075, box.position.z * 0.3)
	eye.fov = fov
	eye.rotation = Vector3(deg_to_rad(-6) + turn.y, yaw + turn.x, 0)

# Drag to look around, wheel to zoom, double-click to face front again.
func look_around(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
		turn += Vector2(e.relative.x, e.relative.y) * deg_to_rad(fov) / glass.size.y
		var inside := in_cockpit()
		turn.x = clampf(turn.x, -0.95, 0.95) if inside else wrapf(turn.x, -PI, PI)
		turn.y = clampf(turn.y, -0.75, 0.75)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP: fov = maxf(18, fov * 0.92)
		if e.button_index == MOUSE_BUTTON_WHEEL_DOWN: fov = minf(FOV, fov / 0.92)
		if e.button_index == MOUSE_BUTTON_LEFT and e.double_click:
			turn = Vector2.ZERO
			fov = FOV

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("333b4d"))
	draw_rect(Rect2(Vector2(2, HEAD), size - Vector2(4, HEAD + 2)), Color("0b0f16")) # dark when there is no picture

func draw_glass() -> void:
	var font := ThemeDB.fallback_font
	var s := glass.size
	if note != "":
		if not in_cockpit(): glass.draw_rect(Rect2(Vector2.ZERO, s), Color("0b0f16"))
		var clear := Rect2(Vector2.ZERO, s) if not in_cockpit() else Rect2(s * Vector2(0.2, 0.16), s * Vector2(0.6, 0.38))
		if in_cockpit(): glass.draw_rect(clear, Color(0.03, 0.05, 0.08, 0.6))
		for i in 90:
			var at := clear.position + Vector2(randf() * (clear.size.x - 26), randf() * clear.size.y)
			glass.draw_rect(Rect2(at, Vector2(randf_range(4, 26), 1.5)), Color(0.7, 0.8, 0.9, randf_range(0.05, 0.3)))
		glass.draw_string(font, Vector2(0, clear.get_center().y), note, HORIZONTAL_ALIGNMENT_CENTER, s.x, 20, BAD)
		glass.draw_string(font, Vector2(0, clear.get_center().y + 20), game.title(shown), HORIZONTAL_ALIGNMENT_CENTER, s.x, 12, Color.WHITE)
		return
	if chosen < 0 or game.aboard(chosen): # whose view this is, when the list does not say
		glass.draw_string_outline(font, Vector2(8, 16), game.title(shown), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color.BLACK)
		glass.draw_string(font, Vector2(8, 16), game.title(shown), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, game.side_color(0 if shown < game.yours else 1))
	if not in_cockpit(): return
	# sights, straight ahead of the turret
	var ahead := eye.global_position + Vector3(0, 0, -20).rotated(Vector3.UP, eye.global_rotation.y - turn.x)
	var scale := s / Vector2(view.size)
	if not eye.is_position_behind(ahead):
		var c := eye.unproject_position(ahead) * scale
		if c.y < s.y * 0.52:
			for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]: glass.draw_line(c + d * 6, c + d * 14, Color(CYAN, 0.7), 1.5, true)
	if shown != game.sel or not game.phase in ["paint", "fire", "oppfire"]: return
	var mark: Vector3 = game.board.aim_spot() - Vector3(0, 0.2, 0)
	if eye.is_position_behind(mark): return
	var p := eye.unproject_position(mark) * scale
	var r := clampf(0.6 / eye.global_position.distance_to(mark) * s.y / (2 * tan(deg_to_rad(fov / 2))), 7, 60)
	if p.y + r > s.y * 0.56 or p.y < 8 or p.x < 8 or p.x > s.x - 8: return
	var color := CYAN if game.phase == "paint" else BAD
	for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		glass.draw_line(p + q * r, p + q * r - Vector2(q.x * r * 0.45, 0), color, 2)
		glass.draw_line(p + q * r, p + q * r - Vector2(0, q.y * r * 0.45), color, 2)
	var what: String = ("hex" if game.units[game.sel].gun_ready() else "building") if game.bombard != Vector2i.ZERO else game.names[game.target]
	var far: int = Combat.distance(game.tanks[shown].pos, game.bombard if game.bombard != Vector2i.ZERO else game.tanks[game.target].pos)
	glass.draw_string_outline(font, p + Vector2(-50, -r - 5), "%s  %d" % [what, far], HORIZONTAL_ALIGNMENT_CENTER, 100, 12, 4, Color.BLACK)
	glass.draw_string(font, p + Vector2(-50, -r - 5), "%s  %d" % [what, far], HORIZONTAL_ALIGNMENT_CENTER, 100, 12, color)

# ---- The three cockpit screens, side by side on one sheet: drive, scope, damage.
func draw_dials() -> void:
	dials.draw_rect(Rect2(Vector2.ZERO, Vector2(1170, 255)), Color("04141b"))
	if shown < 0 or game.units[shown].squad: return
	var font := ThemeDB.fallback_font
	var t = game.tanks[shown]
	var u = game.units[shown]
	if v_dead():
		for r in SCREENS.values(): dials.draw_string(font, r.position + Vector2(0, 140), "NO SIGNAL", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 40, BAD)
		return
	draw_drive(font, t, u)
	draw_scope(font, t)
	draw_damage(font, u)

func v_dead() -> bool:
	return game.board.tanks[shown].dead

func draw_drive(font: Font, t, u) -> void:
	var stuck: bool = t.immobile or t.halted
	dials.draw_string(font, Vector2(18, 40), "MOVE" if u.ground else "VELOCITY", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, CYAN)
	dials.draw_string(font, Vector2(14, 142), str(t.vp if u.ground else t.velocity), HORIZONTAL_ALIGNMENT_LEFT, -1, 108, BAD if stuck else Color.WHITE)
	dials.draw_string(font, Vector2(190, 40), "HEADING", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, CYAN)
	var c := Vector2(262, 104)
	dials.draw_arc(c, 46, 0, TAU, 40, Color(CYAN, 0.5), 4)
	for k in 6: dials.draw_circle(c + Vector2.UP.rotated(k * PI / 3) * 46, 5, CYAN)
	var way := Vector2.UP.rotated(t.facing * PI / 3)
	dials.draw_colored_polygon([c + way * 36, c + way.rotated(2.5) * 28, c - way * 10, c + way.rotated(-2.5) * 28], Color("ffe066"))
	var most: int = maxi(1, t.base_thrust)
	for k in most: # thrust: lit, spent, lost
		var wide := 324.0 / most
		dials.draw_rect(Rect2(18 + k * wide, 166, wide - 5, 26), (AMBER if k < (t.max_thrust if u.ground else t.thrust) else Color("1c4552")) if k < t.max_thrust else Color("5a1a18"))
	var state: String = "INSTALLATION" if t.fort else "CANNOT MOVE" if stuck else "UNDER WATER" if t.submerged() else "HULL DOWN" if t.hull_down else "DRIVING" if u.ground else "GROUNDED" if t.grounded else "DRIFTING" if t.adrift() else ["IN FLIGHT", "TREE-TOP", "LOW ALTITUDE"][t.level]
	dials.draw_string(font, Vector2(18, 238), state, HORIZONTAL_ALIGNMENT_LEFT, 330, 34, BAD if stuck else CYAN)

# Everyone within twelve hexes, with the turret's front at the top.
func draw_scope(font: Font, t) -> void:
	var r: Rect2 = SCREENS.ScreenC
	var c := r.position + Vector2(225, 132)
	var reach := 112.0
	for k in [1.0, 0.5]: dials.draw_arc(c, reach * k, 0, TAU, 48, Color(CYAN, 0.45), 3)
	dials.draw_line(c + Vector2(0, -reach), c + Vector2(0, reach), Color(CYAN, 0.25), 2)
	dials.draw_line(c + Vector2(-reach, 0), c + Vector2(reach, 0), Color(CYAN, 0.25), 2)
	var half := deg_to_rad(42)
	for s in [-1, 1]: dials.draw_line(c, c + Vector2.UP.rotated(half * s) * reach, Color(CYAN, 0.6), 2)
	var sweep := fmod(Time.get_ticks_msec() * 0.0015, TAU)
	dials.draw_line(c, c + Vector2.UP.rotated(sweep) * reach, Color(CYAN, 0.8), 3)
	var spin: float = game.board.tanks[shown].turret.global_rotation.y
	var home: Vector3 = game.board.world(t.pos)
	var put := func(c2: Vector2i) -> Vector2:
		var d: Vector3 = (game.board.world(c2) - home) / (sqrt(3.0) * 12) * reach
		return Vector2(d.x, d.z).rotated(spin)
	if game.heart != Vector2i.ZERO:
		var at: Vector2 = put.call(game.heart)
		if at.length() < reach: dials.draw_rect(Rect2(c + at - Vector2(9, 9), Vector2(18, 18)), Color.WHITE, false, 3)
	for n in game.total:
		if n == shown or game.unseen(n) or not game.present(n) or game.aboard(n): continue
		var at: Vector2 = put.call(game.tanks[n].pos)
		if at.length() > reach: continue
		var color := Color("ffe066") if n < game.yours else BAD
		if game.units[n].squad: dials.draw_rect(Rect2(c + at - Vector2(5, 5), Vector2(10, 10)), color)
		else: dials.draw_circle(c + at, 9, color)
		if n == game.target and shown == game.sel and game.phase in ["paint", "fire", "oppfire"]: dials.draw_arc(c + at, 16, 0, TAU, 20, Color.WHITE, 3)
	dials.draw_colored_polygon([c + Vector2(0, -12), c + Vector2(9, 9), c + Vector2(-9, 9)], Color.WHITE)
	dials.draw_string(font, r.position + Vector2(12, 34), "SCOPE", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, CYAN)
	dials.draw_string(font, r.position + Vector2(12, 242), "12 HEX", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, CYAN)

# Plan of the vehicle, each side colored by the armor it has left. A broken shield shows as a gap outside it.
func draw_damage(font: Font, u) -> void:
	var r: Rect2 = SCREENS.ScreenR
	var c := r.position + Vector2(112, 132)
	var shapes := {"Front": [Vector2(-34, -104), Vector2(34, -104), Vector2(52, -62), Vector2(-52, -62)], "Stern": [Vector2(-52, 70), Vector2(52, 70), Vector2(40, 100), Vector2(-40, 100)],
		"Left": [Vector2(-78, -56), Vector2(-52, -56), Vector2(-52, 64), Vector2(-78, 64)], "Right": [Vector2(52, -56), Vector2(78, -56), Vector2(78, 64), Vector2(52, 64)], "Turret": [Vector2(-26, -36), Vector2(26, -36), Vector2(36, 32), Vector2(-36, 32)]}
	for side in shapes:
		if u.armor[side] == 0: continue
		var whole: float = maxf(1, u.armor[side])
		var left: float = clampf((whole - u.hits.get(side, {}).size()) / whole, 0, 1)
		dials.draw_colored_polygon(PackedVector2Array(shapes[side].map(func(p): return c + p)), (AMBER.lerp(Color("4fd38a"), (left - 0.5) * 2) if left > 0.5 else BAD.lerp(AMBER, left * 2)))
	dials.draw_string(font, r.position + Vector2(206, 34), "ARMOR", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, CYAN)
	var full := 0
	var gone := 0
	for side in Combat.SIDES:
		full += int(u.armor[side])
		gone += u.hits.get(side, {}).size()
	dials.draw_string(font, r.position + Vector2(206, 92), "%d%%" % roundi(100.0 * maxi(0, full - gone) / maxi(1, full)), HORIZONTAL_ALIGNMENT_LEFT, -1, 50, Color.WHITE)
	var broken: int = u.known.size()
	dials.draw_string(font, r.position + Vector2(206, 150), "SYSTEMS", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, CYAN)
	dials.draw_string(font, r.position + Vector2(206, 192), "OK" if broken == 0 else "%d HIT" % broken, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color("4fd38a") if broken == 0 else BAD)
