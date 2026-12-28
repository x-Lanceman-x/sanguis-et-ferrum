# Builds the board from the rules' map: sculpted ground, water, cliffs and plants, in the colours of a theme.
# Only looks. Hex tops stay level so units, paths and markers sit where the rules say they are.
extends Node3D
const Rules = preload("res://rules.gd")
const Effects = preload("res://effects.gd")
const N = 8 # rings of vertices in each hex
const WATER = -0.07 # water level below the hex top
const BED = -0.52 # lake depth
const LANE = 0.17 # half the width of a road
const STEP = 0.5 # height of one level
var g
var T: Dictionary
var rng := RandomNumberGenerator.new()
var grain: ImageTexture # noise shared by every shader
var bump := FastNoiseLite.new()
var spots: PackedVector2Array # the vertices of one hex
var faces: PackedInt32Array
var hexes := {} # hex -> what shapes it: drops, shores, streams
var flow := {} # river hex -> how far the water still has to run
var mouths := {} # river hex -> hexside where the river leaves the map
var base := 0.0
var smooth := 0
var crops := {} # hex -> [[multimesh, index]] of what grows there
var burnt := {} # hex -> [state, node]
var towns := {} # hex -> [state it was built for, node]
var deck := SurfaceTool.new() # railings and piers of bridges
var decked := false

static func place(c: Vector2i, elev: float) -> Vector3:
	return Vector3(c.x * 1.5, elev * STEP, (c.y + (0.5 if c.x % 2 == 0 else 0.0)) * sqrt(3.0))

static func corner(i: int) -> Vector2: # hexside d runs from corner(d) to corner(d + 1)
	return Vector2.from_angle(deg_to_rad(-120 + 60 * i))

static func tint(name: String) -> Color: # vertex colours are not converted: the Compatibility renderer takes them as they are
	return Color(name)

func inside(c: Vector2i) -> bool:
	return c.x >= 1 and c.y >= 1 and c.x <= g.width and c.y <= g.height

func build(rules, theme: Dictionary) -> void:
	g = rules
	T = theme
	rng.seed = 5
	bump.frequency = 0.35
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	noise.fractal_octaves = 5
	var img := noise.get_seamless_image(256, 256)
	img.generate_mipmaps()
	grain = ImageTexture.create_from_image(img)
	make_grid()
	var low := INF
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1): low = minf(low, g.hex_at(Vector2i(x, y)).elev)
	base = low * STEP - 0.9
	run_rivers()
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1): hexes[Vector2i(x, y)] = shape(Vector2i(x, y))
	build_ground()
	build_water()
	build_falls()
	build_roads()
	build_plants()
	update_towns()
	build_weather()

func make_grid() -> void:
	spots.append(Vector2.ZERO)
	for r in range(1, N + 1):
		for s in 6:
			for i in r: spots.append(corner(s).lerp(corner(s + 1), i / float(r)) * r / N)
	var at := func(r: int, i: int) -> int: return 0 if r == 0 else 1 + 3 * r * (r - 1) + posmod(i, 6 * r)
	for r in range(1, N + 1):
		for s in 6:
			for i in r:
				var a: int = at.call(r, s * r + i)
				var b: int = at.call(r, s * r + i + 1)
				var p: int = at.call(r - 1, s * (r - 1) + i)
				faces.append_array([p, a, b])
				if i < r - 1: faces.append_array([p, b, at.call(r - 1, s * (r - 1) + i + 1)])

# Which way the water runs: every stretch of river drains to a lake, or else to the lowest place it leaves the map.
func run_rivers() -> void:
	var rivers: Array = []
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			if not g.hex_at(Vector2i(x, y)).edges.is_empty(): rivers.append(Vector2i(x, y))
	while true:
		var start := Vector2i.ZERO
		var best := INF
		for c in rivers:
			if flow.has(c): continue
			var h: Dictionary = g.hex_at(c)
			var worth: float = h.elev * 100 - c.y * 0.1
			if h.edges.any(func(d): return not inside(Rules.neighbor(c, d))): worth -= 30
			if range(6).any(func(d): return g.hex_at(Rules.neighbor(c, d)).terrain == "Lake" and g.hex_at(Rules.neighbor(c, d)).elev <= h.elev): worth -= 60
			if worth < best:
				best = worth
				start = c
		if start == Vector2i.ZERO: break
		for d in g.hex_at(start).edges:
			if not inside(Rules.neighbor(start, d)): mouths[start] = d
		flow[start] = 0
		var queue := [start]
		while not queue.is_empty():
			var c: Vector2i = queue.pop_front()
			for d in g.hex_at(c).edges:
				var to := Rules.neighbor(c, d)
				if not inside(to) or g.hex_at(to).edges.is_empty() or flow.has(to): continue
				flow[to] = flow[c] + 1
				queue.append(to)

func shape(c: Vector2i) -> Dictionary:
	var h: Dictionary = g.hex_at(c)
	var lake: bool = h.terrain == "Lake"
	var out := {"at": place(c, h.elev), "lake": lake, "drops": [], "shores": [], "beach": [], "streams": [], "churn": [], "tracks": [], "climbs": [], "town": h.terrain == "Buildings", "plain": false}
	for d in 6:
		var to := Rules.neighbor(c, d)
		var there: Dictionary = g.hex_at(to)
		var side := [corner(d), corner(d + 1)]
		if not inside(to) or there.elev < h.elev: out.drops.append(side)
		if lake and (not inside(to) or there.terrain != "Lake" or there.elev != h.elev): out.shores.append(side)
		if not lake and inside(to) and there.terrain == "Lake" and there.elev == h.elev: out.beach.append(side)
	# River courses bend smoothly from hexside to hexside, in the direction of flow.
	var ins: Array = []
	var outs: Array = []
	for d in h.edges:
		var to := Rules.neighbor(c, d)
		var middle := (corner(d) + corner(d + 1)) / 2
		var leaves: bool = mouths.get(c, -1) == d if not inside(to) else (g.hex_at(to).terrain == "Lake" or flow.get(to, 9999) < flow.get(c, 0))
		if leaves: outs.append(middle)
		else: ins.append(middle)
		if inside(to) and there_is_fall(to, c): out.churn.append(middle)
	if ins.is_empty() and outs.size() > 1: ins.append(outs.pop_back())
	if outs.is_empty() and ins.size() > 1: outs.append(ins.pop_back())
	if ins.is_empty(): ins.append(Vector2.ZERO)
	if outs.is_empty(): outs.append(Vector2.ZERO)
	if not h.edges.is_empty():
		for a in ins:
			for b in outs:
				var line := PackedVector2Array()
				for i in 9:
					var t := i / 8.0
					line.append(a * (1 - t) * (1 - t) + b * t * t)
				out.streams.append(line)
	# Roads: a bend through the hex, or spokes from a junction.
	var ends: Array = h.roads.map(func(d): return (corner(d) + corner(d + 1)) / 2)
	for d in h.roads:
		var to := Rules.neighbor(c, d)
		if inside(to) and g.hex_at(to).elev > h.elev: out.climbs.append([(corner(d) + corner(d + 1)) / 2, (g.hex_at(to).elev - h.elev) * STEP])
	if ends.size() == 2:
		var bend := PackedVector2Array()
		for i in 13:
			var t := i / 12.0
			bend.append(ends[0] * (1 - t) * (1 - t) + ends[1] * t * t)
		out.tracks.append(bend)
	else:
		for e in ends:
			var spoke := PackedVector2Array()
			for i in 8: spoke.append(e * (1 - i / 7.0))
			out.tracks.append(spoke)
	out.plain = not out.town and out.tracks.is_empty() and out.drops.is_empty() and out.shores.is_empty() and out.beach.is_empty() and out.streams.is_empty() and not lake
	return out

func there_is_fall(from: Vector2i, to: Vector2i) -> bool:
	return g.hex_at(from).elev > g.hex_at(to).elev

static func off(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

func nearest(p: Vector2, sides: Array) -> float:
	var best := 9.0
	for s in sides: best = minf(best, off(p, s[0], s[1]))
	return best

# Distance to the river's course and the current there.
func stream(p: Vector2, h: Dictionary) -> Array:
	var best := 9.0
	var way := Vector2.ZERO
	for line: PackedVector2Array in h.streams:
		for i in line.size() - 1:
			var d := off(p, line[i], line[i + 1])
			if d < best:
				best = d
				way = (line[i + 1] - line[i]).normalized()
	return [best, way]

func track(p: Vector2, h: Dictionary) -> float: # distance to the nearest road
	var best := 9.0
	for line: PackedVector2Array in h.tracks:
		for i in line.size() - 1: best = minf(best, off(p, line[i], line[i + 1]))
	return best

# Height of the ground above or below the hex's level.
func height(p: Vector2, h: Dictionary) -> float:
	var y: float = bump.get_noise_2d(h.at.x + p.x, h.at.z + p.y) * 0.035
	if h.plain: return y
	if h.town: y *= 0.2
	if not h.tracks.is_empty(): y = lerpf(-0.012, y, smoothstep(LANE, LANE + 0.2, track(p, h)))
	if h.lake: y += BED * smoothstep(0.0, 0.5, nearest(p, h.shores))
	if not h.streams.is_empty(): y = minf(y, y - 0.21 * (1 - smoothstep(0.1, 0.36, stream(p, h)[0])))
	if not h.drops.is_empty() and not h.lake: y -= 0.07 * (1 - smoothstep(0.0, 0.16, nearest(p, h.drops)))
	return y

func hex_color(c: Vector2i) -> Color:
	var h: Dictionary = g.hex_at(c)
	if h.terrain == "Rubble": return tint(T.rubble)
	if h.terrain == "Buildings": return tint(T.paved)
	var color := tint(T.low).lerp(tint(T.high), clampf(h.elev / 6.0, 0, 1))
	return color.lerp(tint(T.woods), 0.75) if h.terrain.ends_with("Woods") else color

func surface(v: PackedVector3Array, n: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array, idx: PackedInt32Array, m: Material, shadow := true) -> void:
	if idx.is_empty(): return
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_COLOR] = col
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = m
	if not shadow: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func shader(file: String, colors: Array, values := []) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % file)
	if file != "plants": m.set_shader_parameter("noise", grain)
	for k in colors: m.set_shader_parameter("patch_color" if k == "patch" else k, Color(T[k]))
	for k in values: m.set_shader_parameter(k, T[k])
	return m

func build_ground() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var paint := {}
	for c in hexes: paint[c] = hex_color(c)
	for c in hexes:
		var h: Dictionary = hexes[c]
		var own: Color = paint[c]
		var rim: Array = [] # colour where this hex meets its neighbours: along each side, and at each corner
		var round_it := range(6).map(func(d): return paint.get(Rules.neighbor(c, d), own))
		for d in 6:
			var there: Color = round_it[d]
			var before: Color = round_it[posmod(d - 1, 6)]
			rim.append([(own + there) / 2, (own + there + before) / 3])
		var first := v.size()
		var ys := PackedFloat32Array()
		for k in spots.size():
			var p := spots[k]
			var y := height(p, h)
			ys.append(y)
			v.append(h.at + Vector3(p.x, y, p.y))
			var color := own
			var bank := 1.0 if h.lake else 0.0
			var ring := maxf(absf(p.y), absf(p.x) * 0.866 + absf(p.y) * 0.5) / 0.866
			if ring > 0.5:
				var turn := fposmod(rad_to_deg(p.angle()) + 120, 360) / 60
				var d := int(turn) % 6
				var along := turn - int(turn)
				var edge: Color = rim[d][0].lerp(rim[d][1] if along < 0.5 else rim[(d + 1) % 6][1], absf(along - 0.5) * 2)
				color = own.lerp(edge, smoothstep(0.5, 1.0, ring))
			if not h.plain:
				if not h.streams.is_empty(): bank = maxf(bank, 1 - smoothstep(0.26, 0.48, stream(p, h)[0]))
				if not h.beach.is_empty(): bank = maxf(bank, 1 - smoothstep(0.02, 0.3, nearest(p, h.beach)))
			color.a = bank
			col.append(color)
			uv.append(p)
			uv2.append(Vector2(0, clampf((WATER - y) / 0.45, 0, 1) if h.lake or not h.streams.is_empty() else 0.0))
			n.append(Vector3.ZERO)
		for f in range(0, faces.size(), 3):
			var a := first + faces[f]
			var b := first + faces[f + 1]
			var d := first + faces[f + 2]
			idx.append_array([a, b, d])
			var up := (v[d] - v[a]).cross(v[b] - v[a])
			n[a] += up
			n[b] += up
			n[d] += up
		for k in range(first, v.size()): n[k] = n[k].normalized()
		for d in 6: cliff(c, d, h, own, v, n, col, uv, uv2, idx)
	surface(v, n, col, uv, uv2, idx, shader("ground", ["patch", "bank", "rock", "rock_dark", "grid"], ["grid_strength", "ripple", "sparkle", "snow"]))

# Rock face down to a lower neighbour, or down the outside of the board.
func cliff(c: Vector2i, d: int, h: Dictionary, own: Color, v, n, col, uv, uv2, idx) -> void:
	var to := Rules.neighbor(c, d)
	var there: Dictionary = g.hex_at(to)
	if inside(to) and there.elev >= g.hex_at(c).elev: return
	var foot: float = base if not inside(to) else there.elev * STEP - (0.35 if d in g.hex_at(c).edges else 0.1)
	if inside(to) and there.terrain == "Lake": foot += BED * 0.3
	var out := (corner(d) + corner(d + 1)).normalized()
	var rows := maxi(2, ceili((h.at.y - foot) / 0.17))
	var first: int = v.size()
	for i in N + 1:
		var p := corner(d).lerp(corner(d + 1), i / float(N))
		var top: float = h.at.y + height(p, h)
		for r in rows + 1:
			var t := r / float(rows)
			var y := lerpf(top, foot, t)
			var swell := sin(PI * i / N) ** 0.5 * minf(1, r) * (0.05 + 0.09 * bump.get_noise_3d((h.at.x + p.x) * 3, y * 5, (h.at.z + p.y) * 3) + 0.05 * t)
			var q := p + out * swell
			v.append(Vector3(h.at.x + q.x, y, h.at.z + q.y))
			n.append(Vector3.ZERO)
			col.append(Color(own, 0))
			uv.append(Vector2.ZERO)
			uv2.append(Vector2(1, 0))
	for i in N:
		for r in rows:
			var a := first + i * (rows + 1) + r
			var b := a + rows + 1
			for f in [[a, a + 1, b], [b, a + 1, b + 1]]:
				idx.append_array(f)
				var face: Vector3 = (v[f[2]] - v[f[0]]).cross(v[f[1]] - v[f[0]])
				for k in f: n[k] += face
	for k in range(first, v.size()): n[k] = n[k].normalized()

# Road surface height at a point: level, but ramping up to a higher neighbour.
func grade(p: Vector2, h: Dictionary) -> float:
	var y := 0.0
	for up in h.climbs: y = maxf(y, up[1] * clampf(1 - p.distance_to(up[0]) / 0.55, 0, 1))
	return y

func build_roads() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var bank := [PackedVector3Array(), PackedVector3Array(), PackedColorArray(), PackedVector2Array(), PackedVector2Array(), PackedInt32Array()]
	deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in hexes:
		var h: Dictionary = hexes[c]
		if h.tracks.is_empty(): continue
		var layer := 0
		for line: PackedVector2Array in h.tracks:
			layer += 1
			var first := v.size()
			var run := 0.0
			for i in line.size():
				var p := line[i]
				var way := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
				if i == 0: way = -line[0].normalized() # square to the hexside
				if i == line.size() - 1 and h.tracks.size() == 1 and line[-1].length() > 0.1: way = line[-1].normalized()
				var across := Vector2(-way.y, way.x)
				if i > 0: run += p.distance_to(line[i - 1])
				var y := grade(p, h) + 0.012 + layer * 0.0015
				for s in [-1, 1]:
					var q: Vector2 = p + across * LANE * s
					v.append(h.at + Vector3(q.x, y, q.y))
					n.append(Vector3.UP)
					col.append(Color(1.0 if h.tracks.size() == 1 and not h.town else 0.0, 0, 0))
					uv.append(Vector2(s, run))
				if i == 0: continue
				var a := first + i * 2 - 2
				idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
				var below := height(p, h)
				for s in [0, 1]: # embankment under a ramp, or railings on a bridge
					var x: Vector3 = v[a + s]
					var z: Vector3 = v[a + 2 + s]
					var out := Vector3(across.x, 0, across.y) * (1 if s else -1)
					if below < -0.06: bridge(x, z, i, h)
					elif x.y - h.at.y > 0.03 or z.y - h.at.y > 0.03:
						var k: int = bank[0].size()
						for q in [x, z]:
							var drop: float = q.y - h.at.y + 0.04
							bank[0].append_array([q + Vector3(0, 0.002, 0), q + out * drop * 0.3 - Vector3(0, drop, 0)])
						for q in 4:
							bank[1].append((out + Vector3(0, 0.3, 0)).normalized())
							bank[2].append(Color(tint(T.low), 0))
							bank[3].append(Vector2.ZERO)
							bank[4].append(Vector2(1, 0))
						bank[5].append_array([k, k + 2, k + 1, k + 1, k + 2, k + 3] if s == 0 else [k, k + 1, k + 2, k + 1, k + 3, k + 2])
		if h.tracks.size() != 1 or h.tracks[0][-1].length() < 0.1: # round off a junction or a dead end
			var k := v.size()
			for i in 13:
				var p := Vector2.ZERO if i == 0 else Vector2.from_angle(TAU * i / 12.0) * LANE
				v.append(h.at + Vector3(p.x, grade(p, h) + 0.012 + (layer + 1) * 0.0015, p.y))
				n.append(Vector3.UP)
				col.append(Color.BLACK)
				uv.append(Vector2(0 if i == 0 else 0.6, p.y))
				if i > 0: idx.append_array([k, k + i, k + 1 + i % 12])
	surface(v, n, col, uv, uv, idx, shader("road", ["road", "line", "drift"], ["drifted"]))
	surface(bank[0], bank[1], bank[2], bank[3], bank[4], bank[5], shader("ground", ["patch", "bank", "rock", "rock_dark", "grid"], ["grid_strength", "ripple", "sparkle", "snow"]))
	if decked:
		deck.generate_normals()
		var node := MeshInstance3D.new()
		node.mesh = deck.commit()
		node.material_override = shader("plants", [])
		node.material_override.set_shader_parameter("sway", 0.0)
		node.material_override.set_shader_parameter("snow", T.snow * 0.4)
		add_child(node)

func bridge(a: Vector3, b: Vector3, i: int, h: Dictionary) -> void:
	decked = true
	var stone := tint(T.paved).darkened(0.1)
	slab(deck, (a + b) / 2 - Vector3(0, 0.045, 0), Vector3(0.03, 0.09, a.distance_to(b) + 0.02), b - a, stone.darkened(0.25))
	slab(deck, (a + b) / 2 + Vector3(0, 0.085, 0), Vector3(0.018, 0.018, a.distance_to(b) + 0.01), b - a, stone)
	slab(deck, b + Vector3(0, 0.04, 0), Vector3(0.022, 0.09, 0.022), b - a, stone)
	if i % 3 == 0: slab(deck, b + Vector3(0, -0.3, 0), Vector3(0.06, 0.55, 0.06), b - a, stone.darkened(0.3))

# A box turned to face along "way".
func slab(st: SurfaceTool, at: Vector3, size: Vector3, way: Vector3, color: Color) -> void:
	smooth += 1
	var turn := Basis(Vector3.UP, atan2(way.x, way.z))
	var b := BoxMesh.new()
	b.size = size
	var a := b.get_mesh_arrays()
	var face := 0
	for i in a[Mesh.ARRAY_INDEX]:
		if face % 6 == 0: smooth += 1
		face += 1
		st.set_smooth_group(smooth)
		st.set_color(color)
		st.add_vertex(at + turn * a[Mesh.ARRAY_VERTEX][i])

# ---- Buildings: six blocks around each town hex, rebuilt when it is damaged.

func update_towns() -> void:
	for c in towns.keys() + g.buildings.keys():
		var house = g.buildings.get(c)
		var state: Array = [0, 0] if house == null else [house.standing, house.lost.size()]
		if towns.has(c) and towns[c][0] == state: continue
		if house == null and g.scarred.get(c, "") == "glass": # melted, not fallen
			towns[c][1].queue_free()
			towns.erase(c)
			continue
		var node: Node3D = fallen(c) if house == null else town(c, house)
		if house == null: burnt[c] = ["", node] # HELL rounds clear this away too
		add_child(node)
		if towns.has(c):
			var lost_floors: int = towns[c][0][0] - state[0]
			towns[c][1].queue_free()
			if lost_floors > 0:
				for i in 5:
					var p := corner(i) * 0.6
					Effects.dust_burst(self, hexes[c].at + Vector3(p.x, 0.3 + state[0] * STEP, p.y), 1.5, Color("9a9288"))
		towns[c] = [state, node]
		if house == null: # stop looking at it
			towns.erase(c)

# Artillery flattens woods and melts the ground.
func update_scars() -> void:
	for c in g.scarred:
		var state: String = g.scarred[c]
		if burnt.has(c) and burnt[c][0] == state: continue
		for crop in crops.get(c, []): crop[0].set_instance_transform(crop[1], Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -50, 0)))
		crops.erase(c)
		if burnt.has(c): burnt[c][1].queue_free()
		var node: Node3D = fallen(c, true) if state == "rubble" else Node3D.new()
		node.position = hexes[c].at
		var disc := MeshInstance3D.new()
		var plate := CylinderMesh.new()
		plate.top_radius = 0.92
		plate.bottom_radius = 0.92
		plate.height = 0.02
		plate.radial_segments = 6
		disc.mesh = plate
		disc.rotation.y = PI / 6
		disc.position.y = 0.012
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.09, 0.08, 0.07, 0.55) if state == "rubble" else Color(0.05, 0.07, 0.07, 0.86)
		m.roughness = 0.9 if state == "rubble" else 0.12
		m.metallic = 0.0 if state == "rubble" else 0.35
		disc.material_override = m
		node.add_child(disc)
		add_child(node)
		burnt[c] = [state, node]

# From the middle of a hex to the middle of a hexside.
func way(c: Vector2i, d: int) -> Vector2:
	var to := place(g.neighbor(c, d), 0) - place(c, 0)
	return Vector2(to.x, to.z) / 2

static func off_way(p: Vector2, l: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2.ZERO, l))

# Paths engineers have cut through woods: the trees in the way are gone, leaving stumps and bare earth.
var cuts := {} # hex -> [sides it was drawn for, node, plants taken away: [multimesh, index, where it stood]]
func update_trails() -> void:
	for c in cuts.keys():
		if str(g.trails.get(c, [])) == cuts[c][0]: continue
		if not burnt.has(c): for crop in cuts[c][2]: crop[0].set_instance_transform(crop[1], crop[2]) # undone
		cuts[c][1].queue_free()
		cuts.erase(c)
	for c in g.trails:
		if cuts.has(c): continue
		var lines: Array = []
		for pair in g.trails[c]:
			for d in pair: lines.append(way(c, d))
		var node := Node3D.new()
		node.position = hexes[c].at
		var earth := StandardMaterial3D.new()
		earth.albedo_color = Color(T.pit_rim)
		earth.roughness = 1.0
		var wood := StandardMaterial3D.new()
		wood.albedo_color = Color("c9a06a")
		var put := func(mesh: Mesh, at: Vector3, m: Material) -> MeshInstance3D:
			var piece := MeshInstance3D.new()
			piece.mesh = mesh
			piece.position = at
			piece.material_override = m
			node.add_child(piece)
			return piece
		var middle := CylinderMesh.new()
		middle.top_radius = 0.21
		middle.bottom_radius = 0.21
		middle.height = 0.02
		put.call(middle, Vector3(0, 0.012, 0), earth)
		for l: Vector2 in lines:
			var strip := BoxMesh.new()
			strip.size = Vector3(0.42, 0.02, l.length())
			put.call(strip, Vector3(l.x / 2, 0.01, l.y / 2), earth).rotation.y = atan2(l.x, l.y)
		var gone: Array = []
		for crop in crops.get(c, []):
			var stood: Transform3D = crop[0].get_instance_transform(crop[1])
			var p := Vector2(stood.origin.x - node.position.x, stood.origin.z - node.position.z)
			if not lines.any(func(l): return off_way(p, l) < 0.33): continue
			gone.append([crop[0], crop[1], stood])
			crop[0].set_instance_transform(crop[1], Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -50, 0)))
			if stood.basis.get_scale().x < 0.75 or gone.size() > 12: continue
			var stump := CylinderMesh.new()
			stump.top_radius = 0.035
			stump.bottom_radius = 0.045
			stump.height = 0.07
			stump.radial_segments = 7
			put.call(stump, Vector3(p.x, 0.035, p.y), wood)
		add_child(node)
		cuts[c] = [str(g.trails[c]), node, gone]

func town(c: Vector2i, house) -> Node3D:
	if house.fort_type > 0: return Node3D.new() # board3d.gd builds installations
	var luck := RandomNumberGenerator.new()
	luck.seed = c.x * 1000 + c.y
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hurt := clampf(house.lost.size() / float(house.armor * house.floors), 0, 1)
	if house.damaged(): hurt = 0.15 + 0.5 * hurt
	var full: float = house.standing * STEP
	var broken: bool = house.standing < house.floors
	for i in 6:
		var p := corner(i) * luck.randf_range(0.69, 0.73)
		var foot := Vector3(p.x, -0.03, p.y)
		var turn := Basis(Vector3.UP, -p.angle())
		var wide := luck.randf_range(0.21, 0.27)
		var deep := luck.randf_range(0.24, 0.32)
		var share := luck.randf_range(0.55, 1.0)
		var tall: float = full * (1.0 if i % 3 == 0 or broken else share)
		var wall := tint(T.walls[luck.randi() % T.walls.size()]) * luck.randf_range(0.92, 1.06)
		if house.floors == 1:
			block(st, foot, Vector3(wide, tall * 0.58, deep), turn, wall, hurt)
			gable(st, foot + Vector3(0, tall * 0.58, 0), Vector3(wide * 1.12, tall * 0.3, deep * 1.1), turn, tint(T.gable), hurt)
			continue
		if tall > 1.6 and not broken: # towers step in towards the top
			block(st, foot, Vector3(wide, tall * 0.72, deep), turn, wall, hurt)
			block(st, foot + Vector3(0, tall * 0.72, 0), Vector3(wide * 0.74, tall * 0.28, deep * 0.74), turn, wall, hurt)
			if i % 2 == 0: slab_at(st, foot + Vector3(0, tall + 0.12, 0), Vector3(0.012, 0.26, 0.012), turn, tint(T.roof))
		else: block(st, foot, Vector3(wide, tall, deep), turn, wall, hurt)
		if broken: # jagged top
			for k in 4: slab_at(st, foot + turn * Vector3(luck.randf_range(-0.4, 0.4) * wide, tall + luck.randf_range(0, 0.07), luck.randf_range(-0.4, 0.4) * deep), Vector3(0.07, luck.randf_range(0.06, 0.2), 0.05), turn.rotated(Vector3.FORWARD, luck.randf_range(-0.5, 0.5)), wall.darkened(0.45), hurt)
		else:
			slab_at(st, foot + turn * Vector3(0.03, tall + 0.022, -0.04), Vector3(0.07, 0.045, 0.09), turn, tint(T.roof).lightened(0.15))
	st.generate_normals()
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.material_override = town_mat()
	node.position = hexes[c].at
	return node

var fronts: ShaderMaterial
func town_mat() -> ShaderMaterial:
	if fronts == null: fronts = shader("building", [], ["snow"])
	return fronts

func quad(st: SurfaceTool, p: Array, across: float, up: float, windows: bool, color: Color, hurt: float) -> void:
	smooth += 1
	st.set_smooth_group(smooth)
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_color(color)
		st.set_uv([Vector2(0, 0), Vector2(0, up), Vector2(across, up), Vector2(across, 0)][k])
		st.set_uv2(Vector2(1 if windows else 0, hurt))
		st.add_vertex(p[k])

# Four walls and a flat roof standing on "foot".
func block(st: SurfaceTool, foot: Vector3, size: Vector3, turn: Basis, color: Color, hurt: float, windows := true) -> void:
	var x := size.x / 2
	var z := size.z / 2
	var ring := [Vector3(-x, 0, -z), Vector3(x, 0, -z), Vector3(x, 0, z), Vector3(-x, 0, z)].map(func(q): return foot + turn * q)
	var up := Vector3(0, size.y, 0)
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		quad(st, [b, b + up, a + up, a], maxf(1, roundf(a.distance_to(b) / 0.062)), maxf(1, roundf(size.y / 0.083)), windows, color, hurt)
	quad(st, [ring[0] + up, ring[3] + up, ring[2] + up, ring[1] + up] if false else [ring[0] + up, ring[1] + up, ring[2] + up, ring[3] + up], 1, 1, false, tint(T.roof) if windows else color, hurt)

func slab_at(st: SurfaceTool, at: Vector3, size: Vector3, turn: Basis, color: Color, hurt := 0.0) -> void:
	block(st, at - Vector3(0, size.y / 2, 0), size, turn, color, hurt, false)

func gable(st: SurfaceTool, foot: Vector3, size: Vector3, turn: Basis, color: Color, hurt: float) -> void:
	var x := size.x / 2
	var z := size.z / 2
	var p := [Vector3(-x, 0, -z), Vector3(x, 0, -z), Vector3(x, 0, z), Vector3(-x, 0, z), Vector3(0, size.y, -z), Vector3(0, size.y, z)].map(func(q): return foot + turn * q)
	quad(st, [p[3], p[5], p[4], p[0]], 1, 1, false, color, hurt)
	quad(st, [p[1], p[4], p[5], p[2]], 1, 1, false, color, hurt)
	quad(st, [p[0], p[4], p[4], p[1]], 1, 1, false, color.lightened(0.25), hurt)
	quad(st, [p[2], p[5], p[5], p[3]], 1, 1, false, color.lightened(0.25), hurt)

# What is left when a building comes down in play.
func fallen(c: Vector2i, woods := false) -> Node3D:
	var node := Node3D.new()
	node.position = hexes[c].at
	var m := shader("plants", [])
	m.set_shader_parameter("sway", 0.0)
	var luck := RandomNumberGenerator.new()
	for kind in ([["slab", 12, 1.5], ["stone", 16, 1.3]] if not woods else [["bare", 7, 0.7], ["stone", 9, 0.8]]):
		var mesh := plant(kind[0])
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.mesh = mesh
		many.instance_count = kind[1]
		for i in kind[1]:
			var p := Vector2.from_angle(luck.randf() * TAU) * sqrt(luck.randf()) * 0.8
			many.set_instance_transform(i, Transform3D(Basis(Vector3.UP, luck.randf() * TAU).scaled(Vector3.ONE * kind[2] * luck.randf_range(0.7, 1.3)), Vector3(p.x, 0, p.y)))
			many.set_instance_color(i, tint("2c2622") if woods else tint(T.walls[luck.randi() % T.walls.size()]).darkened(0.2))
			if woods and kind[0] == "bare": # charred trunks lying about
				var q := Vector2.from_angle(luck.randf() * TAU) * luck.randf_range(0.1, 0.6)
				many.set_instance_transform(i, Transform3D(Basis(Vector3.UP, luck.randf() * TAU) * Basis(Vector3.RIGHT, luck.randf_range(1.2, 1.5)), Vector3(q.x, 0.05, q.y)))
		var child := MultiMeshInstance3D.new()
		child.multimesh = many
		child.material_override = m
		node.add_child(child)
	return node

func build_water() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for c in hexes:
		var h: Dictionary = hexes[c]
		if not h.lake and h.streams.is_empty(): continue
		var first := v.size()
		var deep := PackedFloat32Array()
		for p in spots:
			var under := WATER - height(p, h)
			deep.append(under)
			v.append(h.at + Vector3(p.x, WATER, p.y))
			n.append(Vector3.UP)
			var froth := 0.0
			for m in h.churn: froth = maxf(froth, 1 - smoothstep(0.12, 0.5, p.distance_to(m)))
			col.append(Color(clampf(under / (0.42 if h.lake else 0.24), 0, 1), froth, 0))
			uv.append(p)
			var run := stream(p, h)
			uv2.append(run[1] * (1 - smoothstep(0.3, 0.8, run[0])))
		for f in range(0, faces.size(), 3):
			if maxf(deep[faces[f]], maxf(deep[faces[f + 1]], deep[faces[f + 2]])) > -0.02: idx.append_array([first + faces[f], first + faces[f + 1], first + faces[f + 2]])
	surface(v, n, col, uv, uv2, idx, shader("water", ["shallow", "deep", "foam", "sky", "grid"], ["grid_strength", "ice"]), false)

# Water pours over the edge wherever a river drops a level or runs off the board.
func build_falls() -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for c in hexes:
		var h: Dictionary = hexes[c]
		for d in g.hex_at(c).edges:
			var to := Rules.neighbor(c, d)
			var over: bool = not inside(to)
			if over and mouths.get(c, -1) != d or (not over and not there_is_fall(c, to)): continue
			var middle := (corner(d) + corner(d + 1)) / 2
			var out := middle.normalized()
			var across := Vector2(-out.y, out.x)
			var top: float = h.at.y + WATER + 0.012
			var foot: float = base - 0.5 if over else g.hex_at(to).elev * STEP + WATER
			var rows := maxi(5, ceili((top - foot) / 0.12))
			var first := v.size()
			for r in rows + 1:
				var t := r / float(rows)
				var lean := -0.1 if r == 0 else 0.1 + 0.16 * sqrt(t)
				var y := top if r == 0 else lerpf(top - 0.01, foot, pow(t, 1.25))
				for i in 7:
					var p := middle + out * (lean + 0.03 * sin(i * 2.1 + r)) + across * (i / 6.0 - 0.5) * (0.58 + 0.12 * t)
					v.append(Vector3(h.at.x + p.x, y, h.at.z + p.y))
					n.append(Vector3(out.x, 0.5, out.y).normalized())
					col.append(Color(1, 1, 1, 1 - smoothstep(0.35, 1.0, t) if over else 1.0))
					uv.append(Vector2(i / 6.0, top - y + (0.0 if r == 0 else 0.15)))
			for r in rows:
				for i in 6:
					var a := first + r * 7 + i
					idx.append_array([a, a + 1, a + 7, a + 1, a + 8, a + 7])
			if over: continue
			var mist := Effects.puffs(14, 1.5, 0.12, 0.42, [Color(1, 1, 1, 0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)], 0.35)
			mist.spread = 60
			mist.color = Color(T.foam)
			mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			mist.emission_sphere_radius = 0.2
			add_child(mist)
			mist.position = Vector3(h.at.x + middle.x + out.x * 0.3, foot + 0.05, h.at.z + middle.y + out.y * 0.3)
			mist.preprocess = 1.5
			mist.emitting = true
	surface(v, n, col, uv, uv, idx, shader("falls", ["shallow", "foam"]), false)

# ---- Plants and stones. Each kind is one small mesh drawn many times.

# Rings of vertices from bottom to top: [height, radius, colour]. "wobble" makes it uneven.
func lathe(st: SurfaceTool, rings: Array, sides: int, at := Vector3.ZERO, lean := Vector3.ZERO, wobble := 0.0) -> void:
	smooth += 1
	st.set_smooth_group(smooth) # each piece is rounded on its own
	var points: Array = []
	for r in rings:
		var row: Array = []
		for s in sides:
			var a := TAU * s / sides
			var k := 1.0 + wobble * sin(s * 2.4 + r[0] * 31.0)
			row.append(at + lean * r[0] + Vector3(cos(a) * r[1] * k, r[0], sin(a) * r[1] * k))
		points.append(row)
	for i in rings.size() - 1:
		for s in sides:
			var q := (s + 1) % sides
			for p in [[i, s], [i, q], [i + 1, s], [i, q], [i + 1, q], [i + 1, s]]:
				st.set_color(tint(rings[p[0]][2]))
				st.add_vertex(points[p[0]][p[1]])

func blob(st: SurfaceTool, at: Vector3, size: Vector3, low: String, high: String, sides := 7) -> void:
	var rings: Array = []
	for i in 5:
		var a := -PI / 2 + PI * i / 4.0
		rings.append([sin(a) * size.y, maxf(0.001, cos(a) * size.x), Color(low).lerp(Color(high), i / 4.0).to_html(false)])
	lathe(st, rings, sides, at, Vector3.ZERO, 0.14)

func plant(kind: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"pine":
			lathe(st, [[0, 0.035, "4b3826"], [0.16, 0.026, "4b3826"]], 5)
			for t in [[0.1, 0.23, 0.27], [0.24, 0.18, 0.25], [0.38, 0.125, 0.26]]:
				lathe(st, [[t[0] + 0.03, 0.02, "274a29"], [t[0], t[1], "33592b"]], 8, Vector3.ZERO, Vector3.ZERO, 0.12)
				lathe(st, [[t[0], t[1], "44703a"], [t[0] + t[2] * 0.5, t[1] * 0.42, "56853f"], [t[0] + t[2], 0.002, "6a9f55"]], 8, Vector3.ZERO, Vector3.ZERO, 0.12)
		"broadleaf":
			lathe(st, [[0, 0.035, "5a4632"], [0.24, 0.022, "5a4632"]], 5)
			blob(st, Vector3(0, 0.36, 0), Vector3(0.19, 0.16, 0), "33591f", "7ea544")
			blob(st, Vector3(0.1, 0.29, 0.06), Vector3(0.12, 0.1, 0), "2f531e", "6f983d", 6)
			blob(st, Vector3(-0.09, 0.3, -0.07), Vector3(0.13, 0.11, 0), "2f531e", "759d40", 6)
		"bare":
			lathe(st, [[0, 0.03, "6a5d53"], [0.3, 0.018, "8b7f75"], [0.55, 0.003, "9a8f86"]], 5)
			for k in 7:
				var a := k * 2.4
				lathe(st, [[0, 0.011, "8b7f75"], [0.15, 0.002, "a59b92"]], 3, Vector3(0, 0.17 + k * 0.045, 0), Vector3(cos(a), 0, sin(a)) * 1.1)
		"cactus":
			var ribs := [[0, 0.055, "4d6b35"], [0.1, 0.066, "5b7d3e"], [0.38, 0.062, "6b8f48"], [0.45, 0.045, "7ba052"], [0.48, 0.002, "8fb061"]]
			lathe(st, ribs, 9, Vector3.ZERO, Vector3.ZERO, 0.1)
			for a in [[1, 0.17, 0.2], [-1, 0.25, 0.14]]: # arms
				lathe(st, [[0, 0.03, "557639"], [0.03, 0.036, "5f8341"], [0.055, 0.032, "5f8341"]], 6, Vector3(a[0] * 0.05, a[1], 0), Vector3(a[0] * 1.6, 0, 0))
				lathe(st, [[0, 0.034, "557639"], [a[2] * 0.85, 0.034, "6b8f48"], [a[2], 0.002, "8fb061"]], 6, Vector3(a[0] * 0.13, a[1] + 0.02, 0))
		"acacia":
			lathe(st, [[0, 0.03, "6b4c33"], [0.3, 0.018, "7d5a3d"]], 5, Vector3.ZERO, Vector3(0.15, 0, 0.1))
			blob(st, Vector3(0.05, 0.37, 0.03), Vector3(0.27, 0.06, 0), "55642a", "93994d", 9)
			blob(st, Vector3(-0.05, 0.31, -0.04), Vector3(0.17, 0.045, 0), "4f5e28", "858c45", 7)
		"shrub":
			blob(st, Vector3(0, 0.05, 0), Vector3(0.1, 0.075, 0), "6d6632", "a39a58", 6)
			blob(st, Vector3(0.08, 0.035, 0.04), Vector3(0.065, 0.05, 0), "6d6632", "948b4c", 5)
		"stone": blob(st, Vector3(0, 0.02, 0), Vector3(0.07, 0.05, 0), "ffffff", "ffffff", 6)
		"slab":
			for q in [[Vector3(0, 0.09, 0), Vector3(0.2, 0.2, 0.05)], [Vector3(0.05, 0.02, 0.09), Vector3(0.14, 0.05, 0.12)], [Vector3(-0.06, 0.22, 0), Vector3(0.07, 0.09, 0.05)]]: # broken wall
				var b := BoxMesh.new()
				b.size = q[1]
				st.set_color(Color.WHITE)
				var a := b.get_mesh_arrays()
				for i in a[Mesh.ARRAY_INDEX]:
					st.set_color(Color.WHITE)
					st.add_vertex(q[0] + a[Mesh.ARRAY_VERTEX][i])
		"tuft", "reed":
			var tall := 0.085 if kind == "tuft" else 0.24
			for k in 6:
				var a := k * 1.13
				var foot := Vector3(cos(a * 2), 0, sin(a * 2)) * 0.025
				var side := Vector3(cos(a), 0, sin(a)) * (0.011 if kind == "tuft" else 0.009)
				for q in [[foot - side, 0.55], [foot + Vector3(cos(a * 2) * 0.04, tall * (0.7 + 0.3 * sin(k * 5.0)), sin(a * 2) * 0.04), 1.25], [foot + side, 0.55]]:
					st.set_color(Color(q[1], q[1], q[1]))
					st.add_vertex(q[0])
	st.index()
	st.generate_normals()
	return st.commit()

func choose(mix: Dictionary) -> String:
	var roll := rng.randf()
	for kind in mix:
		roll -= mix[kind]
		if roll <= 0: return kind
	return mix.keys()[0]

# A free spot in the hex, clear of any water.
func somewhere(h: Dictionary, near := 0.0, far := 0.86) -> Vector2:
	for i in 12:
		var p := Vector2.from_angle(rng.randf() * TAU) * sqrt(lerpf(near * near, far * far, rng.randf()))
		if (h.streams.is_empty() or stream(p, h)[0] > 0.36) and (h.tracks.is_empty() or track(p, h) > LANE + 0.06): return p
	return Vector2.INF

func build_plants() -> void:
	var lots := {} # kind -> [[transform, colour, hex]]
	var here := [Vector2i.ZERO]
	var put := func(kind: String, h: Dictionary, p: Vector2, size: float, color: Color, squash := Vector3.ONE):
		if p == Vector2.INF: return
		if not lots.has(kind): lots[kind] = []
		lots[kind].append([Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size * squash), h.at + Vector3(p.x, height(p, h) - 0.01, p.y)), color, here[0]])
	var stone := tint(T.rock).lerp(tint(T.rock_dark), 0.3)
	for c in hexes:
		here[0] = c
		var h: Dictionary = hexes[c]
		var kind: String = g.hex_at(c).terrain
		var shade := func(spread: float) -> Color:
			var k := 1 + rng.randf_range(-spread, spread)
			return Color(k * rng.randf_range(0.93, 1.07), k, k * rng.randf_range(0.93, 1.07))
		if kind.ends_with("Woods"):
			var heavy := kind.begins_with("Heavy")
			for i in 17 if heavy else 6: put.call(choose(T.thicket if heavy else T.trees), h, somewhere(h, 0.2), rng.randf_range(0.8, 1.25), shade.call(0.18))
		if kind == "Rubble":
			for i in 7: put.call("slab", h, somewhere(h, 0.15, 0.8), rng.randf_range(1.0, 1.9), tint("b3aa9c") * shade.call(0.15))
			for i in 10: put.call("stone", h, somewhere(h), rng.randf_range(0.6, 1.5), tint("8e867b") * shade.call(0.2))
		if h.lake or h.town: continue
		for i in T.tufts: put.call("tuft", h, somewhere(h), rng.randf_range(0.6, 1.2), tint(T.tuft) * shade.call(0.25))
		for i in rng.randi_range(0, T.pebbles): put.call("stone", h, somewhere(h), rng.randf_range(0.25, 0.8), stone * shade.call(0.2), Vector3(1, 0.7, 1))
		if not h.streams.is_empty(): # reeds and boulders along the banks
			for i in 26:
				var p := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 0.85
				var d: float = stream(p, h)[0]
				if d > 0.27 and d < 0.4 and track(p, h) > LANE + 0.05: put.call("reed" if i % 4 else "stone", h, p, rng.randf_range(0.6, 1.1), (tint(T.reeds) if i % 4 else stone) * shade.call(0.2))
		if not h.beach.is_empty():
			for i in 24:
				var p := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * 0.95
				if nearest(p, h.beach) < 0.16 and track(p, h) > LANE + 0.05: put.call("reed", h, p, rng.randf_range(0.6, 1.1), tint(T.reeds) * shade.call(0.2))
	for kind in lots:
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.mesh = plant(kind)
		many.instance_count = lots[kind].size()
		for i in lots[kind].size():
			many.set_instance_transform(i, lots[kind][i][0])
			many.set_instance_color(i, lots[kind][i][1])
			if not crops.has(lots[kind][i][2]): crops[lots[kind][i][2]] = []
			crops[lots[kind][i][2]].append([many, i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		var m := shader("plants", [])
		m.set_shader_parameter("sway", {"stone": 0.0, "slab": 0.0, "cactus": 0.0, "tuft": 1.2, "reed": 0.4}.get(kind, 0.05))
		m.set_shader_parameter("grass", 1.0 if kind in ["tuft", "reed"] else 0.0)
		m.set_shader_parameter("snow", T.snow * {"tuft": 0.0, "reed": 0.0, "bare": 0.0, "stone": 0.45, "slab": 0.45}.get(kind, 1.0))
		node.material_override = m
		if kind in ["tuft", "reed"]: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

func build_weather() -> void:
	if T.weather == "": return
	var snowing: bool = T.weather == "snow"
	var p := Effects.puffs(420 if snowing else 26, 9.0, 0.05 if snowing else 1.6, 0.055 if snowing else 3.2, [Color(1, 1, 1, 0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0)] if snowing else [Color(1, 1, 1, 0), Color(1, 1, 1, 0.13), Color(1, 1, 1, 0)], 0.1)
	p.color = Color(T.dust)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(g.width * 0.75, 0.3, g.height * 0.87)
	p.position = Vector3(g.width * 0.78, 6.0 if snowing else base + 1.6, g.height * 0.87)
	p.direction = Vector3(0.25, -1, 0.1) if snowing else Vector3(1, 0.02, 0.25)
	p.spread = 12
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.55 if snowing else 0.7
	p.initial_velocity_max = 0.85 if snowing else 1.3
	p.preprocess = 9.0
	add_child(p)
	p.emitting = true
