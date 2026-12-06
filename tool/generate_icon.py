"""Генерация иконки Ownkey Chat.

Рисует латунную плитку с тёмной замочной скважиной. Цвета совпадают с
палитрой приложения (lib/app/theme.dart): AppColors.brandGradient и
AppColors.onAccentDark.

Запуск из корня проекта:

    python tool/generate_icon.py
    dart run flutter_launcher_icons

Требуется Pillow.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "icon"

SIZE = 1024
SS = 2  # суперсэмплинг: рисуем в 2x и уменьшаем

BRASS_START = (0xF0, 0xB8, 0x61)  # #F0B861
BRASS_END = (0xD0, 0x7C, 0x3F)  # #D07C3F
INK = (0x23, 0x15, 0x05)  # #231505


def brass_gradient(size: int) -> Image.Image:
    """Диагональный градиент латуни, построенный на маленькой сетке."""
    grid = 64
    small = Image.new("RGB", (grid, grid))
    pixels = small.load()
    for y in range(grid):
        for x in range(grid):
            t = (x + y) / (2 * (grid - 1))
            pixels[x, y] = tuple(
                round(BRASS_START[i] + (BRASS_END[i] - BRASS_START[i]) * t)
                for i in range(3)
            )
    return small.resize((size, size), Image.Resampling.BICUBIC).convert("RGBA")


def keyhole_mask(size: int, glyph_scale: float = 1.0) -> Image.Image:
    """Чёрно-белая маска скважины: круг + расширяющийся книзу ствол."""
    canvas = size * SS
    part = Image.new("L", (canvas, canvas), 0)
    draw = ImageDraw.Draw(part)

    cx = canvas / 2
    circle_r = canvas * 0.13
    circle_cy = canvas * 0.355

    draw.ellipse(
        [
            cx - circle_r,
            circle_cy - circle_r,
            cx + circle_r,
            circle_cy + circle_r,
        ],
        fill=255,
    )

    # Ствол выходит из нижней части круга и расширяется к низу.
    top_y = circle_cy + circle_r * 0.95
    bottom_y = circle_cy + circle_r * 2.95
    top_half = circle_r * 0.33
    bottom_half = circle_r * 0.72

    draw.polygon(
        [
            (cx - top_half, top_y),
            (cx + top_half, top_y),
            (cx + bottom_half, bottom_y),
            (cx - bottom_half, bottom_y),
        ],
        fill=255,
    )

    # Скругляем низ ствола, чтобы силуэт не был «обрубленным».
    bottom_r = bottom_half
    draw.ellipse(
        [
            cx - bottom_r,
            bottom_y - bottom_r * 0.42,
            cx + bottom_r,
            bottom_y + bottom_r * 0.42,
        ],
        fill=255,
    )

    mask = part.resize((size, size), Image.Resampling.LANCZOS)
    if glyph_scale == 1.0:
        return mask

    scaled = mask.resize(
        (round(size * glyph_scale), round(size * glyph_scale)),
        Image.Resampling.LANCZOS,
    )
    centered = Image.new("L", (size, size), 0)
    offset = (size - scaled.width) // 2
    centered.paste(scaled, (offset, offset))
    return centered


def build_plate(size: int, glyph_scale: float) -> Image.Image:
    plate = brass_gradient(size)
    mask = keyhole_mask(size, glyph_scale)
    plate.paste(INK + (255,), (0, 0), mask)
    return plate


def build_foreground(size: int, glyph_scale: float) -> Image.Image:
    foreground = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    mask = keyhole_mask(size, glyph_scale)
    foreground.paste(INK + (255,), (0, 0), mask)
    return foreground


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)

    icon = build_plate(SIZE, 1.0)
    icon.save(OUT / "app_icon.png")
    icon.resize((512, 512), Image.Resampling.LANCZOS).save(
        OUT / "app_icon_512.png"
    )

    # Адаптивная иконка: глиф крупнее, потому что flutter_launcher_icons
    # заворачивает foreground в <inset 16%>. 1.45 * 0.68 ≈ 0.99 от плиты.
    build_foreground(SIZE, 1.45).save(OUT / "app_icon_foreground.png")

    print("Готово:")
    for name in ("app_icon.png", "app_icon_512.png", "app_icon_foreground.png"):
        path = OUT / name
        print(f"  {path.relative_to(ROOT)} — {path.stat().st_size} байт")


if __name__ == "__main__":
    main()
