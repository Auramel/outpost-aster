"""Short room returns for the supplied STCS reference takes (NumPy).
The game's existing reflections contain no direct signal. Only the leading
shot transient excites the IR so the recorded tail is not reverberated again.
"""
import argparse
from pathlib import Path
import struct
import wave

import numpy as np

from mechanics import ROOT, TEMP, RATE, ORDER, save

# Target relative energies, including the delay and decay. The source takes
# already have a length of outdoor tail. Keep this layer low in the mix.
LEVELS = {"canyon": -23., "deck": -20., "hall": -18.}


def impulse(zone):
    path = ROOT / "art_source/audio/audio-05/Source/IR" / (zone+".wav")
    riff = path.read_bytes()
    if riff[:4] != b"RIFF" or riff[8:16] != b"WAVEfmt ":
        raise ValueError(f"{path} must be a WAVE file")
    if struct.unpack_from("<HHI", riff, 20) != (3, 1, RATE):
        raise ValueError(f"{path} must be mono float32 at 48k")
    start = riff.index(b"data") + 8
    return np.frombuffer(riff[start:], "<f4").astype(float)


def wet(dry, ir, target_db):
    hit = dry[:round(.075 * RATE)].copy()
    tail = round(.012 * RATE)
    hit[-tail:] *= np.cos(np.linspace(0, np.pi/2, tail))**2
    n = 1 << (len(hit) + len(ir) - 2).bit_length()
    bounce = np.fft.irfft(np.fft.rfft(hit, n) * np.fft.rfft(ir, n))
    # Trim only the very end after 99.995% of the reflected energy.
    energy = np.cumsum(bounce * bounce)
    bounce = bounce[:np.searchsorted(energy, .99995*energy[-1])+tail]
    bounce[-tail:] *= np.cos(np.linspace(0, np.pi/2, tail))**2
    return bounce * (np.linalg.norm(dry) / np.linalg.norm(bounce)) * 10**(target_db/20)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="?", default=TEMP/"stcs/fire")
    parser.add_argument("--out", type=Path, default=TEMP/"foley/rooms")
    args = parser.parse_args()
    impulses = {zone: impulse(zone) for zone in LEVELS}
    reel = []
    for family in ORDER:
        print(family, round(sum(map(len, reel))/RATE,3))
        directory = args.out / family
        directory.mkdir(parents=True, exist_ok=True)
        for file in sorted((args.source/family).glob("fire_*.wav")):
            with wave.open(str(file), "rb") as wav:
                if wav.getparams()[:3] != (1, 2, RATE):
                    raise ValueError(f"Invalid format of {file}")
                dry = np.frombuffer(wav.readframes(wav.getnframes()), "<i2").astype(float)
            for zone, gain in LEVELS.items():
                bounce = wet(dry, impulses[zone], gain)
                mix = np.zeros(max(len(dry),len(bounce)))
                mix[:len(dry)] += dry
                mix[:len(bounce)] += bounce
                if np.max(abs(mix)) >= 32767 or not np.isfinite(mix).all():
                    raise ValueError(f"Invalid level of {file} {zone}")
                save(directory/file.name.replace("fire_", zone+"_"), bounce)
                if file.name == "fire_01.wav":
                    reel.extend((mix, np.zeros(round(RATE*.175))))
        reel.append(np.zeros(round(RATE*.25)))
    save(args.out/"demo.wav", np.concatenate(reel))


if __name__ == "__main__":
    main()
