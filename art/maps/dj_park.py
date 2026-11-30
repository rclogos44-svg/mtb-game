"""Dirt jump park generator: steep-lipped doubles, tables, a hip, a transfer,
a step-up / step-down, berms and rollers, stamped into a fine heightfield.

  python3 art/maps/dj_park.py art/maps/dj_park.json [preview.png]

Writes game/assets/maps/<id>_layout.json, _height.bin, _mask.bin (the game's
TrailMap draws the heightfield on the GPU and collides with it) and
design/<id>_plan.json (everything the blueprint page draws).

Frame: x across, z along the lines (riders head +z off the start deck), y up.
A heading psi points along (sin psi, cos psi): +psi turns towards +x (left
for a rider heading +z).
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mapgen as mg  # noqa: E402

ROOT = os.path.join(HERE, "..", "..")
G = 9.81
AIR_K = 0.5 * 1.2 * 0.5 / 90.0          # drag in the air (as mapgen)
POP = 2.2                               # m/s of pop the landings are sized for (the rider pops hard: launches come out ~12 deg steeper than the lip)
LAUNCH_BIAS = 0.5                       # m: with a measured launch, the bike still lands a little short of the point mass
SHORT_BIAS = 1.4                        # m: rides land this much shorter than the model (fitted to the bike)
MIN_GAP = 2.0
TROUGH = 0.75                           # gaps: how far below the lip-knuckle line the floor is
COM_H = 0.95                            # centre of mass above the tyres' contact line (m)
LAND_AT = 0.55                          # touchdown this far down the landing (knuckle -> end)
BACK = math.radians(55.0)               # steep back faces of takeoffs and landings
SIDE = 1.0                              # side slopes 1:1
TO_W, LAND_W = 2.4, 3.4                 # top widths


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def hdir(psi):
    return np.array([math.sin(psi), math.cos(psi)])


# ------------------------------------------------------------------ 1D profiles
def takeoff_profile(h, ang):
    """Circular transition from flat up to the lip: returns (u array, y array, lip u)."""
    a = math.radians(ang)
    R = h / (1 - math.cos(a))
    L = R * math.sin(a)
    u = np.linspace(0, L, 40)
    y = R - np.sqrt(np.maximum(R * R - u * u, 0))
    ub = L + h / math.tan(BACK)
    return np.concatenate([u, [ub]]), np.concatenate([y, [0.0]]), L


def landing_profile(hk, land_ang=None):
    """Back face up to the knuckle, a short flat top, a tight roll-over into the
    landing angle, a steep straight, then a long round transition (radius RT)
    into the run-out, so landing speed isn't crushed out at the bottom.
    u = 0 at the knuckle. Returns (u, y, u_end, straight start, straight end)."""
    if land_ang is None:
        land_ang = min(39 + 2.5 * hk, 45)
    th = math.radians(land_ang)
    tp = math.tan(th)
    KF, RK = 0.45, 1.2
    RT = min(10.0, 0.72 * hk / (1 - math.cos(th)))     # a sweeping transition (at speed a tight one bottoms you out)
    us = [-hk / math.tan(BACK), 0.0, KF]
    ys = [0.0, hk, hk]
    for i in range(1, 9):                               # roll-over
        a = th * i / 8
        us.append(KF + RK * math.sin(a))
        ys.append(hk - RK * (1 - math.cos(a)))
    u1, y1 = us[-1], ys[-1]
    yt = RT * (1 - math.cos(th))                        # height where the transition starts
    ls = max((y1 - yt) / tp, 0.2)
    us.append(u1 + ls)
    ys.append(y1 - tp * ls)
    ua, ya = us[-1], ys[-1]
    for i in range(1, 17):                              # transition: circle tangent to the straight and the ground
        a = th * (1 - i / 16)
        us.append(ua + RT * (math.sin(th) - math.sin(a)))
        ys.append(max(ya - RT * (math.cos(a) - math.cos(th)), 0.0))
    return np.array(us), np.array(ys), us[-1], u1, ua + 0.5 * RT * math.sin(th)


def rollin_profile(h, ang=35.0):
    """Drop off the start deck: roll over, a straight at ang, a long transition to flat."""
    t = math.tan(math.radians(ang))
    du = 0.02
    u, y, s = [0.0], [h], 0.0
    ro, tr = 1.4, 7.5
    # pick the straight's length so the drop comes out at exactly h
    lo, hi = 0.0, 20.0
    for _ in range(40):
        st = 0.5 * (lo + hi)
        yy, uu = h, 0.0
        while True:
            if uu < ro:
                s = t * uu / ro
            elif uu < ro + st:
                s = t
            elif uu < ro + st + tr:
                s = t * (1 - (uu - ro - st) / tr)
            else:
                break
            yy -= s * du
            uu += du
        if yy > 0:
            lo = st
        else:
            hi = st
    yy, uu = h, 0.0
    while yy > 0:
        if uu < ro:
            s = t * uu / ro
        elif uu < ro + st:
            s = t
        else:
            s = t * max(1 - (uu - ro - st) / tr, 0.02)
        yy -= s * du
        uu += du
        u.append(uu)
        y.append(max(yy, 0.0))
    return np.array(u), np.array(y)


# ------------------------------------------------------------------ the park
class Park:
    def __init__(self, d):
        self.d = d
        e = d["extent"]
        self.grid = mg.Grid(e, d["step"])
        # the riding area falls gently away from the start deck (like most dirt jump
        # lines), so gravity gives back the speed each jump costs
        self.grade = d.get("grade", 0.045)
        self.base = -self.grade * np.maximum(self.grid.Z - d["deck"]["z1"], 0.0)
        self.H = self.base.copy()
        self.dirt = np.zeros(self.grid.X.shape)
        self.parts = []          # every shape, for the blueprint
        self.lines = {}

    # --- stamping
    def local(self, px, pz, psi):
        dv = hdir(psi)
        X = self.grid.X - px
        Z = self.grid.Z - pz
        u = X * dv[0] + Z * dv[1]
        v = X * dv[1] - Z * dv[0]
        return u, v

    def stamp_profile(self, px, pz, psi, us, ys, width, kind, meta=None, side=SIDE):
        u, v = self.local(px, pz, psi)
        m = (u > us[0] - 0.5) & (u < us[-1] + 0.5) & (np.abs(v) < width / 2 + ys.max() / side + 1)
        y = np.interp(u[m], us, ys, left=0.0, right=0.0)
        y = y - np.maximum(np.abs(v[m]) - width / 2, 0) * side
        self.H[m] = np.maximum(self.H[m], y + self.base[m])
        self.dirt[m] = np.maximum(self.dirt[m], (y > 0.02) * 1.0)
        dv = hdir(psi)
        corners = [(px + dv[0] * uu + dv[1] * vv, pz + dv[1] * uu - dv[0] * vv)
                   for uu, vv in ((us[0], -width / 2), (us[-1], -width / 2), (us[-1], width / 2), (us[0], width / 2))]
        rec = {"kind": kind, "x": round(px, 2), "z": round(pz, 2), "psi": round(math.degrees(psi), 1),
               "poly": [[round(a, 2), round(b, 2)] for a, b in corners],
               "profile": [[round(float(a), 2), round(float(b), 2)] for a, b in zip(us, ys)]}
        if meta:
            rec.update(meta)
        self.parts.append(rec)
        return rec

    def lane(self, pts, width=3.0):
        """Packed dirt along a path (no height)."""
        for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
            L = math.hypot(bx - ax, bz - az)
            if L < 1e-3:
                continue
            psi = math.atan2(bx - ax, bz - az)
            u, v = self.local(ax, az, psi)
            m = (u > -1) & (u < L + 1) & (np.abs(v) < width / 2 + 1.0)
            self.dirt[m] = np.maximum(self.dirt[m], 1.0 - smoothstep(width / 2, width / 2 + 1.0, np.abs(v[m])))

    def base_at(self, x, z):
        return -self.grade * max(z - self.d["deck"]["z1"], 0.0)

    def height_at(self, x, z):
        return float(self.grid.sample(self.H, np.array([x]), np.array([z]))[0])

    # --- flight: lip at (x, z, y) heading psi, speed v at angle ang; returns touchdown
    def fly(self, lip, psi, ang, v, pop=POP, surf=None):
        x, z, y = lip
        a = math.radians(ang)
        dv = hdir(psi)
        # the rider's mass flies, about COM_H above the tyres (off the lip's face, and
        # touching down when the tyres reach the landing, not the centre of mass)
        x -= dv[0] * COM_H * math.sin(a)
        z -= dv[1] * COM_H * math.sin(a)
        y += COM_H * math.cos(a)
        y0 = y
        # the pop off a steep lip goes straight up (see Bike._hop)
        vh = v * math.cos(a)
        vy = v * math.sin(a) + pop
        t, dt = 0.0, 0.004
        apex = y
        while t < 4.0:
            sp = math.hypot(vh, vy)
            vh -= AIR_K * sp * vh * dt
            vy -= (G + AIR_K * sp * vy) * dt
            x += dv[0] * vh * dt
            z += dv[1] * vh * dt
            y += vy * dt
            apex = max(apex, y)
            t += dt
            sf = surf if surf else self.height_at
            g = sf(x, z)
            sl = (sf(x - dv[0] * 0.15, z - dv[1] * 0.15) - sf(x + dv[0] * 0.15, z + dv[1] * 0.15)) / 0.3
            past_lip = (x - lip[0]) * dv[0] + (z - lip[1]) * dv[1] > 0.3
            if t > 0.1 and past_lip and y - COM_H * math.sqrt(1 + min(sl * sl, 1.0)) <= g:
                return {"x": x, "z": z, "y": y - COM_H, "t": t, "apex": apex - COM_H, "vy": vy, "vh": vh}
        return None

    # --- jumps
    def jump(self, line, f, x, z, psi):
        """A takeoff at (x, z) heading psi, and its landing placed so the design lip
        speed (plus half a pop) touches down LAND_AT of the way down it."""
        kind = f["t"]
        h, ang = f["h"], f["ang"]
        us, ys, L = takeoff_profile(h, ang)
        if kind == "table":
            us, ys = us[:-1], ys[:-1]          # no back face: the deck carries on
        to = self.stamp_profile(x, z, psi, us, ys, TO_W, "takeoff", {"id": f["id"], "name": f["name"], "h": h, "ang": ang, "line": line})
        dv = hdir(psi)
        lip = (x + dv[0] * L, z + dv[1] * L, h + self.base_at(x + dv[0] * L, z + dv[1] * L))
        turn = math.radians(f.get("turn", 0.0))
        psi_l = psi + turn
        dl = hdir(psi_l)
        hk = h + f.get("up", 0.0) + (0.25 + 0.15 * h if kind in ("double", "hip", "transfer") else 0.0)
        if kind == "table":
            hk = h - 0.05
        lu, ly, lend, s0, s1 = landing_profile(hk)
        if kind == "stepup":
            # land on top of a deck: the landing is the deck, sloping down 6 deg
            deck = f.get("deck", 5.0)
            lu = np.array([-hk / math.tan(BACK), 0.0, deck])
            ly = np.array([0.0, hk, hk - deck * math.tan(math.radians(6))])
            lend, s0, s1 = deck, 0.6, deck - 0.8
        u_t = s0 + LAND_AT * (s1 - s0) if kind != "stepup" else 0.4 * deck
        u_t += (SHORT_BIAS if "launch" not in f else LAUNCH_BIAS) + f.get("land_shift", 0.0)
        v = f["v"] / 3.6
        # measured launch off this lip (speed km/h, angle deg, pop already in it), once ridden
        fl_v, fl_a, fl_p = (f["launch"][0] / 3.6, f["launch"][1], 0.0) if "launch" in f else (v, ang, POP)

        def land_surface(K):
            def surf(px, pz):
                du = (px - K[0]) * dl[0] + (pz - K[1]) * dl[1]
                dvv = (px - K[0]) * dl[1] - (pz - K[1]) * dl[0]
                y = float(np.interp(du, lu, ly, left=0.0, right=0.0)) - max(abs(dvv) - LAND_W / 2, 0) * SIDE
                # the takeoff's own back face is under the first part of the flight
                tu = (px - x) * dv[0] + (pz - z) * dv[1]
                tv = (px - x) * dv[1] - (pz - z) * dv[0]
                yt = float(np.interp(tu, us, ys, left=0.0, right=0.0)) - max(abs(tv) - TO_W / 2, 0) * SIDE
                return max(y, yt, 0.0) + self.base_at(px, pz)
            return surf

        # place the knuckle so the flight's touchdown sits at u_t on the landing's centre line
        D = 5.0
        for _ in range(30):
            tdx, tdz = lip[0] + dv[0] * D, lip[1] + dv[1] * D
            K = (tdx - dl[0] * u_t, tdz - dl[1] * u_t)
            r = self.fly(lip, psi, fl_a, fl_v, fl_p, land_surface(K))
            if r is None:
                break
            got = (r["x"] - lip[0]) * dv[0] + (r["z"] - lip[1]) * dv[1]
            if abs(got - D) < 0.01:
                break
            D += 0.7 * (got - D)
        # never closer than MIN_GAP past the lip: a landing must not stand in front of its own takeoff
        gl = (K[0] - lip[0]) * dv[0] + (K[1] - lip[1]) * dv[1]
        if gl < MIN_GAP:
            K = (K[0] + dv[0] * (MIN_GAP - gl), K[1] + dv[1] * (MIN_GAP - gl))
        if kind == "table":
            # table: sized like a double, with the gap filled in as a flat deck you can case
            dk_len = max((K[0] - lip[0]) * dv[0] + (K[1] - lip[1]) * dv[1], 0.5)
            self.stamp_profile(lip[0], lip[1], psi, np.array([-0.05, dk_len + 0.05]), np.array([h, hk]), TO_W, "deck")
        meta = {"id": f["id"] + "L", "name": f["name"] + " landing", "hk": round(hk, 2), "line": line}
        self.stamp_profile(K[0], K[1], psi_l, lu, ly, LAND_W, "landing", meta)
        if kind in ("double", "hip", "stepup"):
            # the gap is dug at most TROUGH below the lip-to-knuckle line: come up short
            # and you ride through a rough dip instead of into a wall
            gap_len = (K[0] - lip[0]) * dv[0] + (K[1] - lip[1]) * dv[1]
            if gap_len > 0.2:
                gu = np.array([-0.3, gap_len + 0.3])
                gy = np.array([h - TROUGH, hk - TROUGH])
                self.stamp_profile(lip[0], lip[1], psi, gu, gy, TO_W, "gapfloor")
        # windows: lip speeds that land between knuckle and the end of the straight, with and without a pop
        surf = land_surface(K)
        rec = {"id": f["id"], "name": f["name"], "t": kind, "line": line, "h": h, "ang": ang, "hk": round(hk, 2),
               "turn": f.get("turn", 0.0), "v_lip": f["v"],
               "lip": [round(lip[0], 2), round(lip[1], 2), round(lip[2], 2)], "knuckle": [round(K[0], 2), round(K[1], 2)],
               "gap": round(math.hypot(K[0] - lip[0], K[1] - lip[1]), 2) if kind != "table" else 0.0}
        r = self.fly(lip, psi, fl_a, fl_v, fl_p, surf)
        if r:
            rec.update({"air": round(r["t"], 2), "apex": round(r["apex"], 2), "td": [round(r["x"], 2), round(r["z"], 2)]})

        def lands(vv, pop):
            rr = self.fly(lip, psi, ang, vv / 3.6, pop, surf)
            if rr is None:
                return False
            lu_ = (rr["x"] - K[0]) * dl[0] + (rr["z"] - K[1]) * dl[1] - SHORT_BIAS   # where the bike really lands
            lo = -0.3 if kind != "table" else -20
            return lo <= lu_ <= (s1 + 0.6 * (lend - s1))
        for pop, key in ((0.0, "win0"), (POP, "win1")):
            ok = [k for k in range(8, 60) if lands(k, pop)]
            rec[key] = [min(ok), max(ok)] if ok else None
        end = (K[0] + dl[0] * lend, K[1] + dl[1] * lend)
        return rec, lip, end, psi_l

    def stepdown(self, line, f, x, z, psi, deck_y):
        """Off the end of the step-up's deck: a small kick, then a landing back to the ground."""
        kick = math.radians(f.get("kick", 8))
        dv = hdir(psi)
        kl = 1.2
        ky = deck_y + kl * math.tan(kick) * 0.5
        us = np.array([-0.2, kl])
        ys = np.array([deck_y, ky])
        self.stamp_profile(x, z, psi, us, ys, LAND_W, "kicker", {"id": f["id"], "name": f["name"], "line": line})
        lip = (x + dv[0] * kl, z + dv[1] * kl, ky + self.base_at(x + dv[0] * kl, z + dv[1] * kl))
        lu, ly, lend, s0, s1 = landing_profile(ky - 0.35, 32)
        v = f["v"] / 3.6
        u_t = s0 + LAND_AT * (s1 - s0) + SHORT_BIAS
        D = 3.0
        surf = None
        for _ in range(30):
            K = (lip[0] + dv[0] * (D - u_t), lip[1] + dv[1] * (D - u_t))

            def surf(px, pz, K=K):
                du = (px - K[0]) * dv[0] + (pz - K[1]) * dv[1]
                return max(float(np.interp(du, lu, ly, left=0.0, right=0.0)), 0.0) + self.base_at(px, pz)
            r = self.fly(lip, psi, math.degrees(kick), v, POP, surf)
            got = (r["x"] - lip[0]) * dv[0] + (r["z"] - lip[1]) * dv[1]
            if abs(got - D) < 0.01:
                break
            D += 0.7 * (got - D)
        # the deck carries on (at deck height) to the landing's knuckle
        self.stamp_profile(lip[0], lip[1], psi, np.array([-0.1, D - u_t + 0.05]), np.array([ky, ky - 0.35]), LAND_W, "deck")
        self.stamp_profile(K[0], K[1], psi, lu, ly, LAND_W, "landing", {"id": f["id"] + "L", "name": f["name"] + " landing", "line": line})
        r = self.fly(lip, psi, math.degrees(kick), v, POP, surf)
        rec = {"id": f["id"], "name": f["name"], "t": "stepdown", "line": line, "h": round(ky, 2), "ang": f.get("kick", 8),
               "v_lip": f["v"], "lip": [round(lip[0], 2), round(lip[1], 2), round(ky, 2)], "knuckle": [round(K[0], 2), round(K[1], 2)],
               "gap": 0.0, "air": round(r["t"], 2), "apex": round(r["apex"], 2), "hk": round(ky - 0.35, 2),
               "td": [round(r["x"], 2), round(r["z"], 2)]}
        ok0 = [k for k in range(8, 60) if (lambda rr: rr and 0 <= (rr["x"] - K[0]) * dv[0] + (rr["z"] - K[1]) * dv[1] - SHORT_BIAS <= s1 + 1)(self.fly(lip, psi, math.degrees(kick), k / 3.6, 0.0, surf))]
        rec["win0"] = [min(ok0), max(ok0)] if ok0 else None
        rec["win1"] = rec["win0"]
        end = (K[0] + dv[0] * lend, K[1] + dv[1] * lend)
        return rec, lip, end

    def berm(self, line, f, x, z, psi):
        """A banked turn of f["turn"] degrees (+ = left, towards +x) of radius r."""
        R = f["r"]
        turn = math.radians(f["turn"])
        sgn = 1.0 if turn > 0 else -1.0
        dv = hdir(psi)
        left = np.array([math.cos(psi), -math.sin(psi)])     # the +turn side (+x when heading +z)
        c = np.array([x, z]) + left * R * sgn
        X = self.grid.X - c[0]
        Z = self.grid.Z - c[1]
        r = np.hypot(X, Z)
        ang = np.arctan2(X, Z)                                 # bearing of each cell from the centre
        a0 = math.atan2(x - c[0], z - c[1])
        da = np.mod((ang - a0) * sgn + math.pi, 2 * math.pi) - math.pi   # progress round the turn
        span = abs(turn)
        on = smoothstep(-0.5, 0.0, da) * (1 - smoothstep(span, span + 0.5, da))
        tw = 3.4
        bank = math.tan(math.radians(f.get("bank", 45)))
        rr = r - (R - tw / 2)
        wall = np.clip(rr, 0, tw + 0.6) * bank * 0.55 + np.clip(rr - tw * 0.5, 0, None) * bank * 0.45
        wall = np.minimum(wall, tw * bank * 0.75)
        outer = R + tw / 2 + 0.6
        wall = np.where(r > outer, np.maximum(wall - (r - outer) * 1.2, 0), wall)
        wall = np.where(rr < 0, 0, wall)
        hb = wall * on
        self.H = np.maximum(self.H, hb + self.base)
        self.dirt = np.maximum(self.dirt, ((rr > -0.5) & (rr < tw + 1.5)) * on)
        end_psi = psi + turn
        p = np.array([x, z])
        pts = []
        for k in range(0, 25):
            a = a0 + sgn * span * k / 24
            pts.append(c + R * np.array([math.sin(a), math.cos(a)]))
        end = pts[-1]
        self.parts.append({"kind": "berm", "id": f["id"], "name": f["name"], "line": line, "c": [round(c[0], 2), round(c[1], 2)],
                           "r": R, "turn": f["turn"], "a0": round(math.degrees(a0), 1), "bank": f.get("bank", 45)})
        return [list(map(float, q)) for q in pts], (float(end[0]), float(end[1])), end_psi

    def rollers(self, line, f, x, z, psi):
        dv = hdir(psi)
        n, L, h = f["n"], f["len"], f["h"]
        us = np.linspace(0, n * L, n * 24 + 1)
        ys = h * 0.5 * (1 - np.cos(2 * np.pi * us / L))
        self.stamp_profile(x, z, psi, us, ys, 3.0, "rollers", {"name": f.get("name", "Rollers"), "line": line, "n": n, "h": h}, side=0.8)
        return (x + dv[0] * n * L, z + dv[1] * n * L)

    def rollin(self, line, f, x, z, psi):
        us, ys = rollin_profile(f["h"], f.get("ang", 35.0))
        self.stamp_profile(x, z, psi, us, ys, 3.2, "rollin", {"name": "Roll-in", "line": line, "h": f["h"]}, side=1.2)
        dv = hdir(psi)
        return (x + dv[0] * us[-1], z + dv[1] * us[-1])

    def start_deck(self):
        """The start deck, plus any taller towers on it (the Pro line drops in from
        its own), each with steep sides and a long ramp up the back."""
        dk = self.d["deck"]
        X, Z = self.grid.X, self.grid.Z
        for k, pl in enumerate([dk] + dk.get("towers", [])):
            h = pl["h"]
            bs = pl.get("back_slope", dk["back_slope"])
            inx = np.clip(np.minimum(X - pl["x0"], pl["x1"] - X), None, 0)
            inz_back = Z - pl["z0"]
            y = np.where(inz_back < 0, h + inz_back * bs, h)                 # long ramp up the back
            y = y + np.minimum(inx, 0) * 1.4                                 # steep sides
            y = np.where(Z > pl["z1"], -100.0, y)
            self.H = np.maximum(self.H, y)
            self.dirt = np.maximum(self.dirt, (y > 0.05) * 1.0)
            self.parts.append({"kind": "deck", "name": "Start deck" if k == 0 else pl.get("name", "Tower"), "h": h,
                               "poly": [[pl["x0"], pl["z0"]], [pl["x1"], pl["z0"]], [pl["x1"], pl["z1"]], [pl["x0"], pl["z1"]]],
                               "back": [[pl["x0"], pl["z0"] - h / bs], [pl["x1"], pl["z0"] - h / bs]]})

    def start_h(self, line_x):
        """Height of the platform a line drops in from."""
        dk = self.d["deck"]
        h = dk["h"]
        for t in dk.get("towers", []):
            if t["x0"] <= line_x <= t["x1"]:
                h = max(h, t["h"])
        return h


def build(d):
    P = Park(d)
    P.start_deck()
    dk = d["deck"]
    jumps = {}
    paths = {}
    lips = {}
    pos_after = {}
    deferred = []
    for ln in d["lines"]:
        if "from" in ln:
            deferred.append(ln)
            continue
        x, z, psi = ln["x"], dk["z1"], 0.0
        z_back = dk["z0"]
        for t in dk.get("towers", []):
            if t["x0"] <= x <= t["x1"]:
                z_back = t["z0"]
        path = [[x, dk["z1"] - 7.0], [x, z]]      # where the game puts you for this line
        lip_list = []
        deck_y = 0.0
        for f in ln["features"]:
            t = f["t"]
            dv = hdir(psi)
            if t == "rollin":
                x, z = P.rollin(ln["id"], f, x, z, psi)
                path.append([x, z])
            elif t == "flat":
                x, z = x + dv[0] * f["len"], z + dv[1] * f["len"]
                path.append([x, z])
            elif t in ("double", "table", "hip", "stepup"):
                rec, lip, end, psi2 = P.jump(ln["id"], f, x, z, psi)
                jumps[f["id"]] = rec
                pos_after[f["id"]] = (end, psi2)
                pos_before = (x, z, psi)
                rec["start"] = [round(x, 2), round(z, 2)]
                lip_list.append(f["id"])
                path += [[lip[0], lip[1]]]
                if "td" in rec and t == "hip":
                    path.append(rec["td"])
                path.append(list(end))
                x, z = end
                psi = psi2
                if t == "stepup":
                    deck_y = rec["hk"] - f.get("deck", 5.0) * math.tan(math.radians(6))
                    # carry on from the end of the deck
            elif t == "stepdown":
                rec, lip, end = P.stepdown(ln["id"], f, x, z, psi, deck_y)
                jumps[f["id"]] = rec
                lip_list.append(f["id"])
                path += [[lip[0], lip[1]], list(end)]
                x, z = end
            elif t == "berm":
                pts, (x, z), psi = P.berm(ln["id"], f, x, z, psi)
                path += pts[1:]
            elif t == "rollers":
                x, z = P.rollers(ln["id"], f, x, z, psi)
                path.append([x, z])
            elif t == "end":
                pass
            # remember where we are before each feature, for transfers
            pos_after.setdefault(f.get("id", "_"), ((x, z), psi))
        paths[ln["id"]] = path
        lips[ln["id"]] = lip_list
        P.lane(path)
    # transfers: leave a line after a feature, veer, jump across, merge into another line
    for ln in deferred:
        (x, z), psi = pos_after[ln["after"]]
        path = [[x, z]]
        lip_list = []
        tgt = ln["to"]
        for f in ln["features"]:
            t = f["t"]
            if t == "veer":
                psi2 = psi + math.radians(f["turn"])
                # a gentle S off the parent line
                for k in range(1, 7):
                    a = psi + (psi2 - psi) * k / 6
                    dv = hdir(a)
                    x, z = x + dv[0] * f["len"] / 6, z + dv[1] * f["len"] / 6
                    path.append([x, z])
                psi = psi2
            elif t == "transfer":
                f2 = dict(f)
                f2["t"] = "hip"
                rec, lip, end, psi = P.jump(ln["id"], f2, x, z, psi)
                rec["t"] = "transfer"
                rec["start"] = [round(x, 2), round(z, 2)]
                jumps[f["id"]] = rec
                lip_list.append(f["id"])
                path += [[lip[0], lip[1]], rec.get("td", list(end)), list(end)]
                x, z = end
            elif t == "merge":
                tj = jumps[f["before"]]
                sx, sz = tj["start"]
                # ease across to the target line, arriving lined up 6 m before its takeoff
                # run straight on between the lines, then ease across in the last 20 m
                zs = sz - 20.0
                while z < zs - 1.0:
                    z += 2.0
                    path.append([x, z])
                p0 = np.array([x, z])
                p3 = np.array([sx, sz])
                d0 = hdir(psi)
                d3 = hdir(0.0)
                L = np.linalg.norm(p3 - p0)
                for k in range(1, 13):
                    tt = k / 12
                    q = ((2 * tt ** 3 - 3 * tt ** 2 + 1) * p0 + (tt ** 3 - 2 * tt ** 2 + tt) * d0 * L * 0.5
                         + (-2 * tt ** 3 + 3 * tt ** 2) * p3 + (tt ** 3 - tt ** 2) * d3 * L * 0.5)
                    path.append([float(q[0]), float(q[1])])
                x, z = sx, sz
        paths[ln["id"]] = path
        lips[ln["id"]] = lip_list
        P.lane(path)
    P.jumps, P.paths, P.lips = jumps, paths, lips
    return P


# ------------------------------------------------------------------ outputs
def route_points(P, ids, d):
    """Rideable routes: a line, or a line -> transfer -> line."""
    by = {ln["id"]: ln for ln in d["lines"]}
    out = []
    lipd = []
    if len(ids) == 1:
        segs = [P.paths[ids[0]]]
        jl = list(P.lips[ids[0]])
    else:
        src, tr, dst = ids
        tl = by[tr]
        # parent up to the point the transfer leaves, the transfer, then the target from the merge on
        start = P.paths[tr][0]
        pp = P.paths[src]
        k = int(np.argmin([math.hypot(a - start[0], b - start[1]) for a, b in pp]))
        before = by[tr]["features"][-1]["before"]
        sx, sz = P.jumps[before]["start"]
        qd = P.paths[dst]
        j = int(np.argmin([math.hypot(a - sx, b - sz) for a, b in qd]))
        segs = [pp[:k + 1], P.paths[tr][1:], qd[j:]]
        def at(path, jid):
            lx, lz = P.jumps[jid]["lip"][0], P.jumps[jid]["lip"][1]
            return int(np.argmin([math.hypot(a - lx, b - lz) for a, b in path]))
        jl = [i for i in P.lips[src] if at(pp, i) <= k] + \
            P.lips[tr] + P.lips[dst][P.lips[dst].index(before):]
    poly = np.array([q for s in segs for q in s], float)
    # resample every 0.5 m
    seg = np.linalg.norm(np.diff(poly, axis=0), axis=1)
    keep = np.concatenate([[True], seg > 1e-3])
    poly = poly[keep]
    pts = mg.resample(poly, 1.0)
    vapp = by[ids[-1] if len(ids) == 1 else ids[0]]["v_app"] / 3.6
    s = 0.0
    for i, (x, z) in enumerate(pts):
        out.append([round(float(x), 2), round(P.height_at(x, z), 2), round(float(z), 2), round(vapp, 2)])
    for jid in jl:
        J = P.jumps[jid]
        lx, lz = J["lip"][0], J["lip"][1]
        i = int(np.argmin([math.hypot(p[0] - lx, p[2] - lz) for p in out]))
        lipd.append({"lip": float(i), "kn": float(i) + max(J["gap"], 0.5), "end": float(i) + max(J["gap"], 0.5) + 5.0,
                     "name": J["name"], "t": "table" if J["t"] == "table" else "double", "id": jid,
                     "v_lip": J["v_lip"], "v_app": None, "win0": J.get("win0"), "win1": J.get("win1"),
                     "knx": J["knuckle"][0], "knz": J["knuckle"][1], "lx": J["lip"][0], "lz": J["lip"][1]})
    return out, lipd


def outputs(d, P, preview=None):
    grid = P.grid
    mid = d["id"]
    out_dir = os.path.join(ROOT, "game", "assets", "maps")
    nz = mg.Noise(d["seed"])
    # grass around the dirt: a little texture in the ground away from the riding
    ground = 0.12 * nz.fbm(grid.X / 9.0, grid.Z / 9.0, 3) * (1 - np.clip(P.dirt * 2, 0, 1))
    ground = np.where(P.H - P.base > 0.02, 0, ground)
    Hf = P.H + ground
    (Hf.astype("<f4") / grid.step).tofile(os.path.join(out_dir, mid + "_height.bin"))
    track = np.clip(P.dirt, 0, 1)
    forest = smoothstep(18, 30, distance_to_dirt(P)) * 0.8
    M = np.stack([track, np.zeros_like(track), np.zeros_like(track), forest * (1 - track)], axis=-1)
    np.clip(np.round(M * 255), 0, 255).astype(np.uint8).tofile(os.path.join(out_dir, mid + "_mask.bin"))
    # scenery: woods round the park, grass and a few rocks, nothing on the dirt
    rng = np.random.default_rng(d["seed"])
    dd = distance_to_dirt(P)
    inst, cols = {}, []

    def add(name, x, z, sc, sink=0.1, col=None):
        y = float(grid.sample(Hf, np.array([x]), np.array([z]))[0]) - sink
        inst.setdefault(name, []).append([round(x, 2), round(y, 2), round(z, 2), round(float(rng.uniform(0, 6.283)), 3), round(sc, 3)])
        if col:
            cols.append([col[0], round(x, 2), round(y, 2), round(z, 2), col[1], col[2]])

    e = d["extent"]
    for z in np.arange(e["z0"] + 2, e["z1"] - 2, 4.0):
        for x in np.arange(e["x0"] + 2, e["x1"] - 2, 4.0):
            x1, z1 = x + rng.uniform(-1.8, 1.8), z + rng.uniform(-1.8, 1.8)
            ix = int((x1 - grid.x0) / grid.step)
            iz = int((z1 - grid.z0) / grid.step)
            dist = dd[iz, ix]
            r = rng.random()
            if dist > 14 and r < 0.55 * smoothstep(14, 26, dist):
                k = rng.random()
                name = "TreeSpruce" if k < 0.5 else ("TreePine" if k < 0.85 else "TreeYoung")
                sc = float(rng.uniform(0.9, 1.4))
                add(name, x1, z1, sc, 0.2, ("tree", round(0.16 * sc + 0.05, 3), round(5 * sc, 2)) if dist < 30 else None)
            elif dist > 6 and r < 0.04:
                add("Boulder%d" % rng.integers(0, 5), x1, z1, float(rng.uniform(0.5, 1.0)), 0.2)
            elif dist > 8 and r < 0.08:
                add("Deadfall", x1, z1, float(rng.uniform(0.7, 1.0)), 0.1)
            elif dist > 4 and r < 0.14:
                add("Juniper%d" % rng.integers(0, 2), x1, z1, float(rng.uniform(0.7, 1.2)), 0.0)
    for z in np.arange(e["z0"] + 1, e["z1"] - 1, 1.6):
        for x in np.arange(e["x0"] + 1, e["x1"] - 1, 1.6):
            x1, z1 = x + rng.uniform(-0.7, 0.7), z + rng.uniform(-0.7, 0.7)
            ix = int((x1 - grid.x0) / grid.step)
            iz = int((z1 - grid.z0) / grid.step)
            if 1.2 < dd[iz, ix] < 22 and rng.random() < 0.5:
                add("GrassTuft", x1, z1, float(rng.uniform(0.8, 1.5)), 0.03)
    # lines and routes
    by = {ln["id"]: ln for ln in d["lines"]}
    lines, routes = [], []
    for ln in d["lines"]:
        feats = [P.jumps[j] for j in P.lips[ln["id"]]]
        pts = [[round(a, 2), round(P.height_at(a, b), 2), round(b, 2), ln["v_app"] / 3.6] for a, b in mg.resample(np.array(P.paths[ln["id"]], float), 2.0)]
        lines.append({"id": ln["id"], "name": ln["name"], "color": ln["color"], "level": ln["level"], "hw": 1.5,
                      "from": ln.get("from"), "to": ln.get("to"), "pts": pts, "feats": feats})
    route_defs = [["pro"], ["mid"], ["flow"], ["mid", "transfer", "pro"]]
    for ids in route_defs:
        pts, lipd = route_points(P, ids, d)
        rid = ids[0] if len(ids) == 1 else "transfer"
        name = by[ids[0]]["name"] if len(ids) == 1 else "Mid Line > Transfer > Pro hip"
        routes.append({"id": rid, "name": name, "lines": ids, "pts": pts, "lips": lipd})
    # signs at the top of each roll-in, facing the rider on the deck
    signs = []
    dk = d["deck"]
    for ln in d["lines"]:
        if "from" in ln:
            continue
        x = ln["x"] + 2.6
        signs.append({"x": x, "y": P.start_h(ln["x"]), "z": dk["z1"] - 2.5, "yaw": round(mg.yaw_of(0, -1), 3),
                      "boards": [{"text": ln["name"].upper(), "sub": ln["level"].split(":")[0], "color": ln["color"], "dir": 0}]})
    starts = {}
    for ln in d["lines"]:
        if "from" in ln:
            continue
        starts[ln["id"]] = {"x": ln["x"], "y": P.start_h(ln["x"]), "z": dk["z1"] - 7.0, "yaw": round(mg.yaw_of(0, 1), 3)}
    tj = P.jumps["T1"]
    signs.append({"x": tj["start"][0] - 2.2, "y": 0.0, "z": tj["start"][1] - 5.0, "yaw": round(mg.yaw_of(0, -1), 3),
                  "boards": [{"text": "TRANSFER", "sub": "to the Pro hip", "color": "link", "dir": 1}]})
    lay = {"name": d["name"], "kind": "dj", "origin": d["origin"], "grade": P.grade, "grade_from": d["deck"]["z1"],
           "grid": {"x0": grid.x0, "z0": grid.z0, "nx": grid.nx, "nz": grid.nz, "step": grid.step},
           "lines": lines, "routes": routes, "instances": inst, "colliders": cols,
           "markers": {"signs": signs, "flags": [], "checkpoints": [], "bridges": [],
                       "start": starts["mid"], "starts": starts}}
    with open(os.path.join(out_dir, mid + "_layout.json"), "w") as fh:
        json.dump(lay, fh, separators=(",", ":"))
    # the blueprint's data
    plan = {"name": d["name"], "extent": d["extent"], "deck": d["deck"], "parts": P.parts,
            "jumps": P.jumps, "lines": [{"id": ln["id"], "name": ln["name"], "color": ln["color"], "level": ln["level"],
                                         "path": [[round(a, 2), round(b, 2)] for a, b in P.paths[ln["id"]]],
                                         "jumps": P.lips[ln["id"]]} for ln in d["lines"]],
            "routes": [{"id": r["id"], "name": r["name"], "profile": [[i, p[1], p[0], p[2]] for i, p in enumerate(r["pts"])],
                        "lips": [l["id"] for l in r["lips"]]} for r in routes]}
    os.makedirs(os.path.join(ROOT, "design"), exist_ok=True)
    with open(os.path.join(ROOT, "design", mid + "_plan.json"), "w") as fh:
        json.dump(plan, fh, separators=(",", ":"))
    if preview:
        shade_png(P, Hf, preview)
    for jid, J in P.jumps.items():
        print("%-4s %-10s lip %.1f m %2d deg  gap %5.2f m  air %.2f s  apex %.1f m  v %d km/h  win %s pop %s" % (
            jid, J["t"], J["h"], J["ang"], J["gap"], J.get("air", 0), J.get("apex", 0), J["v_lip"], J.get("win0"), J.get("win1")))
    print("instances", {k: len(v) for k, v in inst.items()})


def distance_to_dirt(P):
    """Rough distance (m) from each cell to packed dirt, by repeated dilation on a coarse grid."""
    if hasattr(P, "_dd"):
        return P._dd
    f = 4
    dirt = (P.dirt > 0.3) | (P.H > 0.05)
    nz_, nx_ = dirt.shape
    c = dirt[:nz_ - nz_ % f, :nx_ - nx_ % f].reshape(nz_ // f, f, nx_ // f, f).any(axis=(1, 3))
    dist = np.where(c, 0.0, 1e9)
    cell = P.grid.step * f
    cur = c.copy()
    for k in range(1, 60):
        nb = cur.copy()
        nb[1:] |= cur[:-1]
        nb[:-1] |= cur[1:]
        nb[:, 1:] |= cur[:, :-1]
        nb[:, :-1] |= cur[:, 1:]
        dist = np.where(nb & ~cur, k * cell, dist)
        cur = nb
    full = np.repeat(np.repeat(dist, f, axis=0), f, axis=1)
    out = np.full(dirt.shape, 60 * cell)
    out[:full.shape[0], :full.shape[1]] = full
    P._dd = out
    return out


def shade_png(P, H, path):
    gz, gx = np.gradient(H, P.grid.step)
    light = np.array([-0.6, 0.8, -0.4])
    n = np.stack([-gx, np.ones_like(H), -gz], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    sh = np.clip(n @ (light / np.linalg.norm(light)), 0, 1)
    dirt = np.array([0.66, 0.50, 0.34])
    grass = np.array([0.42, 0.52, 0.30])
    base = grass[None, None, :] * (1 - P.dirt[..., None]) + dirt[None, None, :] * P.dirt[..., None]
    base = base * (1 + 0.06 * np.clip(H, 0, 5)[..., None])
    img = np.clip(base * (0.35 + 0.8 * sh[..., None]), 0, 1)
    mg.write_png(path, (img * 255).astype(np.uint8))


if __name__ == "__main__":
    d = mg.load(sys.argv[1])
    P = build(d)
    outputs(d, P, sys.argv[2] if len(sys.argv) > 2 else None)
