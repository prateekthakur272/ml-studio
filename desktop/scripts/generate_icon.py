"""Procedural generator for the ML Studio app icon.

Regenerate everything (from the repo root):

    uv run --with pillow --with numpy python desktop/scripts/generate_icon.py

Design: macOS-style squircle tile in the app's dark surface colours, holding an
abstract neuron in the app accent #38BDF8: three inputs flow along curves into
one node, which feeds one output. Nodes share one horizontal axis and an even
vertical step, and the mark is centred on the tile.
Master is rendered at 1024px with 4x supersampling and downscaled with
LANCZOS. Sizes <= 64 use a bolder variant (larger nodes and
thicker links) so the icon stays readable. Output is deterministic.

Writes: macOS AppIcon.appiconset PNGs, Windows app_icon.ico, shared
assets/icon/app_icon.png (1024 master).
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT
SS = 4
S = 1024



def rgb(value):
    return np.array([(value >> 16) & 255, (value >> 8) & 255, value & 255], np.float32)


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
    # UI surfaces: raised panel at the top fading into the window background
    img = lerp(rgb(0x252932), rgb(0x101216), np.clip((y - 0.1) / 0.8, 0, 1))
    # soft accent light behind the mark
    g = np.exp(-(((x - 0.5) ** 2 + (y - 0.46) ** 2) / 0.07))
    return img + g[..., None] * (rgb(0x38BDF8) - img) * 0.13


def render(size, bold=False):
    W = size * SS
    k = W / S
    tile = Image.fromarray(np.clip(background(W), 0, 255).astype(np.uint8)).convert(
        "RGBA"
    )
    mark = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    draw = ImageDraw.Draw(mark)
    accent, lite = (56, 189, 248, 255), (196, 236, 255, 255)

    def dot(p, r, colour):
        x, y = p
        draw.ellipse(
            [(x - r) * k, (y - r) * k, (x + r) * k, (y + r) * k], fill=colour
        )

    # inputs, hub and output; leftmost and rightmost edges are equidistant
    # from the tile centre
    in_x, hub, out = 258, (578, 512), (766, 512)
    inputs = [(in_x, 512 + i * 220) for i in (-1, 0, 1)]
    link = 27 if bold else 18  # half width
    node = 66 if bold else 54

    # links: cubic curves stamped as overlapping discs for smooth edges
    for x, y in inputs:
        pts = ((x, y), (x + 160, y), (x + 160, 512), hub)
        for i in range(1201):
            t = i / 1200
            u = 1 - t
            weights = (u**3, 3 * u * u * t, 3 * u * t * t, t**3)
            q = [sum(w * p[j] for w, p in zip(weights, pts)) for j in (0, 1)]
            dot(q, link, accent)
    draw.rectangle(
        [hub[0] * k, (512 - link) * k, out[0] * k, (512 + link) * k], fill=accent
    )

    for p in inputs:
        dot(p, node, lite)
    dot(hub, 116 if bold else 104, accent)
    dot(hub, 54 if bold else 48, lite)
    dot(out, node, lite)

    # soft accent glow under the mark
    alpha = mark.getchannel("A").filter(ImageFilter.GaussianBlur(28 * k))
    glow = Image.new("RGBA", (W, W), accent)
    glow.putalpha(alpha.point(lambda v: int(v * 0.35)))
    tile.alpha_composite(glow)
    tile.alpha_composite(mark)

    # clip to the squircle
    mask = squircle_mask(W, W * 0.10)
    tile.putalpha(Image.fromarray((mask * 255).astype(np.uint8)))
    return tile.resize((size, size), Image.LANCZOS)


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
