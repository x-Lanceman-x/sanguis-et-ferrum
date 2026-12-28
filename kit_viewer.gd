# Parts browser. Open kit_viewer.tscn and press F6. Edit data/vehicles.json or models/kit_examples.json, then press R to reload.
extends Node3D
const Kit = preload("res://vehicle_kit.gd")
const TEAMS = ["yellow", "red", "wreck"]
var items: Array = [] # [title, recipe]; a single part is a recipe with only a hull
var index := 0
var team := 0
var power := true
var yaw := 0.7
var pitch := 25.0
var zoom := 1.0
var size := 1.0
var middle := Vector3.ZERO
var vehicle := {}
var cam := Camera3D.new()
var label := Label.new()
var help := Label.new()

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("5c6878")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b8c6da")
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -40, 0)
	sun.shadow_enabled = true
	add_child(sun)
	add_child(cam)
	cam.fov = 40
	label.position = Vector2(16, 12)
	add_child(label)
	help.position = Vector2(16, 765)
	add_child(help)
	reload()

func reload() -> void:
	items = []
	var broken := ""
	for file in ["data/vehicles.json", "models/kit_examples.json"]:
		var recipes = JSON.parse_string(FileAccess.get_file_as_string("res://" + file))
		if recipes is Dictionary:
			for title in recipes: items.append([title, recipes[title]])
		else: broken = file
	var names := Kit.library().keys()
	names.sort()
	for part in names: items.append(["Part: " + part, {"hull": part}])
	index = mini(index, items.size() - 1)
	show_item()
	if broken != "": label.text = broken + " could not be read: check its commas and quotes.\n" + label.text

func show_item() -> void:
	if vehicle.has("root"): vehicle.root.queue_free()
	vehicle = Kit.build_wreck(items[index][1]) if TEAMS[team] == "wreck" else Kit.build(items[index][1], TEAMS[team])
	add_child(vehicle.root)
	Kit.set_power(vehicle, power, TEAMS[team])
	var box := AABB()
	var first := true
	for node in [vehicle.root] + vehicle.root.find_children("*", "MeshInstance3D", true, false):
		if not node is MeshInstance3D: continue
		var b: AABB = node.global_transform * node.get_aabb()
		box = b if first else box.merge(b)
		first = false
	middle = box.get_center()
	size = maxf(box.get_longest_axis_size(), 0.1)
	var info := "%s   (%d of %d)" % [items[index][0], index + 1, items.size()]
	var recipe: Dictionary = items[index][1]
	if recipe.has("fit"):
		info += "\nHull: " + str(recipe.hull)
		for key in recipe.fit: info += "\n  %s: %s" % [key, recipe.fit[key][0] if recipe.fit[key] is Array else recipe.fit[key]]
	else:
		var sockets: Dictionary = Kit.library()[recipe.hull].sockets
		if not sockets.is_empty(): info += "\nSockets: " + ", ".join(sockets.keys())
	for p in vehicle.problems: info += "\nPROBLEM: " + p
	label.text = info
	help.text = "Left/Right: browse   T: colours   G: power   R: reload files   Drag: rotate   Wheel: zoom   Esc: main menu"

func _process(_delta: float) -> void:
	cam.position = middle + Vector3(0, sin(deg_to_rad(pitch)), cos(deg_to_rad(pitch))).rotated(Vector3.UP, yaw + PI) * size * 1.9 * zoom
	cam.near = 0.01
	cam.look_at(middle)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask != 0:
		yaw -= e.relative.x * 0.008
		pitch = clampf(pitch + e.relative.y * 0.4, -85, 89)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP: zoom = maxf(0.4, zoom * 0.9)
		if e.button_index == MOUSE_BUTTON_WHEEL_DOWN: zoom = minf(3, zoom * 1.1)
	elif e is InputEventKey and e.pressed:
		match e.keycode:
			KEY_RIGHT: index = (index + 1) % items.size()
			KEY_LEFT: index = posmod(index - 1, items.size())
			KEY_T: team = (team + 1) % 3
			KEY_G: power = not power
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://menu.tscn")
				return
			KEY_R:
				reload()
				return
			_: return
		show_item()
