# Small top-down picture of a map with both starting lines.
extends Control
const Rules = preload("res://rules.gd")
const Combat = preload("res://combat.gd")
const Setup = preload("res://setup.gd")
const UI = preload("res://ui.gd")
var ground
var spots: Array = []
var yours := 0
var look: Dictionary
var heart := Vector2i.ZERO # the objective
var forts: Array = [] # hexes of defense installations
var keeper := -1
signal picked(c: Vector2i)

func show_battle(battle: Dictionary) -> void:
	look = Setup.Themes.get_theme(battle.get("theme", "Grass")).map
	ground = Rules.new()
	ground.load_map(Setup.map_path(battle.map))
	heart = Setup.objective(ground, battle)
	forts = Setup.raise_forts(ground, battle, heart)
	spots = Setup.positions(ground, battle, heart)
	yours = battle.yellow.size()
	keeper = Setup.holder(battle)
	queue_redraw()

# What stands out on this map, in words.
func describe() -> String:
	var n := {}
	var top := -INF
	var low := INF
	var river := false
	var road := false
	for x in range(1, ground.width + 1):
		for y in range(1, ground.height + 1):
			var h: Dictionary = ground.hex_at(Vector2i(x, y))
			n[h.terrain] = n.get(h.terrain, 0) + 1
			top = maxf(top, h.elev)
			low = minf(low, h.elev)
			river = river or not h.edges.is_empty()
			road = road or not h.roads.is_empty()
	var all: float = ground.width * ground.height
	var woods: float = (n.get("Light Woods", 0) + n.get("Heavy Woods", 0)) / all
	var list := ["No woods" if woods == 0 else "Woods %d%%" % maxi(1, roundi(woods * 100))]
	if n.has("Buildings"): list.append("town")
	if road: list.append("roads")
	if river: list.append("river")
	if n.has("Lake"): list.append("lake")
	if n.has("Rubble"): list.append("rubble")
	list.append("flat" if top == low else "hills to level %d" % top)
	return ", ".join(list)

func _draw() -> void:
	if ground == null: return
	var fit := frame(ground, size)
	paint(self, ground, look, fit[0], fit[1])
	if heart != Vector2i.ZERO:
		outline(self, Setup.zone(ground, heart), fit[0], fit[1], Color.BLACK, 6)
		outline(self, Setup.zone(ground, heart), fit[0], fit[1], Color.WHITE, 3)
	for c in forts:
		var at: Vector2 = fit[0] + Combat.point(c) * fit[1]
		var wide: Vector2 = Vector2.ONE * fit[1] * 1.5
		draw_rect(Rect2(at - wide / 2, wide), Color.BLACK)
		draw_rect(Rect2(at - wide * 0.38, wide * 0.76), UI.GOLD if keeper == 0 else Color("ff4438"))
	for n in spots.size():
		var at: Vector2 = fit[0] + Combat.point(spots[n]) * fit[1]
		draw_circle(at, fit[1] * 0.95, Color.BLACK)
		draw_circle(at, fit[1] * 0.72, UI.GOLD if n < yours else Color("ff4438"))

func _gui_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or ground == null: return
	var fit := frame(ground, size)
	for x in range(1, ground.width + 1):
		for y in range(1, ground.height + 1):
			if (fit[0] + Combat.point(Vector2i(x, y)) * fit[1]).distance_to(e.position) < fit[1] * 0.87:
				picked.emit(Vector2i(x, y))
				return

# The border around a group of hexes.
static func outline(on: CanvasItem, hexes: Array, base: Vector2, r: float, color: Color, width: float) -> void:
	for c in hexes:
		for d in 6:
			if Rules.neighbor(c, d) in hexes: continue
			var a := base + Combat.point(c) * r
			on.draw_line(a + Vector2.from_angle((d - 2) * PI / 3) * r, a + Vector2.from_angle((d - 1) * PI / 3) * r, color, width, true)

# Where hex 0,0 goes and how big a hex is, for the whole map to fit in a space.
static func frame(g, room: Vector2) -> Array:
	var r := minf(room.x / (g.width * 1.5 + 0.5), room.y / ((g.height + 0.5) * sqrt(3.0)))
	var used := Vector2((g.width * 1.5 + 0.5) * r, (g.height + 0.5) * sqrt(3.0) * r)
	return [(room - used) / 2 + Vector2(-0.5, -sqrt(3.0) / 2) * r, r]

# Flat picture of a map, shared by the setup screen and the map editor.
static func paint(on: CanvasItem, g, look: Dictionary, base: Vector2, r: float, numbers := false) -> void:
	var font := ThemeDB.fallback_font
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			var c := Vector2i(x, y)
			var h: Dictionary = g.hex_at(c)
			var high := Color(look.high)
			var rise := clampf(h.elev / 6.0, 0, 1)
			var color := Color(look.low).lerp(high, rise)
			match h.terrain:
				"Lake": color = Color(look.water)
				"Rubble": color = Color(look.rubble)
				"Light Woods": color = Color(look.light).lerp(high, rise * 0.4)
				"Heavy Woods": color = Color(look.heavy).lerp(high, rise * 0.3)
				"Buildings": color = Color(look.town)
			var hex: PackedVector2Array = []
			for k in 6: hex.append(base + Combat.point(c) * r + Vector2.from_angle(k * PI / 3) * r * 0.97)
			on.draw_colored_polygon(hex, color)
	for lines in [["edges", Color(look.river), 0.45], ["roads", Color(look.road), 0.26]]:
		for x in range(1, g.width + 1):
			for y in range(1, g.height + 1):
				var c := Vector2i(x, y)
				var a := base + Combat.point(c) * r
				for d in g.hex_at(c)[lines[0]]: on.draw_line(a, a.lerp(base + Combat.point(Rules.neighbor(c, d)) * r, 0.5), lines[1], r * lines[2], true)
				if not g.hex_at(c)[lines[0]].is_empty(): on.draw_circle(a, r * lines[2] / 2, lines[1])
	for x in range(1, g.width + 1):
		for y in range(1, g.height + 1):
			var c := Vector2i(x, y)
			var h: Dictionary = g.hex_at(c)
			var a := base + Combat.point(c) * r
			if h.terrain == "Buildings": # six blocks, darker when taller
				for k in 6: on.draw_rect(Rect2(a + Vector2.from_angle(k * PI / 3) * r * 0.62 - Vector2.ONE * r * 0.15, Vector2.ONE * r * 0.3), Color("4a4f5a").darkened(minf(0.6, (h.get("floors", 2) - 1) * 0.08)))
			if not numbers or r < 11: continue
			if h.elev != 0: on.draw_string(font, a + Vector2(-r, r * 0.78), str(h.elev), HORIZONTAL_ALIGNMENT_CENTER, r * 2, int(r * 0.42), Color(0, 0, 0, 0.75))
			if h.terrain == "Buildings": on.draw_string_outline(font, a + Vector2(-r, r * 0.2), "%dF" % h.floors, HORIZONTAL_ALIGNMENT_CENTER, r * 2, int(r * 0.5), 5, Color.BLACK)
			if h.terrain == "Buildings": on.draw_string(font, a + Vector2(-r, r * 0.2), "%dF" % h.floors, HORIZONTAL_ALIGNMENT_CENTER, r * 2, int(r * 0.5), Color.WHITE)
