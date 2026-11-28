"""Build the app icon, splash and login background images.

Scene: the low-poly tree from the logo artwork (app_logo_source.webp) in front of the
Munich sky background (render_background.html + skyline_wide.svg).

1. Cut the tree out of the artwork: the artwork is a tree on an almost uniform cream
   background (inside a rounded-square frame with transparent corners). Coloured pixels
   become the tree (soft edges, colours un-mixed from the cream); pixels that are only a
   darker cream become a semi-transparent shadow, so the shadow under the trunk falls on
   the new background.
2. Render the background for each canvas with headless Edge.
3. Composite the tree onto it.

All canvases share one layout in 1024x1024 "design units" (the background's own
coordinates); each canvas is a window onto it: (width, height, zoom, centre x, centre y).

Needs numpy, ffmpeg on PATH and Microsoft Edge (set EDGE to its path if it is elsewhere):
    conda run -n hackatum2026 python frontend/assets/icon/make_logo_assets.py <out_dir>
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
SRC = HERE / "app_logo_source.webp"
BACKGROUND = HERE / "render_background.html"
EDGE = os.environ.get("EDGE", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")
N = 1024

# Where the tree stands in the scene: this point of the artwork (source px) goes to
# TREE_AT (design units), scaled by TREE_SCALE design units per source px.
TREE_BASE_SRC = (512, 858)  # x: centre of the whole tree (crown is fuller on the right)
TREE_AT = (512, 815)
TREE_SCALE = 0.74

CANVASES = {
    # name: (width, height, zoom, design centre x, design centre y)
    "icon_1024": (1024, 1024, 1.25, 512, 530),         # iOS / Android legacy / web icons
    "adaptive_1536": (1536, 1536, 1.25, 512, 530),     # Android 8+ layer, 25% mask margin
    "maskable_1280": (1280, 1280, 1.25, 512, 530),     # web maskable, 80% safe zone
    "splash_portrait": (1440, 3200, 1.62, 512, 520),
    "splash_landscape": (2560, 1440, 1.6, 512, 520),
    # Login: scene low on the screen, so the form floats in the sky above the tree.
    "login_portrait": (1440, 3200, 1.5, 512, 150),
}


def run(cmd, **kw):
    return subprocess.run(cmd, check=True, **kw)


def read_rgba(path, w=N, h=N):
    raw = run(["ffmpeg", "-v", "error", "-i", str(path), "-f", "rawvideo", "-pix_fmt", "rgba",
               "-"], capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(h, w, 4).astype(np.float32)


def write_rgba(path, rgba):
    h, w, _ = rgba.shape
    run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{w}x{h}",
         "-i", "-", str(path)], input=np.clip(rgba + 0.5, 0, 255).astype(np.uint8).tobytes())


def cream_rows(img):
    """Cream colour per row, from a strip left of the tree inside the rounded square."""
    strip, alpha = img[:, 50:120, :3], img[:, 50:120, 3]
    rows = np.full((N, 3), np.nan, np.float32)
    for y in range(N):
        ok = alpha[y] >= 255
        if ok.sum() > 20:
            rows[y] = np.median(strip[y][ok], axis=0)
    valid = np.where(~np.isnan(rows[:, 0]))[0]
    for c in range(3):
        rows[:, c] = np.interp(np.arange(N), valid, rows[valid, c])
    k = np.ones(25) / 25
    return np.stack([np.convolve(np.pad(rows[:, c], 12, mode="edge"), k, "valid")
                     for c in range(3)], axis=1)


def cut_out_tree(img):
    """RGBA of the tree (and its shadow) without the cream background and frame."""
    cream = np.broadcast_to(cream_rows(img)[:, None, :], (N, N, 3))
    rgb = img[:, :, :3]
    ratio = rgb / np.maximum(cream, 1)
    # Colour shift from the cream (tree) vs. plain darkening (shadow)
    spread = ratio.max(axis=2) - ratio.min(axis=2)
    tree_a = np.clip((spread - 0.03) / 0.09, 0, 1)
    # Very dark pixels are tree even if grey-ish
    tree_a = np.maximum(tree_a, np.clip((0.45 - ratio.mean(axis=2)) / 0.1, 0, 1))
    shadow_a = np.clip(1 - ratio.mean(axis=2), 0, 1) * (1 - tree_a)
    # Un-mix the tree colour from the cream at soft edges
    a = np.maximum(tree_a, 1e-3)[..., None]
    tree_rgb = np.clip((rgb - (1 - a) * cream) / a, 0, 255)
    alpha = tree_a + shadow_a
    out_rgb = tree_rgb * (tree_a / np.maximum(alpha, 1e-3))[..., None]  # shadow is black
    # Only inside the rounded square (drop the frame and its drop shadow)
    inside = (img[:, :, 3] >= 255).astype(np.float32)
    for _ in range(18):
        inside[1:, :] = np.minimum(inside[1:, :], inside[:-1, :])
        inside[:-1, :] = np.minimum(inside[:-1, :], inside[1:, :])
        inside[:, 1:] = np.minimum(inside[:, 1:], inside[:, :-1])
        inside[:, :-1] = np.minimum(inside[:, :-1], inside[:, 1:])
    alpha = alpha * inside
    alpha[alpha < 0.02] = 0  # clean up noise in the cream
    return np.dstack([out_rgb, alpha * 255])


def render_background(path, w, h, s, cx, cy):
    url = BACKGROUND.as_uri() + f"?w={w}&h={h}&s={s}&cx={cx}&cy={cy}"
    with tempfile.TemporaryDirectory() as profile:
        run([EDGE, "--headless=new", f"--user-data-dir={profile}", "--hide-scrollbars",
             "--force-device-scale-factor=1", "--allow-file-access-from-files",
             f"--window-size={w},{h}", "--virtual-time-budget=5000",
             f"--screenshot={path}", url], capture_output=True)
    if not Path(path).exists():
        raise RuntimeError(f"Edge did not render {path}")


def main(out_dir):
    out = Path(out_dir).resolve()
    out.mkdir(parents=True, exist_ok=True)
    tree = out / "tree_cutout.png"
    write_rgba(tree, cut_out_tree(read_rgba(SRC)))
    for name, (w, h, s, cx, cy) in CANVASES.items():
        bg = out / f"_bg_{name}.png"
        render_background(bg, w, h, s, cx, cy)
        k = TREE_SCALE * s  # canvas px per source px
        x0 = round(w / 2 + (TREE_AT[0] - cx) * s - TREE_BASE_SRC[0] * k)
        y0 = round(h / 2 + (TREE_AT[1] - cy) * s - TREE_BASE_SRC[1] * k)
        size = round(N * k)
        run(["ffmpeg", "-v", "error", "-y", "-i", str(bg), "-i", str(tree), "-filter_complex",
             f"[1]scale={size}:{size}:flags=lanczos[t];[0][t]overlay={x0}:{y0}:format=auto",
             "-pix_fmt", "rgb24", str(out / f"{name}.png")])
        bg.unlink()
        print(name, w, h)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "logo_out")
