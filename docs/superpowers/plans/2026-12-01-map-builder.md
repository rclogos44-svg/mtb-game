# Map Builder Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An in-game Builder mode where the player sculpts terrain, draws trails, places parametric jumps/wood/scenery, sees a ghost bike's real tyre paths, sets spawn markers, rides the map, and saves/exports it.

**Architecture:** A `Builder` node (entered with **B**) owns a `BuilderMap` (pure data: heights, paint, paths, pieces, markers), a `BuilderTerrain` (GPU-displaced drawing + `HeightMapShape3D` collision from the same heights, brush operations), a `PieceFactory` that turns a piece dictionary into mesh + collision, a `BuilderGhost` (a second real `Bike` on its own collision layer with an autopilot, drawing tyre traces), an undo stack, storage, and the UI. Everything a map is lives in `BuilderMap`, so save/load is `to_dict` / `from_dict`.

**Tech Stack:** Godot 4.4.1 GDScript, GL Compatibility, web export; existing `bike.gd`, `map_terrain_gpu.gdshader`, `assets/maps/alpine_kit.glb`.

**Spec:** `docs/superpowers/specs/2026-12-01-map-builder-design.md`

## Global Constraints

- Godot 4.4.1, GL Compatibility; must run in the web export; each published file < 15 MB (no new large assets; meshes are procedural or from `alpine_kit.glb`).
- `bike.gd` physics unchanged; the ghost is a `Main.make_bike()` instance.
- Terrain grid spacing 0.5 m. Plot sizes 100 x 150 m (default) up to 200 x 300 m; base slope 0-15% (default 4%).
- Brush size 1-30 m. Path width 1.5-6 m. Spawn markers numbered 1-9.
- Keys: **B** opens the builder, **Tab** Build/Ride, **1-9** teleport to markers (in Ride, inside the builder), **R** back to the last marker, **Esc** leave (autosaves), **Ctrl+Z / Ctrl+Y** undo/redo (≥ 100 steps), **Ctrl+D** duplicate, **Del** delete, **Ctrl+S** save, fly camera WASD / Q E / right-drag / wheel / Shift / F.
- Ghost: pedal flat out, pop held from 6 m before each lip to 0.35 m before it, restart 0.3 s after a change, replay at `Engine.time_scale = 6`, stop at path end, 60 s ride time, or crash. Never change the physics step to go faster.
- Touchdown marks: green on a landing's slope, amber on a knuckle or flat, red where the frame hit / crash.
- Autosave every 30 s and on every switch to Ride; maps stored under `user://maps/`.
- Tests are headless SceneTree scripts printing `PASS`/`FAIL` lines and `RESULT: OK` (pattern of `tests/sim_test.gd`), run with
  `godot --headless --path game --fixed-fps 120 -s tests/<file>.gd`.

## Review Focus

1. Brushing at the plot edge or with a 30 m brush must not index out of the height array or leave collision and drawing out of step → test in Task 2 (`edge stroke stays in bounds and matches`).
2. A map saved by this version and loaded after a plot-size change, or a hand-edited/older map file with missing keys, must load with defaults rather than crash → test in Task 1 (`loads a map with missing keys`).
3. The ghost starting with no marker placed, or a marker off the plot, must show a clear "place a spawn marker" state rather than error → test in Task 7 (`ghost without a marker does nothing`).
4. Undo after deleting a piece that the ghost path snapped to, and undo of a path edit, must restore the exact geometry (terrain carve included) → test in Task 3 (`undo restores a carved path exactly`).
5. Switching to Ride while the ghost is mid-replay must leave `Engine.time_scale` at 1.0 and the player bike solid and visible → test in Task 8 (`ride mode restores time scale and bike`).

---

## File Structure

All new code in `game/scripts/builder/`:

| File | Responsibility |
|---|---|
| `builder_map.gd` | `class_name BuilderMap` — the map as data; `to_dict()` / `from_dict()` |
| `builder_terrain.gd` | `class_name BuilderTerrain` — draws and collides the height grid; brush ops |
| `builder_undo.gd` | `class_name BuilderUndo` — command stack |
| `piece_catalog.gd` | `class_name PieceCatalog` — every piece type: group, parameters, defaults, ranges |
| `piece_factory.gd` | `class_name PieceFactory` — piece dict → `Node3D` with mesh, collision, lip info |
| `piece_profiles.gd` | `class_name PieceProfiles` — takeoff/landing/roller/berm profiles (port of `art/maps/dj_park.py`) |
| `builder_paths.gd` | `class_name BuilderPaths` — path curves, carving, snapping |
| `builder_ghost.gd` | `class_name BuilderGhost` — ghost bike, autopilot, traces, touchdown marks |
| `builder_camera.gd` | fly camera |
| `builder_storage.gd` | `class_name BuilderStorage` — save/list/load under `user://maps/`, export/import |
| `builder_ui.gd` | panels: tools, brush settings, palette, inspector, map list, status |
| `builder.gd` | `class_name Builder` — modes, tools, selection, markers, undo wiring, autosave |

Tests: `game/tests/builder_test.gd` (data, terrain, undo, pieces, paths, storage), `game/tests/builder_ghost_test.gd` (ghost honesty, ghost states), `game/tests/builder_mode_test.gd` (modes, markers, keys).

Modified: `game/scripts/main.gd` (B key, `get_builder()`), `game/scripts/hud.gd` (help line), `web/play.html`, `README.md`.

---

### Task 1: BuilderMap data and save/load

**Files:** Create `game/scripts/builder/builder_map.gd`, `game/tests/builder_test.gd`

**Interfaces — Produces:**
- `BuilderMap.new_plot(size_x: float, size_z: float, slope: float) -> BuilderMap` (static); grid spacing `STEP := 0.5`; `nx`, `nz` (points), `heights: PackedFloat32Array` (row-major z then x, metres, initialised to the base slope `-slope * z`), `paint: PackedByteArray` (0 grass, 1 dirt, 2 rock, 3 snow), `paths: Array[Dictionary]` (`{"pts": Array[Vector2], "width": float, "bank": bool, "max_bank": float}`), `pieces: Array[Dictionary]` (`{"type": String, "pos": Vector3, "yaw": float, "params": Dictionary, "id": int}`), `markers: Array[Dictionary]` (`{"n": int, "pos": Vector3, "yaw": float}`), `name: String`, `slope: float`.
- `height_at(x: float, z: float) -> float` (bilinear), `index(ix: int, iz: int) -> int`, `next_id() -> int`.
- `to_dict() -> Dictionary` (`"version": 1`; heights stored as base64 of float32 deltas from the base slope, zlib-compressed) and `static from_dict(d: Dictionary) -> BuilderMap` (missing keys → defaults).

- [ ] **Step 1: Write failing tests** in `builder_test.gd` (structure like `sim_test.gd`: `check(name, ok, detail)`, `RESULT:` line):
  `new plot has the right grid` (100 x 150 → `nx == 201`, `nz == 301`; `height_at(10, 100) ≈ -4.0` for slope 0.04),
  `save/load round trip is identical` (edit a few heights, paint, one path, one piece, one marker; `from_dict(to_dict())` equals the original field by field),
  `loads a map with missing keys` (`from_dict({"version": 1, "size": [100, 150]})` gives a valid plot with slope 0.04, no pieces).
- [ ] **Step 2:** run `godot --headless --path game --fixed-fps 120 -s tests/builder_test.gd` → FAIL (class not found).
- [ ] **Step 3:** implement `builder_map.gd`.
- [ ] **Step 4:** run → `RESULT: OK`.
- [ ] **Step 5:** commit `builder: map data and save/load`.

### Task 2: BuilderTerrain (drawing, collision, brushes)

**Files:** Create `builder_terrain.gd`; extend `builder_test.gd`

**Interfaces — Consumes:** `BuilderMap`. **Produces:**
- `BuilderTerrain` (extends `Node3D`): `bind(map: BuilderMap) -> void` builds GPU chunks (reuse `map_terrain_gpu.gdshader`; height texture `FORMAT_RF` values `heights / STEP`; mask texture from `paint`: R dirt, G rock, B snow) and a `StaticBody3D` with `HeightMapShape3D` (uniform scale `STEP`).
- `stroke(tool: String, at: Vector3, size: float, strength: float, extra := {}) -> Rect2i` applies one brush dab and returns the changed grid rect; tools `"raise"`, `"lower"`, `"smooth"`, `"flatten"` (`extra.height`), `"slope"` (`extra.from: Vector3, extra.to: Vector3`), `"paint"` (`extra.kind: int`). Falloff smoothstep from centre to radius; strength 0-1 = up to 0.25 m per dab.
- `refresh(rect: Rect2i, collision := true) -> void` updates texture rows and, if `collision`, the shape data. During a drag call `refresh(rect, false)` and `refresh(rect, true)` at most every 0.2 s and on release.
- `snapshot(rect: Rect2i) -> Dictionary` / `restore(snap: Dictionary) -> void` for undo.

- [ ] **Step 1: Failing tests:** `raise stroke lifts the ground and collision agrees` (after `stroke("raise", ...)` + `refresh`, a downward ray at the centre hits within 0.02 m of `map.height_at`), `flatten levels to the clicked height`, `slope makes an even incline` (heights along A→B are linear within 0.05 m), `paint marks dirt`, `edge stroke stays in bounds and matches` (30 m raise at a corner: no error, ray height matches at three points), `snapshot/restore puts heights back exactly`.
- [ ] **Step 2:** run → FAIL.
- [ ] **Step 3:** implement.
- [ ] **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: terrain drawing, collision and brushes`.

### Task 3: Undo stack and paths

**Files:** Create `builder_undo.gd`, `builder_paths.gd`; extend `builder_test.gd`

**Interfaces — Produces:**
- `BuilderUndo`: `push(do_fn: Callable, undo_fn: Callable, label: String) -> void` (runs `do_fn`), `undo() -> bool`, `redo() -> bool`, `LIMIT := 200`.
- `BuilderPaths`: `static sample(path: Dictionary, step := 0.5) -> PackedVector3Array` (Catmull-Rom through `pts`, y from terrain), `static carve(map: BuilderMap, path: Dictionary) -> Rect2i` (grade along the path = terrain smoothed over 8 m; within `width/2` set to grade (+ bank tilt on corners if `bank`, angle from curvature capped at `max_bank`), blend back to the hillside over `width/2 + 1.4 * |cut|`; paint dirt), `static nearest(path: Dictionary, p: Vector3) -> Dictionary` (`{"pos": Vector3, "dir": Vector3, "s": float}`) for snapping.
- Carving is applied on top of a stored pre-path terrain: `Builder` keeps `map.heights` as the sculpted base and recomputes carved terrain for all paths after any path or terrain edit (so deleting a path restores the hillside).

- [ ] **Step 1: Failing tests:** `undo and redo a raise stroke`, `undo limit is 200`, `path carves an even grade` (path across a 2 m bump: height along the centre changes ≤ 0.12 m per metre), `path paints dirt`, `pieces snap to a path` (`nearest` direction is the path tangent), `undo restores a carved path exactly` (add path, delete path, undo delete → heights identical to before delete).
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: undo stack and paths`.

### Task 4: Piece catalog and dirt pieces

**Files:** Create `piece_catalog.gd`, `piece_profiles.gd`, `piece_factory.gd`; extend `builder_test.gd`

**Interfaces — Produces:**
- `PieceCatalog.TYPES: Dictionary` — `type → {"group": String, "label": String, "params": {name: [default, min, max, unit]}}`. Groups `"dirt"`, `"wood_jump"`, `"wood_ride"`, `"start"`, `"scenery"`. Dirt types: `takeoff`, `landing`, `double`, `table`, `stepup`, `stepdown`, `hip`, `spine`, `whale_tail`, `rollers`, `berm`.
- `PieceProfiles`: `takeoff(h, ang) -> PackedVector2Array`, `landing(hk, ang) -> PackedVector2Array` (same shapes as `dj_park.py`: circular takeoff transition, knuckle flat 0.45 m + roll-over r 1.2 m + straight + sweeping transition r ≤ 10 m), `rollers(n, length, h)`.
- `PieceFactory.build(piece: Dictionary, map: BuilderMap) -> Node3D` — child `MeshInstance3D` (terrain shader, dirt mask) and `StaticBody3D` with `ConcavePolygonShape3D` from the same triangles; sits on `map.height_at` and follows the slope. Metadata `node.set_meta("lips", Array[Dictionary])` with `{"pos": Vector3, "dir": Vector3, "kind": "jump"|"drop"}` in world space, and `set_meta("landings", Array[Dictionary])` with `{"knuckle": Vector3, "dir": Vector3, "end": float}` for touchdown colouring.

- [ ] **Step 1: Failing tests:** `takeoff lip height and angle` (rays on a 1.8 m / 40° takeoff: top within 0.03 m of 1.8, slope over the last 0.3 m within 2° of 40°), `double has a gap and a landing` (ray at gap centre lower than lip by ≥ 0.5 m; knuckle height matches), `hip landing is turned` (landing `dir` rotated by the `turn` param), `berm banks to its angle`, `every dirt type builds with defaults` (loop `TYPES` in group dirt: node has mesh and collision), `lips metadata matches the mesh`.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: piece catalog and dirt pieces`.

### Task 5: Wood, start/finish and scenery pieces

**Files:** Modify `piece_catalog.gd`, `piece_factory.gd`; extend `builder_test.gd`

**Interfaces — Produces:** catalog types `kicker`, `drop_deck`, `wood_landing` (wood_jump); `skinny`, `ladder_bridge`, `a_frame`, `wallride`, `wood_berm`, `seesaw` (wood_ride); `tower`, `start_hut`, `finish_arch`, `gate` (start); `tree`, `rock`, `log`, `bush`, `fence`, `sign`, `flag` (scenery, meshes from `alpine_kit.glb`; trees/rocks get trunk/sphere colliders). `seesaw` is a `RigidBody3D` plank on a `HingeJoint3D` with limits ±15°. `tower` has a deck on top and `set_meta("spawn_hint", Vector3)`.

- [ ] **Step 1: Failing tests:** `skinny surface is solid and narrow` (ray hits at its width/2 - 0.05, misses at width/2 + 0.05), `wallride is steep and rideable` (surface normal angle = param), `seesaw tips under a weight` (drop a 90 kg box on one end: plank rotates > 5° within 1 s), `tower deck is at its height`, `every type in the catalog builds` (all groups).
- [ ] **Step 2:** run → FAIL. **Step 3:** implement (timber: boards along the length as in `big_line.gd`'s planks, posts to the ground). **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: wood, start and scenery pieces`.

### Task 6: Storage (save, list, export, import)

**Files:** Create `builder_storage.gd`; extend `builder_test.gd`

**Interfaces — Produces:** `BuilderStorage.save(map: BuilderMap) -> String` (path `user://maps/<slug>.json`), `list() -> Array[Dictionary]` (`{"name", "path", "size": Vector2, "modified": int}`, newest first), `load(path: String) -> BuilderMap`, `delete(path: String) -> void`, `export_file(map) -> void` (web: `JavaScriptBridge.download_buffer(bytes, name + ".mtbmap.json")`; desktop: write to `user://exports/`), `import_file(callback: Callable) -> void` (web: a hidden `<input type=file>` through `JavaScriptBridge`, reading text and calling `callback.call(BuilderMap)`; desktop: `FileDialog`).

- [ ] **Step 1: Failing tests:** `save then list shows the map`, `load returns an identical map`, `delete removes it`, `two maps with the same name get distinct files`.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: storage, export and import`.

### Task 7: Ghost rider

**Files:** Create `builder_ghost.gd`, `game/tests/builder_ghost_test.gd`

**Interfaces — Consumes:** `Main.make_bike(xform)`, `Bike.autopilot`, piece `lips`/`landings` metadata, `BuilderPaths.sample`. **Produces:**
- `BuilderGhost` (extends `Node3D`): `start(from: Transform3D, path: Dictionary, lips: Array, landings: Array) -> void` (empty `path` → ride straight along `from`'s heading), `stop() -> void`, `request_restart() -> void` (debounced 0.3 s), `running: bool`, `traces: {"front": PackedVector3Array, "rear": PackedVector3Array, "air": PackedByteArray}`, `touchdowns: Array[Dictionary]` (`{"pos": Vector3, "kind": "clean"|"short"|"crash", "lip_speed": float}`), `status: String` (`"no marker"`, `"riding"`, `"finished"`, `"crashed"`).
- Ghost bike: `collision_layer = 8`, `collision_mask = 1`; hidden visual; its wheel rays exclude the player bike.
- Autopilot: `pedal 1.0`, steer toward the point 4 + 0.5·v m ahead on the path, `hop` true while 0.35 m < distance-to-next-lip < 6 m along velocity; tyre contact points taken from the wheels' contact each physics tick.
- Touchdown kind: `crash` if the ghost bailed; `clean` if the first contact after a lip is ≥ 1.0 m past a landing knuckle and ≤ the landing's `end`; else `short`.
- Draws traces with an `ImmediateMesh` (rear white, front light blue; airborne segments brighter/thicker), touchdown marks as small discs green/amber/red, lip speed `Label3D`s.
- Speed: `Engine.time_scale = 6.0` while running in Build mode; restored to 1.0 on `stop()`.

- [ ] **Step 1: Failing tests:** `ghost honesty` (a test map with a double, a hip and a drop deck; ghost touchdowns vs a normal `Bike` ridden from the same marker with the same autopilot callable at `time_scale 1`: every touchdown within 0.3 m), `ghost reports a cased double as short` (double sized far too long), `ghost without a marker does nothing` (`status == "no marker"`, no error), `ghost restores time scale when stopped`, `restart is debounced` (three edits in 0.1 s → one restart).
- [ ] **Step 2:** run `godot --headless --path game --fixed-fps 120 -s tests/builder_ghost_test.gd` → FAIL. **Step 3:** implement. **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: ghost rider with real tyre traces`.

### Task 8: Builder mode, camera, selection, markers

**Files:** Create `builder.gd`, `builder_camera.gd`, `game/tests/builder_mode_test.gd`; modify `main.gd`

**Interfaces — Consumes:** everything above. **Produces:**
- `Main.get_builder() -> Builder`; action `"builder"` on key **B**; while the builder is open, area keys 1-7 are not handled by `Main` (`Builder` consumes 1-9).
- `Builder` (extends `Node3D`, placed at world origin `Vector3(0, 0, 4000)`): `open(map: BuilderMap)`, `close()`, `mode: String` (`"build"`/`"ride"`), `set_mode(m: String)`, `tool: String` (`"select"`, `"sculpt"`, `"path"`, `"piece"`, `"marker"`), `add_piece(type: String, pos: Vector3, yaw: float) -> int`, `remove_piece(id: int)`, `set_piece_param(id: int, name: String, value: float)`, `place_marker(n: int, pos: Vector3, yaw: float)`, `teleport_to_marker(n: int) -> bool`, `rebuild_piece(id: int)`, every edit through `BuilderUndo` and followed by `ghost.request_restart()`.
- Build mode: player bike frozen (`freeze = true`), hidden, `collision_layer = 0`; fly camera current; Ride mode: bike restored, chase camera current, ghost stopped. Mouse picking with a physics ray against layer 1 (ground and pieces); drag to move on the ground; ring handle / R key to rotate (15° with Shift); Ctrl+D, Del, F focus.

- [ ] **Step 1: Failing tests:** `B opens the builder`, `tab switches to ride and back`, `ride mode restores time scale and bike` (switch during a ghost replay: `Engine.time_scale == 1.0`, bike visible, `collision_layer == 1`), `number keys teleport to markers` (marker 2 placed → pressing `KEY_2` in ride puts the bike within 0.1 m of it), `R goes back to the last marker`, `add, change and undo a piece` (param change rebuilds; undo restores the old param), `esc closes and autosaves`.
- [ ] **Step 2:** run `... -s tests/builder_mode_test.gd` → FAIL. **Step 3:** implement. **Step 4:** run → OK; also run `tests/sim_test.gd` → `RESULT: OK` (nothing else broke).
- [ ] **Step 5:** commit `builder: modes, camera, selection and markers`.

### Task 9: UI panels and autosave

**Files:** Create `builder_ui.gd`; modify `builder.gd`, `hud.gd`; extend `builder_mode_test.gd`

**Interfaces — Produces:** top bar tabs **Sculpt / Path / Props / Markers / Ride ▶**; Sculpt panel (tool radio, size 1-30 m, strength sliders); Path panel (width, bank on/off, max bank, new/finish/delete path); Props palette grouped by `PieceCatalog` group with the label of each type; inspector (sliders from the catalog's param ranges, numeric field, copy/delete); ghost panel (active marker, status text, "lip speed" slider when a jump is selected: launches the ghost 8 m before that lip at the chosen speed); map list (new with size/slope, open, rename, delete, export, import); status line with key hints. Autosave every 30 s and on switch to Ride via `BuilderStorage.save`.

- [ ] **Step 1: Failing tests:** `inspector slider changes the piece` (set the `height` slider of a takeoff → piece rebuilt with the new lip height), `palette lists every catalog type`, `autosave after 30 s` (advance 31 s of process time: file exists in `list()`), `new map dialog makes the chosen size`.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** run → OK.
- [ ] **Step 5:** commit `builder: panels and autosave`.

### Task 10: Ship

**Files:** modify `web/play.html` (keys list: B builder, Tab, 1-9; a **Build** button next to Ride on the start screen that starts the game with `args: ["--builder"]`, which `main.gd` reads to open the builder's map list straight away), `README.md` (Map builder section), `game/export_presets.cfg` if new non-resource files are needed.

- [ ] **Step 1:** run all suites: `sim_test`, `tricks_test`, `builder_test`, `builder_ghost_test`, `builder_mode_test` → all `RESULT: OK`.
- [ ] **Step 2:** performance check in the web build: a 30 m brush drag on a 200 x 300 m plot and a ghost replay keep ≥ 30 fps in the browser smoke run (log `Engine.get_frames_per_second()`); web export, gzip pack, check `game.pck.gz.wasm` < 15 MB; browser smoke test (open, press B, place a takeoff, Tab, ride) with no console errors.
- [ ] **Step 3:** publish the game artifact; commit `builder: docs and web build`; push.
