# Dust, smoke and fire for any vehicle built by vehicle_kit.gd. Nothing here is specific to one vehicle:
# emitters attach to the kit's named parts, and update() is told what state the vehicle is in.
extends Node3D
const Kit = preload("res://vehicle_kit.gd")
# Which fitted part smokes when a system is damaged: [name starts with, recipe key, which one of a pair].
const SMOKES = [["Turret", "turret", 0], ["Gunner", "turret", 0], ["Commander", "turret", 0], ["Targeting", "turret", 0], ["Comm", "turret", 0],
	["Hull 1", "launch", 0], ["Hull 2", "launch", 1], ["Left", "side", 0], ["Right", "side", 1],
	["Thrust", "engine", 0], ["Stern", "engine", 0], ["Grav Drive", "engine", 0], ["Engine", "engine", 0], ["Infantry", "engine", 0], ["Ammo", "", 0],
	["Front", "", 0], ["Driver", "", 0], ["TS&R", "", 0], ["Helm", "", 0], ["Bottom", "", 0], ["Digging", "", 0]]
static var ground_dust := Color("dccda4") # set by the map theme
const SPRAY = Color("dcecf5")
static var soft: StandardMaterial3D
static var bright: StandardMaterial3D

var vehicle: Dictionary
var ring: CPUParticles3D # grav dust
var trails: Array = [] # one per track or wheel
var smokes := {} # anchor -> emitter
var flames: Array = []
var column: CPUParticles3D
var light: OmniLight3D
var radius := 0.6
var was_up := true
var was_wreck := false

static func material(glow: bool) -> StandardMaterial3D:
	if soft == null:
		var fade := Gradient.new()
		fade.set_color(0, Color.WHITE)
		fade.set_color(1, Color(1, 1, 1, 0))
		var blob := GradientTexture2D.new()
		blob.gradient = fade
		blob.fill = GradientTexture2D.FILL_RADIAL
		blob.fill_from = Vector2(0.5, 0.5)
		blob.fill_to = Vector2(0.5, 0.0)
		for i in 2:
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			m.billboard_keep_scale = true
			m.vertex_color_use_as_albedo = true
			m.albedo_texture = blob
			if i == 1:
				m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				bright = m
			else: soft = m
	return bright if glow else soft

# A puff emitter. Colours run from birth to death; sizes are in hex units (a hex is about 1.7 across).
static func puffs(count: int, life: float, from_size: float, to_size: float, colors: Array, rise: float, glow := false) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.material = material(glow)
	p.mesh = quad
	p.amount = count
	p.lifetime = life
	p.emitting = false
	p.randomness = 0.4
	p.lifetime_randomness = 0.3
	p.direction = Vector3.UP
	p.spread = 25
	p.gravity = Vector3(0.12, 0, 0.05) # a light breeze, so smoke leans the same way everywhere
	p.initial_velocity_min = rise * 0.6
	p.initial_velocity_max = rise
	p.scale_amount_min = to_size * 0.75
	p.scale_amount_max = to_size
	var grow := Curve.new()
	grow.add_point(Vector2(0, from_size / to_size))
	grow.add_point(Vector2(1, 1))
	p.scale_amount_curve = grow
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array(range(colors.size()).map(func(i): return i / float(colors.size() - 1)))
	ramp.colors = PackedColorArray(colors)
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

# A one-off burst that cleans itself up.
static func burst(parent: Node3D, at: Vector3, p: CPUParticles3D) -> void:
	p.one_shot = true
	p.explosiveness = 0.9
	parent.add_child(p)
	p.position = at
	p.emitting = true
	p.create_tween().tween_callback(p.queue_free).set_delay(p.lifetime * 1.5)

static func dust_burst(parent: Node3D, at: Vector3, size: float, color: Color = ground_dust) -> void:
	var p := puffs(14, 0.9, size * 0.4, size, [Color(1, 1, 1, 0.65), Color(1, 1, 1, 0)], 1.0)
	p.color = color
	p.spread = 70
	p.gravity = Vector3(0, -0.6, 0)
	burst(parent, at, p)

static func sparks(parent: Node3D, at: Vector3, count := 14) -> void:
	var p := puffs(count, 0.45, 0.07, 0.04, [Color("fff0b0"), Color("ff8a20"), Color(0.6, 0.1, 0, 0)], 2.4, true)
	p.spread = 85
	p.gravity = Vector3(0, -5, 0)
	burst(parent, at, p)

static func explosion(parent: Node3D, at: Vector3, size: float) -> void:
	burst(parent, at, puffs(18, 0.6, size * 0.4, size, [Color("fff3c0"), Color("ff9a2e"), Color(0.5, 0.1, 0, 0)], 1.4, true))
	var smoke := puffs(16, 2.0, size * 0.5, size * 1.4, [Color(0.1, 0.09, 0.08, 0.8), Color(0.2, 0.19, 0.18, 0)], 1.1)
	smoke.spread = 60
	burst(parent, at, smoke)
	sparks(parent, at, 34)
	var flash := OmniLight3D.new()
	flash.light_color = Color("ffb055")
	flash.light_energy = 2.2
	flash.omni_range = size * 3.5
	parent.add_child(flash)
	flash.position = at + Vector3(0, 0.4, 0)
	var tw := flash.create_tween()
	tw.tween_property(flash, "light_energy", 0.0, 0.6)
	tw.tween_callback(flash.queue_free)

# Smoke trail for a missile: call extend_trail() as it flies, then end_trail().
static func trail(parent: Node3D, at: Vector3) -> CPUParticles3D:
	var p := puffs(130, 0.9, 0.16, 0.36, [Color(1, 0.98, 0.94, 0.95), Color(0.85, 0.85, 0.85, 0.6), Color(0.7, 0.7, 0.7, 0)], 0.08)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.position = at
	p.set_meta("tip", at)
	parent.add_child(p)
	p.emitting = true
	return p
# Fill the stretch flown since the last frame, so the trail has no gaps at any frame rate.
static func extend_trail(p: CPUParticles3D, tip: Vector3) -> void:
	var from: Vector3 = p.get_meta("tip")
	var gap := from.distance_to(tip)
	p.set_meta("tip", tip)
	if gap < 0.001: return
	p.emission_box_extents = Vector3(0.02, 0.02, gap / 2)
	var side := Vector3.UP if absf((tip - from).normalized().y) < 0.95 else Vector3.RIGHT
	p.look_at_from_position((from + tip) / 2, tip, side)
static func end_trail(p: CPUParticles3D) -> void:
	p.emitting = false
	p.create_tween().tween_callback(p.queue_free).set_delay(1.0)

func setup(built: Dictionary) -> void:
	vehicle = built
	var box: AABB = vehicle.root.get_aabb()
	radius = maxf(box.size.x, box.size.z) * 0.5 * vehicle.root.scale.x
	ring = puffs(150, 1.2, 0.28, 0.85, [Color(1, 1, 1, 0.4), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)], 0.35)
	ring.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	ring.emission_ring_axis = Vector3.UP
	ring.emission_ring_radius = radius * 0.95
	ring.emission_ring_inner_radius = radius * 0.5
	ring.emission_ring_height = 0.05
	ring.radial_accel_min = 0.8
	ring.radial_accel_max = 1.6
	add_child(ring)
	for key in ["track", "wheel"]:
		for node: MeshInstance3D in vehicle.nodes.get(key, []):
			var p := puffs(34, 1.1, 0.14, 0.55, [Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)], 0.5)
			p.direction = Vector3(0, 0.6, 1) # thrown up behind
			node.add_child(p)
			p.position = Vector3(0, 0.05, node.get_aabb().end.z)
			trails.append(p)
	# Wreck fire sits in the turret ring and the engine bay
	for spot in [_socket("turret"), _socket("engine") + Vector3(0, 0.08, -0.12)]:
		var f := puffs(30, 0.6, 0.32, 0.1, [Color(1, 0.85, 0.4, 0.9), Color(1, 0.42, 0.08, 0.8), Color(0.5, 0.06, 0, 0)], 0.75, true)
		f.spread = 14
		f.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		f.emission_sphere_radius = 0.09
		f.position = spot
		add_child(f)
		flames.append(f)
	column = puffs(60, 3.2, 0.22, 1.0, [Color(0.06, 0.055, 0.05, 0), Color(0.07, 0.065, 0.06, 0.75), Color(0.16, 0.15, 0.15, 0.45), Color(0.3, 0.3, 0.3, 0)], 0.85)
	column.spread = 9
	column.position = _socket("turret") + Vector3(0, 0.15, 0)
	add_child(column)
	light = OmniLight3D.new()
	light.light_color = Color("ff8a35")
	light.omni_range = 1.9
	light.position = column.position + Vector3(0, 0.3, 0)
	light.visible = false
	add_child(light)

func _socket(name: String) -> Vector3:
	return Kit.library()[String(vehicle.root.name)].sockets.get(name, Vector3(0, 0.2, 0)) * vehicle.root.scale.x

# Finds (or falls back from) the part that should smoke for a damaged system.
func _anchor(system: String) -> Array:
	for rule in SMOKES:
		if not system.begins_with(rule[0]): continue
		var key: String = rule[1]
		if key == "side":
			for k in ["lift", "track", "wheel"]:
				if vehicle.nodes.has(k): key = k
		var found: Array = Kit.hull_gear(vehicle, "L" if rule[2] == 0 else "R") if key == "launch" else vehicle.nodes.get(key, [])
		if key == "" or found.is_empty(): return ["front", vehicle.root]
		return ["%s %d" % [key, rule[2]], found[0 if key == "launch" else mini(rule[2] if key != "wheel" else rule[2] * found.size() / 2, found.size() - 1)]]
	return ["front", vehicle.root]

# moving: is it travelling right now?  up: is the grav field on?  damaged: names of damaged systems.
# age: turns since it was destroyed (fresh wrecks burn, old ones only smoulder).
func update(moving: bool, up: bool, height: float, damaged: Array, wreck: bool, age: int, water: bool) -> void:
	var hovers: bool = trails.is_empty()
	var dust := SPRAY if water else ground_dust
	ring.position.y = 0.05 - height
	ring.color = dust
	ring.emitting = moving and hovers and up and not wreck
	for p in trails:
		p.color = dust
		p.emitting = moving and not wreck
	if was_up and not up and hovers: dust_burst(self, Vector3(0, 0.05 - height, 0), radius * 1.5, dust) # settling
	was_up = up
	var wanted := {}
	if not wreck:
		for system in damaged:
			var spot := _anchor(system)
			wanted[spot[0]] = [spot[1], wanted.get(spot[0], [null, 0])[1] + 1]
	for key in smokes:
		if not wanted.has(key): smokes[key].emitting = false
	for key in wanted:
		if not smokes.has(key):
			var p := puffs(30, 1.9, 0.12, 0.55, [Color(1, 1, 1, 0.2), Color(1, 1, 1, 0.9), Color(1.5, 1.5, 1.5, 0)], 0.6)
			var host: MeshInstance3D = wanted[key][0]
			host.add_child(p)
			var box := host.get_aabb()
			p.position = Kit.library()[String(vehicle.root.name)].sockets.get("front", Vector3.ZERO) * 0.55 + Vector3(0, 0.12, 0) if key == "front" else Vector3(box.get_center().x, box.end.y * 0.8, box.get_center().z)
			smokes[key] = p
		var worst: int = wanted[key][1] # more hits in one place: darker smoke
		var grey: float = [0.6, 0.32, 0.13][mini(worst, 3) - 1]
		smokes[key].color = Color(grey, grey, grey, 0.7 + 0.1 * mini(worst, 3))
		smokes[key].emitting = true
	if wreck and not was_wreck: explosion(self, Vector3(0, 0.3, 0), radius * 1.5)
	was_wreck = wreck
	var burning := wreck and age <= 2
	for f in flames: f.emitting = burning
	column.emitting = wreck
	column.color = Color.WHITE if burning else Color(1.8, 1.8, 1.8, 0.35)
	light.visible = burning
	if burning: light.light_energy = 0.55 + sin(Time.get_ticks_msec() * 0.013) * 0.14 + sin(Time.get_ticks_msec() * 0.031) * 0.1
