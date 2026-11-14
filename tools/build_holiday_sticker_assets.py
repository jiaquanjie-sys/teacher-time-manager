"""Prepare confirmed Scheme A images as transparent Flutter assets."""

from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageFilter


ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = Path(
    r"C:\Users\Administrator\.cursor\projects\d-teacher-time-manager\assets"
)
OUTPUT_DIR = ROOT / "app_flutter" / "assets" / "holiday_stickers"
SOURCE_FILES = {
    "new_year": "holiday-a-new-year.png",
    "spring_festival": "holiday-a-spring-festival.png",
    "qingming": "holiday-a-qingming.png",
    "labor_day": "holiday-a-labor-day.png",
    "dragon_boat": "holiday-a-dragon-boat.png",
    "mid_autumn": "holiday-a-mid-autumn.png",
    "national_day": "holiday-a-national-day.png",
    "workday": "holiday-a-workday.png",
    "rest": "holiday-a-rest-v2.png",
}


def make_transparent(source_path: Path) -> Image.Image:
    rgb = np.array(Image.open(source_path).convert("RGB"))
    near_white = np.all(rgb >= 242, axis=2).astype(np.uint8)
    _, labels = cv2.connectedComponents(near_white, connectivity=8)
    border_labels = (
        set(labels[0, :])
        | set(labels[-1, :])
        | set(labels[:, 0])
        | set(labels[:, -1])
    )
    background = np.isin(labels, list(border_labels))
    alpha = np.where(background, 0, 255).astype(np.uint8)
    alpha = np.array(
        Image.fromarray(alpha).filter(ImageFilter.GaussianBlur(0.8))
    )

    ys, xs = np.where(alpha > 8)
    x0, x1 = xs.min(), xs.max() + 1
    y0, y1 = ys.min(), ys.max() + 1
    return Image.fromarray(np.dstack([rgb, alpha])[y0:y1, x0:x1], "RGBA")


def main() -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, filename in SOURCE_FILES.items():
        image = make_transparent(SOURCE_DIR / filename)
        scale = 512 / max(image.size)
        size = (
            max(1, round(image.width * scale)),
            max(1, round(image.height * scale)),
        )
        image.resize(size, Image.Resampling.LANCZOS).save(
            OUTPUT_DIR / f"{name}.png",
            optimize=True,
        )


if __name__ == "__main__":
    main()
