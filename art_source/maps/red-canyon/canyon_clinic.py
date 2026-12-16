"""Re-export the source medical booth with a standing-height, covered entrance."""

from argparse import ArgumentParser
from pathlib import Path

from canyon_segments import IDENTITY, SegmentWriter, Source, Transform


class ClinicSource(Source):
    def primitives(self, material_name):
        return [
            primitive for primitive in super().primitives("FieldHospital")
            if self.document["materials"][primitive["material"]]["name"] == material_name
        ]


def export(source, output):
    model = ClinicSource(source)
    writer = SegmentWriter(model)
    floor = 13.5
    rear = -17.24
    height = 1.48
    depth = 2.38
    standing = Transform((1.0, height, 1.0), (0.0, floor * (1.0 - height), 0.0))
    interior = Transform((1.0, height, depth), (0.0, floor * (1.0 - height), rear * (1.0 - depth)))
    writer.mesh("MedicalBooth", [
        ("Oxide | stone", interior),
        ("Oxide | shell", interior),
        ("white", interior),
        ("Oxide | light", standing),
        ("Oxide | vermilion", standing),
        ("Oxide | iron", standing),
        ("Oxide | armor", IDENTITY),
    ])
    writer.write(output)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    export(args.source, args.output)
