# 3D view of the game. It only reads game state; all rules stay in rules.gd and combat.gd.
extends Node3D
const Rules = preload("res://rules.gd")
const Kit = preload("res://vehicle_kit.gd")
const Effects = preload("res://effects.gd")
const Themes = preload("res://themes.gd")
const Terrain = preload("res://terrain.gd")
const OVERLAY = 2 # layer for name tags, rings and lines, which only the board camera shows
const BACKDROP = 4 # layer for the far landscape, which only the unit camera shows
const FORT_SCALE = 1.9 # installations carry the same turrets, much larger
const VEHICLE_SCALE = 1.12 # one size for every kit vehicle, so light and heavy ones stay in proportion
var game
var look: Dictionary # the theme
var land # the terrain
var cam := Camera3D.new()
var focus := Vector3(20, 0, 14)
var yaw := 0.0
var pitch := 52.0
var dist := 30.0
var side := 0.09
var tanks: Array = []
var shown_path: Array = []
var fx_time := 0.0 # seconds until queued weapon effects finish
var mats := {}
var routes := ArrayMesh.new() # movement paths, rebuilt when a path changes
var route_key := ""
var costs := Node3D.new()
var aim_line := ImmediateMesh.new()
const ALOFT = [0.0, 0.75, 1.9] # how much higher vehicles are drawn in tree-top and low-altitude flight
var grain := NoiseTexture2D.new()

func world(c: Vector2i) -> Vector3:
	return Vector3(c.x * 1.5, game.tanks[0].hex_at(c).elev * 0.5, (c.y + (0.5 if c.x % 2 == 0 else 0.0)) * sqrt(3.0))

# Tanks whose model is under the mouse: the nearest one, plus any sharing its hex.
func tanks_at(at: Vector2) -> Array:
	var best := -1
	var near := INF
	for n in game.total:
		if game.unseen(n) or game.aboard(n) or (game.units[n].squad and (game.units[n].destroyed or game.units[n].gone)): continue
		var p: Vector3 = tanks[n].root.position + Vector3(0, 0.25, 0)
		if cam.is_position_behind(p): continue
		var middle := cam.unproject_position(p)
		var reach := maxf(20, middle.distance_to(cam.unproject_position(p + cam.global_basis.x * 0.65)))
		var d := middle.distance_to(at)
		if d < reach and d < near:
			near = d
			best = n
	var c: Vector2i = game.tanks[best].pos if best >= 0 else pick(at)
	return range(game.total).filter(func(n): return game.tanks[n].pos == c and not game.unseen(n) and not game.units[n].gone and not game.aboard(n) and not (game.units[n].squad and game.units[n].destroyed))

# Screen position of a tank's name tag.
func label_point(n: int) -> Vector2:
	return cam.unproject_position(tanks[n].root.position + Vector3(0, 0.95, 0))

func screen(c: Vector2i) -> Vector2:
	if cam.is_position_behind(world(c)): return Vector2(-10000, -10000)
	return cam.unproject_position(world(c) + Vector3(0, 0.3, 0))

func outline(c: Vector2i) -> PackedVector2Array:
	var line := PackedVector2Array()
	for i in 7:
		var p := world(c) + Vector3(cos(i * PI / 3), 0, sin(i * PI / 3)) * 0.93 + Vector3(0, 0.06, 0)
		if cam.is_position_behind(p): return PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
		line.append(cam.unproject_position(p))
	return line

# Craters and smoke, kept in step with the rules.
var pits := {} # hex -> [node per crater]
var clouds := {} # hex -> emitter
var fields := {} # hex -> its mines
func update_ground() -> void:
	var g = game.tanks[0]
	if fx_time == 0: # floors come down and woods burn once the shots have landed
		land.update_towns()
		land.update_scars()
		land.update_trails()
	var shown := {} # hex -> how its mines should look; Red's hidden ones are never drawn
	for c in g.mines: shown[c] = "%s %s" % [g.mines[c], g.lanes.get(c, [])]
	for c in g.buried: if g.buried[c] == 0 and not shown.has(c): shown[c] = "hidden"
	for c in fields.keys():
		if shown.has(c) and (fields[c].get_meta("look") == shown[c] or fx_time > 0): continue
		fields[c].queue_free()
		fields.erase(c)
	for c in shown:
		if fields.has(c) or fx_time > 0: continue
		var field := Node3D.new()
		field.set_meta("look", shown[c])
		var lines: Array = [] # cleared paths, from hexside to hexside
		for pair in g.lanes.get(c, []) if g.mines.has(c) else []:
			for d in pair: lines.append(land.way(c, d))
		var glow := Color("8fd0ff") if shown[c] == "hidden" else Color("ffe066") if g.mines[c].has(0) else Color("ff5a4e")
		add_child(field)
		field.position = world(c)
		for i in 9:
			var p := Vector2.from_angle(i * 2.4) * (0.18 + 0.062 * i)
			if lines.any(func(l): return land.off_way(p, l) < 0.24): continue
			part(field, cone(0.075, 0.1, 0.07, 8), Vector3(p.x, 0.04, p.y), mat(Color("23262c")))
			part(field, ball(0.036), Vector3(p.x, 0.085, p.y), mat(glow, true))
		for l: Vector2 in lines: # white posts along both edges
			for k in 4:
				for s in [-1, 1]:
					var p: Vector2 = l * (0.16 + k * 0.27) + l.orthogonal().normalized() * 0.2 * s
					part(field, box(0.035, 0.2, 0.035), Vector3(p.x, 0.1, p.y), mat(Color("f4f6fa"), true))
		fields[c] = field
	for c in pits.keys() + g.craters.keys():
		if not pits.has(c): pits[c] = []
		while pits[c].size() > game.craters_seen(c): pits[c].pop_back().queue_free()
		while pits[c].size() < game.craters_seen(c):
			var pit := Node3D.new()
			add_child(pit)
			pit.position = world(c) + Vector3(0.12, 0, 0.1) * pits[c].size()
			var rim := TorusMesh.new()
			rim.inner_radius = 0.56
			rim.outer_radius = 0.84
			rim.rings = 20
			rim.ring_segments = 8
			part(pit, rim, Vector3(0, 0.03, 0), mat(Color(look.pit_rim), false, true)).scale.y = 1.2
			part(pit, cone(0.62, 0.62, 0.02, 20), Vector3(0, 0.03, 0), mat(Color(look.pit), false, true))
			Effects.dust_burst(self, pit.position + Vector3(0, 0.15, 0), 1.0, Color(look.dust).darkened(0.25))
			pits[c].append(pit)
	for c in clouds.keys():
		if g.smoke.has(c): continue
		var old: CPUParticles3D = clouds[c]
		clouds.erase(c)
		old.emitting = false
		old.create_tween().tween_callback(old.queue_free).set_delay(3.0)
	for c in g.smoke:
		if clouds.has(c): continue
		var p := Effects.puffs(26, 2.6, 0.7, 1.15, [Color(0.86, 0.88, 0.9, 0), Color(0.86, 0.88, 0.9, 0.85), Color(0.78, 0.8, 0.83, 0.75), Color(0.75, 0.77, 0.8, 0)], 0.12)
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = Vector3(0.6, 0.2, 0.6)
		add_child(p)
		p.position = world(c) + Vector3(0, 0.4, 0)
		p.preprocess = 1.0
		p.emitting = true
		clouds[c] = p

func mat(color: Color, glow := false, rough := false) -> StandardMaterial3D:
	var key := [color, glow, rough]
	if not mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		if rough:
			m.albedo_texture = grain
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.35
		if glow:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mats[key] = m
	return mats[key]

func part(parent: Node3D, mesh: Mesh, at: Vector3, m: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.material_override = m
	parent.add_child(node)
	return node

func box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

func cone(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = sides
	c.rings = 0
	return c

func ball(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	return s

func setup(main) -> void:
	game = main
	look = Themes.get_theme(game.Setup.current.get("theme", "Grass"))
	Effects.ground_dust = Color(look.dust)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	grain.noise = noise
	grain.seamless = true
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.7, 0.7, 0.7))
	ramp.set_color(1, Color(1.15, 1.15, 1.15))
	grain.color_ramp = ramp
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(look.back)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(look.ambient)
	env.ambient_light_energy = look.ambient_energy
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(look.sun_angle[0], look.sun_angle[1], 0)
	sun.light_color = Color(look.sun)
	sun.light_energy = look.sun_energy
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS # half the drawing of the default
	sun.directional_shadow_max_distance = 80 * span()
	add_child(sun)
	add_child(cam)
	cam.fov = 50
	cam.cull_mask = 0xFFFFF & ~BACKDROP
	build_terrain()
	build_backdrop()
	add_child(costs)
	for mesh in [routes, aim_line]:
		part(self, mesh, Vector3.ZERO, line_mat(false)).layers = OVERLAY
		part(self, mesh, Vector3.ZERO, line_mat(true)).layers = OVERLAY
	for n in game.total:
		if game.units[n].squad: build_squad(n)
		else: build_tank(n)
	plant_flag()
	reset_camera()
	aim_camera()

# The objective: a border around it and a flag in the middle, both in the holder's color.
var flag: Node3D
var flag_owner := -2
func plant_flag() -> void:
	if game.heart == Vector2i.ZERO: return
	flag = Node3D.new()
	add_child(flag)
	for c in game.zone:
		for d in 6:
			if game.Rules.neighbor(c, d) in game.zone: continue
			var ends := [d - 2, d - 1].map(func(k): return world(c) + Vector3(cos(k * PI / 3), 0, sin(k * PI / 3)) * 0.94)
			var middle: Vector3 = (ends[0] + ends[1]) / 2
			var rail := part(flag, box(0.96, 0.05, 0.09), middle + Vector3(0, 0.09, 0), null)
			rail.rotation.y = -atan2(ends[1].z - ends[0].z, ends[1].x - ends[0].x)
			rail.name = "Rail%d_%d_%d" % [c.x, c.y, d]
	var foot := world(game.heart) + Vector3(0, 0, -0.72)
	part(flag, cone(0.025, 0.03, 1.7, 6), foot + Vector3(0, 0.85, 0), mat(Color("d8dce4"))).name = "Pole"
	part(flag, box(0.62, 0.36, 0.02), foot + Vector3(0.33, 1.5, 0), null).name = "Cloth"

func fly_flag() -> void:
	if flag == null or flag_owner == game.held_by: return
	flag_owner = game.held_by
	for node in flag.get_children():
		if node.name != "Pole": node.material_override = mat(game.side_color(flag_owner), true)

func flag_point() -> Vector2:
	var p := world(game.heart) + Vector3(0, 1.8, -0.72)
	return Vector2(-10000, -10000) if cam.is_position_behind(p) else cam.unproject_position(p)

# Rolling country beyond the map's edge, rising into hills on the horizon.
func build_backdrop() -> void:
	var wide: float = game.tanks[0].width * 1.5 + 1.5
	var deep: float = (game.tanks[0].height + 1.5) * sqrt(3.0)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.018
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 5.0
	var reach := 130.0
	var across := int((wide + reach * 2) / step) + 1
	var down := int((deep + reach * 2) / step) + 1
	for j in down + 1:
		for i in across + 1:
			var p := Vector2(i * step - reach, j * step - reach)
			var out := Vector2(maxf(maxf(-p.x, p.x - wide), 0), maxf(maxf(-p.y, p.y - deep), 0)).length() # distance from the map
			var y := -0.5 + (noise.get_noise_2d(p.x, p.y) + 0.35) * minf(out, 90) * 0.24 if out > 0 else -0.9
			st.set_color(Color(look.low).lerp(Color(look.woods), clampf(noise.get_noise_2d(p.x * 4, p.y * 4) + 0.5, 0, 1)))
			st.add_vertex(Vector3(p.x, maxf(y, -0.5) if out > 0 else y, p.y))
	for j in down:
		for i in across:
			var a := j * (across + 1) + i
			for k in [a, a + 1, a + across + 1, a + 1, a + across + 2, a + across + 1]: st.add_index(k)
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	m.albedo_texture = grain
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.12
	var far := part(self, st.commit(), Vector3.ZERO, m)
	far.layers = BACKDROP
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_terrain() -> void:
	var g = game.tanks[0]
	land = Terrain.new()
	add_child(land)
	land.build(g, look)
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			var c := Vector2i(x, y)
			if g.hex_at(c).elev == 0: continue
			var label := Label3D.new()
			label.text = str(g.hex_at(c).elev)
			label.position = world(c) + Vector3(0, 0.06, 0.62)
			label.rotation.x = -PI / 2
			label.font_size = 40
			label.outline_size = 14
			label.pixel_size = 0.009
			label.layers = OVERLAY
			add_child(label)

# Eight small figures; casualties disappear from the group.
func build_squad(n: int) -> void:
	var root := Node3D.new()
	add_child(root)
	var cloth := mat(Color("d2a72c") if n < game.yours else Color("b5352c"))
	var dark := mat(Color("2b2f36"))
	var men: Array = []
	for i in 8:
		var man := Node3D.new()
		root.add_child(man)
		man.position = Vector3((i % 4 - 1.5) * 0.24, 0, (i / 4 - 0.5) * 0.36 + (0.08 if i % 2 else 0.0))
		part(man, box(0.05, 0.1, 0.05), Vector3(-0.03, 0.05, 0), dark)
		part(man, box(0.05, 0.1, 0.05), Vector3(0.03, 0.05, 0), dark)
		part(man, box(0.13, 0.13, 0.08), Vector3(0, 0.165, 0), cloth)
		part(man, ball(0.045), Vector3(0, 0.27, 0), cloth)
		part(man, box(0.1, 0.11, 0.05), Vector3(0, 0.17, 0.065), dark) # bounce pack
		if game.units[n].crew: # unarmed, in a tight little group
			man.position = Vector3((i - 6) * 0.22, 0, 0.1 if i == 6 else 0.0)
		elif i >= 4: # missile tube on the shoulder
			if not game.units[n].mortars: part(man, box(0.045, 0.045, 0.26), Vector3(0.07, 0.24, -0.02), dark)
			elif i % 2 == 0: # mortar standing beside its crew
				part(man, cone(0.03, 0.035, 0.24, 8), Vector3(0.1, 0.12, -0.06), dark).rotation.x = -0.4
		else: part(man, box(0.025, 0.03, 0.18), Vector3(0.05, 0.17, -0.09), dark)
		men.append(man)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.62
	ring.outer_radius = 0.72
	var marker := part(root, ring, Vector3(0, 0.02, 0), mat(Color.WHITE, true))
	marker.layers = OVERLAY
	var edge := part(marker, ring, Vector3(0, -0.015, 0), mat(Color(0.05, 0.05, 0.07), true))
	edge.scale = Vector3(1.09, 1, 1.09)
	edge.layers = OVERLAY
	name_tag(root, n)
	root.position = world(game.tanks[n].pos)
	tanks.append({"tag": root.get_node("Tag"), "root": root, "men": men, "marker": marker, "todo": [], "fire_at": null})
	shown_path.append(0)

func update_squad(n: int, delta: float) -> void:
	var v: Dictionary = tanks[n]
	var s = game.tanks[n]
	var u = game.units[n]
	var size: int = s.path.size()
	for i in range(maxi(1, shown_path[n]), size): v.todo.append(s.path[i][0])
	if size < shown_path[n]: v.todo.clear()
	shown_path[n] = size
	var hidden: bool = game.unseen(n) or game.aboard(n) or (u.gone and v.todo.is_empty())
	v.root.visible = not hidden
	var goal := world(v.todo[0] if not v.todo.is_empty() else s.pos)
	if v.todo.is_empty() and not hidden: goal += spread_out(n)
	if s.hull_down: goal.y -= 0.08
	if u.hiding > 0: goal.y -= 0.12 # flat on the ground
	if s.floor > 0: goal.y += s.floor * 0.5 - 0.25 # marked by a ring at their floor
	if hidden or game.phase == "hide": v.root.position = goal # rides along unseen
	v.root.position = v.root.position.move_toward(goal, delta * 4.0)
	if not v.todo.is_empty() and v.root.position.distance_to(goal) < 0.05: v.todo.pop_front()
	var walking: bool = v.root.position.distance_to(goal) > 0.05
	var crowded: bool = not v.todo.is_empty() or spread_out(n) != Vector3.ZERO # shrink a little to fit beside a vehicle
	v.root.scale = v.root.scale.lerp(Vector3.ONE * (0.75 if crowded else 1.0), minf(1, delta * 6))
	v.root.rotation.y = lerp_angle(v.root.rotation.y, -s.facing * PI / 3, minf(1, delta * 10))
	if fx_time > 0: return # men fall once the shots have landed
	for i in 8:
		v.men[i].visible = i >= 8 - u.men and not u.destroyed and s.floor == 0
		v.men[i].position.y = absf(sin(Time.get_ticks_msec() * 0.008 + i)) * 0.16 if walking else 0.0
	var targeted: bool = (n == game.target and game.phase in ["fire", "oppfire"]) and n != game.sel
	v.marker.visible = (n == game.sel or targeted or s.floor > 0) and not u.destroyed
	v.marker.material_override = mat(Color.WHITE if n == game.sel else Color("ff4438") if targeted else Color("ffe066") if n < game.yours else Color("ff8b80"), true)
	v.marker.scale = Vector3.ONE * (1.35 if s.floor > 0 else 1.0)
	v.tag.text = game.names[n] + ("  floor %d" % s.floor if s.floor > 0 else "")
	v.tag.visible = not u.destroyed
	if s.floor == 0 or not game.tanks[0].buildings.has(s.pos) or game.tanks[0].buildings[s.pos].fort_type == 0: return
	# a garrison shares one label and shows no rings, or it would hide the installation
	v.marker.visible = v.marker.visible and (n == game.sel or targeted)
	var mates := range(game.total).filter(func(o): return game.units[o].squad and not game.units[o].destroyed and not game.units[o].gone and not game.aboard(o) and game.tanks[o].pos == s.pos and game.tanks[o].floor > 0 and (o < game.yours) == (n < game.yours))
	v.tag.visible = n == mates[0] if not mates.is_empty() else false
	v.tag.text = "%d squad%s inside" % [mates.size(), "" if mates.size() == 1 else "s"]

# Units sharing a hex stand apart: vehicles side by side, squads in front of or behind them.
func spread_out(n: int) -> Vector3:
	if game.units[n].fort != null: return Vector3.ZERO
	var yellow: bool = n < game.yours
	var foot: bool = game.units[n].squad
	var here := range(game.total).filter(func(o): return game.tanks[o].pos == game.tanks[n].pos and not game.aboard(o) and not game.unseen(o) and not (game.units[o].squad and (game.units[o].destroyed or game.units[o].gone)))
	if here.size() < 2: return Vector3.ZERO
	var row := here.filter(func(o): return (o < game.yours) == yellow and game.units[o].squad == foot)
	var cars := here.filter(func(o): return not game.units[o].squad).size()
	var depth := 0.45
	if foot: depth = 0.62 if cars > 0 else 0.35
	elif cars < 2: depth = 0.12
	return Vector3((row.find(n) - (row.size() - 1) / 2.0) * minf(0.8 if foot else 0.62, 1.2 / row.size()), 0, depth if yellow else -depth)

func name_tag(root: Node3D, n: int) -> void:
	var tag := Label3D.new()
	tag.text = game.names[n] if game.units[n].squad else game.title(n)
	tag.position = Vector3(0, 0.62 if game.units[n].squad else 0.95, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0009
	tag.font_size = 24
	tag.outline_size = 8
	tag.modulate = Color("ffe066") if n < game.yours else Color("ff8b80")
	tag.name = "Tag"
	tag.layers = OVERLAY
	root.add_child(tag)

func build_tank(n: int) -> void:
	var root := Node3D.new()
	add_child(root)
	var recipe: Dictionary = game.units[n].spec
	var model := Kit.build(recipe, "yellow" if n < game.yours else "red")
	var wreck := Kit.build_wreck(recipe)
	model.root.set_meta("part", recipe.hull)
	for m in [model, wreck]:
		m.root.scale = Vector3.ONE * (FORT_SCALE if game.units[n].fort != null else VEHICLE_SCALE)
		root.add_child(m.root)
	wreck.root.visible = false
	var ring := TorusMesh.new()
	ring.inner_radius = 0.78
	ring.outer_radius = 0.9
	var marker := part(root, ring, Vector3(0, -0.05, 0), mat(Color.WHITE, true))
	marker.layers = OVERLAY
	var edge := part(marker, ring, Vector3(0, -0.015, 0), mat(Color(0.05, 0.05, 0.07), true))
	edge.scale = Vector3(1.09, 1, 1.09)
	edge.layers = OVERLAY
	name_tag(root, n)
	root.position = world(game.tanks[n].pos)
	root.rotation.y = -game.tanks[n].facing * PI / 3
	var fx := Effects.new()
	root.add_child(fx)
	fx.setup(model)
	tanks.append({"fx": fx, "died": 0, "last": root.position, "still": 1.0, "smoking": [], "root": root, "marker": marker, "model": model, "wreck": wreck.root, "turret": model.nodes.turret[0], "powered": true, "fire_at": null, "dead": false, "todo": []})
	shown_path.append(0)
	if game.units[n].fort != null: build_fort(n)

# The bunker under an installation's turret, floor by floor, with its shield projectors and missile silos.
func build_fort(n: int) -> void:
	var team := "yellow" if n < game.yours else "red"
	var house = game.units[n].fort
	var base := Node3D.new()
	add_child(base)
	base.position = world(game.tanks[n].pos)
	var storeys: Array = []
	for i in house.floors:
		storeys.append(Kit.make_part("fort_storey", team))
		storeys[i].position.y = i * 0.5
		base.add_child(storeys[i])
	var silos: Array = []
	for i in house.launchers:
		silos.append(Kit.make_part("fort_tube", team))
		silos[i].position = Vector3(0, 0.02, -0.73).rotated(Vector3.UP, PI + (i - (house.launchers - 1) / 2.0) * PI / 3 + (PI / 6 if house.launchers % 2 == 0 else 0.0))
		silos[i].scale = Vector3.ONE * 0.8
		base.add_child(silos[i])
	var ring := Kit.make_part("fort_shield", team)
	base.add_child(ring)
	tanks[n].merge({"storeys": storeys, "silos": silos, "projectors": ring, "base": base})
	tanks[n].root.position = base.position + Vector3(0, house.standing * 0.5, 0)

func update_fort(n: int) -> void:
	if fx_time > 0: return
	var v: Dictionary = tanks[n]
	var house = game.units[n].fort
	var up: int = house.standing if game.tanks[0].buildings.get(game.tanks[n].pos) == house else 0
	for i in v.storeys.size(): v.storeys[i].visible = i < up
	for tube in v.silos: tube.visible = up > 0 and house.launchers > 0
	v.projectors.visible = up > 0 and house.gen
	v.projectors.position.y = up * 0.5
	v["high"] = up * 0.5
	v.marker.position.y = 0.05 - v.high

# Tanks glide along the hexes they really entered, then the turret tracks its target.
func _process(delta: float) -> void:
	if game == null: return
	fx_time = maxf(0, fx_time - delta)
	update_ground()
	var t := Time.get_ticks_msec() / 1000.0
	for n in game.total:
		if game.units[n].squad:
			update_squad(n, delta)
			continue
		var v: Dictionary = tanks[n]
		var s = game.tanks[n]
		var root: Node3D = v.root
		if game.unseen(n):
			root.visible = false
			root.position = world(s.pos)
			root.rotation.y = -s.facing * PI / 3
			shown_path[n] = 0
			if v.has("stem"): v.stem.visible = false
			continue
		if game.phase == "hide" and Vector2(root.position.x, root.position.z).distance_to(Vector2(world(s.pos).x, world(s.pos).z)) > 1.2: root.position = world(s.pos)
		if v.get("was_unseen", true): root.visible = true
		v["was_unseen"] = false
		var size: int = s.path.size()
		if size > shown_path[n]:
			for i in range(maxi(1, shown_path[n]), size):
				v.todo.append(s.path[i][0])
		elif size < shown_path[n]:
			v.todo.clear() # undo or new turn
		shown_path[n] = size
		if game.units[n].destroyed and fx_time == 0 and not v.dead: # falls apart once the shots have landed
			v.dead = true
			v.died = game.round_no
		var wreck: bool = v.dead
		if game.units[n].fort != null: update_fort(n)
		var lift: float = v.get("high", game.units[n].fort.standing * 0.5) if game.units[n].fort != null else (-0.1 if s.hull_down and not wreck else 0.01) if s.wheeled else -0.4 if s.under or ((s.grounded or wreck) and s.hex_at(s.pos).terrain == "Lake") else -0.09 if s.hull_down and not wreck else 0.08 if s.grounded or wreck else 0.38 + ALOFT[s.level] + sin(t * 2.5 + n) * 0.04
		var goal := world(v.todo[0] if not v.todo.is_empty() else s.pos) + Vector3(0, lift, 0)
		# tanks sharing a hex stand apart
		if v.todo.is_empty():
			goal += spread_out(n)
		root.position = root.position.move_toward(goal, delta * 7.0)
		root.visible = not (s.gone and v.todo.is_empty() and fx_time == 0)
		if s.level > 0 or v.has("stem"): # a thin line down to the hex it is over
			if not v.has("stem"):
				var rod := CylinderMesh.new()
				rod.top_radius = 0.018
				rod.bottom_radius = 0.018
				rod.height = 1.0
				rod.radial_segments = 6
				v["stem"] = part(self, rod, Vector3.ZERO, mat(Color("9fd8ff"), true))
				v.stem.layers = OVERLAY
			var under_it: float = world(s.pos if v.todo.is_empty() else v.todo[0]).y
			var tall: float = root.position.y - under_it
			v.stem.visible = root.visible and s.level > 0 and tall > 0.3
			if v.stem.visible:
				v.stem.position = Vector3(root.position.x, under_it + tall / 2, root.position.z)
				v.stem.scale = Vector3(1, tall, 1)
		if not v.todo.is_empty() and root.position.distance_to(goal) < 0.05:
			v.todo.pop_front()
		root.rotation.y = lerp_angle(root.rotation.y, -s.facing * PI / 3, minf(1, delta * 10))
		var aim := 0.0
		var aiming: bool = n == game.sel and game.phase in ["paint", "fire", "oppfire"] and (game.bombard != Vector2i.ZERO or game.tanks[game.target].pos != s.pos)
		if fx_time == 0: v.fire_at = null
		var at = v.fire_at if v.fire_at != null else (aim_spot() if aiming else null)
		if at != null:
			var to: Vector3 = at - root.position
			aim = atan2(-to.x, -to.z) - root.rotation.y
		if not wreck: v.turret.rotation.y = lerp_angle(v.turret.rotation.y, aim, minf(1, delta * 8))
		v.model.root.visible = not wreck
		v.wreck.visible = wreck
		var power: bool = not s.immobile if s.wheeled else not s.grounded # grav lights go out on the ground
		if v.powered != power:
			v.powered = power
			Kit.set_power(v.model, v.powered, "yellow" if n < game.yours else "red")
		var step: Vector3 = (root.position - v.last) * Vector3(1, 0, 1)
		v.last = root.position
		v.still = 0.0 if step.length() > delta * 0.5 else v.still + delta
		if fx_time == 0: v.smoking = game.units[n].known.keys() # wait for the shots to land
		v.fx.update(v.still < 0.15, not s.grounded and not s.under and s.level == 0, lift, v.smoking, wreck, game.round_no - v.died, game.tanks[0].hex_at(s.pos).terrain == "Lake" and not s.wheeled)
		var targeted: bool = n == game.target and game.phase in ["paint", "fire", "oppfire"]
		var painted: bool = not game.units[n].painted_by.is_empty()
		var second: bool = n == game.split and game.phase == "fire" and not targeted
		v.marker.visible = n == game.sel or targeted or painted or second
		v.marker.material_override = mat(Color.WHITE if n == game.sel else (Color("ffb02e") if second else Color("ff4438") if targeted and game.phase != "paint" else Color("7ff0ff")), true)
	aim_camera()
	update_routes()
	update_aim_line()
	fly_flag()

func aim_spot() -> Vector3:
	return world(game.bombard) + Vector3(0, 0.4, 0) if game.bombard != Vector2i.ZERO else tanks[game.target].root.position + Vector3(0, 0.4, 0)

func recoil(gun: Node3D) -> void:
	flash(Kit.muzzle(gun), 0.09, Color("ffe9a8"))
	Effects.burst(self, Kit.muzzle(gun), Effects.puffs(8, 0.8, 0.08, 0.3, [Color(0.85, 0.83, 0.8, 0.5), Color(0.7, 0.7, 0.7, 0)], 0.4))
	if not gun.has_meta("rest"): gun.set_meta("rest", gun.position)
	var rest: Vector3 = gun.get_meta("rest")
	gun.position = rest + Vector3(0, 0, 0.08)
	gun.create_tween().tween_property(gun, "position", rest, 0.35)

func flash(at: Vector3, size: float, color: Color) -> void:
	var boom := part(self, ball(size), at, mat(color, true))
	var tw := boom.create_tween()
	tw.tween_property(boom, "scale", Vector3.ONE * 2.2, 0.25)
	tw.tween_callback(boom.queue_free)

# One animation per shot in the volley, played one after another.
const BOLTS = {"25mm": 0.03, "50mm": 0.045, "100mm": 0.057, "150mm": 0.07, "200mm": 0.085, "tvlg": 0.09, "smlm": 0.13, "mdc": 0.06}
func volley(a: int, b, shots: Array) -> void: # b is a unit, or the hex of a building
	var house: bool = b is Vector2i
	var mark: Vector3 = world(b) + Vector3(0, 0.45, 0) if house else world(game.tanks[b].pos) + Vector3(0, 0.45, 0) + (spread_out(b) - Vector3(0, 0.25, 0) if game.units[b].squad else Vector3.ZERO)
	var tall: float = game.tanks[0].buildings[b].standing * 0.5 if house and game.tanks[0].buildings.has(b) else 0.5
	for s in shots:
		var hit: bool = s.hit
		var bomb: bool = s.kind == "mortar"
		var missile: bool = s.kind in ["tvlg", "smlm"]
		var laser: bool = s.kind in ["laser", "ap", "iwf"]
		var mdc: bool = s.kind == "mdc"
		var man: int = clampi(8 - game.units[a].men + randi() % maxi(1, game.units[a].men), 0, 7) if game.units[a].squad else 0
		var mount: Node3D = tanks[a].men[man] if game.units[a].squad else tanks[a].model.nodes[s.key][0]
		var to := mark
		if house: # somewhere on the near face
			var back := (world(game.tanks[a].pos) - world(b)) * Vector3(1, 0, 1)
			to = world(b) + back.normalized() * 0.7 + Vector3(randf_range(-0.25, 0.25), randf_range(0.15, maxf(0.3, tall - 0.1)), randf_range(-0.25, 0.25))
		if not hit: # shells and missiles land beside the target, beams pass by
			var wide := Vector2.from_angle(randf() * TAU) * randf_range(0.8, 1.3)
			to += Vector3(wide.x, randf_range(0, 0.5) if laser or mdc else -0.42, wide.y)
		var power: float = game.units[a].LASER.get(s.name, 8 if s.kind == "laser" else 3) * 0.007 # beam width follows damage
		var shot := part(self, box(power, power, 1) if laser else (box(0.05, 0.05, 1) if mdc else ball(BOLTS.get(s.name, BOLTS.get(s.kind, 0.06)))), to, mat(Color("ff3b6b") if laser else (Color("8feaff") if mdc else (Color("ffd27a") if missile else Color("fff3c0"))), true))
		shot.visible = false
		var flight := 0.2 if laser else (0.7 if missile else (0.18 if mdc else 0.8 if bomb else 0.35))
		var peak := clampf(world(game.tanks[a].pos).distance_to(to) * 0.22, 0.6, 2.5) if missile else 0.2
		if bomb: peak = clampf(world(game.tanks[a].pos).distance_to(to) * 0.35, 1.5, 6.0)
		var start := [to] # the muzzle position is only known once the turret has come round
		var smoke: Array = []
		var tw := shot.create_tween()
		tw.tween_callback(func(): tanks[a].fire_at = mark).set_delay(fx_time)
		tw.tween_interval(0.3)
		tw.tween_callback(func():
			start[0] = mount.global_position + Vector3(0, 0.2, 0) if game.units[a].squad else Kit.muzzle(mount)
			shot.position = start[0]
			if laser:
				shot.position = (start[0] + to) / 2
				shot.look_at(to)
				shot.scale.z = start[0].distance_to(to)
			elif mdc: # a streak, stretched along its path
				shot.look_at(to)
				flash(start[0], 0.1, Color("8feaff"))
			elif bomb: flash(start[0], 0.12, Color("ffe9a8"))
			elif not missile: recoil(mount)
			if missile: smoke.append(Effects.trail(self, start[0]))
			shot.show())
		if laser: tw.tween_interval(flight)
		else: tw.tween_method(func(k: float):
			shot.position = start[0].lerp(to, k) + Vector3(0, sin(k * PI) * peak, 0)
			for p in smoke: Effects.extend_trail(p, shot.position), 0.0, 1.0, flight)
		tw.tween_callback(func():
			for p in smoke: Effects.end_trail(p)
			if hit:
				flash(to, 0.32 if s.kind == "smlm" else 0.22, Color("8feaff") if mdc else Color("ff9a2e"))
				Effects.sparks(self, to)
			elif not laser and not mdc: Effects.dust_burst(self, to, 0.55))
		tw.tween_callback(shot.queue_free)
		fx_time += 0.3 + flight * 0.75

# An artillery round drops out of the sky.
func strike(kind: String, c: Vector2i, spread: Array, reach := 1, level := false) -> void:
	var at := world(c) + Vector3(0, 0.1, 0)
	if level: # fired from a gun on the map: volley() has drawn the shell
		create_tween().tween_callback(impact.bind(kind, at, spread, reach)).set_delay(fx_time)
		fx_time += 0.4
		return
	if kind == "Laser":
		sky_beam(at, spread)
		return
	if kind == "Thor":
		thunderbolt(at)
		return
	var from := at + Vector3(-2.5, 14, -3.5)
	var shell := part(self, box(0.06, 0.06, 0.9), from, mat(Color("ffe9a8"), true))
	shell.look_at_from_position(from, at)
	shell.visible = false
	var tw := shell.create_tween()
	tw.tween_callback(shell.show).set_delay(fx_time)
	tw.tween_property(shell, "position", at, 0.45)
	tw.tween_callback(impact.bind(kind, at, spread, reach))
	tw.tween_callback(shell.queue_free)
	fx_time += 0.8

# Seen through, and brighter where it overlaps.
func light(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = color
	return m

# A ship's laser bay: a thread of light from orbit that swells into a burning column seven hexes wide.
func sky_beam(at: Vector3, spread: Array) -> void:
	var root := Node3D.new()
	add_child(root)
	root.position = at
	root.visible = false
	var tw := root.create_tween()
	tw.tween_callback(root.show).set_delay(fx_time)
	var skins: Array = []
	for layer in [[0.5, Color(1.0, 0.95, 0.95, 0.9)], [1.3, Color(1.0, 0.45, 0.55, 0.5)], [2.35, Color(1.0, 0.2, 0.4, 0.25)]]:
		var skin := light(layer[1])
		skins.append(skin)
		part(root, cone(layer[0], layer[0], 60, 24), Vector3(0, 30, 0), skin)
	root.scale = Vector3(0.05, 1, 0.05)
	tw.tween_property(root, "scale", Vector3(0.12, 1, 0.12), 0.35)
	tw.tween_property(root, "scale", Vector3.ONE, 0.18).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		for h in spread: Effects.explosion(self, world(h) + Vector3(0, 0.2, 0), 1.2))
	tw.tween_interval(0.35)
	tw.set_parallel()
	for skin in skins: tw.tween_property(skin, "albedo_color:a", 0.0, 0.5)
	tw.tween_property(root, "scale", Vector3(0.3, 1, 0.3), 0.5)
	tw.chain().tween_callback(root.queue_free)
	fx_time += 1.0

# A Thor javelin: a white-hot rod, nearly straight down and too fast to follow, and the shock where it strikes.
func thunderbolt(at: Vector3) -> void:
	var from := at + Vector3(randf_range(-3, 3), 34, randf_range(-5, -2))
	var rod := part(self, box(0.05, 0.05, 1.6), from, mat(Color("eafcff"), true))
	rod.look_at_from_position(from, at)
	rod.visible = false
	var streak := part(self, box(0.16, 0.16, from.distance_to(at)), (from + at) / 2, light(Color(0.45, 0.85, 1.0, 0.0)))
	streak.look_at_from_position((from + at) / 2, at)
	var tw := rod.create_tween()
	tw.tween_callback(rod.show).set_delay(fx_time)
	tw.tween_property(rod, "position", at, 0.16)
	tw.tween_callback(func():
		rod.hide()
		streak.material_override.albedo_color.a = 0.9
		streak.create_tween().tween_property(streak.material_override, "albedo_color:a", 0.0, 0.55)
		flash(at + Vector3(0, 0.25, 0), 0.34, Color("dff8ff"))
		Effects.sparks(self, at + Vector3(0, 0.3, 0), 40)
		Effects.dust_burst(self, at, 1.2)
		var glow := light(Color(0.6, 0.9, 1.0, 0.6))
		var ring := part(self, cone(1.0, 1.0, 0.03, 32), at + Vector3(0, 0.03, 0), glow)
		ring.scale = Vector3(0.1, 1, 0.1)
		var swell := ring.create_tween().set_parallel()
		swell.tween_property(ring, "scale", Vector3(1.7, 1, 1.7), 0.4).set_ease(Tween.EASE_OUT)
		swell.tween_property(glow, "albedo_color:a", 0.0, 0.45)
		swell.chain().tween_callback(ring.queue_free))
	tw.tween_interval(0.7)
	tw.tween_callback(streak.queue_free)
	tw.tween_callback(rod.queue_free)
	fx_time += 0.65

func impact(kind: String, at: Vector3, spread: Array, reach := 1) -> void:
	match kind:
		"Missiles":
			Effects.explosion(self, at + Vector3(0, 0.5, 0), 3.0 + reach)
			for ring in [[1.0, Color(1.0, 0.9, 0.7, 0.8)], [1.5, Color(0.65, 0.85, 1.0, 0.4)]]:
				var glow := light(ring[1])
				var dome := part(self, ball(1.0), at, glow)
				var swell := dome.create_tween().set_parallel()
				swell.tween_property(dome, "scale", Vector3.ONE * reach * 1.75 * ring[0], 0.9).set_ease(Tween.EASE_OUT)
				swell.tween_property(glow, "albedo_color:a", 0.0, 1.1)
				swell.chain().tween_callback(dome.queue_free)
			for h in spread: Effects.dust_burst(self, world(h) + Vector3(0, 0.2, 0), 2.0)
		"HELL":
			Effects.explosion(self, at + Vector3(0, 0.3, 0), 3.4)
			var glow := StandardMaterial3D.new() # a pale dome that swells and fades
			glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			glow.albedo_color = Color(0.65, 0.85, 1.0, 0.7)
			var dome := part(self, ball(1.0), at, glow)
			dome.scale = Vector3.ONE * 0.4
			var swell := dome.create_tween().set_parallel()
			swell.tween_property(dome, "scale", Vector3.ONE * 2.6, 0.7).set_ease(Tween.EASE_OUT)
			swell.tween_property(glow, "albedo_color:a", 0.0, 0.7)
			swell.chain().tween_callback(dome.queue_free)
			for h in spread: Effects.dust_burst(self, world(h) + Vector3(0, 0.2, 0), 1.5)
		"HAFE-I":
			for h in spread: Effects.explosion(self, world(h) + Vector3(randf_range(-0.3, 0.3), 0.3, randf_range(-0.3, 0.3)), 1.1)
		"GLAD":
			flash(at + Vector3(0, 0.3, 0), 0.26, Color("ff9a2e"))
			Effects.sparks(self, at + Vector3(0, 0.3, 0), 24)
		"ADM", "AMA": Effects.sparks(self, at + Vector3(0, 0.6, 0), 26)
		_: Effects.dust_burst(self, at, 1.3)

func mine_blast(n: int) -> void:
	Effects.explosion(self, world(game.tanks[n].pos) + Vector3(0, 0.15, 0), 0.9)

# Lines are solid where visible and faint where a hill or trees hide them.
func line_mat(hidden: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if hidden:
		m.no_depth_test = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1, 1, 1, 0.25)
	return m

func tri(st, color: Color, points: Array) -> void:
	for p in points:
		if st is ImmediateMesh:
			st.surface_set_color(color)
			st.surface_add_vertex(p)
		else:
			st.set_color(color)
			st.add_vertex(p)

func ribbon(st, a: Vector3, b: Vector3, side: Vector3, color: Color) -> void:
	tri(st, color, [a - side, a + side, b + side, a - side, b + side, b - side])

# A path hugs the ground: across the hex, up or down the cliff, then on to the next centre.
func trace(st: SurfaceTool, steps: Array, color: Color, width: float, lift: float) -> void:
	for i in range(1, steps.size()):
		var a := world(steps[i - 1][0]) + Vector3(0, lift, 0)
		var b := world(steps[i][0]) + Vector3(0, lift, 0)
		var dir := ((b - a) * Vector3(1, 0, 1)).normalized()
		var side := dir.cross(Vector3.UP) * width
		var edge := (a + b) / 2
		if not is_equal_approx(a.y, b.y):
			edge += dir * (0.06 if a.y > b.y else -0.06) # stand clear of the cliff face
		var up := Vector3(edge.x, a.y, edge.z)
		var down := Vector3(edge.x, b.y, edge.z)
		ribbon(st, a, up, side, color)
		ribbon(st, up, down, side, color)
		ribbon(st, down, b, side, color)
		for k in 6: # round off the corner
			tri(st, color, [b, b + Vector3(cos(k * PI / 3), 0, sin(k * PI / 3)) * width, b + Vector3(cos((k + 1) * PI / 3), 0, sin((k + 1) * PI / 3)) * width])
		var tip := down.lerp(b, 0.55) + Vector3(0, 0.01, 0)
		tri(st, color, [tip + dir * 0.12, tip - dir * 0.22 + side * 2.8, tip - dir * 0.22 - side * 2.8])

# Bright: this turn. Thin and dark: last turn. Numbers are the VP each hex cost.
func update_routes() -> void:
	var key := str(game.sel)
	for s in game.tanks: key += str(s.path) + str(s.last_path)
	if key == route_key: return
	route_key = key
	routes.clear_surfaces()
	for old in costs.get_children(): old.queue_free()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for n in game.total:
		var s = game.tanks[n]
		var color := Color("ffe066") if n < game.yours else Color("ff5a4e")
		any = any or s.path.size() > 1 or s.last_path.size() > 1
		trace(st, s.last_path, color.darkened(0.45), 0.035, 0.07 + n * 0.004)
		trace(st, s.path, Color(0.05, 0.05, 0.07), 0.1, 0.085 + n * 0.004) # dark border, so it reads on sand and snow
		trace(st, s.path, color, 0.07, 0.1 + n * 0.004)
		if n != game.sel: continue
		for i in range(1, s.path.size()):
			var a := world(s.path[i - 1][0])
			var b := world(s.path[i][0])
			var tag := Label3D.new()
			tag.text = str(s.path[i][1])
			tag.position = Vector3((a.x + b.x) / 2, maxf(a.y, b.y) + 0.4, (a.z + b.z) / 2)
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tag.no_depth_test = true
			tag.font_size = 48
			tag.outline_size = 16
			tag.pixel_size = 0.008
			tag.modulate = color
			tag.layers = OVERLAY
			costs.add_child(tag)
	if any: st.commit(routes)

# Dashed line from the active tank's turret to its target: red to fire, blue to paint.
func update_aim_line() -> void:
	aim_line.clear_surfaces()
	if not game.phase in ["paint", "fire", "oppfire"] or (game.laying() and game.bombard == Vector2i.ZERO): return
	dashes(aim_spot(), Color("7ff0ff") if game.phase == "paint" else Color("ff4438"))
	if game.phase != "fire": return # amber: missiles going at a second target
	if game.split_hex != Vector2i.ZERO: dashes(world(game.split_hex) + Vector3(0, 0.4, 0), Color("ffb02e"))
	elif game.split >= 0: dashes(tanks[game.split].root.position + Vector3(0, 0.5, 0), Color("ffb02e"))

func dashes(b: Vector3, color: Color) -> void:
	var a: Vector3 = tanks[game.sel].root.position + Vector3(0, 0.4, 0)
	var length := a.distance_to(b)
	if length < 0.5: return
	var dir := (b - a) / length
	var side := dir.cross(cam.global_basis.z).normalized() * 0.035 # turn the ribbon to face the camera
	aim_line.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var at := 0.0
	while at < length:
		ribbon(aim_line, a + dir * at, a + dir * minf(at + 0.3, length), side, color)
		at += 0.5
	aim_line.surface_end()

func aim_camera() -> void:
	var back := Vector3(0, sin(deg_to_rad(pitch)), cos(deg_to_rad(pitch))).rotated(Vector3.UP, yaw)
	cam.position = focus + back * dist
	cam.look_at(focus)
	# slide the board clear of the side panels when they are open
	side = move_toward(side, 0.09 if game.open.armor or (game.open.log and not game.big_log) else 0.0, get_process_delta_time() * 0.4)
	cam.h_offset = dist * side

func reset_camera() -> void:
	focus = Vector3(game.tanks[0].width * 0.77, 0, game.tanks[0].height * 0.93)
	yaw = 0.0
	pitch = 52.0
	dist = 30.0 * span()

# How much bigger than a standard 26 by 15 map this one is.
func span() -> float:
	return maxf(1.0, maxf(game.tanks[0].width / 27.0, game.tanks[0].height / 15.0))

func pan(d: Vector2) -> void:
	focus += Vector3(-d.x, 0, -d.y).rotated(Vector3.UP, yaw) * dist * 0.0012
	focus = focus.clamp(Vector3(0, 0, 0), Vector3(game.tanks[0].width * 1.6, 0, game.tanks[0].height * 1.87))

# Right-drag rotates, middle-drag or Shift+right-drag pans, wheel zooms, Q/E turn, C resets.
func control(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_MIDDLE or (e.button_mask & MOUSE_BUTTON_MASK_RIGHT and e.shift_pressed):
			pan(e.relative)
		elif e.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= e.relative.x * 0.006
			pitch = clampf(pitch + e.relative.y * 0.3, 8, 89)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP: dist = maxf(5, dist * 0.9)
		if e.button_index == MOUSE_BUTTON_WHEEL_DOWN: dist = minf(70 * span(), dist * 1.1)
	elif e is InputEventMagnifyGesture:
		dist = clampf(dist / e.factor, 5, 70 * span())
	elif e is InputEventPanGesture:
		pan(-e.delta * 12)
	elif e is InputEventKey and e.pressed:
		if e.keycode == KEY_Q: yaw -= PI / 12
		if e.keycode == KEY_E: yaw += PI / 12
		if e.keycode == KEY_C:
			reset_camera()

# The hex under the mouse, found by casting a ray at each hex top.
func pick(at: Vector2) -> Vector2i:
	var from := cam.project_ray_origin(at)
	var ray := cam.project_ray_normal(at)
	var best := Vector2i.ZERO
	var near := INF
	for x in range(1, game.tanks[0].width + 1):
		for y in range(1, game.tanks[0].height + 1):
			var p := world(Vector2i(x, y))
			var d := (p.y - from.y) / ray.y
			if d > 0 and d < near and (from + ray * d).distance_to(p) < 0.9:
				near = d
				best = Vector2i(x, y)
	for c in game.tanks[0].buildings: # walls count as part of the hex
		for k in range(1, game.tanks[0].buildings[c].standing + 1):
			var p := world(c) + Vector3(0, k * 0.5, 0)
			var d := (p.y - from.y) / ray.y
			if d > 0 and d < near and (from + ray * d).distance_to(p) < 0.85:
				near = d
				best = c
	return best
