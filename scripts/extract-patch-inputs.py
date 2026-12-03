#!/usr/bin/env python3
"""Extract paths touched by quilt patches from the official Chromium tarball."""

import shutil
import sys
import tarfile
from pathlib import Path, PurePosixPath

from _common import parse_series
from prune_binaries import prune_dirs, prune_files


def main():
    archive, prefix, destination, *series_directories = sys.argv[1:]
    destination = Path(destination)
    paths = set()
    for directory in map(Path, series_directories):
        for patch in parse_series(directory / "series"):
            for line in (directory / patch).read_text(encoding="utf-8").splitlines():
                if line.startswith(("--- a/", "+++ b/")):
                    path = PurePosixPath(line[6:].split("\t", 1)[0])
                    if path.is_absolute() or ".." in path.parts:
                        raise ValueError(f"Invalid patch path: {path}")
                    paths.add(prefix + path.as_posix())

    with tarfile.open(archive, mode="r|xz") as source:
        for member in source:
            if member.name in paths and member.isfile():
                relative_path = member.name.removeprefix(prefix)
                output = destination / relative_path
                output.parent.mkdir(parents=True, exist_ok=True)
                with source.extractfile(member) as original, output.open("wb") as copy:
                    shutil.copyfileobj(original, copy)
            # Python before 3.13 caches headers even in stream mode.
            source.members.clear()

    pruning_list = Path(series_directories[0]).parent / "pruning.list"
    prune_dirs(destination, False, None)
    prune_files(destination, filter(None, pruning_list.read_text(encoding="utf-8").splitlines()))


if __name__ == "__main__":
    main()
