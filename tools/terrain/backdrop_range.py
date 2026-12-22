#!/usr/bin/env python3
"""Erodes the mountain range that stands outside the playable square and packs it for MountainRange.

One range per biome character (meadow, grove, badlands, barrens) is grown on a cartesian grid with uplift,
river incision (stream power, implicit solver) and slope failure, so ridgelines, gullies, spurs and fans
come from water running downhill and not from noise. Each is then resampled on a ring round the map:

  assets/textures/terrain/range_heights.png   544 x (4 * 44)   height for the mesh, 16 bit in R (high), G (low)
  assets/textures/terrain/range_detail.png    2048 x (4 * 256)   RG fine slope (outward, sideways), B occlusion, A scree

The four characters are stacked top to bottom in BiomeMap order. Columns run round the compass, rows outward
(MountainRange.ring_reach). Keep the constants below in step with mountain_range.gd.

  pip install numpy numba scipy pillow
  python3 tools/terrain/backdrop_range.py [--preview /tmp/range]
"""
import argparse
import math
import os

import numpy as np
from numba import njit
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates, maximum_filter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
OUT = os.path.join(ROOT, "assets", "textures", "terrain")

HALF = 320.0          # half the playable square
OUTER = 1080.0        # radius of the outermost row
REACH_POWER = 1.6    # rows crowd towards the map
COLUMNS, ROWS = 544, 44
DETAIL_W, DETAIL_H = 2048, 256
MAX_HEIGHT = 400.0    # 16 bit full scale
MAX_SLOPE = 2.0       # fine slope full scale

EXTENT = 1240.0
CELL = 2.5
N = int(2 * EXTENT / CELL) + 1
BASE_IN = -44.0       # the foot of the range: the inner side of the raised map edge

# name, seed, erodibility, diffusion (m), critical slope, layers, jag, height scale
KINDS = [
    dict(name="meadow", seed=11, k=1.0, smooth=1.5, slope=1.15, layers=0.0, jag=0.0, scale=1.0),
    dict(name="grove", seed=23, k=1.35, smooth=2.2, slope=1.5, layers=0.0, jag=0.0, scale=0.95),
    dict(name="badlands", seed=37, k=0.9, smooth=0.7, slope=1.9, layers=1.0, jag=0.0, scale=0.86),
    dict(name="barrens", seed=53, k=0.75, smooth=0.0, slope=2.3, layers=0.0, jag=1.0, scale=1.12),
]


def value_noise(rng, wavelength, octaves=1, gain=0.5):
    """Smooth noise in -1..1 over the grid."""
    out = np.zeros((N, N))
    amp, total = 1.0, 0.0
    for _ in range(octaves):
        m = int(2 * EXTENT / wavelength) + 5
        g = rng.uniform(-1, 1, (m, m))
        c = np.arange(N) * CELL / wavelength + 1
        yy, xx = np.meshgrid(c, c, indexing="ij")
        out += amp * map_coordinates(g, [yy, xx], order=3, mode="nearest")
        total += amp
        amp *= gain
        wavelength *= 0.5
    return out / total


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def envelope(rng, d):
    """How high the ground wants to be. `reach` is the most each distance may rise: a front range, the low ground
    the giant walks through, a middle belt and the high country far behind. Inside it wandering ridges and
    massifs of very different size decide, so nothing runs parallel to the map's edge for long."""
    at = d + 38 * value_noise(rng, 260, 2)
    stops = [-44, -10, 45, 95, 150, 215, 300, 370, 430, 530, 600, 720, 800]
    reach = np.interp(at, stops, [20, 62, 104, 80, 44, 46, 150, 165, 200, 370, 370, 130, 60])
    reach = gaussian_filter(reach, 12 / CELL)
    size = 150 + 110 * smoothstep(60, 420, d)
    near = 1 - np.abs(value_noise(rng, 135, 2, 0.45)) * 2.1
    wide = 1 - np.abs(value_noise(rng, 205, 3, 0.5)) * 2.1
    t = smoothstep(170, 270, size)
    ridge = np.clip(near * (1 - t) + wide * t, 0, 1) ** 1.3
    massif = np.clip(0.5 + 0.95 * (value_noise(rng, 190, 1) * (1 - t) + value_noise(rng, 290, 2) * t), 0, 1)
    want = reach * np.clip(0.12 + 0.5 * ridge * (0.35 + 0.65 * massif) + 0.5 * massif * massif, 0, 1.05)
    return want * smoothstep(BASE_IN, BASE_IN + 30, d)


@njit(cache=True)
def receivers(h, fixed, n, cell):
    rec = np.empty(n * n, np.int32)
    dist = np.empty(n * n, np.float32)
    for i in range(n * n):
        rec[i] = i
        dist[i] = cell
        if fixed[i]:
            continue
        y, x = divmod(i, n)
        best = 0.0
        for dy in range(-1, 2):
            for dx in range(-1, 2):
                if (dx or dy) and 0 <= y + dy < n and 0 <= x + dx < n:
                    j = i + dy * n + dx
                    l = cell * (1.41421356 if dx and dy else 1.0)
                    s = (h[i] - h[j]) / l
                    if s > best:
                        best = s
                        rec[i] = j
                        dist[i] = l
    return rec, dist


@njit(cache=True)
def order_down(rec):
    """Every node after the one it drains into (Braun and Willett's stack)."""
    m = rec.size
    count = np.zeros(m + 1, np.int32)
    for i in range(m):
        count[rec[i] + 1] += 1
    start = np.cumsum(count)
    fill = start[:-1].copy()
    donors = np.empty(m, np.int32)
    for i in range(m):
        donors[fill[rec[i]]] = i
        fill[rec[i]] += 1
    stack = np.empty(m, np.int32)
    todo = np.empty(m, np.int32)
    k = 0
    for root in range(m):
        if rec[root] != root:
            continue
        todo[0] = root
        t = 1
        while t:
            t -= 1
            i = todo[t]
            stack[k] = i
            k += 1
            for q in range(start[i], start[i + 1]):
                if donors[q] != i:
                    todo[t] = donors[q]
                    t += 1
    return stack


@njit(cache=True)
def erode(h, up, kf, fixed, crit, layers, n, cell, steps, dt, m_exp):
    for step in range(steps):
        rec, dist = receivers(h, fixed, n, cell)
        stack = order_down(rec)
        area = np.full(n * n, cell * cell, np.float32)
        for q in range(n * n - 1, -1, -1):
            i = stack[q]
            if rec[i] != i:
                area[rec[i]] += area[i]
        for q in range(n * n):
            i = stack[q]
            if fixed[i]:
                continue
            h[i] += up[i] * dt
            j = rec[i]
            if j == i:
                continue
            k = kf[i]
            if layers > 0.0:
                # Hard caps and soft beds: the beds wear back under the caps into steps.
                band = 0.5 + 0.5 * math.sin(h[i] * 0.33 + kf[i] * 3.0)
                k *= 1.0 + layers * (1.7 * band * band * band - 0.72)
            f = k * dt * area[i] ** m_exp / dist[i]
            h[i] = (h[i] + f * h[j]) / (1.0 + f)
            top = h[j] + crit[i] * dist[i]
            if h[i] > top:
                h[i] = top
    return area


def grow(kind):
    rng = np.random.default_rng(kind["seed"])
    c = np.linspace(-EXTENT, EXTENT, N)
    zz, xx = np.meshgrid(c, c, indexing="ij")
    qx, qz = np.abs(xx) - HALF, np.abs(zz) - HALF
    d = np.hypot(np.maximum(qx, 0), np.maximum(qz, 0)) + np.minimum(np.maximum(qx, qz), 0)
    want = envelope(rng, d) * kind["scale"]
    fixed = (d < BASE_IN) | (np.maximum(np.abs(xx), np.abs(zz)) > EXTENT - 2 * CELL)
    h = want * 0.35 + rng.uniform(0, 2.0, (N, N)) + 3.0 * value_noise(rng, 60, 3)
    h[fixed] = 0.0
    kf = kind["k"] * np.exp(0.55 * value_noise(rng, 120, 4, 0.65))
    crit = kind["slope"] * (1.0 + 0.28 * value_noise(rng, 45, 3))
    if kind["jag"] > 0.0:
        crit *= 1.0 + 0.5 * np.clip(value_noise(rng, 26, 2), 0, 1)
    up = want / 100.0
    h = h.ravel().astype(np.float64)
    erode(h, up.ravel(), kf.ravel() * 0.0135, fixed.ravel(), crit.ravel(), kind["layers"], N, CELL, 170, 1.4, 0.5)
    h = h.reshape(N, N)
    # Meet the wanted crest heights without touching the shapes: a slowly varying gain.
    tops = gaussian_filter(maximum_filter(h, size=int(70 / CELL)), 40 / CELL)
    goal = gaussian_filter(maximum_filter(want, size=int(40 / CELL)), 40 / CELL)
    h *= np.clip(goal / np.maximum(tops, 4.0), 0.1, 6.0)
    if kind["smooth"] > 0:
        # Rounder in the soft ranges, but the drainage lines stay cut.
        soft = gaussian_filter(h, kind["smooth"] * 2.0 / CELL)
        h = soft + (h - soft) * 0.45
    h += (0.6 + 0.02 * h) * value_noise(rng, 16, 2) * smoothstep(0, 30, d)
    return h, d


def reach(t, r0):
    return r0 + (OUTER - r0) * np.power(t, REACH_POWER)


def ring(field, columns, rows, centre_columns):
    a = (np.arange(columns) + (0.5 if centre_columns else 0.0)) / columns * 2 * math.pi
    t = (np.arange(rows) + 0.5) / rows if centre_columns else np.arange(rows) / (rows - 1)
    dx, dz = np.sin(a), np.cos(a)
    r0 = HALF / np.maximum(np.abs(dx), np.abs(dz))
    r = reach(t[:, None], r0[None, :])
    px, pz = (r * dx + EXTENT) / CELL, (r * dz + EXTENT) / CELL
    return [map_coordinates(f, [pz, px], order=1, mode="nearest") for f in field], dx, dz


def pack(kind):
    h, d = grow(kind)
    (heights,), _, _ = ring([gaussian_filter(h, 0.7)], COLUMNS, ROWS, False)
    # What the mesh cannot carry: the slope left after taking away the ground at the mesh's own scale.
    broad = gaussian_filter(h, 9.0 / CELL)
    gz, gx = np.gradient(h - broad, CELL)
    hollow = np.zeros_like(h)
    for sigma, share in ((5.0, 0.4), (16.0, 0.35), (50.0, 0.25)):
        rel = (h - gaussian_filter(h, sigma / CELL)) / (sigma * 0.42)
        hollow += share * np.clip(0.5 + 0.5 * rel, 0, 1)
    sz, sx = np.gradient(gaussian_filter(h, 1.0), CELL)
    steep = np.hypot(sx, sz)
    scree = smoothstep(0.62, 0.45, hollow) * smoothstep(1.25, 0.65, steep)
    (gx, gz, hollow, scree), dx, dz = ring([gx, gz, hollow, scree], DETAIL_W, DETAIL_H, True)
    out = gx * dx + gz * dz
    side = gx * dz - gz * dx
    detail = np.stack([0.5 + 0.5 * np.clip(out / MAX_SLOPE, -1, 1), 0.5 + 0.5 * np.clip(side / MAX_SLOPE, -1, 1),
                       hollow, scree], -1)
    print("%-9s crest %3.0f m, edge %2.0f..%2.0f m" % (kind["name"], heights.max(), heights[0].min(), heights[0].max()))
    return heights, detail, h


def preview(path, h):
    gz, gx = np.gradient(h, CELL)
    n = 1.0 / np.sqrt(gx ** 2 + gz ** 2 + 1)
    lit = np.clip((gx * 0.6 + gz * 0.35 + 0.72) * n, 0, 1)
    Image.fromarray((lit * 255).astype(np.uint8)).save(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", default="")
    args = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    heights, details = [], []
    for kind in KINDS:
        hh, dd, raw = pack(kind)
        heights.append(hh)
        details.append(dd)
        if args.preview:
            os.makedirs(args.preview, exist_ok=True)
            preview(os.path.join(args.preview, kind["name"] + ".png"), raw)
    v = np.clip(np.concatenate(heights) / MAX_HEIGHT * 65535, 0, 65535).astype(np.uint16)
    rgb = np.stack([v >> 8, v & 255, np.zeros_like(v)], -1).astype(np.uint8)
    Image.fromarray(rgb).save(os.path.join(OUT, "range_heights.png"), optimize=True)
    im = np.round(np.concatenate(details) * 255).astype(np.uint8)
    Image.fromarray(im, "RGBA").save(os.path.join(OUT, "range_detail.png"), optimize=True)


if __name__ == "__main__":
    main()
