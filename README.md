# MTB Dirt Jump — bike, suspension and rider

First playable piece of the mountain bike sandbox: a 29" trail/enduro bike with
real suspension kinematics, a rider in a full-face helmet who pedals with the
cranks, a flat baseplate (plus rollers and a small drop), and a short trail:
a climb, a rock-garden descent and a tabletop jump with a long landing.

## Play it

1. Install **Godot 4.4** (standard build, not .NET): https://godotengine.org/download
2. Open Godot → **Import** → pick `game/project.godot` → **Edit**, then press **F5**.

| Keyboard | Controller | Action |
|---|---|---|
| W | RT | Pedal (shifts through a 12-speed 10–51 cassette by itself) |
| S | LT | Brake |
| A D / ← → | Left stick | Steer; in the air, spin |
| ↓ ↑ | Right stick | ↓ leans back: W + ↓ = wheelie (coasting: manual), in the air a backflip. ↑ in the air: frontflip |
| Space (hold, release) | A | Load the suspension, then pop a bunny hop |
| Shift / E | RB | Pump: push on the back side of a roller or landing, let go up the next face |
| R | Y | Reset |
| 2 / G, 1 | | Go to the top of the trail, back to the baseplate |
| 3 / P | | Top of the big slope line |
| 4 | | Alpine Ridge (a whole downhill mountain, see below) |
| 5 / 6 / 7 | | Dirt jump park: top of the Pro / Mid / Flow line |
| C | X | Camera: chase → side (best for watching suspension) → orbit |
| T | Back | Slow motion |
| Right-drag, mouse wheel | | Look around, zoom |

On a phone or tablet, on-screen buttons appear instead (turn the phone
sideways): one joystick for the left thumb (it appears wherever the thumb lands), PEDAL / BRAKE / HOP / PUMP
with the right, and CAM / SLOPE / DJ PARK / ALPINE / BIG LINE / TRAIL / BASE / RESET along the top.
The joystick does the riding: left/right steer (spin in the air), down leans back (wheelie, backflip), up
pedals on the ground and throws a frontflip in the air. Still holding up as you leave a lip keeps it
pedalling, so a run-in never turns into an accidental frontflip: let it come back and push again to flip.
Several fingers work at once (`tests/touch_test.gd`).

A speedometer dial sits bottom right (on phones, under the info panel).

The panel in the corner shows live fork and shock travel, spring rate, air
pressure and leverage ratio.

## How the suspension works

* **Geometry** (`art/geometry.py`) defines the frame's hard points and solves
  the rear linkage: chainstay on a main pivot, seatstay link, rocker on the
  seat tube, and a coil shock running forward to a brace under the top tube.
  It writes `game/assets/geometry.json`, which both Blender and the game read,
  so the model and the physics always match.
  * Rear: 161 mm travel from a 210×55 coil shock, leverage 3.1 → 2.8 (progressive).
  * Front: 160 mm air fork, 65° head angle, 44 mm offset.
* **Wheels** (`game/scripts/bike.gd`): each wheel is a real unsprung mass
  (4.5 kg rear, 3.5 kg front) between the tyre (a ~120 N/mm spring) and the
  suspension, integrated in 8 substeps per physics tick. A fan of rays round
  the tyre finds the ground; each hit counts only as far as that point really
  touches the tyre, so rocks and roller edges are felt without flinging the bike.
* **Springs and dampers** (`game/scripts/suspension.gd`): coil spring with a
  progressive bottom-out bumper; air fork with positive and negative chambers;
  two-stage (low/high speed) compression and rebound damping.
* **Setup like a real bike**: spring rate and fork pressure are chosen from the
  rider's weight to hit 24 % rear / 17 % front sag (set firm, "pumped up"),
  with two volume tokens in the fork; damping is set as a
  fraction of critical. All exposed on the `Bike` node.
* **Wheels** (`game/scripts/bike.gd`): each wheel ray-casts the ground, models
  the tyre as a torus (so leaning is right), compresses the suspension through
  the linkage, and applies slip-angle cornering, rolling resistance, pedalling
  (power- and cadence-limited) and braking inside a friction circle. The rider
  modulates the brakes short of an endo or a skid and absorbs pitch.

## Rebuild the 3D models (optional)

The Blender files are in `art/` (`bike.blend`, `rider.blend`). Models are built
by scripts, so changes are repeatable:

```bash
cd art
python3 geometry.py                 # frame + linkage -> geometry.json
blender -b -P build_bike.py         # -> game/assets/bike.glb
blender -b -P build_rider.py        # -> game/assets/rider.glb (+ pedalling animation)
```

The pedalling animation is one crank revolution; the game seeks it to the
bike's real crank angle, so the feet stay locked to the pedals.

## Helmet

Built in `art/helmet.py` (run `HELMET_STAGE=blockout` to get the grey
silhouette-only version; `art/render_helmet.py` renders front/side/rear views).
Construction follows real full-face MTB helmets, read from the reference photos:

* **Shell** (IXS side/rear/top views): one moulded piece, longer than wide,
  flattened crown, small rear lip, coverage low behind the head, jawline
  rising toward the ear; black EPS liner and rubber trim at every edge.
* **Peak** (IXS top & 3/4, Fox): bolted at both temples and the centre, sweeps
  down at the sides, projects forward with a centre rib and two vent cut-outs.
* **Chin bar** (IXS 3/4 & side, Fox): wide and solid, flat front, level
  underside, large mouth opening backed by mesh with two moulded bars, side vents.
* **Vents** (IXS top, Fox, IXS rear): real openings - brow intakes under the
  peak, crown vents, rear exhausts, chin vents.
* Open eye port for separate goggles (none fitted), padding at the cheeks and
  neck, one restrained side graphic.

## Tests

```bash
godot --headless --path game -s tests/sim_test.gd
```

Rides the bike with an autopilot and checks: sag, standing still, pedalling up
to speed, crank cadence, steering and leaning, braking in a corner, hard
braking without an endo, a 1 m drop, a bunny hop, riding into a wall, knees
staying put while pedalling crouched, the rear wheel tracking the rollers, and
the whole trail (rock garden + jump) at three pedalling efforts.
`tests/feel_test.gd` checks the spin rule, sideways landings and skid turns, the landing assist and pumping.

## The trail

`game/scripts/trail.gd` builds a hill from a centre-line profile: climb at
~13 %, a flat top, a 3 m descent with a rock garden in its steep middle, a
run-in, a 1 m takeoff at 28°, a 2.6 m table, and a 30° landing that runs down
to the ground. Coasting rolls the table; a light pedal lands on the sweet spot;
flat-out overshoots to the bottom, like a real tabletop.

## Tricks

* **Wheelie**: hold ↓ (with or without pedalling) to pull the front up, then
  balance it yourself: keep holding and it keeps rising until it loops out
  past the balance point (~35°); ease off ↓ to bring it down, or dab the rear
  brake (S) to snap the front down.
* **Flips**: ↓ / ↑ in the air throw a backflip / frontflip (up to 4.5 rad/s, about 1.4 s per flip).
* **Spins**: ← / → in the air spin the bike (up to 3.8 rad/s, about 1.7 s for a 360); the camera keeps facing the direction of travel.
  A real spin is thrown off the lip: start it within ~0.2 s of leaving the ground for full speed.
  Started later there's nothing to push against, so it only turns slowly (at most ~1.1 rad/s).
* **Slides and skid turns**: land crossed up and the tyres skate sideways at reduced grip while the
  rider steers back in line, so you slide, straighten and ride away instead of crashing (only landing
  on your side or upside down is a crash). Full brake plus hard steer at speed locks the rear and swings
  it out about 30°, a skid turn; let go and it lines back up.
* **Pumping**: hold Pump on the back side of a roller or landing (the legs and arms straighten and push
  the bike down, about one extra body weight for one 0.4 s stroke) and let go up the next face (the legs
  bend and unweight it). Timed right it holds or gains speed through a roller line where coasting loses
  over half of it; pushing on the faces instead slows you. A rider still pumps a big jump's landing by instinct.
* **Landing assist**: hidden and gentle. In the air it predicts where you'll touch down; if that's flat
  ground (the flat past a landing, or a deck), and a proper landing slope is within 4 m along the line, it nudges the
  flight toward it by at most 1 m/s² (about the size of air drag). It does nothing over flat ground or when
  you're already coming down on a good landing.
* **Turning in a wheelie**: steer while on the back wheel and the rider
  turns with hips and shoulders, a smooth wide arc with no side-to-side wobble.
* Let go near the end: the rider spots the landing and stops the rotation
  lined up with the flight path. The tabletop on the trail has enough air for
  a backflip, frontflip or 360 at a moderate pedal.

## The big line

`game/scripts/big_line.gd` builds a 90 m start tower on a 15% hillside, 200 m
out from the spawn, with eight features: dirt jumps J1-J5 and timber W1 (a
plank kicker), W2 (a deck on stilts that the hill falls away under, with a
small kick, onto a long matched landing) and W3 (a big plank kicker), then a
berm and run-out. Press 3 (or P) to drop in. Timber planks are real riding
surfaces (each a collision box along the curve), on posts down to the hill.

Ride it pedalling and pop every lip (hold Space up the takeoff, let go at the
top): every gap was sized by riding the line in the game that way until each
feature touched down a bit under halfway down its landing. Landings are long
(16-29 m, a few degrees shallower than the flight) so a short pop, no pop, or
even coasting with a pop all land every feature; the timber is 4 m wide. Gaps grow with speed, from 10.6 m to 33 m. The design lives in
`game/assets/big_line.json`, read by both the game and the blueprint
(`design/big_line_blueprint.html`).

## Alpine Ridge

Press 4 (or tap ALPINE). A full downhill map: a summit start hut, three lines
down a 1 km mountain, two transfers between them, and one shared finish
section through the forest to a finish arch. Pick a line by steering at the
start signs; signs at every split and merge name where each way goes, and a
sign 30 m before each jump or drop gives the speed range it lands at (with
or without a pop). Course flags in each line's colour mark the edges. The run
clock starts as you roll out of the start hut and stops under the arch; crash
and you're put back at the last checkpoint (every 40 m) you rode through.

| Line | Colour | Length | Features |
|---|---|---|---|
| Ridgeback | black (expert) | 776 m | summit rock garden, Summit Ledge drop, Notch Gap, Granite Garden, Shelf Step-down, Cornice Drop, Spine Gap, Saddle Rocks, Saddle Double, rollers |
| Marmot Meadows | blue (intermediate) | 992 m | switchbacks with berms, rollers, six tabletops (safe to case), a timber bridge over the creek |
| Scree Chute | red (advanced) | 896 m | scree rock garden, Talus Step-down, Boulder Drop, Timber Drop (a wooden deck on posts), Chute Rocks, Scree Double, Moraine Step-down, Last Gap |
| Cornice Cut | transfer | 154 m | off the ridge to the west, a step-down, rollers, joins Marmot Meadows |
| Hip Transfer | transfer | 178 m | off the ridge to the east, Transfer Gap, rollers, joins Scree Chute |
| Saddle to Finish | all lines | 278 m | rollers, berms, Saddle Table, Final Table, finish arch |

Berms are banked for riders carrying a good deal more than the design speed
(up to 44° on the blue line and the finish), and the steering knows about
banking: holding a turn on a berm wall corners far harder than on flat
ground, the way a berm should catch you, and the bike leans with the berm, sitting square to its surface.

All lines meet at the saddle and share the finish. Every route (each line,
and each line via a transfer) is ridden end to end by
`tests/alpine_ride.gd`: a test rider follows the line at the design speed,
pops each lip and checks every jump lands between the knuckle and the end of
the landing. It passes popping, not popping, and riding 8% faster.

### How the map is made

* `art/maps/alpine_kit.py` (Blender, scripted): the asset kit, 26 meshes:
  spruce, pine, young tree, wind-bent krummholz, dead snag, five boulders, two
  layered granite outcrops, a cliff face, a rock ledge, two junipers, grass
  tufts, deadfall, a timber bridge segment and crib pier, the start hut, the
  finish arch, a sign post, a course flag, a cairn and the distant peaks.
* `art/maps/alpine_ridge.json`: the design: the terrain recipe (ridge,
  valleys, summit, creek, treeline, snowline) and every line as control
  points plus features (position, height, lip angle, landing angle).
* `art/maps/mapgen.py`: turns the design into the map: carves the hillside to
  the trails (cut and fill banks, berms banked from the corner speed), shapes
  each jump on the slope and sizes its gap from a rider speed model (gravity,
  rolling resistance, drag, braking for corners, the speed a takeoff costs,
  fitted to the bike), scatters ~41,000 pieces of scenery by altitude, slope
  and forest cover clear of the trails, and places signs, flags, checkpoints,
  the start and the finish.
* `art/maps/build_map.py` (Blender): builds the trail treads and timber and
  writes `game/assets/maps/alpine_ridge.glb`, `_layout.json`, `_height.bin`
  and `_mask.bin`.
* `game/scripts/trail_map.gd`: loads it: the hillside is drawn on the GPU from
  the heightfield (the same one the collision uses), treads and timber collide
  exactly as drawn, scenery is instanced per 160 m chunk with draw distances
  per kind, tree trunks and big rocks near the trails are solid.

```bash
/opt/tools/bpyenv/bin/python art/maps/alpine_kit.py
/opt/tools/bpyenv/bin/python art/maps/build_map.py art/maps/alpine_ridge.json
godot --headless --path game --import
godot --headless --path game --fixed-fps 120 -s tests/alpine_ride.gd -- [route ...] [nopop|fast]
python3 art/maps/preview.py art/maps/alpine_ridge.json top_down.png
```

## Dirt jump park

Press 5, 6 or 7 for the top of the Pro, Mid or Flow line (on a phone, tap
DJ PARK; tap again for the next line). Each line has its own drop-in: Flow
off the 2.5 m main deck, Mid off a 5 m tower, Pro off a 7 m tower. The rule:
**pedal in from where you start, drop in, keep pedalling and pop every lip**,
and every jump lands cleanly; coast and you come up short on the first
double. The riding area falls away at 8%, and pumping a landing (any steep
face) gives back what the next lip costs.

| Line | Jumps |
|---|---|
| Pro Line (expert) | 7 m tower; P1-P4 doubles, lips 2.4-3.0 m at 40-42°, gaps 6-12 m, up to 2 s of air; the Big Hip (landing turned 35°), the Return Berm (145°, banked 48°) and six pump rollers back (pedal there, it climbs) |
| Mid Line (intermediate) | M1-M3 doubles, lips 1.6-1.9 m at 38-39°, a step-up onto a deck 0.5 m higher, a step-down off its end |
| Flow Line (beginner) | three tables you can case, rollers, one small double |
| Transfer | leave the Mid Line after M2, veer 22°, jump across, run down between the lines and into the Pro hip |

Landings are tall and steep with long sweeping transitions (up to 10 m
radius) so they don't crush the speed out. Each landing is placed where the
test rider's real launch off that lip comes down: `tests/alpine_ride.gd`
with `MAP=dj FULL=1` pedals every line flat out from the start, pops each lip
and records the launch, and the tuner feeds it back into `art/maps/dj_park.json`
(`launch`, `land_shift`) until every line lands clean. Pop off a lip steeper
than about 33° and the rider springs up rather than back along the tilted bike.

* `art/maps/dj_park.json`: the design; `art/maps/dj_park.py` builds the
  heightfield, masks, scenery, routes and `design/dj_park_plan.json`.
* `design/dj_park_blueprint.html`: the blueprint, drawn from that plan.
* `MAP=dj FULL=1 godot --headless --path game --fixed-fps 120 -s tests/alpine_ride.gd -- [pro|mid|flow|transfer]`

## Map builder

Press **B** (or **Build a map** on the start page) to build your own map on a
computer. The map list opens: make a new plot (50-200 m wide, 50-300 m
long, downhill slope 0-15%), open a saved one, or import a file.

* **Tab** switches between **Build** and **Ride**. In Ride, **1-9** take you
  to your spawn markers and **R** back to the last one. **Esc** leaves
  (it saves first).
* **Build**: fly with WASD, Q/E down/up, Shift faster, right-drag to look,
  wheel to move in and out.
  * **Sculpt**: raise, lower, smooth, flatten, slope (drag from A to B for
    an even incline) and paint (grass, dirt, rock, snow), size 1-30 m.
  * **Path**: click points to lay a trail; it's carved into the hill at an
    even grade, packed to dirt, and its corners bank by themselves.
  * **Props**: 31 pieces. Dirt: takeoff, landing, double, table, step-up,
    step-down, hip, spine, whale tail, rhythm rollers, berm. Wood to jump
    off: kicker, drop deck, wooden landing. Wood to ride on: skinny, ladder
    bridge, A-frame, wallride, wooden berm, see-saw (it tips). Start and
    finish: drop-in tower, start hut, finish arch, gate. Scenery: trees,
    rocks, logs, bushes, fences, signs, flags. Props dropped near a trail
    snap onto it. Select one to change its sizes in the inspector.
  * **Markers**: spawn points 1-9 with a direction arrow.
  * Select, drag to move, R rotates (Shift: 15°), Ctrl+D copies, Del
    deletes, F focuses, Ctrl+Z / Ctrl+Y undo and redo (200 steps).
* **The ghost rider**: a second copy of the real bike rides your map from
  the active marker, pedalling flat out along the trail and popping every
  lip, and draws where its **tyres** went: white rear, blue front, bright in
  the air. Each landing gets a disc (green clean, amber short or flat, red
  crash) and each lip its speed. It reruns a moment after every change, at
  6x speed: the physics step stays exactly 1/120 s (720 ticks a second at
  time scale 6), so it rides precisely as you would with the same inputs;
  on a slow computer the replay slows down rather than cutting corners.
  With a jump selected, **Test this jump at lip speed** launches it just
  before that lip at the speed you pick.
* Maps save in your browser (`user://maps/`) every 30 s and whenever you
  ride; **Export** downloads a `.mtbmap.json` file and **Import** loads one.

Code: `game/scripts/builder/` (`builder.gd` modes and tools, `builder_ui.gd`
panels, `builder_terrain.gd` heights and brushes, `builder_paths.gd`
trails, `piece_*.gd` the props, `builder_ghost.gd` the ghost,
`builder_storage.gd` saving). Tests:

```bash
godot --headless --path game --fixed-fps 120 -s tests/builder_test.gd
godot --headless --path game --fixed-fps 120 -s tests/builder_ghost_test.gd
godot --headless --path game --fixed-fps 120 -s tests/builder_mode_test.gd
```

`builder_ghost_test.gd` checks the ghost is honest: a normal bike ridden the
same way from the same marker touches down at the same points (within 0.3 m;
it measures 0.000 m).

## Slopestyle

Press **8** (on a phone, tap SLOPE) for the slopestyle course: one line down a
15% hillside, from a 9 m wooden drop-in tower to the finish arch.

| Feature | What it is |
|---|---|
| Opener | double, 6.0 m lip at 42°, 12 m gap, 7.5 m straight landing at 38° with a 6 m deck (about 44 km/h at the lip) |
| Big Step | double, 6.5 m lip at 43°, 20.5 m gap, 8.0 m straight landing at 38° with a 12 m deck; the hill steepens before it (about 52 km/h) |
| Timber Drop | 6.0 m wooden drop deck onto a 3.6 m straight landing at 28° with a 3 m deck |
| Canyon | double, 6.5 m lip at 44°, 13 m gap, 8.0 m straight landing at 38° with a 6 m deck (about 47 km/h) |
| Sky Deck | 6.0 m wooden drop deck onto a 3.6 m straight landing at 28° with a 3 m deck |
| Big Berm | dirt berm, 15 m radius, 2.6 m wall |
| Wall of Wood | wooden berm, 20 m radius, 3 m wall, turning 70° |
| Timber Turn | wooden berm, 2.4 m wall |
| The Big One | double, 7.0 m lip at 45°, 20.3 m gap, 9.0 m straight landing at 38° with a 9 m deck, then a steep run-out to the finish (about 53 km/h) |

No rollers, just jumps, drops and berms. **Pedal off the tower, keep
pedalling, pop every lip** and every jump and drop lands on its slope.

Every landing is straight (one even slope from knuckle to foot), with tall
takeoffs to match. There is room for error: each landing has a deck (a table
top reaching back from the knuckle toward the takeoff), so a jump that comes
up short lands on the deck and rolls on. Just before touchdown the rider
matches the bike to the landing's slope (so a straight landing isn't hit
nose-first), a hard landing that bottoms out on both wheels only scrapes the
frame, and the hidden landing assist nudges an overshoot back toward the
slope. The line is checked with four clean rides (full pedal, starting 0.5 m
back, pedalling at 70%, popping late) plus twelve sloppy ones that hit one
jump 12% too fast or 12% too slow: all sixteen ride to the finish. Some touch
down on a deck or right at a knuckle rather than on the slope, which the
check still counts as "short".

Berms are built like real ones (see the game brain's berm study): a concave
face, flat at the trail and near-vertical at the lip, the wall building up
before the turn and full height all the way round, with an earth bank behind
(dirt) or an open timber frame under a plank deck (wood). Drop decks have an
eased run-up with a long rounded crest, so nothing throws you before the edge.

It was built with the map builder's own pieces, and every gap was set by
the ghost rider: `tests/make_slopestyle.gd` lays the line out, rides it with
the ghost (the real bike) and moves each landing until four different rides
(setting off from different spots on the deck, pedalling full or a bit
less) all land clean. `-- check` re-rides the saved map the same way. The
map is `game/assets/builder_maps/slopestyle.json`; press **Tab** on it to
edit your own copy in the builder.

## Bails and speed

* Crash (frame hits the ground or a jump face, land more than ~60 deg off,
  end up upside down) and the rider bails: his skeleton becomes a ragdoll
  (capsules with real joint limits), the bike tumbles on, the camera follows
  him, and you're back at the last start after 3 s.
* Pedalling spins out at ~47 km/h; past that the rider tucks and coasts.
  Tucked, drag drops from CdA 0.55 to 0.36, so hills carry real speed.
* Sprinting: the rider drops into an attack posture (chest low, elbows out,
  hips forward over the cranks); the bike stays level.
* Steering: the bike turns where the bars point straight away (a yaw assist
  from the bicycle's steering geometry) while the tyres and lean catch up;
  a tap gives 0.35 g, held 0.85 g within 0.35 s. The bike only tips a little
  into turns (30% of the balance lean, at most 12°); the rider holds it up.
  Steering input eases in over ~0.15 s; the rider rides the turn with his
  body (hips to the inside, shoulders in, head turned toward the exit).
* Front-wheel-first and tail-first landings are ridden out; only landing
  sideways or upside down, or the frame staying on the ground, is a bail.
