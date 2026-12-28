# Sanguis et Ferrum

*Blood and iron.* A turn-based hex battle game with grav tanks, infantry and artillery, played against the computer on a 3D board. It is a fan game based on the tabletop game Renegade Legion: Centurion, made in [Godot](https://godotengine.org).

## Running it

1. Install Godot 4.3 or later. No add-ons are needed.
2. Clone this repository, or download it as a zip and unpack it.
3. In Godot's project list choose **Import** and pick `project.godot`.
4. Let Godot finish importing, then press **F5**.

To update a clone, run `git pull`. Your own maps, vehicles and last battle setup are kept outside this folder, so updating never touches them.

## What is in it

- 33 grav and 21 ground vehicles, infantry and mortar squads, and defense installations
- Battles of up to nine vehicles a side, with objectives, turn limits and victory points
- Artillery, naval fire, Thor satellites, mines, smoke, engineers and hidden units
- Tree-top and low-altitude flight for grav vehicles (**+** and **-** change height), with squads jumping out by grav belt
- A map editor, and grass, desert and snow themes
- A camera that shows the battle from any unit's seat
- A vehicle workshop for designing your own under the rulebook's construction rules

The bar at the bottom of the screen lists the keys for whatever is happening. Right-drag turns the view, middle-drag pans it, the wheel zooms and **C** resets it.

## Sharing vehicles

Vehicles you save in the **Vehicle workshop** are one small file each. **Show folder** opens the folder they are in (on Windows, `%APPDATA%\Godot\app_userdata\Sanguis et Ferrum\vehicles`). Send a file to another player, and put theirs in the same folder to use it. The file's name is the vehicle's name. In the battle setup lists they appear under **Custom**.

The game works out mass, thrust and points from the design each time, and leaves out any file that breaks the rules. The workshop's **Open** list says why.

## Finding your way around

| Files | What they do |
|---|---|
| `rules.gd`, `combat.gd`, `squad.gd`, `building.gd` | The rules, with no graphics in them |
| `ai.gd` | How Red moves |
| `main.gd` | The flow of a battle, input and the panels |
| `design.gd`, `workshop.gd` | Vehicle construction rules and the workshop screen |
| `setup.gd`, `lobby.gd`, `menu.gd` | Battle setup and menus |
| `board3d.gd`, `terrain.gd`, `effects.gd`, `themes.gd` | The 3D board |
| `vehicle_kit.gd`, `models/` | Vehicles, built from shared parts |
| `unit_camera.gd` | The first-person window |
| `editor.gd`, `maps.gd`, `data/` | The map editor, maps and vehicle stats |
| `art_src/` | Blender files and the scripts that make the models |

## Credits and license

The unit data, the original maps and much of the rules reference come from [Legatus](https://sourceforge.net/projects/legatus/), an earlier Java version of the game, under the GPL version 2. This project is under the same license: see [LICENSE](LICENSE).

The Michroma typeface is under the SIL Open Font License: see `fonts/Michroma-OFL.txt`.

Renegade Legion and Centurion belong to their respective owners. This is an unofficial, non-commercial project and is not endorsed by them. The 3D models are original designs.
