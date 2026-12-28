# Builds vehicles from the modular parts in models/kit.glb.
# A recipe is {"hull": part, "fit": {socket: part, ...}}, listed in order.
#   "turret"      fits the socket of that name on the hull
#   "launch"      fits every matching socket: launch_L and launch_R
#   "turret/gun"  fits a socket on a part added earlier
#   "launch_L#2"  a second part on the same socket
# Instead of a name, a part can be [name, x, y, z] to shift it from the socket.
extends RefCounted
const GLOW = {"GlowGrav": Color("5fd8ff"), "GlowEngine": Color("ff9a3c"), "Lamps": Color("fff6d0"), "Lens": Color("ff3b6b")}
static var parts := {} # name -> {"mesh": Mesh, "sockets": {name: Vector3}}
static var mats := {}

static func library() -> Dictionary:
	if parts.is_empty():
		for skin in ["kit", "fort"]:
			var kit: Node = load("res://models/%s.glb" % skin).instantiate()
			for node in kit.find_children("*", "MeshInstance3D", true, false):
				var sockets := {}
				for child in node.get_children():
					if String(child.name).begins_with("S_"):
						sockets[String(child.name).substr(2).get_slice("__", 0)] = child.position
				parts[String(node.name)] = {"mesh": node.mesh, "sockets": sockets, "skin": skin}
			kit.free()
	return parts

# team: "yellow", "red" or "wreck"
static func material(kind: String, team: String, skin := "kit") -> StandardMaterial3D:
	var lit := GLOW.has(kind) and team != "wreck"
	var key := kind if lit else skin + team
	if not mats.has(key):
		var m := StandardMaterial3D.new()
		if lit:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = GLOW[kind]
		else:
			m.albedo_texture = load("res://models/%s_%s.png" % [skin, team])
			m.roughness = 0.65
			m.metallic = 0.2
		mats[key] = m
	return mats[key]

static func make_part(name: String, team: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = library()[name].mesh
	for i in node.mesh.get_surface_count():
		node.set_surface_override_material(i, material(node.mesh.surface_get_material(i).resource_name, team, library()[name].skin))
	return node

# Returns {"root": Node3D, "problems": Array, "nodes": {recipe key: [MeshInstance3D, ...]}}.
# Turn nodes["turret"][0] to aim; slide nodes["turret/gun"][0] along z to recoil.
static func build(recipe: Dictionary, team: String) -> Dictionary:
	var lib := library()
	var problems: Array = []
	if not lib.has(recipe.get("hull", "")):
		return {"root": Node3D.new(), "problems": ["Unknown hull: %s" % recipe.get("hull", "none")], "nodes": {}}
	var root := make_part(recipe.hull, team)
	var nodes := {"": [root]}
	for key: String in recipe.get("fit", {}):
		var entry = recipe.fit[key]
		var name: String = entry[0] if entry is Array else entry
		var shift := Vector3(entry[1], entry[2], entry[3]) if entry is Array else Vector3.ZERO
		var cut := key.rfind("/")
		var host_key := key.substr(0, maxi(cut, 0))
		var want := key.substr(cut + 1).get_slice("#", 0)
		if not lib.has(name) or not nodes.has(host_key):
			problems.append("%s: %s" % [key, "nothing is fitted at " + host_key if lib.has(name) else "no part called " + name])
			continue
		nodes[key] = []
		for host in nodes[host_key]:
			var sockets: Dictionary = lib[String(host.get_meta("part", recipe.hull))].sockets
			for s: String in sockets:
				if s == want or s.begins_with(want + "_"):
					var node := make_part(name, team)
					node.set_meta("part", name)
					node.position = sockets[s] + shift
					if entry is Array and entry.size() > 4: node.scale = Vector3.ONE * entry[4] # [part, x, y, z, size]
					host.add_child(node)
					nodes[key].append(node)
		if nodes[key].is_empty(): problems.append("%s: no such socket" % key)
	return {"root": root, "problems": problems, "nodes": nodes}

static func recipe_for(vehicle: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/vehicles.json"))[vehicle]

# The same vehicle, burnt out: turret knocked askew, gun sagging, a launcher gone and
# one nacelle, track or wheel torn off.
static func build_wreck(recipe: Dictionary) -> Dictionary:
	var v := build(recipe, "wreck")
	v.root.rotation = Vector3(0.04, 0, -0.05)
	for key in ["lift", "track", "wheel"]:
		if not v.nodes.has(key) or v.nodes[key].is_empty(): continue
		var loose: Node3D = v.nodes[key].back()
		loose.position += Vector3(signf(loose.position.x) * 0.2, -loose.position.y * 0.55, 0.1)
		loose.rotation = Vector3(0, 0.55, -0.9)
	var tubes := hull_gear(v, "L")
	if not tubes.is_empty(): tubes[0].visible = false
	if v.nodes.has("turret"):
		var turret: Node3D = v.nodes.turret[0]
		turret.position += Vector3(-0.05, 0.015, 0.05)
		turret.rotation = Vector3(-0.1, 0.55, 0.14)
	for key in v.nodes:
		if key.begins_with("turret/gun") and not v.nodes[key].is_empty(): v.nodes[key][0].rotation.x = -0.2
	return v

# Parts on the hull's left (Hull 1) or right (Hull 2) shoulder.
static func hull_gear(vehicle: Dictionary, side: String) -> Array:
	var list: Array = []
	for key in vehicle.nodes:
		if key.begins_with("launch_" + side): list.append_array(vehicle.nodes[key])
	if list.is_empty() and vehicle.nodes.get("launch", []).size() > 1: list.append(vehicle.nodes.launch[0 if side == "L" else 1])
	return list

# World position of a fitted weapon's muzzle.
static func muzzle(node: Node3D) -> Vector3:
	return node.global_transform * (library()[String(node.get_meta("part"))].sockets.get("muzzle", Vector3.ZERO) as Vector3)

# Grav glow and engines go dark when a vehicle grounds.
static func set_power(vehicle: Dictionary, on: bool, team: String) -> void:
	for key in vehicle.nodes:
		for node: MeshInstance3D in vehicle.nodes[key]:
			for i in node.mesh.get_surface_count():
				var kind: String = node.mesh.surface_get_material(i).resource_name
				if kind.begins_with("Glow"):
					node.set_surface_override_material(i, material(kind, team) if on else material("Kit", "wreck"))
