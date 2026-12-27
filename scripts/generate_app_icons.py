#!/usr/bin/env python3
"""Generate EggplantMarkdown app icons for macOS and Android.

Source master (full-bleed opaque 1024x1024 PNG):
  tools/app-icon-preview/candidates/A2-square-folded-M-1024-raw.png

macOS:
  Inset to Apple's optical icon grid (~824/1024) and mask with a ~22.37%
  continuous rounded-rect silhouette (transparent outside), using the shared
  helper in ~/.agents/skills/macos-app-icon/scripts/apply_macos_icon_mask.py.

Android:
  - Legacy mipmaps (mdpi..xxxhdpi): full-bleed square art at standard sizes.
  - Adaptive icons (mipmap-anydpi-v26):
      * Background: seamless diagonal gradient matching A2's Dark Purple corners.
      * Foreground: A2 centered and scaled so the folded white square card sits
        comfortably inside the 66/108dp safe zone, with its outer margin smoothly
        feathered to alpha=0 so zero hard seam appears under any OEM mask.

Usage:
  python3 scripts/generate_app_icons.py
"""

from __future__ import annotations

import argparse
import importlib.util
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SRC = (
    ROOT
    / "tools"
    / "app-icon-preview"
    / "candidates"
    / "A2-square-folded-M-1024-raw.png"
)
MAC_DEST = ROOT / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
ANDROID_RES = ROOT / "android" / "app" / "src" / "main" / "res"

MAC_UNIQUE_SIZES = (16, 32, 64, 128, 256, 512, 1024)
MAC_CONTENTS = [
    ("app_icon_16.png", "16x16", "1x"),
    ("app_icon_32.png", "16x16", "2x"),
    ("app_icon_32.png", "32x32", "1x"),
    ("app_icon_64.png", "32x32", "2x"),
    ("app_icon_128.png", "128x128", "1x"),
    ("app_icon_256.png", "128x128", "2x"),
    ("app_icon_256.png", "256x256", "1x"),
    ("app_icon_512.png", "256x256", "2x"),
    ("app_icon_512.png", "512x512", "1x"),
    ("app_icon_1024.png", "512x512", "2x"),
]

ANDROID_MIPMAP = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

# Android adaptive layer size at xxxhdpi (108dp * 4x).
ADAPTIVE_PX = 432
# Place the 1024 full-bleed art at 60% of the 108dp adaptive canvas so the
# 67.8% white card occupies ~40.7% of 108dp (~56.5% of the 72dp visible circle),
# giving comfortable optical breathing room on both circular and squircle launchers.
ADAPTIVE_ART_FRAC = 0.60


def _load_mask_module():
    path = (
        Path.home()
        / ".agents"
        / "skills"
        / "macos-app-icon"
        / "scripts"
        / "apply_macos_icon_mask.py"
    )
    spec = importlib.util.spec_from_file_location("macos_icon_mask", path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load mask helper: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _hex(rgb: tuple[int, int, int]) -> str:
    return f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"


def write_macos(raw: Image.Image) -> Path:
    mask_mod = _load_mask_module()
    master = mask_mod.apply_macos_icon_mask(raw.convert("RGBA"))
    bbox = master.getchannel("A").getbbox()
    if bbox != (100, 100, 924, 924):
        print(f"warning: unexpected alpha bbox {bbox} (expected (100, 100, 924, 924))")

    MAC_DEST.mkdir(parents=True, exist_ok=True)
    for px in MAC_UNIQUE_SIZES:
        out = MAC_DEST / f"app_icon_{px}.png"
        resized = (
            master
            if px == 1024
            else master.resize((px, px), Image.Resampling.LANCZOS)
        )
        resized.save(out, format="PNG")
        print(f"macOS {px:4d}px -> {out.relative_to(ROOT)}")

    contents = {
        "images": [
            {"filename": name, "idiom": "mac", "scale": scale, "size": size}
            for name, size, scale in MAC_CONTENTS
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (MAC_DEST / "Contents.json").write_text(
        json.dumps(contents, indent=2) + "\n", encoding="utf-8"
    )
    print(f"macOS Contents.json updated (master app_icon_1024.png bbox={bbox})")
    return MAC_DEST / "app_icon_1024.png"


def _feather_foreground(art: Image.Image, canvas_px: int) -> Image.Image:
    """Center art in adaptive canvas with smooth rounded-rect SDF feathering.

    Keeps the entire white card (including its corners) 100% opaque while
    smoothly fading only the outer dark-purple glow region to transparent so
    there is zero seam on any Android OEM mask.
    """
    inner = int(round(canvas_px * ADAPTIVE_ART_FRAC))
    scaled = art.convert("RGBA").resize((inner, inner), Image.Resampling.LANCZOS)

    cx = (inner - 1) / 2.0
    cy = (inner - 1) / 2.0
    # Card occupies ~67.8% of the square art; keep a generous halo opaque.
    card_half = inner * 0.345
    corner_r = inner * 0.11
    fade_end = inner * 0.145

    alpha = Image.new("L", (inner, inner), 255)
    apx = alpha.load()
    for y in range(inner):
        ay = abs(y - cy) - (card_half - corner_r)
        for x in range(inner):
            ax = abs(x - cx) - (card_half - corner_r)
            qx = max(ax, 0.0)
            qy = max(ay, 0.0)
            # Signed distance outside the rounded square card.
            dist = (qx * qx + qy * qy) ** 0.5 + min(max(ax, ay), 0.0) - corner_r
            if dist <= 0.0:
                apx[x, y] = 255
            elif dist >= fade_end:
                apx[x, y] = 0
            else:
                # Start keeping inner glow solid, smoothly fade to 0.
                t = (fade_end - dist) / fade_end
                s = t * t * (3.0 - 2.0 * t)
                apx[x, y] = int(round(255 * s))

    scaled.putalpha(alpha)

    canvas = Image.new("RGBA", (canvas_px, canvas_px), (0, 0, 0, 0))
    pad = (canvas_px - inner) // 2
    canvas.paste(scaled, (pad, pad), scaled)
    return canvas


def write_android(raw: Image.Image) -> None:
    rgb = raw.convert("RGB")
    w, h = rgb.size
    tl = rgb.getpixel((0, 0))
    br = rgb.getpixel((w - 1, h - 1))
    mid = (
        (rgb.getpixel((w - 1, 0))[0] + rgb.getpixel((0, h - 1))[0]) // 2,
        (rgb.getpixel((w - 1, 0))[1] + rgb.getpixel((0, h - 1))[1]) // 2,
        (rgb.getpixel((w - 1, 0))[2] + rgb.getpixel((0, h - 1))[2]) // 2,
    )

    # Legacy density mipmaps (full-bleed square art).
    for folder, px in ANDROID_MIPMAP.items():
        dest_dir = ANDROID_RES / folder
        dest_dir.mkdir(parents=True, exist_ok=True)
        out = dest_dir / "ic_launcher.png"
        rgb.resize((px, px), Image.Resampling.LANCZOS).save(out, format="PNG")
        print(f"Android legacy {folder:14s} {px:3d}px -> {out.relative_to(ROOT)}")

    drawable = ANDROID_RES / "drawable"
    drawable.mkdir(parents=True, exist_ok=True)

    # Seamless diagonal gradient background matching A2's actual corners.
    bg_xml = f"""<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <gradient
        android:type="linear"
        android:angle="315"
        android:startColor="{_hex(tl)}"
        android:centerColor="{_hex(mid)}"
        android:endColor="{_hex(br)}" />
</shape>
"""
    (drawable / "ic_launcher_background.xml").write_text(bg_xml, encoding="utf-8")
    print(
        f"Android adaptive background gradient: "
        f"{_hex(tl)} -> {_hex(mid)} -> {_hex(br)}"
    )

    fg = _feather_foreground(rgb, ADAPTIVE_PX)
    fg_out = drawable / "ic_launcher_foreground.png"
    fg.save(fg_out, format="PNG")
    print(f"Android adaptive foreground {ADAPTIVE_PX}px -> {fg_out.relative_to(ROOT)}")

    anydpi = ANDROID_RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive_xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(adaptive_xml, encoding="utf-8")
    (anydpi / "ic_launcher_round.xml").write_text(adaptive_xml, encoding="utf-8")
    print("Android adaptive ic_launcher.xml & ic_launcher_round.xml written")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", type=Path, default=DEFAULT_SRC)
    parser.add_argument(
        "--platform",
        choices=("macos", "android"),
        action="append",
        help="Generate only the selected platform (repeatable).",
    )
    args = parser.parse_args()
    src = args.src.resolve()
    if not src.is_file():
        raise SystemExit(f"missing source icon: {src}")

    raw = Image.open(src)
    if raw.size != (1024, 1024):
        raw = raw.resize((1024, 1024), Image.Resampling.LANCZOS)

    platforms = args.platform or ["macos", "android"]
    print(f"source: {src}")
    for platform in platforms:
        if platform == "macos":
            write_macos(raw)
        elif platform == "android":
            write_android(raw)
    print("done")


if __name__ == "__main__":
    main()
