"""Tests for tools/prepare_splash_training.py."""

from __future__ import annotations

from typing import TYPE_CHECKING

import pytest
from prepare_splash_training import build

if TYPE_CHECKING:
    from pathlib import Path


def make_dataset(folder: Path, rows: list[tuple[str, str, str]]) -> None:
    """Write photos given as name, is_splash and event."""
    (folder / "images").mkdir()
    (folder / "labels").mkdir()
    for name, _, _ in rows:
        (folder / "images" / f"{name}.jpg").write_bytes(b"photo")
        (folder / "labels" / f"{name}.txt").write_text("0 0.5 0.5 0.1 0.1\n")
    lines = [f"{name}.jpg,{checked},{event}\n" for name, checked, event in rows]
    (folder / "datasheet.csv").write_text("photo,is_splash,event\n" + "".join(lines))


def test_uses_checked_photos_and_keeps_events_apart(tmp_path: Path) -> None:
    make_dataset(
        tmp_path,
        [
            ("a1", "yes", "a"),
            ("a2", "Yes", "a"),
            ("b1", "yes", "b"),
            ("wave", "no", "a"),
            ("new", "", "c"),
        ],
    )
    output = tmp_path / "training"
    assert build(tmp_path, output) == {"train": 3, "val": 1}
    assert {p.name for p in (output / "images/train").iterdir()} == {"a1.jpg", "a2.jpg", "wave.jpg"}
    assert (output / "labels/train/wave.txt").read_text() == ""
    assert (output / "labels/val/b1.txt").read_text().startswith("0 ")


@pytest.mark.parametrize("second", ["", "no", "maybe"])
def test_refuses_unusable_datasheet(tmp_path: Path, second: str) -> None:
    make_dataset(tmp_path, [("a", "yes", "a"), ("b", second, "b")])
    with pytest.raises(ValueError, match=r"is_splash|at least 2"):
        build(tmp_path, tmp_path / "training")
    assert not (tmp_path / "training").exists()
