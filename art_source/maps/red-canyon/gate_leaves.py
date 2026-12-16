#!/usr/bin/env python3
"""Extract the four sliding leaves in their original parked positions."""

from argparse import ArgumentParser
from pathlib import Path

from canyon_segments import IDENTITY, SegmentWriter, Source


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    options = parser.parse_args()

    writer = SegmentWriter(Source(options.source))
    for gate in ("Inner", "Outer"):
        for side in ("L", "R"):
            name = f"Entry{gate}_{side}"
            writer.mesh(name, [(name, IDENTITY)])
    writer.write(options.output)


if __name__ == "__main__":
    main()
