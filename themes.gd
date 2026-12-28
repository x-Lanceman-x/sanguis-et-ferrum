# Environment themes: how a map looks. Nothing here affects play.
# To add one, copy an entry, change it, and it appears in the battle setup screen.
extends RefCounted
const ALL = {
	"Grass": {
		"low": "6f8c3f", "high": "a89766", "woods": "4c6630", "patch": "93984f", "bank": "a8905f", "rock": "85786a", "rock_dark": "574d45", "rubble": "82796d",
		"grid": "1d2a10", "grid_strength": 0.5, "ripple": 0.0, "sparkle": 0.0, "snow": 0.0,
		"shallow": "4fa3a8", "deep": "14466b", "foam": "f2fbff", "sky": "a9cbe6", "ice": 0.0,
		"sun": "fff8ea", "sun_energy": 0.93, "sun_angle": [-48, -42], "ambient": "9db4d0", "ambient_energy": 0.55, "back": "18212c",
		"trees": {"broadleaf": 0.55, "pine": 0.45}, "thicket": {"broadleaf": 0.35, "pine": 0.65}, "tuft": "7f9a45", "tufts": 9, "pebbles": 1, "reeds": "7a8f3c",
		"dust": "dccda4", "pit": "4a3a2a", "pit_rim": "7a6146", "weather": "",
		"road": "56565a", "line": "e6dfc4", "drift": "7d7a4e", "drifted": 0.05, "paved": "8a8880", "walls": ["b8b0a2", "a3553f", "8f949c", "c9b48c", "7a8590", "9c6a4c"], "roof": "5c5f66", "gable": "8a4a38",
		"map": {"low": "78904a", "high": "c9b083", "water": "2f6690", "river": "5aa9e0", "light": "4f7538", "heavy": "2c5a2a", "rubble": "7d756b", "road": "4c4a48", "town": "b9b3a8"}},
	"Desert": {
		"low": "c9a878", "high": "b07a55", "woods": "b0986a", "patch": "d8bf94", "bank": "9c8a50", "rock": "b0683f", "rock_dark": "77402a", "rubble": "a8957a",
		"grid": "4a2a12", "grid_strength": 0.42, "ripple": 1.0, "sparkle": 0.0, "snow": 0.0,
		"shallow": "5cb8a4", "deep": "1b6673", "foam": "fff8e6", "sky": "cfd8d2", "ice": 0.0,
		"sun": "fff3e0", "sun_energy": 0.9, "sun_angle": [-42, -50], "ambient": "bcb2aa", "ambient_energy": 0.5, "back": "2a1e1b",
		"trees": {"cactus": 0.6, "shrub": 0.4}, "thicket": {"acacia": 0.62, "cactus": 0.13, "shrub": 0.25}, "tuft": "b59c5a", "tufts": 2, "pebbles": 5, "reeds": "71893f",
		"dust": "e6c48c", "pit": "6b4427", "pit_rim": "b98452", "weather": "sand",
		"road": "7b6b5a", "line": "efe0b8", "drift": "d2b07c", "drifted": 0.45, "paved": "b79c74", "walls": ["dcbd8c", "c99a68", "e6d2ab", "b98254", "d8c7a4", "c4a071"], "roof": "a58358", "gable": "b0704a",
		"map": {"low": "d2ab70", "high": "a8633c", "water": "2b7f85", "river": "4fb8b0", "light": "a59a52", "heavy": "6f7a35", "rubble": "8d7f6c", "road": "6a523c", "town": "ecd9b4"}},
	"Snow": {
		"low": "d3dde8", "high": "bccad9", "woods": "c0cedb", "patch": "e6eef6", "bank": "a9b9c8", "rock": "6f7a88", "rock_dark": "454e5c", "rubble": "8b929c",
		"grid": "2c4460", "grid_strength": 0.42, "ripple": 0.35, "sparkle": 1.0, "snow": 1.0,
		"shallow": "5f94ad", "deep": "123750", "foam": "f4faff", "sky": "c3d6e8", "ice": 1.0,
		"sun": "fffaf2", "sun_energy": 0.68, "sun_angle": [-38, -48], "ambient": "a9b9d2", "ambient_energy": 0.55, "back": "172233",
		"trees": {"pine": 0.65, "bare": 0.35}, "thicket": {"pine": 0.88, "bare": 0.12}, "tuft": "a59a78", "tufts": 1, "pebbles": 2, "reeds": "a3946a",
		"dust": "f2f7fc", "pit": "4c4a4c", "pit_rim": "b4c0cd", "weather": "snow",
		"road": "4d525a", "line": "e8e3c8", "drift": "dce6ef", "drifted": 0.4, "paved": "9aa3ad", "walls": ["8d949e", "7d4f45", "a9a59b", "6d7885", "94785f", "b3b8bf"], "roof": "59616c", "gable": "5c4b48",
		"map": {"low": "dfe8f1", "high": "96a8bd", "water": "2a5b7c", "river": "5a9cc4", "light": "87a59a", "heavy": "42685f", "rubble": "7c838d", "road": "4a5260", "town": "8a939f"}}}

static func names() -> Array:
	return ALL.keys()

static func get_theme(name: String) -> Dictionary:
	return ALL.get(name, ALL.Grass)
