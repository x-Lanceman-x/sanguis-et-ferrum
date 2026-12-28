# A block of buildings filling one hex: up to 10 floors, each a row of armor boxes. No graphics here.
extends RefCounted
const MOST_FLOORS = 10
const MOST_ARMOR = 40
var floors := 2 # as built
var armor := 20 # boxes on every floor
var standing := 2 # floors still up; the rest have collapsed
# Defense installations only:
var fort_type := 0 # 1 to 4 from the Installation Table, 0 for an ordinary building
var side := -1 # whose it is
var turret = null # the Combat record of the turret on top
var gen := false # shield generators running
var launchers := 0 # HELL missile launchers, for shooting at targets in orbit
var lost := {} # Vector2i(box, floor index) -> true. Box 0 is the innermost

func _init(high := 2, tough := 20) -> void:
	floors = clampi(high, 1, MOST_FLOORS)
	armor = clampi(tough, 1, MOST_ARMOR)
	standing = floors

func left(row: int) -> int:
	return range(armor).filter(func(b): return not lost.has(Vector2i(b, row))).size()

func damaged() -> bool:
	return not lost.is_empty()

# Lays a weapon's template sideways: its width runs up and down the floors, its depth into the building.
# Returns the floor index of every box hit among the last five, where people inside get hurt.
func strike(shape: Array, die: int) -> Array:
	var row := mini(die, standing) - 1
	var box := armor - 1
	while box >= 0 and lost.has(Vector2i(box, row)): box -= 1
	var hurt: Array = []
	if box < 0: return hurt
	for depth in shape.size():
		for dx in (shape[depth] if shape[depth] is Array else range(-(int(shape[depth]) / 2), int(shape[depth]) / 2 + 1)):
			var c := Vector2i(box - depth, row + int(dx))
			if c.x < 0 or c.y < 0 or c.y >= standing or lost.has(c): continue
			lost[c] = true
			if c.x < 5: hurt.append(c.y)
	return hurt

# Blast: so many boxes off every floor, from the outside in. Returns floors like strike().
func batter(points: int) -> Array:
	var hurt: Array = []
	for row in standing:
		var more := points
		for box in range(armor - 1, -1, -1):
			if more == 0: break
			if lost.has(Vector2i(box, row)): continue
			lost[Vector2i(box, row)] = true
			more -= 1
			if box < 5: hurt.append(row)
	return hurt

# Heat that gets through a shield: whole rows from the top down. Returns floors like strike().
func burn(points: int) -> Array:
	var hurt: Array = []
	for row in range(standing - 1, -1, -1):
		for box in range(armor - 1, -1, -1):
			if points == 0: return hurt
			if lost.has(Vector2i(box, row)): continue
			lost[Vector2i(box, row)] = true
			points -= 1
			if box < 5: hurt.append(row)
	return hurt

# End of the turn: cut-off armor falls away, and a floor with none left brings down everything from there up.
func settle() -> bool:
	var held := {}
	var open: Array = range(standing).map(func(r): return Vector2i(0, r))
	while not open.is_empty():
		var c: Vector2i = open.pop_back()
		if c.x < 0 or c.x >= armor or c.y < 0 or c.y >= standing or held.has(c) or lost.has(c): continue
		held[c] = true
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]: open.append(c + d)
	var was := standing
	for r in standing:
		for b in armor:
			if not held.has(Vector2i(b, r)): lost[Vector2i(b, r)] = true
	for r in was:
		if left(r) == 0:
			standing = r
			break
	return standing < was
