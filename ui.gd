# Shared look for the menus.
extends RefCounted
const NIGHT = Color("141a26")
const PANEL = Color("1c2230")
const EDGE = Color("333b4d")
const GOLD = Color("e8c547")
const RED = Color("ff7b6b")
const DIM = Color("9aa3b5")
static var look: Theme

static func flat(fill: Color, edge := Color.TRANSPARENT, left := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.border_width_left = left
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 7
	s.content_margin_bottom = 7
	return s

static func theme() -> Theme:
	if look != null: return look
	look = Theme.new()
	look.default_font_size = 15
	for kind in ["Button", "OptionButton"]:
		look.set_stylebox("normal", kind, flat(EDGE))
		look.set_stylebox("hover", kind, flat(Color("4a5672")))
		look.set_stylebox("pressed", kind, flat(Color("5b6888")))
		look.set_stylebox("hover_pressed", kind, flat(GOLD))
		look.set_stylebox("disabled", kind, flat(Color("232a39")))
		var ring := flat(Color.TRANSPARENT, GOLD)
		ring.set_border_width_all(2)
		look.set_stylebox("focus", kind, ring)
		look.set_color("font_disabled_color", kind, Color("6a7388"))
		look.set_color("font_hover_pressed_color", kind, Color.BLACK)
	return look

static func label(parent: Node, text: String, size := 15, color := Color.WHITE, title := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if title: l.add_theme_font_override("font", load("res://fonts/Michroma-Regular.ttf"))
	parent.add_child(l)
	return l

static func button(parent: Node, text: String, action: Callable, strong := false) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	if strong:
		b.add_theme_stylebox_override("normal", flat(GOLD))
		b.add_theme_stylebox_override("hover", flat(Color("f7dc75")))
		b.add_theme_stylebox_override("pressed", flat(Color("c9a72f")))
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(c, Color.BLACK)
		var ring := flat(Color.TRANSPARENT, Color.WHITE)
		ring.set_border_width_all(2)
		b.add_theme_stylebox_override("focus", ring)
	parent.add_child(b)
	return b

static func panel(parent: Node, at: Rect2) -> VBoxContainer:
	var p := PanelContainer.new()
	p.position = at.position
	p.size = at.size
	var s := flat(PANEL)
	s.set_content_margin_all(16)
	p.add_theme_stylebox_override("panel", s)
	parent.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	p.add_child(box)
	return box
