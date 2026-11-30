"""Build a downhill map in Blender from its design file and export it for the game.

  /opt/tools/bpyenv/bin/python art/maps/build_map.py art/maps/alpine_ridge.json [--render out.png]

Writes, next to the game's other map assets (game/assets/maps/):
  <id>.glb          terrain chunks, trail treads (ribbons) and timber structures
  <id>_layout.json  lines, routes, signs, flags, checkpoints, scenery instances, colliders
  <id>_height.bin   carved heightfield (float32, divided by the grid step) for collision

Blender axes: the map's (x, z, up y) go to Blender (x, -z, y) so that glTF's
Y-up conversion lands them back on the game's (x, y, z).
"""
import math
import os
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
import mapgen as mg  # noqa: E402
from meshkit import clear_scene, material  # noqa: E402

OUT_DIR = os.path.join(HERE, "..", "..", "game", "assets", "maps")


def to_b(x, y, z):
    return np.stack([x, -z, y], axis=-1)


def grid_mesh(name, V, C, rows, cols, mat, skip_rows=None, quad_ok=None):
    """Mesh from a rows x cols vertex grid (V: (rows*cols, 3) in Blender axes),
    with per-vertex RGBA colours C. Quads between consecutive rows/cols."""
    r, c = np.meshgrid(np.arange(rows - 1), np.arange(cols - 1), indexing="ij")
    a = (r * cols + c).ravel()
    q = np.stack([a, a + cols, a + cols + 1, a + 1], axis=1)
    keep = np.ones(len(q), bool)
    if skip_rows is not None:
        sk = skip_rows[r.ravel()] | skip_rows[r.ravel() + 1]
        keep &= ~sk
    if quad_ok is not None:
        keep &= quad_ok
    q = q[keep]
    # triangulate along the shorter diagonal-agnostic split (fixed, so it matches the heightfield)
    tris = np.concatenate([q[:, [0, 1, 2]], q[:, [0, 2, 3]]])
    used = np.unique(tris)
    remap = np.full(rows * cols, -1)
    remap[used] = np.arange(len(used))
    tris = remap[tris]
    V = V[used]
    C = C[used]
    me = bpy.data.meshes.new(name)
    me.vertices.add(len(V))
    me.vertices.foreach_set("co", V.astype(np.float32).ravel())
    me.loops.add(tris.size)
    me.loops.foreach_set("vertex_index", tris.astype(np.int32).ravel())
    me.polygons.add(len(tris))
    me.polygons.foreach_set("loop_start", (np.arange(len(tris)) * 3).astype(np.int32))
    me.polygons.foreach_set("loop_total", np.full(len(tris), 3, np.int32))
    me.polygons.foreach_set("use_smooth", np.ones(len(tris), bool))
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    attr.data.foreach_set("color", C.astype(np.float32).ravel())
    me.color_attributes.active_color = attr
    me.update(calc_edges=True)
    me.validate()
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def terrain_masks(d, M):
    """Per-grid-point colour masks for the terrain shader: R unused (tread),
    G rock, B snow, A forest floor."""
    grid, H = M["grid"], M["H"]
    t = d["terrain"]
    nz = M["nz"]
    gz, gx = np.gradient(H, grid.step)
    slope = np.hypot(gx, gz)
    rock = mg.smoothstep(0.65, 1.0, slope) + 0.6 * mg.smoothstep(0.3, 0.8, nz.fbm(grid.X / 9.0, grid.Z / 9.0, 3)) \
        * mg.smoothstep(t["treeline"] + 10, t["treeline"] + 40, H)
    rock = np.clip(rock, 0, 1)
    snow = mg.smoothstep(t["snowline"] - 6, t["snowline"] + 10, H + 6 * nz.fbm(grid.X / 25, grid.Z / 25, 2)) * (1 - 0.7 * rock)
    forest = mg.smoothstep(-0.05, 0.2, nz.fbm(grid.X / 120.0, grid.Z / 120.0, 3) + 0.15) * \
        (1 - mg.smoothstep(t["treeline"] - 16, t["treeline"] - 4, H))
    C = np.stack([np.zeros_like(H), rock, snow, forest], axis=-1)
    return np.clip(np.round(C * 255), 0, 255).astype(np.uint8)


def ribbon_objects(M, mat):
    objs = []
    for ln in M["lines"]:
        r = M["ribbons"][ln.id]
        rows, cols = r["X"].shape
        V = to_b(r["X"], r["Y"], r["Z"]).reshape(-1, 3)
        C = np.stack([r["track"], r["rock"], np.zeros_like(r["track"]), np.zeros_like(r["track"])], axis=-1).reshape(-1, 4)
        objs.append(grid_mesh("Trail_" + ln.id, V, C, rows, cols, mat, skip_rows=r["skip"]))
    return objs


def wood_objects(M, timber, timber_dark):
    """Timber decks for the wooden drops: planks across a 2.4 m deck that follows the
    takeoff profile, stringers under the edges, posts down to the ground."""
    objs = []
    grid, H = M["grid"], M["H"]
    for ln in M["lines"]:
        for w in ln.wood:
            if w["kind"] != "deck":
                continue
            idx = np.arange(w["i0"], w["i1"] + 1)
            y = np.array(w["y"])
            P, N = ln.P[idx], ln.N[idx]
            hw = 1.2
            verts, faces, mats = [], [], []

            def quad(a, b, c, dd, m):
                k = len(verts)
                verts.extend([a, b, c, dd])
                faces.append((k, k + 1, k + 2, k + 3))
                mats.append(m)

            def box(c, u, v, w_, m):
                c, u, v, w_ = map(np.asarray, (c, u, v, w_))
                p = [c + sx * u + sy * v + sz * w_ for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
                for f in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
                    quad(*[p[i] for i in f], m)

            def B(x, yy, z):
                return np.array([x, -z, yy])

            step = 0.3
            s_rel = (idx - idx[0]) * mg.DS
            n_pl = int(s_rel[-1] / step)
            for k in range(n_pl):
                s_mid = (k + 0.5) * step
                i = int(round(s_mid / mg.DS))
                i = min(i, len(idx) - 1)
                c = P[i]
                yy = y[i] - 0.04
                t3 = np.array([ln.T[idx[i], 0], -ln.T[idx[i], 1], 0.0])
                n3 = np.array([N[i, 0], -N[i, 1], 0.0])
                dy = (y[min(i + 1, len(y) - 1)] - y[max(i - 1, 0)]) / (2 * mg.DS)
                t3 = (t3 + np.array([0, 0, dy])) / math.sqrt(1 + dy * dy)
                box(B(c[0], yy, c[1]), n3 * (hw + (0.03 if k % 3 else -0.02)), t3 * 0.135, np.array([0, 0, 0.04]), 0)
            for side in (-1, 1):
                for i in range(0, len(idx) - 4, 4):
                    a = P[i] + N[i] * side * (hw - 0.15)
                    b = P[i + 4] + N[i + 4] * side * (hw - 0.15)
                    c = 0.5 * (a + b)
                    t3 = np.array([b[0] - a[0], -(b[1] - a[1]), y[i + 4] - y[i]]) * 0.5
                    box(B(c[0], 0.5 * (y[i] + y[i + 4]) - 0.2, c[1]), np.array([N[i, 0], -N[i, 1], 0]) * 0.06, t3,
                        np.array([0, 0, 0.12]), 1)
                for i in range(0, len(idx), 6):
                    a = P[i] + N[i] * side * (hw - 0.15)
                    g = float(grid.sample(H, np.array([a[0]]), np.array([a[1]]))[0]) - 0.3
                    top = y[i] - 0.3
                    if top - g < 0.15:
                        continue
                    box(B(a[0], 0.5 * (top + g), a[1]), np.array([0.08, 0, 0]), np.array([0, 0.08, 0]),
                        np.array([0, 0, 0.5 * (top - g)]), 1)
            me = bpy.data.meshes.new("Wood_%s_%d" % (ln.id, w["i0"]))
            me.from_pydata([tuple(v) for v in verts], [], faces)
            me.materials.append(timber)
            me.materials.append(timber_dark)
            for p, m in zip(me.polygons, mats):
                p.material_index = m
            me.update()
            ob = bpy.data.objects.new(me.name, me)
            bpy.context.scene.collection.objects.link(ob)
            objs.append(ob)
    return objs


def main():
    path = sys.argv[1]
    d = mg.load(path)
    mid = os.path.splitext(os.path.basename(path))[0]
    M = mg.build(d)
    os.makedirs(OUT_DIR, exist_ok=True)
    mg.write_outputs(d, M, os.path.join(OUT_DIR, mid + "_layout.json"), os.path.join(OUT_DIR, mid + "_height.bin"))
    clear_scene()
    terrain_mat = material("MapTerrain", (0.4, 0.42, 0.3), roughness=0.95)
    trail_mat = material("MapTrail", (0.45, 0.33, 0.22), roughness=0.95)
    timber = material("Timber", (0.55, 0.40, 0.25), roughness=0.85)
    timber_dark = material("TimberDark", (0.33, 0.23, 0.14), roughness=0.9)
    # the terrain itself is drawn by the game from the heightfield (GPU displacement), with these masks
    terrain_masks(d, M).tofile(os.path.join(OUT_DIR, mid + "_mask.bin"))
    objs = ribbon_objects(M, trail_mat) + wood_objects(M, timber, timber_dark)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    out = os.path.join(OUT_DIR, mid + ".glb")
    bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_format="GLB", export_yup=True,
                              export_vertex_color="ACTIVE", export_normals=True)
    print("exported", out, len(objs), "objects")
    if "--render" in sys.argv:
        render(sys.argv[sys.argv.index("--render") + 1], M)


def render(path, M):
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("Cam")
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (0, -(-250), 520)
    cam.rotation_euler = (math.radians(38), 0, 0)
    cam.location = (0, 300, 560)
    cam.rotation_euler = (math.radians(30), 0, math.radians(180))
    cam_data.clip_end = 5000
    scene.camera = cam
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = 3.0
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = (math.radians(40), 0, math.radians(200))
    scene.collection.objects.link(so)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 16
    scene.render.resolution_x, scene.render.resolution_y = 1400, 900
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
