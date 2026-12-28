# Esc menu over a battle.
extends CanvasLayer
const UI = preload("res://ui.gd")
var first: Button
var heading: Label
var shifts: Button
var game

func setup(main) -> void:
	game = main
	visible = false
	var shade := ColorRect.new() # also keeps clicks off the board
	shade.color = Color(0.03, 0.05, 0.09, 0.7)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.theme = UI.theme()
	add_child(shade)
	var box := UI.panel(shade, Rect2(490, 215, 300, 340))
	heading = UI.label(box, "", 20, Color.WHITE, true)
	first = UI.button(box, "Back to the battle", toggle, true)
	UI.button(box, "Restart this battle", func(): get_tree().reload_current_scene())
	UI.button(box, "Change the setup", func(): get_tree().change_scene_to_file("res://lobby.tscn"))
	shifts = UI.button(box, "", func():
		game.ask_shifts = not game.ask_shifts
		label_shifts())
	shifts.tooltip_text = "Hits by your Elite troops, and hits on you by Green ones, may move one column.\nPlace each one yourself, or let the game pick the best column."
	label_shifts()
	UI.button(box, "Main menu", func(): get_tree().change_scene_to_file("res://menu.tscn"))
	for b in box.get_children():
		if b is Button: b.custom_minimum_size.y = 44

func label_shifts() -> void:
	shifts.text = "Shifted hits: you place them" if game.ask_shifts else "Shifted hits: automatic"

func toggle() -> void:
	visible = not visible
	label_shifts()
	heading.text = "Battle over" if game.phase == "over" else "Turn %d" % game.round_no
	if visible: first.grab_focus()
