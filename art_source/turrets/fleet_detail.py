"""Extract a seamless microfinish from the existing CC0 perimeter steel."""

import argparse
from pathlib import Path
import sys

import bpy
import numpy as np


def read(path, size):
    image = bpy.data.images.load(str(path))
    image.colorspace_settings.name = "Non-Color"
    image.scale(size, size)
    pixels = np.empty(size * size * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    return pixels.reshape(size, size, 4)


def gaussian(field, sigma):
    rows = np.fft.fftfreq(field.shape[0])
    columns = np.fft.rfftfreq(field.shape[1])
    radius = rows[:, None] ** 2 + columns ** 2
    weight = np.exp(-2 * (np.pi * sigma) ** 2 * radius)
    return np.fft.irfft2(np.fft.rfft2(field) * weight, s=field.shape, axes=(0, 1))


def bandpass(field):
    return gaussian(field, .65) - gaussian(field, 7.0)


def normalise(field):
    scale = np.percentile(np.abs(field), 97.0)
    return np.clip(field / max(scale, 1e-5), -1.0, 1.0)


def save(path, values, colour):
    height, width, _ = values.shape
    image = bpy.data.images.new(path.stem, width=width, height=height, alpha=True, is_data=not colour)
    image.colorspace_settings.name = "sRGB" if colour else "Non-Color"
    image.alpha_mode = "STRAIGHT"
    image.pixels.foreach_set(values.astype(np.float32).ravel())
    image.filepath_raw = str(path)
    image.file_format = "PNG"
    image.save()


def run():
    cli = argparse.ArgumentParser()
    cli.add_argument("--out", type=Path, required=True)
    args = cli.parse_args(sys.argv[sys.argv.index("--") + 1:])
    args.out = args.out.resolve()
    args.out.mkdir(parents=True, exist_ok=True)
    root = Path(__file__).resolve().parents[2]
    reference = root / "assets/art/materials/fortification"
    size = 1024
    paint = read(reference / "blue_metal_plate_diff_2k.jpg", size)
    steel = read(reference / "blue_metal_plate_nor_gl_2k.jpg", size)
    luma = paint[:, :, :3] @ np.array((.2126, .7152, .0722))
    texture = normalise(bandpass(luma))
    grain = np.empty((size, size, 4), dtype=np.float32)
    grain[:, :, :3] = (.884 + .105 * texture)[:, :, None]
    grain[:, :, 3] = .57
    save(args.out / "detail_albedo.png", grain, True)
    normal = np.empty_like(grain)
    for channel in (0, 1):
        axis = 1 - channel
        slope = (np.roll(texture, 1, axis) - np.roll(texture, -1, axis)) * .5
        normal[:, :, channel] = np.clip(
            .5 + .213 * normalise(bandpass(steel[:, :, channel])) + .049 * slope, .16, .84
        )
    radial = ((normal[:, :, :2] - .5) * 2) ** 2
    normal[:, :, 2] = .5 + .5 * np.sqrt(np.maximum(1 - radial.sum(axis=2), 0.0))
    normal[:, :, 3] = 1.0
    save(args.out / "detail_normal.png", normal, False)


if __name__ == "__main__":
    run()
