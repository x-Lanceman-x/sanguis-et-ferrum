# Main menu, with a vehicle on a turntable behind it.
extends Control
const Setup = preload("res://setup.gd")
const UI = preload("res://ui.gd")
const Kit = preload("res://vehicle_kit.gd")
var stand := Node3D.new()

func _ready() -> void:
	Setup.bring_old_files()
	theme = UI.theme()
	build_scene()
	UI.label(self, "SANGUIS", 58, Color("d9473a"), true).position = Vector2(72, 84)
	UI.label(self, "ET", 24, UI.GOLD, true).position = Vector2(78, 185)
	UI.label(self, "FERRUM", 58, Color("dfe5ee"), true).position = Vector2(132, 152)
	UI.label(self, "Blood and iron", 17, UI.DIM).position = Vector2(76, 236)
	UI.label(self, "A fan game based on the tabletop game Renegade Legion: Centurion", 13, UI.DIM).position = Vector2(76, 762)
	var list := VBoxContainer.new()
	list.position = Vector2(76, 290)
	list.custom_minimum_size.x = 300
	list.add_theme_constant_override("separation", 10)
	add_child(list)
	var first := UI.button(list, "Set up a battle", func():
		Setup.recall()
		get_tree().change_scene_to_file("res://lobby.tscn"), true)
	UI.button(list, "Quick battle", func():
		Setup.current = Setup.START.duplicate(true)
		get_tree().change_scene_to_file("res://main.tscn"))
	UI.button(list, "Vehicle workshop", func(): get_tree().change_scene_to_file("res://workshop.tscn"))
	UI.button(list, "Map editor", func(): get_tree().change_scene_to_file("res://editor.tscn"))
	UI.button(list, "Vehicle parts viewer", func(): get_tree().change_scene_to_file("res://kit_viewer.tscn"))
	UI.button(list, "Quit", func(): get_tree().quit())
	for b in list.get_children():
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 19)
		b.custom_minimum_size.y = 48
	var note := UI.label(self, "Quick battle: three Liberators a side on Map 1.", 14, UI.DIM)
	note.position = Vector2(76, 652)
	first.grab_focus()

func build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = UI.NIGHT
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8fa6cc")
	env.ambient_light_energy = 0.45
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -55, 0)
	sun.light_energy = 1.3
	sun.light_color = Color("ffe9c4")
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 32
	cam.position = Vector3(0, 1.25, 4.1)
	cam.look_at(Vector3(0, 0.2, 0))
	cam.h_offset = -0.72
	add_child(stand)
	var names := Setup.vehicles()
	if names.is_empty(): return
	var tank := Kit.build(Setup.facts(names.pick_random()), "yellow")
	tank.root.position.y = 0.3
	stand.add_child(tank.root)
	for ring in [[1.06, "39445c", 0.0], [0.94, "202839", 0.012]]: # hex pad
		var pad := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = ring[0]
		mesh.bottom_radius = ring[0]
		mesh.height = 0.06
		mesh.radial_segments = 6
		mesh.rings = 0
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(ring[1])
		m.roughness = 0.8
		pad.mesh = mesh
		pad.material_override = m
		pad.position.y = ring[2]
		stand.add_child(pad)
	stand.rotation.y = 0.75

func _process(delta: float) -> void:
	stand.rotation.y += delta * 0.18
