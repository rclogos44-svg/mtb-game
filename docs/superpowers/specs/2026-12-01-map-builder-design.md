# Map Builder: design

## Intent

The player wants to build their own riding maps inside the game, on a
computer: sculpt ground, draw trails, place jumps and wooden features, and
ride them straight away.

The heart of it is a trajectory that doesn't lie. While building the dirt
jump park, every prediction made with a formula (a point flying a parabola)
disagreed with what the bike actually did: the real bike came down 1.5-4 m
short depending on speed and pop, so a jump that looked fine on paper was
cased in the game. The player wants the preview to show where the bike's
**tyres** really go, so that a landing that looks right in the builder is
right when ridden.

## Goals

- A Builder mode inside the game (web and desktop builds), used with
  keyboard and mouse.
- Terrain you can sculpt with brushes, and trails you draw as paths.
- A large library of props: dirt jumps, wooden features (some to jump off,
  some to ride on), start/finish pieces, scenery.
- A ghost rider: the real bike physics, ridden from a spawn marker, pedalling
  flat out and popping every lip, with its front and rear tyre paths drawn
  over the map, redrawn after every change.
- Spawn markers to start test rides from, and one-key switching between
  building and riding.
- Saving, loading, export and import of maps.

## Non-goals (this version)

- Building on phones or tablets (the builder needs a mouse; touch players can
  still ride saved maps).
- Online sharing or multiplayer. Sharing is by exported file.
- Overhangs, caves or tunnels in terrain (it stays a height grid).
- Modelling your own shapes: pieces are parametric (you set sizes, not
  vertices).

## Anti-goals

- A trajectory preview that disagrees with the ride. If the ghost says a jump
  lands, riding it the same way must land it.
- Losing work (a closed tab, a crash, an accidental delete).
- A builder too slow to use on an ordinary laptop in the browser.

## Constraints

- Godot 4.4.1, GL Compatibility renderer, exported to the web (the playable
  artifact). Each published file must stay under ~15 MB, so the builder must
  add little to the download (procedural meshes, reuse of the existing
  Blender kits; no new large assets).
- The bike, its physics and its controls stay as they are (`bike.gd`); the
  ghost is a second instance of the same bike, not a re-implementation.
- Existing map tech to build on: heightfield collision (`HeightMapShape3D`)
  plus GPU-displaced terrain drawn from the same heights
  (`map_terrain_gpu.gdshader`, `TrailMap._terrain_gpu`), dirt/rock/grass
  masks, MultiMesh scenery, the Alpine kit meshes (trees, rocks, logs,
  bridge segments, start hut, finish arch, signs, flags).
- GDScript performance in the browser: edits must stay interactive.

## Approaches considered

1. **Builder mode inside the game (chosen).** The ghost is the real bike on
   the real ground; switching between building and riding is one key.
2. **A separate editor web page that exports maps to the game.** Easier UI
   work, but its trajectory would have to come from a formula, which is the
   lie the player wants gone, and testing means juggling two apps. Rejected.
3. **Godot's own editor with an add-on.** Powerful tools, but needs Godot
   installed and the source checked out, and isn't in the browser game.
   Rejected.

## The design

### Entering and modes

- A **Builder** entry on the start screen and a key (**B**) from anywhere in
  the game opens the map list: new map, open, import.
- Two modes, **Build** and **Ride**, toggled with **Tab**.
  - Build: the player's bike is frozen and hidden (no collision), a free
    camera flies over the plot, tools are active, the ghost runs.
  - Ride: the normal bike, camera and HUD. Number keys **1-9** teleport to
    spawn markers 1-9 (inside the builder they replace the area keys);
    **R** goes back to the last marker used.
- **Esc** leaves the builder (autosaving first).

### Camera and editing basics (Build)

- Fly camera: WASD to move, Q/E down/up, right-drag to look, wheel to zoom,
  Shift for speed, F to focus the selection.
- Click to select a piece, path point or marker; drag to move it over the
  ground; a ring handle rotates it; **R**otate by 15° steps with Shift;
  **Ctrl+D** duplicate, **Del** delete, **Ctrl+Z / Ctrl+Y** undo/redo
  (at least 100 steps, including brush strokes and path edits).
- An inspector panel shows the selected item's parameters as sliders with
  numbers (heights in m, angles in degrees).

### The plot

- New map: choose a size (100 x 150 m default, up to 200 x 300 m) and a base
  downhill slope (0-15%, default 4%).
- Terrain is a height grid at **0.5 m** spacing (precise shapes like lips are
  pieces, not terrain, so the grid can be coarse enough to edit live).
- Around the plot: open grass ground that is solid (as the dirt jump park now
  does), trees at the edges.

### Terrain tools

Brush tools with size (1-30 m) and strength:
raise, lower, smooth, flatten (to the height first clicked), slope (drag A to
B for an even incline) and paint (grass, dirt, rock, snow; looks only).
Collision and the drawn ground update together while dragging: rewrite the
affected rows of the height array and texture during the stroke, and rebuild
the `HeightMapShape3D` data when the stroke ends (and at most every 0.2 s
during it). A stroke is one undo step.

### Paths

- Click points on the ground to lay a trail; it is a smooth curve through
  them. Width 1.5-6 m. Points can be dragged, inserted and removed.
- A path shapes the terrain under it like the Alpine trails: carves into
  hillsides and fills dips to a smoothed grade, packs dirt (paint), and can
  bank its own corners (on/off, max bank angle).
- Pieces dropped on a path snap to it: centred, lined up with its direction,
  sitting on its surface.
- The ghost follows the path it starts on (see below).

### Pieces

Each piece is generated in the game from its parameters as a mesh plus
exact collision (dirt shapes as extruded profiles with sloped sides, as in
`art/maps/dj_park.py`; wood from boards and posts like the big line's
timber). Pieces sit on the terrain and follow its slope.

| Group | Pieces | Main parameters |
|---|---|---|
| Dirt | takeoff, landing, double (takeoff + gap + landing), table, step-up, step-down, hip (landing turned), spine, whale tail, rhythm rollers, berm | height, lip angle, width, gap, landing angle/length, turn, bank |
| Wood, jump off | kicker, drop deck, wooden landing | height, angle, length, width |
| Wood, ride on | skinny (beam), ladder bridge, A-frame, wallride, wooden berm, see-saw | length, width, height, angle |
| Start / finish | drop-in tower, start hut, finish arch, gates | height, width |
| Scenery | trees, rocks, logs, bushes, fences, signs, flags | placed one by one or with a scatter brush |

- Ride-on wood has exact, solid surfaces you can balance along. The see-saw
  is a hinged physics body that tips under the bike.
- Every jump piece records its lip (position, direction) so the ghost knows
  where to pop.

### The ghost rider

- A second `Bike` instance on its own collision layer: it collides with the
  terrain and pieces, not with the player's bike, and is invisible except
  for its traces.
- It starts at the **active spawn marker** (selectable; marker 1 by default)
  and rides with an autopilot: pedal flat out, steer along the path it
  starts on (or straight along the marker's heading if none), pop at every
  lip (hold the pop 6 m before the lip, release 0.35 m before it, as
  `tests/dj_first.gd` does).
- **Traces:** the contact points of the front and rear tyres every tick,
  drawn as two lines (on the ground: thin; in the air: bright, so each
  flight stands out). Each touchdown gets a mark: green on a landing's
  slope, amber on a knuckle or flat (short or long), red where the frame
  hit or the ghost crashed. A label gives the speed at each lip.
- **When it runs:** it restarts from the marker 0.3 s after any change and
  replays at about **6x** speed (`Engine.time_scale`; nothing else is moving
  in Build mode), so its lines draw in over a second or two. It stops at the
  end of the path, after 60 s of ride time, or when it crashes.
- **Speed of the replay:** 6x speed means about 720 physics ticks a second
  for one bike. If the browser can't keep up, the replay slows down rather
  than dropping accuracy (the physics step never changes, only how many run
  per frame); it must never take shortcuts that make it ride differently
  from the real bike.
- **Single-jump tuning:** with a jump selected, a "lip speed" slider launches
  the ghost from just before that takeoff at the chosen speed, to shape one
  jump quickly. The line ride from the marker remains the truth.
- **Honesty check:** the ghost is the same bike code with the same inputs,
  so riding the same way must land the same way. A test (below) enforces
  this.

### Spawn markers

- Place with the marker tool; each has a number (1-9) and a facing arrow.
- In Ride mode, number keys teleport there; the active marker is where the
  ghost starts.

### Saving

- Maps are JSON: format version, plot size and slope, height grid (stored as
  compressed deltas from the base slope), paint grid, paths, pieces with
  their parameters, markers, scenery.
- Stored under `user://maps/` (in the browser this is IndexedDB, kept
  between visits). A map list shows name, size and last edit.
- **Autosave** every 30 s and on every switch to Ride; **Ctrl+S** saves now.
- **Export** downloads the map file; **Import** opens a file picker (through
  the web JavaScript bridge in the browser build).

## Testing

- Piece generation: each piece's mesh and collision match its parameters
  (heights, angles, lip position).
- Terrain tools: a stroke changes collision and drawing identically; undo
  restores both exactly.
- Save/load: round trip gives an identical map.
- **Ghost honesty:** for a test map with a double, a hip and a drop, the
  ghost's touchdown points match a normal ride with the same inputs within
  0.3 m.
- Performance: a brush stroke and a ghost replay stay interactive on the
  200 x 300 m plot in the web build.

## Left to the builder

- The look of the UI panels and the exact icons.
- Default parameter values and slider ranges beyond those listed.
- How piece meshes are textured (reuse the terrain and timber materials).
- Exact scatter-brush densities and which kit meshes it picks.

## Calls made in this design (not discussed)

- Entry by key **B** and a start-screen button; **Tab** toggles Build/Ride;
  number keys mean spawn markers inside the builder.
- Terrain grid at 0.5 m; precise shapes are pieces.
- Plot sizes 100 x 150 m to 200 x 300 m, base slope 0-15%.
- Ghost replay at about 6x speed, restarting 0.3 s after a change.
- Phones can ride saved maps but not build them.
