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
		"height": [1.5, 0.3, 4.5, "m"], "angle": [40.0, 20.0, 55.0, "°"], "width": [3.0, 1.2, 6.0, "m"]}},
	"double": {"group": "dirt", "label": "Double", "params": {
		"height": [1.5, 0.3, 4.5, "m"], "angle": [40.0, 10.0, 70.0, "°"], "gap": [3.5, 0.5, 12.0, "m"],
		"land_height": [1.5, 0.3, 4.5, "m"], "land_angle": [40.0, 20.0, 55.0, "°"], "width": [2.5, 1.2, 6.0, "m"]}},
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
		"radius": [6.0, 3.0, 20.0, "m"], "turn": [90.0, -180.0, 180.0, "°"], "bank": [45.0, 15.0, 75.0, "°"],
		"width": [3.4, 2.0, 6.0, "m"]}},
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
