"""Procedural generator for the ML Studio app icon.

Regenerate everything (from the repo root):

    uv run --with pillow --with numpy python scripts/generate_icon.py

Design: macOS-style squircle tile (indigo -> violet gradient with a faint
sky-blue glow matching the app accent), holding a brain drawn as a neural
network (two mirrored hemispheres of glossy nodes joined by glowing links).
Master is rendered at 1024px with 4x supersampling and downscaled with
LANCZOS. Sizes <= 64 use a bolder variant (bigger nodes, thicker links) so the
icon stays readable. Output is deterministic.

Writes: macOS AppIcon.appiconset PNGs, Windows app_icon.ico, shared
assets/icon/app_icon.png (1024 master).
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "apps" / "desktop"
SS = 4
S = 1024

# Left hemisphere nodes (x < 512) in 1024 space; mirrored for the right one.
LEFT = [
    (452, 262),
    (356, 292),
    (278, 366),
    (246, 466),
    (274, 568),
    (350, 650),
    (452, 694),
    (440, 372),
    (352, 442),
    (448, 494),
    (356, 556),
    (452, 600),
]
MID = [(512, 318), (512, 540), (512, 676)]  # shared midline nodes
R_BIG = 30


def nodes():
    pts = list(LEFT) + [(1024 - x, y) for x, y in LEFT] + MID
    f = 1.14  # scale about the tile centre
    return [(512 + (x - 512) * f, 490 + (y - 480) * f) for x, y in pts]


def edges(pts, maxd=155):
    es = set()
    for i, a in enumerate(pts):
        d = sorted(
            (np.hypot(a[0] - b[0], a[1] - b[1]), j) for j, b in enumerate(pts) if j != i
        )
        for dist, j in d[:3]:
            if dist <= maxd:
                es.add((min(i, j), max(i, j)))
    return es


def squircle_mask(size, margin, n=4.0):
    c = size / 2
    r = size / 2 - margin
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    v = (np.abs(x + 0.5 - c) / r) ** n + (np.abs(y + 0.5 - c) / r) ** n
    return np.clip((1.0 - v) * r * n / 2.0 + 0.5, 0, 1)  # ~1px soft edge


def lerp(a, b, t):
    return a + (b - a) * t[..., None]


def background(size):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / size
    t = np.clip((x * 0.45 + y * 0.9) / 1.35, 0, 1)
    c0 = np.array([30, 27, 92], np.float32)  # deep indigo
    c1 = np.array([124, 58, 237], np.float32)  # violet
    img = lerp(c0, c1, t)
    # sky-blue accent glow, lower right
    g = np.exp(-(((x - 0.85) ** 2 + (y - 0.95) ** 2) / 0.10))
    img = img + g[..., None] * (np.array([56, 189, 248], np.float32) - img) * 0.35
    # soft darkening vignette to push the brain forward
    v = np.exp(-(((x - 0.5) ** 2 + (y - 0.52) ** 2) / 0.22))
    img = img * (0.78 + 0.22 * v[..., None])
    # top-left sheen
    sh = np.clip(1 - np.hypot(x - 0.15, y - 0.05) / 0.85, 0, 1) ** 2
    img = img + sh[..., None] * (255 - img) * 0.16
    return img


def sphere_patch(r, bold):
    """Glossy sphere RGBA patch of radius r (px), light from top-left."""
    d = int(r * 2 + 4)
    y, x = np.mgrid[0:d, 0:d].astype(np.float32)
    cx = cy = d / 2
    dx, dy = (x + 0.5 - cx) / r, (y + 0.5 - cy) / r
    rr = np.hypot(dx, dy)
    a = np.clip((1 - rr) * r + 0.5, 0, 1)
    z = np.sqrt(np.clip(1 - rr**2, 0, 1))
    lx, ly, lz = -0.5, -0.6, 0.62
    diff = np.clip(dx * lx + dy * ly + z * lz, 0, 1)
    base_dark = np.array([40, 120, 220], np.float32)
    base_lite = np.array([200, 240, 255], np.float32)
    col = lerp(base_dark, base_lite, diff**0.9)
    # rim light on the lower-right edge (bevel feel)
    rim = np.clip((rr - 0.78) / 0.22, 0, 1) * np.clip(-(dx * lx + dy * ly), 0, 1)
    col = col + rim[..., None] * np.array([110, 90, 255], np.float32) * 0.5
    # specular highlight, top-left
    hd = np.hypot(dx + 0.35, dy + 0.38)
    spec = np.exp(-((hd / 0.26) ** 2)) * (0.9 if not bold else 0.7)
    col = col + spec[..., None] * (255 - col)
    return np.dstack([np.clip(col, 0, 255), a * 255]).astype(np.uint8)


def render(size, bold=False):
    W = size * SS
    k = W / S
    mask = squircle_mask(W, W * 0.10)
    bg = background(W)
    tile = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), "RGB").convert("RGBA")

    pts = nodes()
    MIDS = set(pts[-len(MID) :])
    es = edges(pts)
    lw = (13 if bold else 6) * k
    r_scale = 1.3 if bold else 1.0

    # glowing links
    links = Image.new("L", (W, W), 0)
    dr = ImageDraw.Draw(links)
    for i, j in es:
        dr.line(
            [(pts[i][0] * k, pts[i][1] * k), (pts[j][0] * k, pts[j][1] * k)],
            fill=255,
            width=max(1, int(lw)),
        )
    glow = links.filter(ImageFilter.GaussianBlur(14 * k))
    glow = glow.point(lambda v: min(255, int(v * 1.8)))
    tile.alpha_composite(
        Image.merge(
            "RGBA",
            (
                Image.new("L", (W, W), 90),
                Image.new("L", (W, W), 200),
                Image.new("L", (W, W), 255),
                glow.point(lambda v: int(v * 0.8)),
            ),
        )
    )
    tile.alpha_composite(
        Image.merge(
            "RGBA",
            (
                Image.new("L", (W, W), 200),
                Image.new("L", (W, W), 235),
                Image.new("L", (W, W), 255),
                links.point(lambda v: int(v * 0.85)),
            ),
        )
    )

    # node shadows (one blurred layer)
    sh = Image.new("L", (W, W), 0)
    sd = ImageDraw.Draw(sh)
    for x, y in pts:
        r = R_BIG * r_scale * k
        sd.ellipse(
            [
                x * k - r + 5 * k,
                y * k - r + 11 * k,
                x * k + r + 5 * k,
                y * k + r + 11 * k,
            ],
            fill=170,
        )
    sh = sh.filter(ImageFilter.GaussianBlur(9 * k))
    tile.alpha_composite(
        Image.merge(
            "RGBA",
            (
                Image.new("L", (W, W), 12),
                Image.new("L", (W, W), 8),
                Image.new("L", (W, W), 50),
                sh,
            ),
        )
    )

    # glossy spheres (midline nodes slightly smaller for depth variety)
    for idx, (x, y) in enumerate(pts):
        rad = R_BIG * (0.82 if (x, y) in MIDS else 1.0) * r_scale
        patch = Image.fromarray(sphere_patch(rad * k, bold), "RGBA")
        tile.alpha_composite(
            patch,
            (round(x * k - patch.width / 2), round(y * k - patch.height / 2)),
        )

    # clip to the squircle
    alpha = Image.fromarray((mask * 255).astype(np.uint8), "L")
    tile.putalpha(alpha)
    out = tile.resize((size, size), Image.LANCZOS)
    return out


def main():
    master = render(S)
    cache = {S: master}

    def get(sz):
        if sz not in cache:
            if sz <= 64:
                cache[sz] = render(sz * 8 if sz < 128 else sz, bold=True).resize(
                    (sz, sz), Image.LANCZOS
                )
            else:
                cache[sz] = master.resize((sz, sz), Image.LANCZOS)
        return cache[sz]

    mac = APP / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for sz in (16, 32, 64, 128, 256, 512, 1024):
        get(sz).save(mac / f"app_icon_{sz}.png")

    ico_sizes = [16, 24, 32, 48, 64, 128, 256]
    imgs = [
        get(s)
        if s in (16, 32, 64, 128, 256)
        else render(s * 8, bold=True).resize((s, s), Image.LANCZOS)
        for s in ico_sizes
    ]
    imgs[-1].save(
        APP / "windows/runner/resources/app_icon.ico",
        sizes=[(s, s) for s in ico_sizes],
        append_images=imgs[:-1],
    )

    (APP / "assets/icon").mkdir(parents=True, exist_ok=True)
    master.save(APP / "assets/icon/app_icon.png")
    print("done")


if __name__ == "__main__":
    main()
