"""Isolate short handling cues from the project author's STCS 3.6 reference.

Input: 48 kHz mono 16-bit PCM decoded by afconvert. No download step.
Requires Python 3 and NumPy. By default only produces a listening reel and
separate review clips under .tools/tmp, outside the game's resource tree.
"""
import argparse
import hashlib
import json
from pathlib import Path
import wave

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
TEMP = ROOT / ".tools/tmp/stance"
RATE = 48000
ORDER = ("rifle", "lmg", "sniper", "shotgun", "launcher")
# Key, clip in/out, local noise reference in/out (seconds), relative gain dB.
# Avoid standalone environmental effects and take only the handling contacts.
CUTS = {
    "rifle_out":   (800.865, 801.406, 800.470, 800.860, 0),
    "rifle_in":    (802.517, 803.212, 802.210, 802.460, 0),
    "rifle_end":   (818.429, 818.906, 818.010, 818.239, 0),
    "lmg_lift":    (1398.552, 1398.827, 1398.243, 1398.502, -1),
    "lmg_out":     (1401.759, 1402.132, 1401.451, 1401.739, 0),
    "lmg_in":      (1402.357, 1402.870, 1402.888, 1403.179, 0),
    "lmg_feed":    (1403.422, 1404.069, 1402.888, 1403.179, -3),
    "lmg_end":     (1405.131, 1405.283, 1404.705, 1405.115, 0),
    "lmg_charge":  (1406.662, 1406.955, 1406.314, 1406.570, -1),
    "sniper_open": (1609.624, 1610.146, 1610.251, 1610.674, 0),
    "sniper_out":  (1624.109, 1624.420, 1623.753, 1624.083, 0),
    "sniper_in":   (1625.581, 1625.811, 1625.063, 1625.475, 0),
    "sniper_close":(1613.728, 1614.015, 1613.410, 1613.690, 0),
    "shotgun_out": (1823.562, 1823.909, 1823.236, 1823.410, 0),
    "shotgun_in":  (1814.885, 1815.511, 1815.800, 1816.125, 0),
    "shotgun_end": (1826.689, 1827.282, 1827.551, 1827.872, 0),
    "launcher_out":(1948.925, 1949.191, 1949.437, 1949.866, -3),
    "launcher_in": (1943.061, 1943.548, 1942.525, 1942.895, 0),
    "launcher_end":(1944.014, 1944.640, 1943.573, 1943.927, 0),
}


def section(wav, begin, end):
    wav.setpos(round(begin * RATE))
    return np.frombuffer(wav.readframes(round(end * RATE) - wav.tell()), "<i2").astype(float)


def clean(signal, bed):
    # Estimate the local wind floor in each channel of an overlapping STFT.
    # Preserve the phase of the recorded contact. No synthesized transients.
    n, hop = 1024, 256
    window = np.sqrt(np.hanning(n))
    frequencies = np.fft.rfftfreq(n, 1 / RATE)
    wind = 1 / np.sqrt(1 + (160 / np.maximum(frequencies, 1))**6)

    def spectrum(x):
        frames = np.lib.stride_tricks.sliding_window_view(x, n)[::hop]
        return np.fft.rfft(frames * window)

    floor = np.quantile(np.abs(spectrum(bed)), .85, axis=0)
    padded = np.pad(signal, (n, n))
    spec = spectrum(padded)
    strength = np.abs(spec) / (floor + 1e-8)
    mask = 1 / (1 + (1.45 / np.maximum(strength, .001))**3)
    mask = (.25 * np.roll(mask, 1, 0) + .5 * mask + .25 * np.roll(mask, -1, 0))
    frames = np.fft.irfft(spec * mask * wind) * window
    out = np.zeros_like(padded)
    for i, frame in enumerate(frames):
        out[hop*i:hop*i+n] += frame
    out = out[n:n+len(signal)]
    out[:240] *= np.sin(np.linspace(0, np.pi / 2, 240))**2
    out[-1440:] *= np.cos(np.linspace(0, np.pi / 2, 1440))**2
    return out


def save(path, signal):
    with wave.open(str(path), "wb") as w:
        w.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        w.writeframes(np.rint(signal).astype("<i2").tobytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="?", default=TEMP/"stcs/source.wav")
    parser.add_argument("--out", type=Path, default=TEMP/"foley/cuts")
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    reel, manifest = [], {}
    with wave.open(str(args.source), "rb") as wav:
        if wav.getparams()[:3] != (1, 2, RATE):
            raise ValueError("Expected 48 kHz mono signed PCM16")
        for family in ORDER:
            print(f"{family} starts at {sum(map(len, reel))/RATE:.3f}s")
            for key, (a, b, na, nb, gain) in CUTS.items():
                if key.split("_")[0] != family:
                    continue
                clip = clean(section(wav, a, b), section(wav, na, nb))
                peak = np.argmax(abs(clip))
                clip *= 32767 * 10**((gain - 9) / 20) / abs(clip[peak])
                dest = args.out / (key + ".wav")
                save(dest, clip)
                manifest[key] = {"start": a, "end": b, "peak": round(peak / RATE, 4),
                                 "sha256": hashlib.sha256(dest.read_bytes()).hexdigest()}
                print(f"{key} peak {peak/RATE:.4f}s")
                reel += [clip, np.zeros(round(RATE * .155))]
            reel.append(np.zeros(round(RATE * .330)))
    save(args.out/"demo.wav", np.concatenate(reel[:-1]))
    (args.out/"cuts.json").write_text(json.dumps(manifest, indent=2)+"\n", encoding="utf-8")


if __name__ == "__main__":
    main()
