# Redpine Freeride

Three connected downhill lines share a wooden start and finish. Each has 14 main jumps over about 2.34 km. A guided lap takes roughly 2½ minutes. Flow has rollers, tabletops and a final canyon gap. Pro adds technical doubles and steep fins. Freeride mixes hips, rock drops and whale tails.

**Start on Flow** by tapping LINE twice from Pro or pressing 2. Hold PEDAL, W or RT. On phones, pushing the left stick up also pedals, freeing your right thumb for HOP. Ride in landscape.

| Light | Action |
|---|---|
| Green • POP | Tap HOP, Space or A when the countdown says TAP HOP, ideally 15–30 m before the lip. ARMED confirms that the rider will load the suspension and release on the lip. |
| Red • ROLL | Keep riding without hopping. Keep your speed through the takeoff. |

The straight landing faces ease into curved runouts. A short landing against the front of a green gap causes a bail. Landing assist still helps match pitch. Line Guide steers through bends when you release steering and regulates approach speed while pedalling. Switch it off in Ride Menu for manual runs. Steer across to another line directly. The guide yields during the crossing and picks up the new line, including after a diagonal landing. For an assisted switch, use LINE or the menu at the start or when TRANSFER OPEN appears.

### Session controls

| Phone | Keyboard | Action |
|---|---|---|
| LINE or Ride Menu | 2 / 3 / 4 | Flow, Pro or Freeride |
| NEXT | Q | Select the next trick |
| TRICK | F | Tap for a single trick or hold to extend any trick. Release to recover. The rider automatically prepares to land. |
| Menu | Esc | Pause, pick kit colors, select a trick or toggle Line Guide |
| Set Marker / Retry Marker | M / V | Save a grounded approach with its speed and gear, then retry it |
| From Start | 1 / P | Clear the marker and score |
| Instant Replay | L | Watch the last 15 seconds at 0.75×. Tap From Start for up to three minutes of recorded riding, Angle to switch cameras and End Replay to resume. |
| CAM | C | Chase, side, orbit or helmet view |

Kit colors save locally on this device. Markers and replays last for the current session. Use NEXT or Q to cycle through five tricks. Hold TRICK or F to extend the pose. Release to start the recovery early.

Open **Menu → Customize** for the bike and rider colors. **Telemetry** toggles suspension readings and the desktop shortcut guide.

The Web export preset uses `web/play.html` as its loading screen. Keep the web directory next to the game directory when exporting. The same page supports the compressed engine and game data when used outside the export preset.

### Riding references

| Trick | What to look for |
|---|---|
| [Turndown whip](https://www.bikeradar.com/features/how-to-whip-like-brendan-fairclough) | The [hips and shoulders](https://www.youtube.com/watch?v=hihjJQPzABg) wind up, then the knees drive the bike sideways. The rider twists back before the rear wheel comes around. |
| [Tabletop](https://newsletter.reconmtb.com/p/how-to-lay-flat-tables-with-ease) | The knees fold together as the bike rolls nearly flat beneath the chest. |
| [Tuck no-hander](https://newsletter.reconmtb.com/p/tucknohander) | The bars come into the lap before the arms sweep out to shoulder height. The rider catches the grips before lowering the front wheel. |
| [Superman](https://riding.guide/superman-slow-motion-02.htm?cf=st) | The heels lift first, then the shoulders, hips and heels stretch into a nearly horizontal line while the hands stay on the grips. |
| [Can-can](https://www.youtube.com/watch?v=HXcmQfn4gEQ) | One foot rises over the top tube, kicks across and clears the frame again on the way back. The other stays on its pedal. |

The head leads [spins](https://www.youtube.com/watch?v=AhwwMspA0yI). The rider folds forward for [frontflips](https://www.youtube.com/watch?v=ovdZ8KOFFfM) and extends back for [backflips](https://www.youtube.com/watch?v=Sa0_sg4imqQ). The physics solver controls rotation and landing assist.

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
| 1 / P | | Restart Redpine |
| B | | Map builder |
| C | X | Camera: chase → side → orbit → helmet |
| T | Back | Slow motion |
| Right-drag, mouse wheel | | Look around, zoom |

On a phone or tablet, on-screen buttons appear instead (turn the phone
sideways): one joystick for the left thumb (it appears wherever the thumb lands), PEDAL / BRAKE / HOP / PUMP
with the right, and CAM and RESET along the top.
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
* The game fits the helmet in `game/scripts/full_face.gd`. The downhill version extends the chin guard and peak and adds a curved amber lens, nose bridge, seals and striped strap. The goggles follow the head bone through tricks and crashes.

## Tests

Run the new park test with landing assist enabled at 120 Hz. Each run checks all 14 touchdowns. The negative test verifies that rolling the first marked double cases the jump.

```bash
for lane in 0 1 2; do
  LANE=$lane godot --headless --path game --fixed-fps 120 -s tests/redpine.gd -- --touch
done
LANE=1 SKIP=1 godot --headless --path game --fixed-fps 120 -s tests/redpine.gd -- --touch
godot --headless --path game --fixed-fps 120 -s tests/session_test.gd -- --touch
godot --headless --path game --fixed-fps 120 -s tests/rodeo.gd -- --touch
godot --headless --path game --fixed-fps 120 -s tests/trick_hold.gd -- --touch
godot --headless --path game --fixed-fps 120 -s tests/whip_transfer.gd -- --touch
RELEASE=early godot --headless --path game --fixed-fps 120 -s tests/whip_transfer.gd -- --touch
godot --headless --path game --fixed-fps 120 -s tests/touch_test.gd -- --touch
```

The old terrain remains available to regression tests in `game/tests/physics_fixture.gd`. The playable scene only builds Redpine. The web preset excludes the retired courses and retains the builder's shared scenery kit.


```bash
godot --headless --path game -s tests/sim_test.gd
```

Rides the bike with an autopilot and checks: sag, standing still, pedalling up
to speed, crank cadence, steering and leaning, braking in a corner, hard
braking without an endo, a 1 m drop, a bunny hop, riding into a wall, knees
staying put while pedalling crouched, the rear wheel tracking the rollers, and
the whole trail (rock garden + jump) at three pedalling efforts.
`tests/feel_test.gd` checks the spin rule, sideways landings and skid turns, the landing assist and pumping.

## Tricks

* **Wheelie**: hold ↓ (with or without pedalling) to pull the front up, then
  balance it yourself: keep holding and it keeps rising until it loops out
  past the balance point (~35°); ease off ↓ to bring it down, or dab the rear
  brake (S) to snap the front down.
* **360 backflip** — Pull diagonally down on the phone stick or press ↓ with ← or → as you leave a big jump. Release early for one spin and flip. On longer jumps, hold through the first quarter of the move for a second rotation. Keep sideways input for a 720, keep down for a double backflip, or keep both for a 720 double backflip. Bias the stick toward either axis to change the bank. The rider automatically lines up for landing. Short jumps and late inputs use regular pitch and spin controls.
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
  lined up with the flight path and landing slope.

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
