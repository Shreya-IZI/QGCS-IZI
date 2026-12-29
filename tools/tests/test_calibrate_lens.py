"""Tests for calibrate_lens.py, using rendered pictures from a lens with known distortion."""

from __future__ import annotations

import json
from typing import TYPE_CHECKING

import pytest

cv2 = pytest.importorskip("cv2")
np = pytest.importorskip("numpy")

import calibrate_lens  # noqa: E402

if TYPE_CHECKING:
    from pathlib import Path

SIZE = (1280, 720)
MATRIX = np.array([[950.0, 0, 652.0], [0, 948.0, 351.0], [0, 0, 1]])
DISTORTION = np.array([-0.28, 0.09, 0.0006, -0.0004, 0.0])


def render_board(
    rotation: tuple[float, float, float], centre: tuple[float, float], distance: float
) -> np.ndarray:
    """Draw a 9 x 6 board (squares of size 1) as the test lens would show it."""
    pixels = (
        np.stack(np.meshgrid(np.arange(SIZE[0]), np.arange(SIZE[1])), -1)
        .reshape(-1, 1, 2)
        .astype(np.float64)
    )
    rays = cv2.undistortPoints(pixels, MATRIX, DISTORTION).reshape(-1, 2)
    rays = np.column_stack([rays, np.ones(len(rays))])
    axes, _ = cv2.Rodrigues(np.array(rotation))
    origin = np.array([centre[0] * distance, centre[1] * distance, distance]) - axes @ np.array(
        [4.0, 2.5, 0.0]
    )
    normal = axes[:, 2]
    on_board = (rays * ((origin @ normal) / (rays @ normal))[:, None] - origin) @ axes
    x, y = on_board[:, 0], on_board[:, 1]
    black = (np.floor(x) + np.floor(y)) % 2 == 0
    inside = (x > -1) & (x < 9) & (y > -1) & (y < 6)
    image = np.where(inside & black, 30, 220).astype(np.uint8).reshape(SIZE[1], SIZE[0])
    return cv2.GaussianBlur(image, (3, 3), 0)


@pytest.fixture
def pictures(tmp_path: Path) -> Path:
    folder = tmp_path / "pictures"
    folder.mkdir()
    views = [(x, y) for x in (-0.36, 0.0, 0.36) for y in (-0.17, 0.0, 0.17)] + [
        (-0.38, 0.19),
        (0.38, -0.19),
        (0, 0),
    ]
    for index, centre in enumerate(views):
        tilt = (0.35 * (-1) ** index, 0.4 * (index % 3 - 1), 0.1 * (index % 4 - 1.5))
        cv2.imwrite(
            str(folder / f"IMG_{index:04}.png"), render_board(tilt, centre, 17 + 2 * (index % 3))
        )
    return folder


def test_recovers_known_lens(pictures: Path, tmp_path: Path) -> None:
    output = tmp_path / "lens.json"
    assert calibrate_lens.main([str(pictures), "--output", str(output)]) == 0
    result = json.loads(output.read_text())
    matrix = np.array(
        [[result["fx"], 0, result["cx"] - 0.5], [0, result["fy"], result["cy"] - 0.5], [0, 0, 1]],
    )

    # Compared as directions, since different coefficients can describe the same lens
    grid = np.stack(np.meshgrid(np.linspace(0, 1279, 9), np.linspace(0, 719, 7)), -1).reshape(
        -1, 1, 2
    )
    expected = cv2.undistortPoints(grid, MATRIX, DISTORTION)
    measured = cv2.undistortPoints(grid, matrix, np.array(result["distortion"]))
    assert np.degrees(np.abs(measured - expected).max()) < 0.2


def test_rejects_too_few_pictures(pictures: Path, capsys: pytest.CaptureFixture[str]) -> None:
    for picture in sorted(pictures.iterdir())[5:]:
        picture.unlink()
    assert calibrate_lens.main([str(pictures)]) == 1
    assert "Only 5 usable pictures" in capsys.readouterr().err


def test_pattern_is_found_by_its_own_detector(tmp_path: Path) -> None:
    pattern = tmp_path / "board.svg"
    assert calibrate_lens.main(["--pattern", str(pattern)]) == 0
    assert pattern.read_text().count("<rect") == 1 + 35
