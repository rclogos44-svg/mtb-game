"""Top-down preview of a map design: hillshaded terrain, 10 m contours, trail lines.

  python art/maps/preview.py art/maps/alpine_ridge.json out.png [carved]
"""
import sys

import numpy as np

import mapgen as mg

LINE_COL = {"black": (20, 20, 20), "red": (210, 40, 30), "blue": (30, 90, 220),
            "green": (30, 160, 60), "finish": (240, 200, 30), "link": (150, 60, 200)}


def render(H, grid, lines, path, scale=1, marks=()):
    gz, gx = np.gradient(H, grid.step)
    light = np.array([-0.5, 0.7, -0.5])
    n = np.stack([-gx, np.ones_like(H), -gz], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    shade = np.clip((n @ light) / np.linalg.norm(light), 0, 1)
    hmin, hmax = H.min(), H.max()
    t = (H - hmin) / (hmax - hmin)
    base = np.stack([0.35 + 0.45 * t, 0.45 + 0.35 * t, 0.30 + 0.45 * t], axis=-1)
    img = base * (0.35 + 0.75 * shade[..., None])
    c = np.mod(H, 10.0)
    img[(c < 0.6)] *= 0.75
    img = (np.clip(img, 0, 1) * 255).astype(np.uint8)
    if scale != 1:
        img = img.repeat(scale, 0).repeat(scale, 1)

    def dot(x, z, col, r):
        px = int((x - grid.x0) / grid.step * scale)
        pz = int((z - grid.z0) / grid.step * scale)
        img[max(pz - r, 0):pz + r + 1, max(px - r, 0):px + r + 1] = col

    for ln in lines:
        col = LINE_COL.get(ln.get("color", "black"), (0, 0, 0))
        for x, z in ln["pts"][::2]:
            dot(x, z, col, 1)
    for x, z, col in marks:
        dot(x, z, col, 3)
    mg.write_png(path, img)


if __name__ == "__main__":
    d = mg.load(sys.argv[1])
    grid = mg.Grid(d["extent"], d["grid"])
    nz = mg.Noise(d["seed"])
    H = mg.RECIPES[d["terrain"]["kind"]](d["terrain"], nz, grid.X, grid.Z)
    lines = [{"color": ln.get("color", "black"), "pts": mg.catmull(ln["pts"])} for ln in d["lines"]]
    lines.append({"color": "blue", "pts": mg.creek_path(d["terrain"])})
    print("height range", H.min(), H.max())
    for ln in d["lines"]:
        P = mg.catmull(ln["pts"])
        h = grid.sample(H, P[:, 0], P[:, 1])
        print(ln["id"], "len %.0f m  drop %.1f m  avg grade %.1f%%" % (len(P), h[0] - h[-1], 100 * (h[0] - h[-1]) / len(P)))
    render(H, grid, lines, sys.argv[2])
