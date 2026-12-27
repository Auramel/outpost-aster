"""Cut the five sets of reports from the supplied STCS 3.6 playthrough.
Input is the 48 kHz mono s16 PCM decode. All times are source seconds.
The shot bank stores no ambient loop, music, voice or additional firing code.
"""
from pathlib import Path
import sys
import wave
import numpy as np

RATE = 48000
# Onset, window after onset and fade length. Stay ahead of the next
# trigger event and the strongest case impacts in the recorded mix.
SHOTS = {
    "rifle": [(795.550, .323, .174), (796.378, .328, .182), (804.930, .324, .175)],
    "lmg": [(1382.158, .343, .128), (1382.958, .336, .132), (1384.859, .332, .128)],
    "sniper": [(1597.491, .650, .240), (1599.710, .661, .235)],
    "shotgun": [(1810.490, .544, .197), (1817.240, .541, .199)],
    "launcher": [(1938.545, .821, .245), (1946.646, .818, .225)],
}


def save(path, audio):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as stream:
        stream.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        stream.writeframes(np.rint(audio * 32767).clip(-32767, 32767).astype("<i2").tobytes())


def render(path, output):
    demo = []
    with wave.open(str(path), "rb") as stream:
        assert stream.getparams()[:3] == (1, 2, RATE)
        for family, cuts in SHOTS.items():
            for n, (hit, duration, fade) in enumerate(cuts, start=1):
                stream.setpos(round((hit - .005) * RATE))
                frames = round((duration + .005) * RATE)
                data = np.frombuffer(stream.readframes(frames), dtype="<i2").astype(float) / 32768
                assert len(data) == frames
                # Linear-phase subsonic cleanup and smooth entry/exit. Retain
                # the attack and early reflections at the recorded speed.
                taps = np.arange(-1080, 1081)
                kernel = np.hanning(len(taps)) * np.sinc(2 * 24 / RATE * taps)
                data -= np.convolve(data, kernel / kernel.sum(), mode="same")
                data[:192] *= np.sin(np.linspace(0, np.pi / 2, 192))**2
                size = round(fade * RATE)
                data[-size:] *= np.cos(np.linspace(0, np.pi / 2, size))**2
                data *= 10**(-4.75/20) / max(abs(data))
                name = f"fire_{n:02d}.wav"
                save(output / family / name, data)
                if n == 1:
                    demo.extend((data, np.zeros(round(RATE * .33))))
                print(f"{family:9} {name} {hit:.3f}s  rms={20*np.log10(np.std(data)):.2f} dBFS")
    save(output / "shots.wav", np.concatenate(demo))


if __name__ == "__main__":
    render(Path(sys.argv[1]), Path(sys.argv[2]))
