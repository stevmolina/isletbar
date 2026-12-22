# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Steven Molina
"""Check the real panel pixels before publishing the two synthetic fixtures."""
from pathlib import Path
import subprocess
import sys


def pixels(path):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(path),
                                    "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "gray", "-"])


def check(folder):
    dark = {}
    shots = {}
    for state in ("closed", "video", "images", "collapsed", "reopened", "final"):
        data = pixels(folder / (state + ".png"))
        shots[state] = data
        dark[state] = sum(x < 60 for x in data)
        if len(data) != 1024**2 or dark[state] < 1000:
            raise ValueError(f"{folder.name}/{state}: empty or missing island")
        if state in ("video", "images", "reopened"):
            if dark[state] < dark["closed"] * 3 or sum(x > 200 for x in data) < 100:
                raise ValueError(f"{folder.name}/{state}: missing media content")
        elif abs(dark[state] - dark["closed"]) > dark["closed"] * 0.1:
            raise ValueError(f"{folder.name}/{state}: did not close")
    if sum(abs(a - b) > 40 for a, b in zip(shots["video"], shots["images"])) < 1000:
        raise ValueError("tool change not visible")
    frames = folder / "frames"
    count = len(list(frames.glob("*.png")))
    if count < 12:
        raise ValueError("insufficient motion samples")
    movie = folder / "flow.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-y", "-framerate", f"{count}/10",
                    "-i", str(frames / "%04d.png"), "-an", "-c:v", "libx264",
                    "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(movie)], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(movie),
                    "-f", "null", "-"], check=True)
    print(folder.name, dark, count, "samples")
    return dark["closed"]


if __name__ == "__main__":
    root = Path(sys.argv[1])
    small = check(root / "small")
    large = check(root / "large")
    if large <= small:
        raise ValueError("large camera did not produce a larger closed island")
