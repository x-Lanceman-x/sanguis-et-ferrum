# Where maps live and how they are written. Built-in maps are in data/, the player's own in user://maps.
# Files use the Legatus map format, with extra tags for buildings.
extends RefCounted
const FOLDER = "user://maps"
const MINE = "user:" # marks the player's own maps in lists and saved setups

static func path(map: String) -> String:
	return "%s/%s.map" % [FOLDER, map.substr(MINE.length())] if map.begins_with(MINE) else "res://data/%s.map" % map

static func mine() -> Array:
	var list: Array = []
	if DirAccess.dir_exists_absolute(FOLDER):
		for file in DirAccess.get_files_at(FOLDER):
			if file.ends_with(".map"): list.append(MINE + file.get_basename())
	list.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return list

static func built_in() -> Array:
	var list: Array = []
	for file in DirAccess.get_files_at("res://data"):
		if file.ends_with(".map"): list.append(file.get_basename())
	list.sort_custom(func(a, b): return b == "Blank" if a == "Blank" or b == "Blank" else a.naturalnocasecmp_to(b) < 0)
	return list

# "Map10-RNS-Heavy" becomes "Map 10".
static func title(map: String) -> String:
	if map.begins_with(MINE): return map.substr(MINE.length())
	if map == "Blank": return "Open ground"
	if not map.begins_with("Map"): return map
	var extra := ""
	if map.ends_with("East"): extra = " East"
	if map.ends_with("West"): extra = " West"
	return map.get_slice("-", 0).replace("Map", "Map ") + extra

# A name that is safe as a file name on any system.
static func tidy(name: String) -> String:
	var out := ""
	for ch in name.strip_edges():
		if ch in " _-'()" or ch.to_upper() != ch.to_lower() or (ch >= "0" and ch <= "9"): out += ch
	return out.strip_edges().left(40).strip_edges()

static func write(g) -> String:
	var out := PackedStringArray(['<?xml version="1.0" encoding="UTF-8"?>', "<CenturionMap>", "  <Name>Centurion Map</Name>", "  <DefaultTerrain>Clear</DefaultTerrain>", "  <Version>1</Version>",
		"  <Width>%d</Width>" % g.width, "  <Height>%d</Height>" % g.height, "  <MapHexes>"])
	for y in range(1, g.height + 1):
		for x in range(1, g.width + 1):
			var h: Dictionary = g.hex_at(Vector2i(x, y))
			if h.terrain == "Clear" and h.elev == 0 and h.edges.is_empty() and h.roads.is_empty(): continue
			out.append("    <MapHex>")
			out.append("      <Coordinate>%d,%d</Coordinate>" % [x, y])
			if h.terrain != "Clear": out.append("      <Terrain>%s</Terrain>" % h.terrain)
			if h.terrain == "Buildings": out.append("      <Floors>%d</Floors><BuildingArmor>%d</BuildingArmor>" % [h.floors, h.armor])
			if h.elev != 0: out.append("      <Elevation>%d</Elevation>" % h.elev)
			for d in h.edges: out.append("      <RiverEdge>%d</RiverEdge>" % (d + 1))
			for d in h.roads: out.append("      <RoadEdge>%d</RoadEdge>" % (d + 1))
			out.append("    </MapHex>")
	out.append_array(["  </MapHexes>", "</CenturionMap>", ""])
	return "\n".join(out)

static func save(name: String, g) -> bool:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var f := FileAccess.open(path(MINE + name), FileAccess.WRITE)
	if f == null: return false
	f.store_string(write(g))
	f.close()
	return true

static func remove(map: String) -> void:
	if map.begins_with(MINE): DirAccess.remove_absolute(path(map))
