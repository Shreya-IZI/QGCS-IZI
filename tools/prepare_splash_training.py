#!/usr/bin/env python3
"""Build a YOLO training set from the checked photos of the "Sea Splash Detector" dataset.

Only rows whose is_splash column says yes or no are used. Photos marked no teach the model what is not a splash.
Photos of the same event always stay together, so that the model is tested on splashes it has never seen.
"""

from __future__ import annotations

import argparse
import csv
import shutil
import sys
from datetime import datetime
from pathlib import Path

VALIDATION_SHARE = 0.2


def read_checked(dataset: Path) -> list[dict[str, str]]:
    """Return the datasheet rows that a person has marked yes or no."""
    with (dataset / "datasheet.csv").open(newline="", encoding="utf-8-sig") as file:
        rows = list(csv.DictReader(file))
    for row in rows:
        row["is_splash"] = row["is_splash"].strip().lower()
        if row["is_splash"] not in ("yes", "no", ""):
            raise ValueError(
                f"{row['photo']}: is_splash must be yes, no or empty, not {row['is_splash']!r}"
            )
    return [row for row in rows if row["is_splash"]]


def validation_events(rows: list[dict[str, str]]) -> set[str]:
    """Choose the events used for testing, with splashes in both parts."""
    splashes = sorted({row["event"] for row in rows if row["is_splash"] == "yes"})
    if len(splashes) < 2:
        raise ValueError(
            f"Training needs at least 2 different splashes, but only {len(splashes)} is marked yes."
        )
    others = sorted({row["event"] for row in rows} - set(splashes))
    chosen: set[str] = set(splashes[-max(1, round(len(splashes) * VALIDATION_SHARE)) :])
    count = round(len(others) * VALIDATION_SHARE)
    return chosen | set(others[len(others) - count :])


def build(dataset: Path, output: Path) -> dict[str, int]:
    """Copy the checked photos and labels to a new folder and return the number of photos per part."""
    rows = read_checked(dataset)
    validation = validation_events(rows)
    counts = {"train": 0, "val": 0}
    for part in counts:
        (output / "images" / part).mkdir(parents=True)
        (output / "labels" / part).mkdir(parents=True)
    for row in rows:
        part = "val" if row["event"] in validation else "train"
        photo = Path(row["photo"])
        shutil.copy2(dataset / "images" / photo, output / "images" / part / photo)
        label = output / "labels" / part / f"{photo.stem}.txt"
        if row["is_splash"] == "yes":
            shutil.copy2(dataset / "labels" / label.name, label)
        else:
            label.write_text("")
        counts[part] += 1
    (output / "data.yaml").write_text(
        f'path: "{output.resolve().as_posix()}"\ntrain: images/train\nval: images/val\nnames:\n  0: splash\n',
        encoding="utf-8",
    )
    return counts


def main() -> int:
    """Run the command line tool."""
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("dataset", type=Path, help='The "Sea Splash Detector" folder')
    dataset = parser.parse_args().dataset
    output = dataset / f"training_{datetime.now():%Y%m%d_%H%M%S}"
    try:
        counts = build(dataset, output)
    except (OSError, ValueError, KeyError) as error:
        print(f"Not created: {error}", file=sys.stderr)
        return 1
    print(f"{output}: {counts['train']} photos for training, {counts['val']} for testing")
    return 0


if __name__ == "__main__":
    sys.exit(main())
