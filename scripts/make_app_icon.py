r"""Draws the Android launcher icon: the leaf of the login screen's logo
(Icons.eco, glyph U+E217 of Flutter's Material Icons font) in white on the
app's header gradient (AppColors.primaryDark to AppColors.primary).

It writes the legacy icons (mipmap-*/ic_launcher.png) and the adaptive icon's
foreground (mipmap-*/ic_launcher_foreground.png). The adaptive icon itself is
mipmap-anydpi-v26/ic_launcher.xml, with its background in
drawable/ic_launcher_background.xml. From the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\make_app_icon.py
"""
import shutil
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "android" / "app" / "src" / "main" / "res"
LEAF = ""
DARK, LIGHT = np.array([0x1E, 0x5E, 0x38]), np.array([0x2E, 0x7D, 0x4F])
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}  # pixels per dp
SUPERSAMPLE = 4  # drawn larger, then shrunk, for smooth edges


def material_icons_font() -> Path:
    flutter = shutil.which("flutter")
    if not flutter:
        raise SystemExit("Flutter is not on PATH; its Material Icons font draws the leaf.")
    return Path(flutter).resolve().parents[1] / "bin" / "cache" / "artifacts" / "material_fonts" / "materialicons-regular.otf"


def gradient(size: int) -> Image.Image:
    # Top-left dark to bottom-right light, like the login header.
    t = np.add.outer(np.arange(size), np.arange(size)) / (2 * (size - 1))
    return Image.fromarray((DARK + (LIGHT - DARK) * t[..., None]).round().astype(np.uint8), "RGB").convert("RGBA")


def leaf(size: int, glyph_size: float, font_path: Path) -> Image.Image:
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    font = ImageFont.truetype(str(font_path), round(glyph_size))
    draw = ImageDraw.Draw(layer)
    left, top, right, bottom = draw.textbbox((0, 0), LEAF, font=font)
    draw.text(((size - (right - left)) / 2 - left, (size - (bottom - top)) / 2 - top), LEAF, font=font,
              fill=(255, 255, 255, 255))
    return layer


def legacy_icon(pixels: int, font_path: Path) -> Image.Image:
    """A 48 dp rounded square, for Android before 8.0."""
    size = pixels * SUPERSAMPLE
    margin = size / 24  # 2 of 48 dp
    art = gradient(size)
    art.alpha_composite(leaf(size, 0.62 * (size - 2 * margin), font_path))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((margin, margin, size - margin, size - margin),
                                           radius=0.23 * (size - 2 * margin), fill=255)
    art.putalpha(mask)
    return art.resize((pixels, pixels), Image.LANCZOS)


def adaptive_foreground(pixels: int, font_path: Path) -> Image.Image:
    """The leaf on a 108 dp transparent layer. Phones show its middle 72 dp,
    so the leaf is sized as on the legacy icon and stays in the 66 dp safe circle."""
    size = pixels * SUPERSAMPLE
    return leaf(size, 0.62 * size * 72 / 108, font_path).resize((pixels, pixels), Image.LANCZOS)


def main():
    font_path = material_icons_font()
    for density, scale in DENSITIES.items():
        folder = RES / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        legacy_icon(round(48 * scale), font_path).save(folder / "ic_launcher.png", optimize=True)
        adaptive_foreground(round(108 * scale), font_path).save(folder / "ic_launcher_foreground.png", optimize=True)
        print(f"{density}: ic_launcher.png and ic_launcher_foreground.png")


if __name__ == "__main__":
    main()
