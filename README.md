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
| R | Y | Reset |
| 2 / G, 1 | | Go to the top of the trail, back to the baseplate |
| 3 / P | | Top of the big slope line |
| C | X | Camera: chase → side (best for watching suspension) → orbit |
| T | Back | Slow motion |
| Right-drag, mouse wheel | | Look around, zoom |

On a phone or tablet, on-screen buttons appear instead (turn the phone
sideways): a d-pad for the left thumb (steer/spin, wheelie/flips), PEDAL / BRAKE / HOP with the right, and
CAM / TRAIL / BASE / RESET along the top. Several fingers work at once.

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
