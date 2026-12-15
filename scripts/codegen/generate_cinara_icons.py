#!/usr/bin/env python3
"""Generate every platform's app icon from the Cinara artwork.

Sources (committed):

* assets/cinara_icon.png: the app icon, a black rounded tile (512x512).
* assets/cinara_logo.png: the mark alone on a transparent background.
* docs/brand/cinara-title.png: the mark plus the CINARA wordmark, for wide tiles.

Outputs (committed): Android launcher, adaptive, monochrome, notification and TV banner
images; the tvOS App Icon image stacks and Top Shelf images; the iOS and macOS Icon
Composer layer; the Windows .ico and MSIX assets; the in-app picker's default TV previews.
The Tizen launcher icon is tizen/shared/res/ic_launcher.png.

Needs Pillow. Run from the repository root:
    python3 scripts/codegen/generate_cinara_icons.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
TILE = Image.open(ROOT / "assets/cinara_icon.png").convert("RGBA")
MARK = Image.open(ROOT / "assets/cinara_logo.png").convert("RGBA")
TITLE = Image.open(ROOT / "docs/brand/cinara-title.png").convert("RGBA")
BLACK = (0, 0, 0, 255)
RES = ROOT / "android/app/src/main/res"


def _crop_to_content(image: Image.Image) -> Image.Image:
    box = image.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox()
    return image.crop(box) if box else image


MARK_TIGHT = _crop_to_content(MARK)
TITLE_TIGHT = _crop_to_content(TITLE)


def fit(image: Image.Image, width: int, height: int) -> Image.Image:
    scale = min(width / image.width, height / image.height)
    return image.resize((max(1, round(image.width * scale)), max(1, round(image.height * scale))), Image.LANCZOS)


def canvas(width: int, height: int, art: Image.Image, fraction: float, background=(0, 0, 0, 0)) -> Image.Image:
    """[art] centred on a [width]x[height] canvas, filling [fraction] of its smaller box."""
    out = Image.new("RGBA", (width, height), background)
    piece = fit(art, round(width * fraction), round(height * fraction))
    out.alpha_composite(piece, ((width - piece.width) // 2, (height - piece.height) // 2))
    return out


def silhouette(image: Image.Image) -> Image.Image:
    """White shape from [image]'s alpha, for monochrome and notification icons."""
    alpha = image.getchannel("A").point(lambda a: 255 if a > 96 else 0)
    out = Image.new("RGBA", image.size, (255, 255, 255, 0))
    out.putalpha(alpha)
    return out


def save(image: Image.Image, path: Path, mode: str | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    (image.convert(mode) if mode else image).save(path, optimize=True)
    print(path.relative_to(ROOT))


def android() -> None:
    for density, size in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        save(TILE.resize((size, size), Image.LANCZOS), RES / f"mipmap-{density}/ic_launcher.png")
    # Adaptive layers are 108dp; the mark stays inside the 66dp safe circle.
    for density, size in {"xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}.items():
        foreground = canvas(size, size, MARK_TIGHT, 0.56)
        save(foreground, RES / f"drawable-{density}/ic_launcher_foreground.png")
        save(silhouette(foreground), RES / f"drawable-{density}/ic_launcher_monochrome.png")
    for density, size in {"mdpi": 24, "hdpi": 36, "xhdpi": 48, "xxhdpi": 72, "xxxhdpi": 96}.items():
        save(silhouette(canvas(size, size, MARK_TIGHT, 0.92)), RES / f"drawable-{density}/ic_stat_notification.png")
    for density, (width, height) in {"xhdpi": (320, 180), "xxhdpi": (480, 270), "xxxhdpi": (640, 360)}.items():
        save(canvas(width, height, TITLE_TIGHT, 0.8, BLACK), RES / f"drawable-{density}/tv_banner.png", "RGB")


def tvos() -> None:
    brand = ROOT / "tvos/Runner/Assets.xcassets/AppIcon.brandassets"
    stacks = {
        "App Icon.imagestack": {"": (400, 240), "@2x": (800, 480)},
        "App Icon - App Store.imagestack": {"": (1280, 768)},
    }
    for stack, sizes in stacks.items():
        for suffix, (width, height) in sizes.items():
            layers = brand / stack
            save(Image.new("RGB", (width, height), BLACK[:3]), layers / f"Back.imagestacklayer/Content.imageset/Back{suffix}.png")
            save(Image.new("RGBA", (width, height), (0, 0, 0, 0)), layers / f"Middle.imagestacklayer/Content.imageset/Middle{suffix}.png")
            save(canvas(width, height, MARK_TIGHT, 0.62), layers / f"Front.imagestacklayer/Content.imageset/Front{suffix}.png")
    save(canvas(1920, 720, TITLE_TIGHT, 0.55, BLACK), brand / "Top Shelf Image.imageset/top-shelf.png")
    for suffix, (width, height) in {"": (2320, 720), "@2x": (4640, 1440)}.items():
        save(canvas(width, height, TITLE_TIGHT, 0.5, BLACK), brand / f"Top Shelf Image Wide.imageset/top-shelf-wide{suffix}.png", "RGB")


def apple_icon_composer() -> None:
    # Icon Composer draws the layer over the icon.json fill (black) and applies the mask.
    for platform in ("ios", "macos"):
        save(canvas(1024, 1024, MARK_TIGHT, 0.78), ROOT / platform / "plezy.icon/Assets/cinara-mark.png")


def windows() -> None:
    ico = ROOT / "windows/runner/resources/app_icon.ico"
    TILE.save(ico, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print(ico.relative_to(ROOT))
    msix = ROOT / "windows/msix/assets"
    for path in sorted(msix.glob("*.png")):
        width, height = Image.open(path).size
        if width != height:
            image = canvas(width, height, TITLE_TIGHT, 0.86)
        elif "unplated" in path.name:
            image = canvas(width, height, MARK_TIGHT, 0.96)
        else:
            image = TILE.resize((width, height), Image.LANCZOS)
        save(image, path)


def previews() -> None:
    out = ROOT / "assets/app_icons/previews"
    out.mkdir(parents=True, exist_ok=True)
    tv = canvas(800, 480, MARK_TIGHT, 0.62, BLACK)
    for name, image in (("default-tvos.webp", tv), ("default-androidtv.webp", canvas(640, 360, TITLE_TIGHT, 0.8, BLACK))):
        side = min(image.size)
        left, top = (image.width - side) // 2, (image.height - side) // 2
        square = image.crop((left, top, left + side, top + side)).resize((216, 216), Image.LANCZOS).convert("RGB")
        square.save(out / name, quality=90)
        print((out / name).relative_to(ROOT))


if __name__ == "__main__":
    android()
    tvos()
    apple_icon_composer()
    windows()
    previews()
