"""Alpine Ridge asset kit, modelled procedurally in Blender (headless bpy).

Every asset is its own object, named, at the origin, exported together as
game/assets/maps/alpine_kit.glb; the game picks meshes out by name and
scatters them (MultiMesh) or places them along the trails.

Axes: Blender Z is up; +Y becomes the game's forward (-Z) after glTF export.
Things with a direction (bridge, signs, start ramp, finish arch) face +Y.

Run:  /opt/tools/bpyenv/bin/python art/maps/alpine_kit.py [--render preview.png]
"""
import math
import os
import random
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector, noise

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from meshkit import Part, clear_scene, material  # noqa: E402

OUT = os.path.join(HERE, "..", "..", "game", "assets", "maps", "alpine_kit.glb")

# ------------------------------------------------------------------ materials
clear_scene()


def srgb(name, color, **kw):
    """Colours below are picked as on screen (sRGB); Blender/glTF want linear."""
    return material(name, tuple(c ** 2.2 for c in color), **kw)


BARK = srgb("Bark", (0.20, 0.14, 0.10), roughness=0.95)
BARK_DEAD = srgb("BarkDead", (0.42, 0.40, 0.37), roughness=0.95)
NEEDLES = srgb("Needles", (0.11, 0.22, 0.13), roughness=0.9)
NEEDLES_DARK = srgb("NeedlesDark", (0.07, 0.16, 0.10), roughness=0.9)
GRANITE = srgb("Granite", (0.43, 0.43, 0.41), roughness=0.92)
GRANITE_DARK = srgb("GraniteDark", (0.31, 0.31, 0.30), roughness=0.92)
LICHEN = srgb("Lichen", (0.55, 0.53, 0.38), roughness=0.95)
JUNIPER = srgb("Juniper", (0.16, 0.25, 0.15), roughness=0.9)
GRASS = srgb("Grass", (0.46, 0.50, 0.26), roughness=0.95)
TIMBER = srgb("Timber", (0.55, 0.40, 0.25), roughness=0.85)
TIMBER_DARK = srgb("TimberDark", (0.33, 0.23, 0.14), roughness=0.9)
STEEL = srgb("Steel", (0.30, 0.31, 0.33), metallic=0.6, roughness=0.45)
BANNER = srgb("Banner", (0.90, 0.32, 0.14), roughness=0.7)
CLOTH_WHITE = srgb("ClothWhite", (0.92, 0.92, 0.90), roughness=0.8)
SNOW = srgb("Snow", (0.90, 0.92, 0.95), roughness=0.6)
FAR_ROCK = srgb("FarRock", (0.42, 0.45, 0.52), roughness=0.95)
FAR_GREEN = srgb("FarGreen", (0.25, 0.33, 0.30), roughness=0.95)
SIGN_FACE = srgb("SignFace", (0.95, 0.93, 0.86), roughness=0.8)
FLAG = srgb("Flag", (0.95, 0.85, 0.15), roughness=0.75)
ROOF = srgb("Roof", (0.25, 0.27, 0.30), roughness=0.7)

rng = random.Random(1907)


# ------------------------------------------------------------------ helpers
def ico(radius, subdiv=2):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    return bm


def displace(bm, amount, freq, seed, scale=(1, 1, 1), flatten_below=None, squash_top=None):
    off = Vector((seed * 13.1, seed * 7.7, seed * 3.3))
    for v in bm.verts:
        n = v.co.normalized() if v.co.length > 1e-6 else Vector((0, 0, 1))
        d = noise.fractal(v.co * freq + off, 0.5, 2.0, 3)
        v.co += n * d * amount
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
        if flatten_below is not None and v.co.z < flatten_below:
            v.co.z = flatten_below
        if squash_top is not None and v.co.z > squash_top:
            v.co.z = squash_top + (v.co.z - squash_top) * 0.35


def add_bm(part, bm, mat, smooth=False, matrix=None):
    if matrix is not None:
        bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
    part._merge(bm, mat, smooth=smooth)


def cone(r_bottom, r_top, z0, z1, seg=8, jitter=0.0, droop=0.0):
    bm = bmesh.new()
    ring_b, ring_t = [], []
    for i in range(seg):
        a = 2 * math.pi * i / seg + rng.uniform(-0.15, 0.15)
        rb = r_bottom * (1 + rng.uniform(-jitter, jitter))
        ring_b.append(bm.verts.new((rb * math.cos(a), rb * math.sin(a), z0 - droop * rng.uniform(0.5, 1.0))))
    tip = bm.verts.new((rng.uniform(-0.05, 0.05), rng.uniform(-0.05, 0.05), z1))
    for i in range(seg):
        bm.faces.new((ring_b[i], ring_b[(i + 1) % seg], tip))
    bm.faces.new(list(reversed(ring_b)))
    return bm


# ------------------------------------------------------------------ trees
def spruce(name, height, width, tiers, mat=NEEDLES, lean=0.0):
    p = Part(name)
    trunk_h = height * 0.25
    p.tube((0, 0, -0.3), (lean * height * 0.2, 0, height * 0.9), width * 0.07, width * 0.025, BARK, seg=7)
    for t in range(tiers):
        f = t / max(tiers - 1, 1)
        z0 = trunk_h + (height - trunk_h) * f * 0.82
        z1 = z0 + (height - trunk_h) / tiers * 1.9
        r = width * (1.0 - 0.82 * f)
        bm = cone(r, 0.05, z0, min(z1, height), seg=8, jitter=0.18, droop=r * 0.25)
        add_bm(p, bm, mat, matrix=Matrix.Translation((lean * z0 * 0.2, 0, 0)))
    return p.build()


def krummholz(name):
    """Wind-bent, stunted pine at the treeline: low, wide, flagged one way."""
    p = Part(name)
    p.tube((0, 0, -0.2), (0.5, 0.1, 1.4), 0.12, 0.05, BARK, seg=6)
    p.tube((0.1, 0, 0.3), (-0.7, 0.3, 0.8), 0.07, 0.03, BARK, seg=5)
    for i in range(6):
        c = Vector((rng.uniform(-0.6, 1.1), rng.uniform(-0.5, 0.5), rng.uniform(0.4, 1.5)))
        bm = ico(rng.uniform(0.45, 0.7), 1)
        displace(bm, 0.25, 1.3, i + 3, scale=(1.4, 1.0, 0.7))
        add_bm(p, bm, NEEDLES_DARK, matrix=Matrix.Translation(c))
    return p.build()


def snag(name):
    p = Part(name)
    p.tube((0, 0, -0.3), (0.1, 0.05, 6.5), 0.18, 0.04, BARK_DEAD, seg=7)
    for i in range(5):
        z = rng.uniform(2.0, 5.5)
        a = rng.uniform(0, 2 * math.pi)
        L = rng.uniform(0.6, 1.4) * (1.0 - z / 8.0)
        p.tube((0, 0, z), (math.cos(a) * L, math.sin(a) * L, z + L * 0.4), 0.05, 0.015, BARK_DEAD, seg=4)
    return p.build()


# ------------------------------------------------------------------ rocks
def boulder(name, size, seed, flat=0.55, mat=GRANITE):
    p = Part(name)
    bm = ico(1.0, 2)
    displace(bm, 0.28, 0.9, seed, scale=(size[0], size[1], size[2]), flatten_below=-size[2] * flat)
    add_bm(p, bm, mat)
    # a lichen patch on top
    bm2 = ico(1.0, 1)
    displace(bm2, 0.2, 1.4, seed + 50, scale=(size[0] * 0.55, size[1] * 0.5, size[2] * 0.25))
    add_bm(p, bm2, LICHEN, matrix=Matrix.Translation((size[0] * 0.1, 0, size[2] * 0.72)))
    return p.build()


def outcrop(name, length, height, seed):
    """Layered, tilted granite slabs: the ridge's rocky spine."""
    p = Part(name)
    r = random.Random(seed)
    for i in range(5):
        w = length * r.uniform(0.35, 0.65)
        d = length * r.uniform(0.2, 0.35)
        h = height * r.uniform(0.25, 0.45)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        for v in bm.verts:
            v.co.x *= w
            v.co.y *= d
            v.co.z *= h
            v.co += Vector((noise.noise(v.co * 1.7 + Vector((seed, i, 0))) * 0.25 * d,) * 3)
        tilt = Matrix.Rotation(r.uniform(-0.35, 0.35), 4, "Y") @ Matrix.Rotation(r.uniform(-0.25, 0.25), 4, "X")
        c = Vector((r.uniform(-0.3, 0.3) * length, r.uniform(-0.2, 0.2) * length, h * 0.4 + i * height * 0.14))
        add_bm(p, bm, GRANITE if i % 2 else GRANITE_DARK, matrix=Matrix.Translation(c) @ tilt)
    return p.build()


def cliff(name):
    """A big fractured rock face, 24 m wide and 14 m tall, for steep ground away from the lines."""
    p = Part(name)
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=24, y_segments=14, size=1.0)
    for v in bm.verts:
        x, y = v.co.x * 12.0, (v.co.y + 1.0) * 7.0
        # vertical face (XZ plane) leaning back, with strata and cracks
        top = 0.75 + 0.25 * noise.fractal(Vector((x * 0.15, 3.0, 2.0)), 0.6, 2.0, 3)
        y *= top + 0.25 * (1 - abs(x) / 12.0)
        depth = 2.4 * noise.fractal(Vector((x * 0.18, y * 0.22, 7.0)), 0.6, 2.1, 5)
        strata = 0.45 * math.sin(y * 1.3 + x * 0.12 + noise.noise(Vector((x * 0.2, 0, 1))) * 2.5)
        v.co = Vector((x, -y * 0.45 + depth + strata - abs(x) * 0.12, y))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add_bm(p, bm, GRANITE_DARK)
    return p.build()


def ledge(name):
    """A natural rock lip for drops: a shelf 4 m wide that the trail rolls off."""
    p = Part(name)
    r = random.Random(77)
    for i in range(4):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        for v in bm.verts:
            v.co.x *= r.uniform(1.0, 1.6)
            v.co.y *= r.uniform(0.6, 0.9)
            v.co.z *= r.uniform(0.5, 0.9)
            v.co += Vector((noise.noise(v.co * 2.1 + Vector((i, 3, 1))) * 0.18,) * 3)
        add_bm(p, bm, GRANITE if i % 2 else GRANITE_DARK,
               matrix=Matrix.Translation(((i - 1.5) * 1.15, r.uniform(-0.15, 0.15), -r.uniform(0.25, 0.45))))
    return p.build()


# ------------------------------------------------------------------ plants
def juniper(name, seed):
    p = Part(name)
    for i in range(3):
        bm = ico(1.0, 1)
        displace(bm, 0.3, 1.5, seed + i, scale=(rng.uniform(0.6, 0.9), rng.uniform(0.5, 0.8), 0.35))
        add_bm(p, bm, JUNIPER, matrix=Matrix.Translation((rng.uniform(-0.4, 0.4), rng.uniform(-0.3, 0.3), 0.15)))
    return p.build()


def grass_tuft(name):
    p = Part(name)
    bm = bmesh.new()
    for i in range(11):
        a = 2 * math.pi * i / 11 + rng.uniform(-0.2, 0.2)
        r0 = rng.uniform(0.02, 0.12)
        h = rng.uniform(0.25, 0.45)
        lean = rng.uniform(0.08, 0.2)
        base = Vector((math.cos(a) * r0, math.sin(a) * r0, -0.02))
        side = Vector((-math.sin(a), math.cos(a), 0)) * 0.025
        tip = base + Vector((math.cos(a) * lean, math.sin(a) * lean, h))
        v1, v2, v3 = bm.verts.new(base - side), bm.verts.new(base + side), bm.verts.new(tip)
        bm.faces.new((v1, v2, v3))
    add_bm(p, bm, GRASS)
    return p.build()


def log(name):
    p = Part(name)
    p.tube((-2.6, 0, 0.25), (2.6, 0.2, 0.3), 0.26, 0.2, BARK_DEAD, seg=9)
    p.tube((1.2, 0.1, 0.3), (1.8, 0.7, 0.6), 0.07, 0.03, BARK_DEAD, seg=5)
    return p.build()


# ------------------------------------------------------------------ built things
def bridge_segment(name):
    """2 m of timber bridge: stringers, 8 deck planks, posts and a handrail on both sides.
    Deck top at z = 0, 3 m wide (x), runs along +Y; tiles end to end."""
    p = Part(name)
    for i in range(8):
        y = -1.0 + 0.125 + i * 0.25
        p.box((rng.uniform(-0.02, 0.02), y, -0.03), (3.0, 0.23, 0.06), TIMBER if i % 3 else TIMBER_DARK)
    for x in (-1.2, -0.4, 0.4, 1.2):
        p.box((x, 0, -0.17), (0.12, 2.0, 0.22), TIMBER_DARK)
    for x in (-1.45, 1.45):
        p.box((x, -0.9, 0.5), (0.1, 0.1, 1.06), TIMBER_DARK)
        p.box((x, 0, 1.0), (0.08, 2.0, 0.09), TIMBER)
        p.box((x, 0, 0.55), (0.06, 2.0, 0.07), TIMBER)
    return p.build()


def bridge_pier(name):
    """A crib pier (stacked logs) to sit under the bridge where the gully is deep."""
    p = Part(name)
    for k in range(6):
        z = -k * 0.32 - 0.35
        if k % 2:
            p.tube((-1.4, -0.6, z), (1.4, -0.6, z), 0.15, mat=TIMBER_DARK, seg=7)
            p.tube((-1.4, 0.6, z), (1.4, 0.6, z), 0.15, mat=TIMBER_DARK, seg=7)
        else:
            p.tube((-1.2, -0.8, z), (-1.2, 0.8, z), 0.15, mat=TIMBER_DARK, seg=7)
            p.tube((1.2, -0.8, z), (1.2, 0.8, z), 0.15, mat=TIMBER_DARK, seg=7)
    return p.build()


def start_hut(name):
    """Start hut on the summit: a timber platform with a roof, banner frame and
    a short roll-in ramp facing +Y. Deck at z = 0."""
    p = Part(name)
    for x in (-2.6, 2.6):
        for y in (-2.6, 1.8):
            p.box((x, y, -1.0), (0.22, 0.22, 2.0), TIMBER_DARK)
            p.box((x, y, 1.4), (0.18, 0.18, 2.8), TIMBER_DARK)
    for i in range(18):
        p.box((0, -2.6 + 0.25 * i + 0.12, -0.04), (5.6, 0.23, 0.08), TIMBER if i % 4 else TIMBER_DARK)
    # roof
    p.box((0, -0.4, 2.95), (6.4, 5.4, 0.14), ROOF, rot=Matrix.Rotation(0.12, 4, "X"))
    # banner beam over the gate
    p.box((0, 1.8, 2.55), (5.4, 0.25, 0.7), BANNER)
    # gate posts with a timing beam
    for x in (-1.3, 1.3):
        p.box((x, 1.6, 0.55), (0.08, 0.08, 1.1), STEEL)
    p.box((0, 1.6, 1.1), (2.6, 0.06, 0.06), STEEL)
    return p.build()


def finish_arch(name):
    """Inflatable-style finish arch with a banner, 9 m wide, spanning the trail along +Y."""
    p = Part(name)
    pts = []
    for i in range(25):
        a = math.pi * i / 24
        pts.append((math.cos(a) * 4.6, 0, math.sin(a) * 4.4))
    p.polytube(pts, 0.42, BANNER, seg=12)
    p.box((0, 0, 3.4), (5.2, 0.35, 1.1), CLOTH_WHITE)
    for x in (-4.6, 4.6):
        p.tube((x, 0, -0.1), (x, 0, 0.3), 0.6, 0.5, BANNER, seg=12)
    return p.build()


def sign_post(name):
    """Trail sign: a post with an arrow board (face +Y). The board is a
    separate material so the game can colour it by difficulty."""
    p = Part(name)
    p.box((0, 0, 0.9), (0.12, 0.12, 2.0), TIMBER_DARK)
    bm = bmesh.new()
    poly = [(-0.55, 0), (0.35, 0), (0.6, 0.17), (0.35, 0.34), (-0.55, 0.34)]
    top = [bm.verts.new((x, 0.07, z + 1.45)) for x, z in poly]
    bot = [bm.verts.new((x, 0.13, z + 1.45)) for x, z in poly]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    for i in range(len(poly)):
        j = (i + 1) % len(poly)
        bm.faces.new((top[i], top[j], bot[j], bot[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    add_bm(p, bm, SIGN_FACE)
    return p.build()


def flag_marker(name):
    p = Part(name)
    p.tube((0, 0, -0.2), (0, 0, 2.2), 0.025, mat=STEEL, seg=6)
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in ((0, 0, 2.15), (0.55, 0.05, 1.98), (0, 0, 1.75))]
    bm.faces.new(vs)
    bm.faces.new(list(reversed([bm.verts.new(v.co) for v in vs])))
    add_bm(p, bm, FLAG)
    return p.build()


def cairn(name):
    p = Part(name)
    z = 0.0
    r = 0.55
    for i in range(6):
        bm = ico(1.0, 1)
        displace(bm, 0.15, 1.8, 200 + i, scale=(r, r * 0.9, r * 0.45))
        add_bm(p, bm, GRANITE if i % 2 else GRANITE_DARK, matrix=Matrix.Translation((rng.uniform(-0.05, 0.05), 0, z + r * 0.4)))
        z += r * 0.75
        r *= 0.82
    return p.build()


def backdrop():
    """Distant range: a ring of jagged peaks 1.6-2.4 km out, snow on the tops.
    One mesh, origin at the centre of the map."""
    p = Part("Backdrop")
    bm = bmesh.new()
    seg, rows = 160, 6
    grid = []
    for j in range(rows):
        row = []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            ridge = 0.5 + 0.5 * noise.fractal(Vector((math.cos(a) * 3, math.sin(a) * 3, 1.3)), 0.6, 2.1, 5)
            R = 1800 + 500 * (noise.noise(Vector((math.cos(a) * 2, math.sin(a) * 2, 5))) * 0.5 + 0.5)
            f = j / (rows - 1)
            h = (220 + 620 * ridge) * (1 - f) ** 0.8 if j < rows - 1 else -40
            rr = R + f * 900
            row.append(bm.verts.new((math.cos(a) * rr, math.sin(a) * rr, h - 30)))
        grid.append(row)
    snow_faces, rock_faces = [], []
    for j in range(rows - 1):
        for i in range(seg):
            a, b = grid[j][i], grid[j][(i + 1) % seg]
            c, d = grid[j + 1][(i + 1) % seg], grid[j + 1][i]
            f = bm.faces.new((a, d, c, b))
            (snow_faces if j == 0 and (a.co.z + b.co.z) * 0.5 > 520 else rock_faces).append(f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.normal_flip() if f.normal.dot(Vector((f.calc_center_median().x, f.calc_center_median().y, 0))) > 0 else None
    mi_snow, mi_rock, mi_green = p._mi(SNOW), p._mi(FAR_ROCK), p._mi(FAR_GREEN)
    vmap = {}
    for v in bm.verts:
        vmap[v] = p.bm.verts.new(v.co)
    for f in bm.faces:
        nf = p.bm.faces.new([vmap[v] for v in f.verts])
        zc = f.calc_center_median().z
        nf.material_index = mi_snow if zc > 470 else (mi_rock if zc > 160 else mi_green)
        nf.smooth = False
    bm.free()
    return p.build()


# ------------------------------------------------------------------ build + export
def build_all():
    objs = []
    objs.append(spruce("TreeSpruce", 9.0, 2.2, 7))
    objs.append(spruce("TreePine", 6.0, 1.8, 5, mat=NEEDLES_DARK, lean=0.15))
    objs.append(spruce("TreeYoung", 3.2, 1.1, 4))
    objs.append(krummholz("TreeKrummholz"))
    objs.append(snag("TreeSnag"))
    for i, s in enumerate([(0.9, 0.7, 0.55), (1.4, 1.0, 0.8), (0.6, 0.5, 0.4), (2.2, 1.6, 1.3), (1.1, 1.3, 0.9)]):
        objs.append(boulder("Boulder%d" % i, s, 11 + i * 5, mat=GRANITE if i % 2 == 0 else GRANITE_DARK))
    objs.append(outcrop("OutcropA", 6.0, 3.0, 31))
    objs.append(outcrop("OutcropB", 9.0, 4.5, 47))
    objs.append(cliff("CliffFace"))
    objs.append(ledge("RockLedge"))
    objs.append(juniper("Juniper0", 5))
    objs.append(juniper("Juniper1", 9))
    objs.append(grass_tuft("GrassTuft"))
    objs.append(log("Deadfall"))
    objs.append(bridge_segment("BridgeSegment"))
    objs.append(bridge_pier("BridgePier"))
    objs.append(start_hut("StartHut"))
    objs.append(finish_arch("FinishArch"))
    objs.append(sign_post("SignPost"))
    objs.append(flag_marker("FlagMarker"))
    objs.append(cairn("Cairn"))
    objs.append(backdrop())
    return objs


def export(objs):
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=OUT, use_selection=True, export_format="GLB",
                              export_apply=True, export_yup=True)
    print("exported", OUT, len(objs), "objects")


def render_preview(objs, path):
    """Lay the kit out on a grid and render it, to check it by eye."""
    import bpy as _b
    shown = [o for o in objs if o.name not in ("Backdrop",)]
    cols, cell = 6, 13.0
    for i, o in enumerate(shown):
        o.location.x += (i % cols) * cell
        o.location.y += (i // cols) * cell
    x = cols * cell
    scene = _b.context.scene
    cam_data = _b.data.cameras.new("Cam")
    cam = _b.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (x * 0.45, -x * 0.62, x * 0.62)
    cam.rotation_euler = (math.radians(52), 0, 0)
    cam_data.lens = 40
    scene.camera = cam
    sun = _b.data.lights.new("Sun", "SUN")
    sun.energy = 3.0
    so = _b.data.objects.new("Sun", sun)
    so.rotation_euler = (math.radians(50), 0, math.radians(30))
    scene.collection.objects.link(so)
    scene.render.engine = "BLENDER_EEVEE_NEXT" if hasattr(_b.types, "EEVEE_NEXT") else "CYCLES"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.render.resolution_x, scene.render.resolution_y = 1800, 700
    scene.world = scene.world or _b.data.worlds.new("W")
    scene.world.color = (0.6, 0.7, 0.85)
    scene.render.filepath = path
    _b.ops.render.render(write_still=True)


if __name__ == "__main__":
    objs = build_all()
    export(objs)
    if "--render" in sys.argv:
        render_preview(objs, sys.argv[sys.argv.index("--render") + 1])
