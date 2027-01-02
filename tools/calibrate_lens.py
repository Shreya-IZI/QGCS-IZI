#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "opencv-python-headless"]
# ///
"""Measure a camera's lens distortion from pictures of a checkerboard, for import into IZI GCS."""

from __future__ import annotations

import argparse
import json
import sys
from datetime import date
from pathlib import Path

import cv2
import numpy as np

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".bmp"}
MIN_PICTURES = 10
MAX_ERROR_PX = 1.5
MIN_COVERAGE = 0.7


def write_pattern(path: Path, columns: int, rows: int, square_mm: float) -> None:
    """Write a printable A4 landscape checkerboard with the given number of inner corners."""
    width, height = (columns + 1) * square_mm, (rows + 1) * square_mm
    left, top = (297 - width) / 2, (210 - height) / 2
    if left < 5 or top < 5:
        raise ValueError("The board does not fit on A4 paper. Use smaller squares.")
    squares = "".join(
        f'<rect x="{left + x * square_mm}" y="{top + y * square_mm}" width="{square_mm}" height="{square_mm}"/>'
        for y in range(rows + 1)
        for x in range(columns + 1)
        if (x + y) % 2 == 0
    )
    path.write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="297mm" height="210mm" viewBox="0 0 297 210">'
        f'<rect width="297" height="210" fill="white"/>{squares}</svg>\n'
    )


def find_corners(path: Path, columns: int, rows: int) -> tuple[tuple[int, int], np.ndarray | None]:
    """Return the picture size and the board's inner corners, or None for the corners if there is no full board."""
    image = cv2.imread(str(path), cv2.IMREAD_GRAYSCALE)
    if image is None:
        return (0, 0), None
    found, corners = cv2.findChessboardCornersSB(
        image, (columns, rows), flags=cv2.CALIB_CB_NORMALIZE_IMAGE
    )
    return (image.shape[1], image.shape[0]), corners if found else None


def coverage(corners: list[np.ndarray], size: tuple[int, int]) -> float:
    """Return the share of an 8 x 6 grid over the picture in which at least one corner was seen."""
    points = np.concatenate(corners).reshape(-1, 2) / np.array(size)
    cells = {(int(x * 8), int(y * 6)) for x, y in points}
    return len(cells) / 48


def calibrate(folder: Path, columns: int, rows: int) -> dict:
    """Calibrate from every usable picture in the folder. Raises ValueError when the result would be unreliable."""
    pictures = sorted(p for p in folder.iterdir() if p.suffix.lower() in IMAGE_SUFFIXES)
    corners: list[np.ndarray] = []
    size = None
    for picture in pictures:
        picture_size, found = find_corners(picture, columns, rows)
        if found is None:
            print(f"  skipped {picture.name}: the whole board is not visible or not sharp")
            continue
        if size is not None and picture_size != size:
            raise ValueError(
                f"{picture.name} has a different size from the others. Use pictures from one camera only."
            )
        size = picture_size
        corners.append(found)
        print(f"  used    {picture.name}")
    if size is None or len(corners) < MIN_PICTURES:
        raise ValueError(
            f"Only {len(corners)} usable pictures; at least {MIN_PICTURES} are needed."
        )

    seen = coverage(corners, size)
    if seen < MIN_COVERAGE:
        raise ValueError(
            f"The board was seen in only {seen:.0%} of the picture. Add pictures with it near the edges and corners."
        )

    board = np.zeros((rows * columns, 3), np.float32)
    board[:, :2] = np.mgrid[0:columns, 0:rows].T.reshape(-1, 2)
    error, matrix, distortion, _, _ = cv2.calibrateCamera(
        [board] * len(corners), corners, size, None, None
    )
    if not error <= MAX_ERROR_PX:
        raise ValueError(
            f"The typical error is {error:.1f} px. Keep the board flat and still, and use sharp pictures."
        )
    return {
        "imageWidth": size[0],
        "imageHeight": size[1],
        "fx": matrix[0, 0],
        "fy": matrix[1, 1],
        # OpenCV counts from the middle of the first pixel, the app from the picture's edge
        "cx": matrix[0, 2] + 0.5,
        "cy": matrix[1, 2] + 0.5,
        "distortion": [float(value) for value in distortion.ravel()[:5]],
        "errorPx": float(error),
        "calibratedAt": date.today().isoformat(),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "pictures", type=Path, nargs="?", help="folder with pictures of the checkerboard"
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("lens_calibration.json"),
        help="calibration file to write",
    )
    parser.add_argument(
        "--pattern", type=Path, help="write a printable checkerboard (.svg) and stop"
    )
    parser.add_argument("--columns", type=int, default=9, help="inner corners along the long side")
    parser.add_argument("--rows", type=int, default=6, help="inner corners along the short side")
    parser.add_argument(
        "--square-mm", type=float, default=25, help="square size of the printed pattern"
    )
    args = parser.parse_args(argv)

    try:
        if args.pattern:
            write_pattern(args.pattern, args.columns, args.rows, args.square_mm)
            print(
                f"Checkerboard written to {args.pattern}. Print it on A4 and fix it to something flat."
            )
            return 0
        if not args.pictures or not args.pictures.is_dir():
            parser.error("give the folder with the pictures")
        result = calibrate(args.pictures, args.columns, args.rows)
    except ValueError as error:
        print(f"Calibration failed: {error}", file=sys.stderr)
        return 1
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(f"Calibration written to {args.output} (typical error {result['errorPx']:.2f} px).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
