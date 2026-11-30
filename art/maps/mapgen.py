"""Downhill map generator (numpy). Reads a map design file (art/maps/<map>.json):
terrain recipe + trail lines (control points, features) and produces

  * the natural terrain, then the terrain carved to the trails (cut and fill,
    shoulders blending back into the hillside),
  * trail profiles: grade line along each line plus feature shapes (rollers,
    tables, doubles, step-downs, drops, rock gardens, berms from curvature),
  * a speed estimate along each line (gravity, rolling resistance, drag,
    braking for corners) used to size jumps and to steer the test rider,
  * scenery placement (trees, rocks, shrubs, grass) clear of the trails.

The Blender side (build_map.py) turns this into meshes; the game loads the
heightfield for collision and a layout file for lines, signs and scatter.
"""
import json
import math
import struct
import zlib

import numpy as np

G = 9.81


# ------------------------------------------------------------------ noise
class Noise:
    def __init__(self, seed):
        r = np.random.default_rng(seed)
        self.perm = r.permutation(256)
        self.perm = np.concatenate([self.perm, self.perm])
        self.vals = r.uniform(-1, 1, 256)

    def value(self, x, y):
        xi = np.floor(x).astype(np.int64)
        yi = np.floor(y).astype(np.int64)
        fx, fy = x - xi, y - yi
        ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        p = self.perm

        def h(i, j):
            return self.vals[p[(p[i & 255] + j) & 255]]

        a, b = h(xi, yi), h(xi + 1, yi)
        c, d = h(xi, yi + 1), h(xi + 1, yi + 1)
        return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy

    def fbm(self, x, y, octaves=4, lac=2.0, gain=0.5):
        s, a, f = 0.0, 1.0, 1.0
        for o in range(octaves):
            s = s + a * self.value(x * f + o * 17.3, y * f - o * 9.1)
            a *= gain
            f *= lac
        return s

    def ridged(self, x, y, octaves=4):
        s, a, f = 0.0, 1.0, 1.0
        for o in range(octaves):
            s = s + a * (1 - np.abs(self.value(x * f + o * 5.1, y * f + o * 3.7)))
            a *= 0.5
            f *= 2.0
        return s


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ terrain recipes
def terrain_alpine(t, nz, X, Z):
    """Ridge down the middle, valleys either side, walls at the edges, summit at the top,
    everything converging into a saddle and a forested run-out."""
    H = t["top"] - t["slope"] * Z
    rx = 15.0 * np.sin(Z / 150.0)
    dx = X - rx
    f0, f1 = t["ridge_fade"]
    lin = np.clip(1.0 - (Z - f0) / (f1 - f0), 0.0, 1.0)
    fade = lin * lin * (3 - 2 * lin) * 0.35 + lin * 0.65        # ridge sinks steadily into the saddle
    H -= fade * t["ridge_amp"] * (1.0 - np.exp(-(dx / t["ridge_width"]) ** 2))
    # below the saddle: a gentle bowl funnelling to the finish
    H -= (1.0 - fade) * 10.0 * (1.0 - np.exp(-(X / 260.0) ** 2))
    w0, w1, wh = t["walls"]
    H += wh * smoothstep(w0, w1, np.abs(X)) * (0.7 + 0.3 * nz.fbm(X / 90.0, Z / 90.0, 3))
    H += wh * 0.6 * smoothstep(-20, -160, Z)                     # back wall behind the summit
    sx, sz, sr, sh = t["summit"]
    H += sh * np.exp(-((X - sx) ** 2 + (Z - sz) ** 2) / sr ** 2)
    # rugged crest: rocky knobs along the ridge, strongest high up
    H += fade * 4.0 * np.exp(-(dx / 18.0) ** 2) * nz.ridged(X / 30.0, Z / 30.0, 3) * smoothstep(800, 100, Z)
    c = t["creek"]
    dc = dist_to_path(X, Z, creek_path(t))
    H -= c["depth"] * np.exp(-(dc / c["width"]) ** 2)
    # ground texture
    H += 3.5 * nz.fbm(X / 70.0, Z / 70.0, 4) + 0.8 * nz.fbm(X / 14.0, Z / 14.0, 2)
    return H


RECIPES = {"alpine": terrain_alpine}


def creek_path(t):
    return catmull(t["creek"]["pts"], 2.0)


def dist_to_path(X, Z, P):
    d = np.full(X.shape, 1e9)
    for (ax, az), (bx, bz) in zip(P[:-1], P[1:]):
        vx, vz = bx - ax, bz - az
        L2 = vx * vx + vz * vz
        tt = np.clip(((X - ax) * vx + (Z - az) * vz) / L2, 0, 1)
        d = np.minimum(d, np.hypot(X - ax - tt * vx, Z - az - tt * vz))
    return d


# ------------------------------------------------------------------ grid
class Grid:
    def __init__(self, ext, step):
        self.x0, self.z0 = ext["x0"], ext["z0"]
        self.step = step
        self.nx = int(round((ext["x1"] - ext["x0"]) / step)) + 1
        self.nz = int(round((ext["z1"] - ext["z0"]) / step)) + 1
        xs = self.x0 + np.arange(self.nx) * step
        zs = self.z0 + np.arange(self.nz) * step
        self.X, self.Z = np.meshgrid(xs, zs)          # [iz, ix]

    def sample(self, H, x, z):
        """Bilinear sample of grid H at points (x, z) (arrays)."""
        fx = np.clip((np.asarray(x) - self.x0) / self.step, 0, self.nx - 1.001)
        fz = np.clip((np.asarray(z) - self.z0) / self.step, 0, self.nz - 1.001)
        ix, iz = fx.astype(int), fz.astype(int)
        tx, tz = fx - ix, fz - iz
        a = H[iz, ix] * (1 - tx) + H[iz, ix + 1] * tx
        b = H[iz + 1, ix] * (1 - tx) + H[iz + 1, ix + 1] * tx
        return a * (1 - tz) + b * tz


# ------------------------------------------------------------------ curves
def catmull(points, ds=1.0):
    """Centripetal Catmull-Rom through 2D control points, resampled every ds metres."""
    P = np.asarray(points, float)
    P = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        n = max(int(np.linalg.norm(p2 - p1) * 4), 2)
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(P[-2])
    return resample(np.array(out), ds)


def resample(pts, ds):
    seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    n = int(s[-1] / ds) + 1
    si = np.linspace(0, s[-1], n)
    return np.stack([np.interp(si, s, pts[:, 0]), np.interp(si, s, pts[:, 1])], axis=1)


def tangents(P):
    d = np.gradient(P, axis=0)
    return d / np.linalg.norm(d, axis=1, keepdims=True)


def curvature(P, ds):
    T = tangents(P)
    dT = np.gradient(T, axis=0) / ds
    k = T[:, 0] * dT[:, 1] - T[:, 1] * dT[:, 0]           # signed: + turns left (towards -x when heading +z)
    return smooth(k, 6)


def smooth(a, r):
    if r <= 0:
        return a.copy()
    k = np.ones(2 * r + 1) / (2 * r + 1)
    pad = np.concatenate([np.full(r, a[0]), a, np.full(r, a[-1])])
    return np.convolve(pad, k, mode="valid")


# ------------------------------------------------------------------ png
def write_png(path, rgb):
    h, w, _ = rgb.shape
    raw = b"".join(b"\x00" + rgb[y].astype(np.uint8).tobytes() for y in range(h))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def load(path):
    with open(path) as f:
        return json.load(f)


# ------------------------------------------------------------------ trail lines
DS = 0.25                       # profile resolution along a line (m)
MASS, CRR, CDA = 90.0, 0.012, 0.45
K_DRAG = 0.5 * 1.2 * CDA / MASS
AIR_CDA = 0.5
PEDAL_TO, PEDAL_W = 7.0, 280.0
# takeoffs cost more than the climb (suspension, tyres, the rider's legs): fitted to the bike
RAMP_LOSS = 1.2
RAMP_KEEP = 0.85
GAP_MARGIN = 0.85              # the real bike flies a little shorter than the model without a pop
TROUGH = 1.1                    # gaps are dug at most this far below the lip-to-knuckle line
LAND_TARGET = 0.5              # design touchdown: this far down the landing
DESIGN_POP = 0.35               # m/s of pop the design assumes (half a pop)
HALF_WIDTH = {"black": 1.5, "red": 1.5, "blue": 1.8, "finish": 2.0, "link": 1.5}
SHOULDER = 3.6
SPEED_CAP = {"black": 14.5, "red": 13.5, "blue": 11.0, "finish": 12.5, "link": 13.0}
CORNER_G = {"black": 0.65, "red": 0.65, "blue": 0.8, "finish": 0.8, "link": 0.65}


class Line:
    def __init__(self, spec):
        self.spec = spec
        self.id = spec["id"]
        self.color = spec.get("color", "black")
        self.hw = spec.get("half_width", HALF_WIDTH.get(self.color, 1.6))
        self.P = catmull(spec["pts"], DS)
        self.n = len(self.P)
        self.s = np.arange(self.n) * DS
        self.T = tangents(self.P)
        self.N = np.stack([self.T[:, 1], -self.T[:, 0]], axis=1)     # right-hand normal (x, z)
        self.kappa = curvature(self.P, DS)
        self.feats = []          # sized features, for signs/tests/blueprint
        self.rough = np.zeros(self.n)
        self.rock = np.zeros(self.n)
        self.no_ribbon = np.zeros(self.n, bool)
        self.wood = []           # timber structures: {"kind", "i0", "i1", ...}

    def at(self, s):
        return int(np.clip(round(s / DS), 0, self.n - 1))

    def nearest(self, x, z):
        d = np.hypot(self.P[:, 0] - x, self.P[:, 1] - z)
        i = int(np.argmin(d))
        return i, float(d[i])


def _blend(a, b, w):
    return a * (1 - w) + b * w


def build_grades(lines, order, grid, H0):
    """Grade line of each line: the hillside under it, smoothed, mostly downhill,
    joined smoothly to the line it splits from and the line it merges into."""
    by = {ln.id: ln for ln in lines}
    for lid in order:
        ln = by[lid]
        g = grid.sample(H0, ln.P[:, 0], ln.P[:, 1])
        g = smooth(smooth(g, 60), 40)                 # ~15 m, then ~10 m
        # no climbs worth the name
        for i in range(1, ln.n):
            g[i] = min(g[i], g[i - 1] + 0.025 * DS)
        g = smooth(g, 20)
        sp = ln.spec
        if "from" in sp:
            par = by[sp["from"]]
            j, _ = par.nearest(*ln.P[0])
            ln.from_i = j
            w = smoothstep(0, 25, ln.s)
            g = _blend(par.grade[j] - (ln.s * 0.08), g, w)
        if "to" in sp or "merge" in sp:
            tgt = by[sp.get("to", sp.get("merge"))]
            j, _ = tgt.nearest(*ln.P[-1])
            ln.to_i = j
            L = ln.s[-1]
            w = smoothstep(L - 35, L, ln.s)
            g = _blend(g, tgt.grade[j] + (L - ln.s) * 0.08, w)
        ln.grade = g
        ln.surf = g.copy()


def speed_profile(ln, y, bank=None):
    """Rider speed along the line: rolls with gravity, rolling resistance and
    drag, capped by the line's speed and by corner grip (more on berms),
    braking ahead of corners at 3.5 m/s^2."""
    cap = ln.spec.get("speed_cap", SPEED_CAP.get(ln.color, 11.0))
    cg = CORNER_G.get(ln.color, 0.6)
    k = np.maximum(np.abs(ln.kappa), 1e-4)
    gl = cg * G
    if bank is not None:
        gl = gl + G * np.abs(bank) * 0.8
    vmax = np.minimum(np.sqrt(gl / k), cap)
    for i, vc in getattr(ln, "vcap", []):           # slow-down zones (drops)
        vmax[max(i - 8, 0):i + 9] = np.minimum(vmax[max(i - 8, 0):i + 9], vc)
    v = np.zeros(ln.n)
    v[0] = ln.spec.get("v0", 3.0)
    dy = np.gradient(y, DS)
    for i in range(1, ln.n):
        sn = -dy[i] / math.sqrt(1 + dy[i] ** 2)
        a = G * sn - (CRR + 0.06 * ln.rock[i]) * G - K_DRAG * v[i - 1] ** 2      # rock gardens drag
        if v[i - 1] < PEDAL_TO:                       # the rider pedals flat and uphill bits
            a += min(PEDAL_W / (MASS * max(v[i - 1], 1.0)), 1.5)
        v2 = max(v[i - 1] ** 2 + 2 * a * DS, 1.0)
        v[i] = min(math.sqrt(v2), vmax[i])
    for i in range(ln.n - 2, -1, -1):
        v[i] = min(v[i], math.sqrt(v[i + 1] ** 2 + 2 * 3.5 * DS))
    return v


def _interp_poly(poly, u):
    xs = np.array([p[0] for p in poly])
    ys = np.array([p[1] for p in poly])
    return np.interp(u, xs, ys)


def _arc(u, y, a0, a1, h, S):
    R = h / ((math.cos(a0) - math.cos(a1)) + S * (math.sin(a1) - math.sin(a0)))
    out = []
    for i in range(1, 25):
        a = a0 + (a1 - a0) * i / 24
        out.append((u + R * (math.sin(a) - math.sin(a0)), y + R * (math.cos(a0) - math.cos(a))))
    return out


def _flight(prof_u, prof_y, lip, ang, v, pop):
    th = math.radians(ang)
    vx = v * math.cos(th) - pop * math.sin(th)
    vy = v * math.sin(th) + pop * math.cos(th)
    x, y = lip
    t, dt = 0.0, 0.004
    k = 0.5 * 1.2 * AIR_CDA / MASS
    while t < 6.0:
        sp = math.hypot(vx, vy)
        vx -= k * sp * vx * dt
        vy -= (G + k * sp * vy) * dt
        x += vx * dt
        y += vy * dt
        t += dt
        if t > 0.06 and y <= np.interp(x, prof_u, prof_y):
            gs = math.degrees(math.atan2(np.interp(x - 0.1, prof_u, prof_y) - np.interp(x + 0.1, prof_u, prof_y), 0.2))
            return x, t, math.degrees(math.atan2(-vy, vx)), gs
    return 1e9, t, 0.0, 0.0


def place_jump(ln, f, v_design):
    """Takeoff / gap / landing on the line's grade (the big line's shapes).
    kind: double, table, stepdown, drop, wood_drop. With "gap": "auto" the
    gap is sized so the design speed (and half a pop) touches down
    LAND_TARGET of the way down the landing."""
    kind = f["t"]
    s0 = f["s"]
    g = ln.grade
    su = ln.s

    def ground(u):
        return float(np.interp(u, su, g))

    def slope(u):
        return (ground(u - 2) - ground(u + 2)) / 4.0          # positive downhill

    S_in = slope(s0 + 3)
    ang_abs = f["ang"] - math.degrees(math.atan(S_in))      # lip angle is given relative to the slope

    def shape(gap):
        S = S_in
        a0 = -math.atan(S)
        h = f["h"]
        P = [(s0 - 0.5, ground(s0 - 0.5)), (s0, ground(s0))]
        if kind in ("drop", "wood_drop"):
            # a built-up deck: eases from the slope up to a near-level lip over `run` metres
            run = f.get("run", 9.0)
            y0, y1 = ground(s0), ground(s0 + run) + h
            m0, m1 = -S * run, math.tan(math.radians(ang_abs)) * run
            A = []
            for k in range(1, 25):
                t = k / 24
                A.append((s0 + run * t, (2 * t ** 3 - 3 * t ** 2 + 1) * y0 + (t ** 3 - 2 * t ** 2 + t) * m0
                          + (-2 * t ** 3 + 3 * t ** 2) * y1 + (t ** 3 - t ** 2) * m1))
        else:
            hh = h
            for _ in range(3):                               # hit the asked lip height on the real grade
                A = _arc(s0, ground(s0), a0, math.radians(ang_abs), hh, S)
                err = h - (A[-1][1] - ground(A[-1][0]))
                hh += err
        P += A
        lip = P[-1]
        back = math.tan(math.radians(58))
        kn_u = lip[0] + gap
        # knuckle: "kdrop" below the lip (a double sits a little lower, a step-down well
        # lower), but always standing at least 0.8 m proud of the slope
        kn_y = max(lip[1] - f.get("kdrop", 0.4), ground(kn_u) + 0.8)
        if kind == "table":
            P.append((kn_u, kn_y))
        else:
            # the trough: never more than TROUGH below the line from lip to knuckle, so a
            # short landing is a rough ride out of a dip rather than a wall
            def floor(u):
                ln_y = lip[1] + (kn_y - lip[1]) * (u - lip[0]) / max(kn_u - lip[0], 1e-3)
                return max(ground(u), ln_y - TROUGH)
            ub = lip[0] + 0.05
            while lip[1] - (ub - lip[0]) * back > floor(ub) and ub < kn_u:
                ub += 0.05
            uf = kn_u - 0.05
            while kn_y - (kn_u - uf) * back > floor(uf) and uf > ub:
                uf -= 0.05
            if uf > ub + 0.1:
                for u in np.arange(ub, uf, 0.5):
                    P.append((u, floor(u)))
                P.append((uf, floor(uf)))
            else:                                  # faces meet: a v-shaped trough
                um = 0.5 * (ub + uf)
                P.append((um, max(floor(um), lip[1] - (um - lip[0]) * back)))
            P.append((kn_u, kn_y))
        # landing: flat knuckle top, roll-over, straight steep part, curve out
        Sl = max(slope(kn_u + 5), 0.0)
        tp = math.tan(math.radians(f["land_ang"]) + math.atan(Sl))   # landing angle relative to the slope
        KF, KR = 0.4, 1.4
        P.append((kn_u + KF, kn_y))
        for i in range(1, 8):
            x = KR * i / 7
            P.append((kn_u + KF + x, kn_y - tp * x * x / (2 * KR)))
        u1, y1 = kn_u + KF + KR, kn_y - tp * KR * 0.5
        Sk = max(slope(u1 + 6), 0.0)
        h1 = y1 - ground(u1)
        ht = 0.55 * h1
        ls = max((h1 - ht) / max(tp - Sk, 0.05), 0.0)
        for i in range(1, 5):
            x = ls * i / 4
            P.append((u1 + x, y1 - tp * x))
        ua, ya = u1 + ls, y1 - tp * ls
        l2 = 2 * ht / max(tp - Sk, 0.05)
        for i in range(1, 17):
            x = l2 * i / 16
            P.append((ua + x, ya - tp * x + (tp - Sk) * x * x / (2 * l2)))
        end = ua + l2
        return P, lip, kn_u, ua + l2 * 0.75, end

    def flown(gap, v, pop):
        P, lip, kn_u, land_end, end = shape(gap)
        pu = np.concatenate([su[su < P[0][0]], [p[0] for p in P], su[su > end + 0.5]])
        py = np.concatenate([g[su < P[0][0]], [p[1] for p in P], g[su > end + 0.5]])
        x, t, ta, gs = _flight(pu, py, lip, ang_abs, v, pop)
        return x, ta, gs, lip, kn_u, land_end

    # the climb up the takeoff costs speed: size for the speed at the lip
    _, lip0, *_ = shape(5.0)
    rise = max(lip0[1] - ground(s0), 0.0)
    v_app = v_design
    v_design = math.sqrt(max(RAMP_KEEP * v_app ** 2 - 2 * G * rise * RAMP_LOSS, 4.0))
    gap = f.get("gap", "auto")
    if gap == "auto":
        # touchdown minus target falls as the gap grows (except when a tiny gap
        # just slams into the landing's face): take the largest gap that still
        # carries the design speed to the target
        def miss(gp):
            x, ta, gs, lip, kn_u, land_end = flown(gp, v_design, DESIGN_POP)
            return x - (kn_u + LAND_TARGET * (land_end - kn_u))
        gp = 40.0
        while gp > 0.6 and miss(gp) < 0:
            gp -= 1.0
        lo, hi = gp, gp + 1.0
        for _ in range(14):
            mid = 0.5 * (lo + hi)
            if miss(mid) >= 0:
                lo = mid
            else:
                hi = mid
        gap = round(lo * GAP_MARGIN, 2)
    P, lip, kn_u, land_end, end = shape(gap)
    # stamp the shape into the surface
    i0, i1 = ln.at(P[0][0]), ln.at(end)
    poly_y = _interp_poly(P, su[i0:i1 + 1])
    if kind == "wood_drop":
        il = ln.at(lip[0])
        ln.wood.append({"kind": "deck", "i0": ln.at(s0), "i1": il, "y": poly_y[:il - i0 + 1].tolist()})
        ln.surf[i0:i1 + 1] = np.maximum(ln.surf[i0:i1 + 1], poly_y)
        ln.ribbon_override = getattr(ln, "ribbon_override", {})
        ln.ribbon_override.update({i: float(g[i]) for i in range(ln.at(s0), il + 1)})
    else:
        ln.surf[i0:i1 + 1] = np.maximum(ln.surf[i0:i1 + 1], poly_y)

    # windows: lip speeds (km/h) that land, no pop and a full pop
    def window(pop):
        ok = []
        for kmh in range(10, 81):
            x, ta, gs, *_ = flown(gap, kmh / 3.6, pop)
            lo_ok = lip[0] if kind == "table" else kn_u - 0.05     # a table's deck is safe to case
            if lo_ok <= x <= land_end and abs(ta - gs) < 22:
                ok.append(kmh)
        if not ok:
            return None
        # as approach speeds (what the speedo reads before the takeoff)
        return [int(round(3.6 * math.sqrt(((k / 3.6) ** 2 + 2 * G * rise * RAMP_LOSS) / RAMP_KEEP))) for k in (min(ok), max(ok))]

    rec = {"id": f.get("id", "%s_%d" % (kind, s0)), "name": f.get("name", kind.replace("_", " ").title()),
           "t": kind, "s": s0, "lip_s": round(lip[0], 2), "lip_h": f["h"], "ang": round(ang_abs, 1), "ang_rel": f["ang"], "gap": gap,
           "kn_s": round(kn_u, 2), "land_end": round(land_end, 2), "end_s": round(end, 2),
           "v_design": round(v_app * 3.6, 1), "v_lip": round(v_design * 3.6, 1), "rise": round(rise, 2), "win0": window(0.0), "win1": window(1.2)}
    ln.feats.append(rec)
    return rec


def place_feature(ln, f, v):
    t = f["t"]
    i = ln.at(f["s"])
    if t in ("double", "table", "stepdown", "drop", "wood_drop"):
        vd = v[ln.at(f["s"] + 6)]
        if "v_max" in f:
            vd = min(vd, f["v_max"])
            ln.vcap = getattr(ln, "vcap", [])
        rec = place_jump(ln, f, vd)
        if "v_max" in f:
            ln.vcap.append((ln.at(rec["lip_s"]), f["v_max"]))
            rec["v_max"] = round(f["v_max"] * 3.6)
        return rec
    if t == "rollers":
        L, h, n = f.get("len", 7.0), f.get("h", 0.7), f.get("n", 3)
        for k in range(n):
            a = ln.at(f["s"] + k * L)
            b = ln.at(f["s"] + (k + 1) * L)
            ph = (ln.s[a:b] - ln.s[a]) / L
            ln.surf[a:b] += h * 0.5 * (1 - np.cos(2 * np.pi * ph))
        rec = {"t": t, "s": f["s"], "end_s": f["s"] + n * L, "name": f.get("name", "Rollers")}
    elif t == "rocks":
        b = ln.at(f["s"] + f["len"])
        w = np.sin(np.linspace(0, np.pi, b - i)) ** 0.3
        ln.rough[i:b] = np.maximum(ln.rough[i:b], f.get("amp", 0.18) * w)
        ln.rock[i:b] = np.maximum(ln.rock[i:b], w)
        rec = {"t": t, "s": f["s"], "end_s": f["s"] + f["len"], "name": f.get("name", "Rock garden")}
    elif t == "bridge":
        b = ln.at(f["s"] + f["len"])
        y0, y1 = ln.surf[i], ln.surf[b]
        ln.surf[i:b + 1] = np.linspace(y0, y1, b - i + 1)
        # ease the trail onto and off the deck over 12 m, so there's no kink to launch off
        sl = (y1 - y0) / max(b - i, 1)
        E = int(12.0 / DS)
        for k in range(1, E):
            w = 1.0 - (k / E) ** 2 * (3 - 2 * k / E)
            if i - k >= 0:
                ln.surf[i - k] = _blend(ln.surf[i - k], y0 - sl * k, w)
            if b + k < ln.n:
                ln.surf[b + k] = _blend(ln.surf[b + k], y1 + sl * k, w)
        lo, hi = max(i - E, 0), min(b + E, ln.n - 1)
        ln.grade[lo:hi + 1] = ln.surf[lo:hi + 1]
        ln.no_ribbon[i + 2:b - 1] = True
        ln.wood.append({"kind": "bridge", "i0": i, "i1": b})
        rec = {"t": t, "s": f["s"], "end_s": f["s"] + f["len"], "name": f.get("name", "Bridge")}
    else:
        raise ValueError(t)
    ln.feats.append(rec)
    return rec


def banking(ln, v):
    mx = math.radians(ln.spec.get("max_bank", 44 if ln.color in ("blue", "finish") else 36))
    # banked for riders carrying a good deal more than the design speed: a berm
    # should catch you, not just match the speed you were "meant" to be doing
    vb = np.maximum(v * 1.35, 7.0)
    beta = np.arctan(vb ** 2 * np.abs(ln.kappa) / G) * ln.spec.get("bank_gain", 1.0)
    beta = np.where(np.abs(ln.kappa) > 1 / 80.0, beta, beta * 0.3)
    beta = smooth(np.minimum(beta, mx), 24)
    return np.tan(beta) * np.sign(ln.kappa)


# ------------------------------------------------------------------ carving
FLAT = 2.7          # terrain held flat (and sunk) this far beyond the tread edge
SINK = 0.22


def carve(lines, grid, H0, pad=None):
    """Cut and fill the hillside to the trails: flat and sunk under each tread
    (the ribbon sits on top), then a bank back up/down to the hillside."""
    dmin = np.full(H0.shape, 1e9)
    tgt = np.zeros(H0.shape)
    width = np.zeros(H0.shape)
    keep = np.zeros(H0.shape, bool)       # bridges: leave the gully alone
    st = grid.step
    for ln in lines:
        reach = ln.hw + SHOULDER + 30.0
        r = int(reach / st) + 1
        for i in range(0, ln.n, 4):
            cx, cz = ln.P[i]
            ix, iz = int((cx - grid.x0) / st), int((cz - grid.z0) / st)
            a0, a1 = max(iz - r, 0), min(iz + r + 1, grid.nz)
            b0, b1 = max(ix - r, 0), min(ix + r + 1, grid.nx)
            X = grid.X[a0:a1, b0:b1] - cx
            Z = grid.Z[a0:a1, b0:b1] - cz
            al = X * ln.T[i, 0] + Z * ln.T[i, 1]
            o = X * ln.N[i, 0] + Z * ln.N[i, 1]
            d = np.hypot(al, o)
            sel = (np.abs(al) <= 0.75) & (d < dmin[a0:a1, b0:b1]) & (np.abs(o) < reach)
            if ln.no_ribbon[i]:
                sel &= np.abs(o) < ln.hw + 1.0
                keep[a0:a1, b0:b1] |= sel
                dmin[a0:a1, b0:b1] = np.where(sel, d, dmin[a0:a1, b0:b1])
                continue
            oc = np.clip(o, -ln.hw - 1.0, ln.hw + 1.0)
            t = ln.grade[i] + ln.bank[i] * oc
            dm = dmin[a0:a1, b0:b1]
            dm[sel] = d[sel]
            tg = tgt[a0:a1, b0:b1]
            tg[sel] = t[sel]
            wd = width[a0:a1, b0:b1]
            wd[sel] = ln.hw
            kp = keep[a0:a1, b0:b1]
            kp[sel] = False
    H = H0.copy()
    m = (dmin < 1e8) & ~keep
    diff = np.abs(H0 - tgt)
    flat = width + FLAT
    bank = flat + 1.0 + diff * 1.4          # ~35 deg cut/fill banks
    w = 1.0 - smoothstep(flat, bank, dmin)
    sink = SINK * (dmin < flat)
    H[m] = _blend(H0[m], tgt[m] - sink[m], w[m])
    if pad is not None:
        # start area: a level pad for the start hut and the first metres of trail
        px, pz, py, r, tx, tz, sx, sz = pad
        dp = np.hypot(grid.X - px, grid.Z - pz)
        wp = 1.0 - smoothstep(r, r + 6.0 + abs(float(np.max(H0[dp < r + 1])) - py) * 1.4, dp)
        wp *= 1.0 - smoothstep(-3.0, 1.0, (grid.X - sx) * tx + (grid.Z - sz) * tz)   # not over the trail ahead
        H = _blend(H, py - SINK, wp)
    return H, dmin


# ------------------------------------------------------------------ ribbons
PRIORITY = {"finish": 3, "black": 2, "red": 2, "blue": 2, "link": 1}


def ribbon_offsets(hw):
    core = list(np.linspace(-hw, hw, 7))
    sh = [0.35, 0.9, 1.7, 2.6, SHOULDER]
    return np.array([-hw - x for x in reversed(sh)] + core + [hw + x for x in sh])


def build_ribbons(lines, grid, H, nz):
    """Tread + shoulder strips along every line. Returns per line: verts
    (rows x cols x 3), colour channels (track, rock), and a row->station map."""
    out = {}
    for ln in lines:
        offs = ribbon_offsets(ln.hw)
        # stations: every 1 m, every 0.25 m through jumps, drops and rock gardens
        fine = np.zeros(ln.n, bool)
        for f in ln.feats:
            fine[ln.at(f["s"] - 2):ln.at(f.get("end_s", f["s"]) + 2) + 1] = True
        fine |= ln.rock > 0.01
        idx = [i for i in range(ln.n) if fine[i] or i % 4 == 0 or i == ln.n - 1]
        idx = np.array(idx)
        P = ln.P[idx]
        Nn = ln.N[idx]
        X = P[:, 0:1] + Nn[:, 0:1] * offs[None, :]
        Z = P[:, 1:2] + Nn[:, 1:2] * offs[None, :]
        surf = ln.surf[idx].copy()
        ov = getattr(ln, "ribbon_override", {})
        for k, i in enumerate(idx):
            if i in ov:
                surf[k] = ov[i]
        core_y = surf[:, None] + ln.bank[idx][:, None] * np.clip(offs, -ln.hw, ln.hw)[None, :]
        # rock gardens: protruding stones in the tread
        rough = ln.rough[idx][:, None]
        n = nz.fbm(X / 1.1 + 300, Z / 1.1, 2)
        bumps = rough * np.clip(n * 1.6 + 0.25, -0.3, 1.0)
        core_y = core_y + bumps * (np.abs(offs) <= ln.hw)[None, :]
        Tout = grid.sample(H, X, Z) + 0.03
        a = np.abs(offs)
        t = np.clip((a - ln.hw) / SHOULDER, 0, 1) ** 0.8
        edge = surf[:, None] + ln.bank[idx][:, None] * np.clip(offs, -ln.hw, ln.hw)[None, :]
        Y = np.where(a <= ln.hw, core_y, _blend(edge, Tout, t[None, :] * np.ones_like(edge)))
        track = np.clip(1.0 - (a - ln.hw) / 0.5, 0, 1)[None, :] * np.ones_like(Y)
        rock = ln.rock[idx][:, None] * (a <= ln.hw + 0.4)[None, :] * np.clip(n * 2 + 0.6, 0, 1)
        out[ln.id] = {"X": X, "Y": Y, "Z": Z, "track": track, "rock": rock, "idx": idx,
                      "skip": ln.no_ribbon[idx]}
    # where lines overlap (splits and merges), tuck the lesser surface under the other
    for a in lines:
        ra = out[a.id]
        V = np.stack([ra["X"].ravel(), ra["Z"].ravel()], axis=1)
        offa = np.abs(np.tile(ribbon_offsets(a.hw), ra["X"].shape[0]))
        drop = np.zeros(len(V))
        for b in lines:
            if b is a:
                continue
            lo = b.P.min(axis=0) - 8
            hi = b.P.max(axis=0) + 8
            cand = np.where((V[:, 0] > lo[0]) & (V[:, 0] < hi[0]) & (V[:, 1] > lo[1]) & (V[:, 1] < hi[1]))[0]
            if len(cand) == 0:
                continue
            Bp = b.P[::4]
            for c0 in range(0, len(cand), 4000):
                cc = cand[c0:c0 + 4000]
                d = np.min(np.hypot(V[cc, 0:1] - Bp[None, :, 0], V[cc, 1:2] - Bp[None, :, 1]), axis=1)
                pa = PRIORITY.get(a.color, 1) + (0.5 if a.id < b.id else 0)
                pb = PRIORITY.get(b.color, 1) + (0.5 if b.id < a.id else 0)
                in_core_b = d < b.hw + 0.25
                in_rib_b = d < b.hw + SHOULDER
                sh_a = offa[cc] > a.hw
                dd = np.zeros(len(cc))
                dd = np.where(sh_a & in_core_b, 0.3, dd)                  # my shoulder under your tread
                dd = np.where(~sh_a & in_core_b & (pa < pb), 0.06, dd)    # tread vs tread: lesser goes under
                dd = np.where(sh_a & in_rib_b & ~in_core_b & (pa < pb), 0.1, dd)
                drop[cc] = np.maximum(drop[cc], dd)
        ra["Y"] = ra["Y"] - drop.reshape(ra["Y"].shape)
    return out


# ------------------------------------------------------------------ scenery
def scatter(d, lines, grid, H, dmin, nz, rng):
    t = d["terrain"]
    tl = t["treeline"]
    gz, gx = np.gradient(H, grid.step)
    slope = np.hypot(gx, gz)
    inst = {}
    cols = []

    def add(name, x, z, yaw=None, sc=1.0, sink=0.0):
        y = float(grid.sample(H, np.array([x]), np.array([z]))[0]) - sink
        inst.setdefault(name, []).append([round(x, 2), round(y, 2), round(z, 2),
                                          round(rng.uniform(0, 6.283) if yaw is None else yaw, 3), round(sc, 3)])
        return y

    def field(x, z, name):
        fx = (x - grid.x0) / grid.step
        fz = (z - grid.z0) / grid.step
        A = {"d": dmin, "h": H, "sl": slope}[name]
        return A[int(np.clip(round(fz), 0, grid.nz - 1)), int(np.clip(round(fx), 0, grid.nx - 1))]

    ext = d["extent"]
    # keep the start pad and the finish area clear
    clear = [(lines[0].P[0, 0], lines[0].P[0, 1], 22.0)]
    fin = [ln for ln in lines if ln.id == "finish"]
    if fin:
        clear.append((fin[0].P[-1, 0], fin[0].P[-1, 1], 30.0))
    base_add = add

    def add(name, x, z, yaw=None, sc=1.0, sink=0.0):
        for cx, cz, r in clear:
            if (x - cx) ** 2 + (z - cz) ** 2 < r * r:
                return 0.0
        return base_add(name, x, z, yaw, sc, sink)

    # trees + big rocks on a jittered 6 m lattice
    for z in np.arange(ext["z0"] + 3, ext["z1"] - 3, 6.0):
        for x in np.arange(ext["x0"] + 3, ext["x1"] - 3, 6.0):
            x1 = x + rng.uniform(-2.8, 2.8)
            z1 = z + rng.uniform(-2.8, 2.8)
            dd = field(x1, z1, "d")
            h = field(x1, z1, "h")
            sl = field(x1, z1, "sl")
            forest = nz.fbm(x1 / 120.0, z1 / 120.0, 3) + 0.15
            near = dd < 45
            if dd < 4.5:
                continue
            r = rng.random()
            if sl > 1.0:
                if dd > 25 and r < 0.05:
                    add("CliffFace", x1, z1, sc=rng.uniform(0.6, 1.1), sink=2.0)
                elif r < 0.25:
                    add("OutcropB" if r < 0.1 else "OutcropA", x1, z1, sc=rng.uniform(0.7, 1.3), sink=0.8)
                continue
            if h < tl - 12:                             # forest
                dens = 0.75 if forest > 0 else 0.12     # meadows between stands
                if r < dens:
                    k = rng.random()
                    name = "TreeSpruce" if k < 0.55 else ("TreePine" if k < 0.85 else ("TreeYoung" if k < 0.96 else "TreeSnag"))
                    sc = rng.uniform(0.8, 1.35) if name != "TreeYoung" else rng.uniform(0.8, 1.2)
                    if dd < 9:
                        sc *= 0.85
                    add(name, x1, z1, sc=sc, sink=0.2)
                    if near:
                        rad = {"TreeSpruce": 0.16, "TreePine": 0.13, "TreeYoung": 0.08, "TreeSnag": 0.17}[name] * sc + 0.05
                        cols.append(["tree", round(x1, 2), round(float(h) - 0.2, 2), round(z1, 2), round(rad, 3), round(5.0 * sc, 2)])
                elif r < dens + 0.05:
                    add("Deadfall", x1, z1, sc=rng.uniform(0.7, 1.1), sink=0.15)
                elif r < dens + 0.12:
                    add("Boulder%d" % rng.integers(0, 5), x1, z1, sc=rng.uniform(0.6, 1.2), sink=0.25)
            elif h < tl + 18:                           # treeline: stunted trees, rocks, shrubs
                if r < 0.22:
                    k = rng.random()
                    name = "TreeKrummholz" if k < 0.55 else ("TreeYoung" if k < 0.8 else ("TreeSnag" if k < 0.9 else "TreePine"))
                    sc = rng.uniform(0.8, 1.2)
                    add(name, x1, z1, sc=sc, sink=0.15)
                    if near and name != "TreeKrummholz":
                        cols.append(["tree", round(x1, 2), round(float(h) - 0.2, 2), round(z1, 2), round(0.14 * sc, 3), round(4.0 * sc, 2)])
                elif r < 0.42:
                    add("Juniper%d" % rng.integers(0, 2), x1, z1, sc=rng.uniform(0.8, 1.5))
                elif r < 0.55:
                    b = rng.integers(0, 5)
                    sc = rng.uniform(0.6, 1.4)
                    y = add("Boulder%d" % b, x1, z1, sc=sc, sink=0.3 * sc)
                    if near:
                        cols.append(["rock", round(x1, 2), round(y, 2), round(z1, 2), round(0.9 * sc * [0.75, 1.1, 0.5, 1.6, 1.0][b], 3), 0])
            else:                                       # alpine: rock, juniper, the odd cairn
                if r < 0.16:
                    b = rng.integers(0, 5)
                    sc = rng.uniform(0.5, 1.5)
                    y = add("Boulder%d" % b, x1, z1, sc=sc, sink=0.3 * sc)
                    if near:
                        cols.append(["rock", round(x1, 2), round(y, 2), round(z1, 2), round(0.9 * sc * [0.75, 1.1, 0.5, 1.6, 1.0][b], 3), 0])
                elif r < 0.22 and dd > 8:
                    add("OutcropA", x1, z1, sc=rng.uniform(0.6, 1.2), sink=0.7)
                elif r < 0.34:
                    add("Juniper%d" % rng.integers(0, 2), x1, z1, sc=rng.uniform(0.7, 1.3))
    # grass: thick along the trails, thinner further out
    for z in np.arange(ext["z0"] + 1, ext["z1"] - 1, 2.2):
        for x in np.arange(ext["x0"] + 1, ext["x1"] - 1, 2.2):
            x1 = x + rng.uniform(-1, 1)
            z1 = z + rng.uniform(-1, 1)
            dd = field(x1, z1, "d")
            if dd < 2.4 or (dd > 30 and rng.random() > 0.15) or dd > 120:
                continue
            if field(x1, z1, "sl") > 0.8 or rng.random() > 0.55:
                continue
            add("GrassTuft", x1, z1, sc=rng.uniform(0.8, 1.6), sink=0.03)
    # rock gardens: stones along the tread edges
    for ln in lines:
        for i in range(0, ln.n, 6):
            if ln.rock[i] < 0.3:
                continue
            for side in (-1, 1):
                if rng.random() < 0.6:
                    o = side * (ln.hw + rng.uniform(-0.1, 1.3))
                    x, z = ln.P[i] + ln.N[i] * o
                    b = rng.choice([0, 2, 4])
                    sc = rng.uniform(0.35, 0.7)
                    y = add("Boulder%d" % b, x, z, sc=sc, sink=0.2 * sc)
    cols = [c for c in cols if all((c[1] - cx) ** 2 + (c[3] - cz) ** 2 >= r * r for cx, cz, r in clear)]
    return inst, cols


# ------------------------------------------------------------------ whole map
def yaw_of(dx, dz):
    """Rotation about +Y that points an object's -Z (Godot forward) along (dx, dz)."""
    return math.atan2(-dx, -dz)


def build(d, verbose=True):
    rng = np.random.default_rng(d["seed"])
    grid = Grid(d["extent"], d["grid"])
    nz = Noise(d["seed"])
    H0 = RECIPES[d["terrain"]["kind"]](d["terrain"], nz, grid.X, grid.Z)
    lines = [Line(s) for s in d["lines"]]
    by = {ln.id: ln for ln in lines}
    order = d.get("order", [ln.id for ln in lines])
    build_grades(lines, order, grid, H0)
    for lid in order:
        ln = by[lid]
        v0 = speed_profile(ln, ln.grade)
        ln.bank = banking(ln, v0)
        for f in sorted(ln.spec.get("features", []), key=lambda f: f["s"]):
            place_feature(ln, f, v0)
        ln.v = speed_profile(ln, ln.surf, ln.bank)
    first = lines[0]
    pad = (first.P[0, 0] - first.T[0, 0] * 8.0, first.P[0, 1] - first.T[0, 1] * 8.0, float(first.grade[0]), 9.0,
           first.T[0, 0], first.T[0, 1], first.P[0, 0], first.P[0, 1])
    H, dmin = carve(lines, grid, H0, pad)
    ribbons = build_ribbons(lines, grid, H, nz)
    inst, cols = scatter(d, lines, grid, H, dmin, nz, rng)
    if verbose:
        for ln in lines:
            print("%-10s %5.0f m  drop %5.1f m  v %4.1f..%4.1f m/s  bank max %2.0f deg" % (
                ln.id, ln.s[-1], ln.surf[0] - ln.surf[-1], ln.v.min(), ln.v.max(),
                math.degrees(math.atan(np.abs(ln.bank).max()))))
            for f in ln.feats:
                if "lip_s" in f:
                    print("    %-10s s %6.1f  lip %.1f m %2.0f deg  gap %5.2f  v %4.1f km/h  win %s / pop %s" % (
                        f["t"], f["s"], f["lip_h"], f["ang"], f["gap"], f["v_design"], f["win0"], f["win1"]))
        print("instances:", {k: len(v) for k, v in inst.items()}, "colliders", len(cols))
    M = {"grid": grid, "H": H, "H0": H0, "lines": lines, "by": by, "ribbons": ribbons,
         "inst": inst, "cols": cols, "nz": nz, "dmin": dmin}
    M["markers"] = markers(d, M)
    return M


def route(M, ids):
    """A rideable route through several lines: [line, (link), target, ..., finish].
    Returns points every 1 m: x, y, z, v, plus lip positions along it."""
    by = M["by"]
    pts, lips = [], []
    start = 0
    for k, lid in enumerate(ids):
        ln = by[lid]
        i0 = start
        if k + 1 < len(ids):
            nxt = by[ids[k + 1]]
            if getattr(nxt, "from_i", None) is not None and nxt.spec.get("from") == lid:
                i1 = nxt.from_i
                start = 0
            else:
                i1 = ln.n - 1
                j, _ = nxt.nearest(*ln.P[-1])
                start = j
        else:
            i1 = ln.n - 1
        base = len(pts)
        for i in range(i0, i1 + 1, 4):
            pts.append([float(ln.P[i, 0]), float(ln.surf[i]), float(ln.P[i, 1]), float(ln.v[i])])
        for f in ln.feats:
            if "lip_s" in f and i0 * DS <= f["lip_s"] <= i1 * DS:
                o = base - i0 * DS
                lips.append({"lip": round(o + f["lip_s"], 2), "kn": round(o + f["kn_s"], 2), "end": round(o + f["land_end"], 2),
                             "name": f["name"], "t": f["t"], "line": lid,
                             "v_lip": f.get("v_lip"), "v_app": f.get("v_design"), "win0": f.get("win0"), "win1": f.get("win1")})
    return pts, lips


def write_outputs(d, M, layout_path, height_path):
    grid, H = M["grid"], M["H"]
    (H.astype("<f4") / grid.step).tofile(height_path)
    lines = []
    for ln in M["lines"]:
        lines.append({"id": ln.id, "name": ln.spec["name"], "color": ln.color, "level": ln.spec.get("level", ""),
                      "hw": ln.hw, "from": ln.spec.get("from"), "to": ln.spec.get("to"),
                      "pts": [[round(float(ln.P[i, 0]), 2), round(float(ln.surf[i]), 2), round(float(ln.P[i, 1]), 2),
                               round(float(ln.v[i]), 2)] for i in range(0, ln.n, 8)],
                      "feats": ln.feats})
    routes = []
    for r in d["routes"]:
        pts, lips = route(M, r["lines"])
        routes.append({"id": r["id"], "name": r["name"], "lines": r["lines"], "pts": [[round(a, 2) for a in p] for p in pts],
                       "lips": lips})
    lay = {"name": d["name"], "grid": {"x0": grid.x0, "z0": grid.z0, "nx": grid.nx, "nz": grid.nz, "step": grid.step},
           "lines": lines, "routes": routes, "instances": M["inst"], "colliders": M["cols"],
           "markers": M.get("markers", {}), "env": d.get("env", {})}
    with open(layout_path, "w") as f:
        json.dump(lay, f, separators=(",", ":"))


# ------------------------------------------------------------------ markers
def _turn_dir(p0, t0, p1):
    """+1 if p1 lies off to the left of a rider at p0 heading t0, -1 right, 0 ahead."""
    rel = p1 - p0
    left = np.array([t0[1], -t0[0]])
    lat = float(rel @ left)
    return 0.0 if abs(lat) < 12.0 else float(np.sign(lat))


def markers(d, M):
    by = M["by"]
    H, grid = M["H"], M["grid"]
    out = {"signs": [], "flags": [], "checkpoints": [], "bridges": [], "start": {}, "finish": {}}

    def gy(x, z):
        return float(grid.sample(H, np.array([x]), np.array([z]))[0])

    def sign(ln, i, side, boards, back=0.0):
        """A post beside line ln at station i, boards facing riders coming down it."""
        x, z = ln.P[i] + ln.N[i] * side * (ln.hw + 1.4) - ln.T[i] * back
        tx, tz = ln.T[i]
        out["signs"].append({"x": round(float(x), 2), "y": round(gy(x, z), 2), "z": round(float(z), 2),
                             "yaw": round(yaw_of(-tx, -tz), 3), "boards": boards})

    # start: one board per line, fanned out over the start area
    st = d["start"]
    st_y = gy(st["x"], st["z"])
    out["start"] = {"x": st["x"], "y": round(st_y, 2), "z": st["z"], "yaw": round(yaw_of(0, 1), 3)}
    mains = [ln for ln in M["lines"] if "from" not in ln.spec and ln.id != "finish"]
    sb = [{"text": ln.spec["name"].upper(), "sub": ln.spec.get("level", ""), "color": ln.color,
           "dir": _turn_dir(ln.P[0], mains[0].T[0], ln.P[min(200, ln.n - 1)])} for ln in mains]
    ln0 = mains[0]
    sign(ln0, 4, 1, sb)
    # splits and merges
    for ln in M["lines"]:
        sp = ln.spec
        if "from" in sp:
            par = by[sp["from"]]
            j = ln.from_i
            k = min(160, ln.n - 1)
            rel = (ln.P[k] - par.P[j]) @ par.N[j]          # + = branch goes off to the left
            side = 1.0 if rel > 0 else -1.0
            i = max(j - 120, 0)
            sign(par, i, side, [
                {"text": sp["name"].upper(), "sub": sp.get("level", ""), "color": ln.color, "dir": side},
                {"text": par.spec["name"].upper(), "sub": "carry on", "color": par.color, "dir": 0}])
        if "to" in sp:
            tgt = by[sp["to"]]
            sign(ln, max(ln.n - 160, 0), 1, [{"text": "JOINS " + tgt.spec["name"].upper(), "sub": "", "color": tgt.color, "dir": 0}])
    # feature warnings, 30 m before the lip
    for ln in M["lines"]:
        for f in ln.feats:
            if f["t"] in ("rollers",):
                continue
            s_lip = f.get("lip_s", f["s"])
            i = ln.at(max(f["s"] - 30, 2))
            sub = ""
            if "v_design" in f:
                lo = f["win0"][0] if f.get("win0") else None
                if f.get("v_max"):
                    sub = "slow to %d km/h" % f["v_max"]
                elif f["t"] == "table":
                    sub = "table: safe to case"
                elif f.get("win0") or f.get("win1"):
                    ws = [w for w in (f.get("win0"), f.get("win1")) if w]
                    sub = "%d-%d km/h" % (min(w[0] for w in ws), max(w[1] for w in ws))
            elif f["t"] == "rocks":
                sub = "rock garden"
            elif f["t"] == "bridge":
                sub = "narrow bridge"
            sign(ln, i, -1 if (len(out["signs"]) % 2) else 1,
                 [{"text": f["name"].upper(), "sub": sub, "color": ln.color, "dir": 0, "warn": True}])
    # course flags every 25 m, alternating sides
    for ln in M["lines"]:
        for k, i in enumerate(range(40, ln.n - 20, 100)):
            if ln.no_ribbon[i]:
                continue
            side = 1 if k % 2 else -1
            x, z = ln.P[i] + ln.N[i] * side * (ln.hw + 0.9)
            out["flags"].append([round(float(x), 2), round(gy(x, z), 2), round(float(z), 2), ln.color])
        # checkpoints every 40 m, for respawning after a crash
        for i in range(80, ln.n - 40, 160):
            if ln.no_ribbon[i]:
                continue
            out["checkpoints"].append({"line": ln.id, "s": round(float(ln.s[i]), 1), "x": round(float(ln.P[i, 0]), 2),
                                       "y": round(float(ln.surf[i]), 2), "z": round(float(ln.P[i, 1]), 2),
                                       "yaw": round(yaw_of(*ln.T[i]), 3)})
        for w in ln.wood:
            if w["kind"] == "bridge":
                for i in range(w["i0"], w["i1"] - 7, 8):        # 2 m segments
                    c = 0.5 * (ln.P[i] + ln.P[i + 8])
                    t = ln.P[i + 8] - ln.P[i]
                    out["bridges"].append({"x": round(float(c[0]), 2), "y": round(float(0.5 * (ln.surf[i] + ln.surf[i + 8])), 2),
                                           "z": round(float(c[1]), 2), "yaw": round(yaw_of(t[0], t[1]), 3),
                                           "pitch": round(math.atan2(ln.surf[i + 8] - ln.surf[i], float(np.hypot(*t))), 4)})
    fin = by["finish"]
    i = fin.n - 1 - int(18 / DS)
    out["finish"] = {"x": round(float(fin.P[i, 0]), 2), "y": round(float(fin.surf[i]), 2), "z": round(float(fin.P[i, 1]), 2),
                     "yaw": round(yaw_of(*fin.T[i]), 3), "s": round(float(fin.s[i]), 1)}
    sign(fin, max(i - 800, 0), 1, [{"text": "FINISH 200 M", "sub": "", "color": "finish", "dir": 0}])
    return out
