class_name PieceCatalog
extends RefCounted
## Every piece the builder can place, with its parameters:
## name -> [default, min, max, unit]. Groups: dirt, wood_jump, wood_ride,
## start, scenery.

const GROUPS := ["dirt", "wood_jump", "wood_ride", "start", "scenery"]
const GROUP_LABELS := {"dirt": "Dirt", "wood_jump": "Wood (jump)", "wood_ride": "Wood (ride)", "start": "Start / finish", "scenery": "Scenery"}

const TYPES := {
	# ---------------------------------------------------------------- dirt
	"takeoff": {"group": "dirt", "label": "Takeoff", "params": {
		"height": [1.5, 0.3, 4.5, "m"], "angle": [40.0, 10.0, 70.0, "°"], "width": [2.5, 1.2, 6.0, "m"]}},
	"landing": {"group": "dirt", "label": "Landing", "params": {
		"height": [1.5, 0.3, 10.0, "m"], "angle": [40.0, 20.0, 55.0, "°"], "deck": [0.0, 0.0, 12.0, "m"], "straight": [0.0, 0.0, 1.0, ""],
		"width": [3.0, 1.2, 6.0, "m"]}},
	"double": {"group": "dirt", "label": "Double", "params": {
		"height": [1.5, 0.3, 7.0, "m"], "angle": [40.0, 10.0, 70.0, "°"], "gap": [3.5, 0.5, 30.0, "m"],
		"land_height": [1.5, 0.3, 10.0, "m"], "land_angle": [40.0, 20.0, 55.0, "°"], "deck": [0.0, 0.0, 12.0, "m"], "straight": [0.0, 0.0, 1.0, ""],
		"width": [2.5, 1.2, 6.0, "m"]}},
	"table": {"group": "dirt", "label": "Table", "params": {
		"height": [1.2, 0.3, 3.5, "m"], "angle": [30.0, 10.0, 60.0, "°"], "gap": [3.0, 1.0, 10.0, "m"],
		"land_angle": [35.0, 20.0, 55.0, "°"], "width": [3.0, 1.2, 6.0, "m"]}},
	"stepup": {"group": "dirt", "label": "Step-up", "params": {
		"height": [1.5, 0.3, 4.0, "m"], "angle": [45.0, 15.0, 70.0, "°"], "gap": [2.0, 0.5, 8.0, "m"],
		"land_height": [2.3, 0.5, 5.0, "m"], "deck": [4.0, 1.0, 10.0, "m"], "width": [2.5, 1.2, 6.0, "m"]}},
	"stepdown": {"group": "dirt", "label": "Step-down", "params": {
		"height": [2.0, 0.5, 5.0, "m"], "angle": [20.0, 5.0, 45.0, "°"], "gap": [3.0, 0.5, 10.0, "m"],
		"land_height": [1.0, 0.3, 4.0, "m"], "land_angle": [35.0, 20.0, 55.0, "°"], "width": [2.5, 1.2, 6.0, "m"]}},
	"hip": {"group": "dirt", "label": "Hip", "params": {
		"height": [1.5, 0.3, 4.5, "m"], "angle": [40.0, 10.0, 70.0, "°"], "gap": [3.0, 0.5, 10.0, "m"],
		"turn": [45.0, -90.0, 90.0, "°"], "land_height": [1.5, 0.3, 4.5, "m"], "land_angle": [40.0, 20.0, 55.0, "°"],
		"width": [2.5, 1.2, 6.0, "m"]}},
	"spine": {"group": "dirt", "label": "Spine", "params": {
		"height": [1.5, 0.5, 4.0, "m"], "angle": [45.0, 20.0, 70.0, "°"], "width": [2.5, 1.2, 6.0, "m"]}},
	"whale_tail": {"group": "dirt", "label": "Whale tail", "params": {
		"height": [1.4, 0.4, 3.5, "m"], "angle": [40.0, 15.0, 65.0, "°"], "tilt": [0.4, 0.0, 0.8, ""],
		"width": [2.5, 1.5, 6.0, "m"]}},
	"rollers": {"group": "dirt", "label": "Rhythm rollers", "params": {
		"count": [3.0, 1.0, 10.0, ""], "length": [4.0, 2.0, 8.0, "m"], "height": [0.6, 0.2, 1.5, "m"],
		"width": [2.5, 1.2, 6.0, "m"]}},
	"berm": {"group": "dirt", "label": "Berm", "params": {
		"radius": [10.0, 4.0, 25.0, "m"], "turn": [90.0, -180.0, 180.0, "°"], "bank": [50.0, 20.0, 70.0, "°"],
		"height": [2.0, 0.6, 4.0, "m"], "width": [1.5, 0.5, 4.0, "m"]}},
	# ---------------------------------------------------------------- wood you jump off
	"kicker": {"group": "wood_jump", "label": "Kicker", "params": {
		"height": [1.2, 0.3, 3.0, "m"], "angle": [35.0, 10.0, 60.0, "°"], "width": [2.0, 1.0, 4.0, "m"]}},
	"drop_deck": {"group": "wood_jump", "label": "Drop deck", "params": {
		"height": [1.5, 0.5, 8.0, "m"], "length": [4.0, 2.0, 10.0, "m"], "width": [2.0, 1.0, 4.0, "m"]}},
	"wood_landing": {"group": "wood_jump", "label": "Wooden landing", "params": {
		"height": [1.5, 0.5, 4.0, "m"], "angle": [35.0, 20.0, 50.0, "°"], "width": [3.0, 1.5, 5.0, "m"]}},
	# ---------------------------------------------------------------- wood you ride on
	"skinny": {"group": "wood_ride", "label": "Skinny", "params": {
		"length": [6.0, 2.0, 15.0, "m"], "width": [0.3, 0.1, 0.8, "m"], "height": [0.5, 0.1, 2.0, "m"]}},
	"ladder_bridge": {"group": "wood_ride", "label": "Ladder bridge", "params": {
		"length": [8.0, 2.0, 20.0, "m"], "width": [1.0, 0.5, 2.0, "m"], "height": [1.0, 0.3, 3.0, "m"]}},
	"a_frame": {"group": "wood_ride", "label": "A-frame", "params": {
		"length": [6.0, 3.0, 12.0, "m"], "width": [1.2, 0.5, 2.5, "m"], "height": [1.2, 0.4, 3.0, "m"]}},
	"wallride": {"group": "wood_ride", "label": "Wallride", "params": {
		"angle": [70.0, 45.0, 85.0, "°"], "height": [2.5, 1.0, 4.0, "m"], "length": [6.0, 2.0, 12.0, "m"]}},
	"wood_berm": {"group": "wood_ride", "label": "Wooden berm", "params": {
		"radius": [10.0, 4.0, 25.0, "m"], "turn": [90.0, -180.0, 180.0, "°"], "bank": [50.0, 20.0, 70.0, "°"],
		"height": [2.0, 0.6, 4.0, "m"], "width": [1.5, 0.5, 4.0, "m"]}},
	"seesaw": {"group": "wood_ride", "label": "See-saw", "params": {
		"length": [4.0, 2.0, 6.0, "m"], "width": [0.5, 0.3, 1.0, "m"], "height": [0.6, 0.3, 1.0, "m"]}},
	# ---------------------------------------------------------------- start / finish
	"tower": {"group": "start", "label": "Drop-in tower", "params": {
		"height": [5.0, 2.0, 10.0, "m"], "width": [2.5, 1.5, 4.0, "m"]}},
	"start_hut": {"group": "start", "label": "Start hut", "params": {}},
	"finish_arch": {"group": "start", "label": "Finish arch", "params": {}},
	"gate": {"group": "start", "label": "Gate", "params": {"width": [3.0, 1.5, 8.0, "m"]}},
	# ---------------------------------------------------------------- scenery
	"tree": {"group": "scenery", "label": "Tree", "params": {"variant": [0.0, 0.0, 3.0, ""], "scale": [1.0, 0.5, 2.0, "x"]}},
	"rock": {"group": "scenery", "label": "Rock", "params": {"variant": [0.0, 0.0, 4.0, ""], "scale": [1.0, 0.5, 2.0, "x"]}},
	"log": {"group": "scenery", "label": "Log", "params": {"variant": [0.0, 0.0, 0.0, ""], "scale": [1.0, 0.5, 2.0, "x"]}},
	"bush": {"group": "scenery", "label": "Bush", "params": {"variant": [0.0, 0.0, 2.0, ""], "scale": [1.0, 0.5, 2.0, "x"]}},
	"fence": {"group": "scenery", "label": "Fence", "params": {"length": [6.0, 2.0, 20.0, "m"]}},
	"sign": {"group": "scenery", "label": "Sign", "params": {"variant": [0.0, 0.0, 0.0, ""], "scale": [1.0, 0.5, 2.0, "x"]}},
	"flag": {"group": "scenery", "label": "Flag", "params": {"variant": [0.0, 0.0, 0.0, ""], "scale": [1.0, 0.5, 2.0, "x"]}},
}


## Parameter value for a piece, falling back to the catalog default and
## clamped to the catalog range.
static func param(piece: Dictionary, name: String) -> float:
	var spec: Dictionary = TYPES.get(String(piece.get("type", "")), {}).get("params", {})
	var p: Dictionary = piece.get("params", {})
	if not spec.has(name):
		return float(p.get(name, 0.0))
	var s: Array = spec[name]
	return clampf(float(p.get(name, s[0])), float(s[1]), float(s[2]))


static func defaults(type: String) -> Dictionary:
	var out := {}
	for k in TYPES.get(type, {}).get("params", {}):
		out[k] = TYPES[type]["params"][k][0]
	return out


static func in_group(group: String) -> Array:
	var out := []
	for t in TYPES:
		if TYPES[t]["group"] == group:
			out.append(t)
	return out
