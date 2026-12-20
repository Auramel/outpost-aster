"""Original procedural audition. No samples. Python 3, 48 kHz signed 16-bit PCM."""
import array
import math
from pathlib import Path
import random
import sys
import wave

BASE = Path(__file__).parent
RATE = 48000
T = 8
RNG = random.Random(1999)


def wavefile(name, channels, values):
    data = array.array("h", (max(-32767, min(32767, round(32767 * x))) for x in values))
    if sys.byteorder == "big":
        data.byteswap()
    target = BASE if channels == 2 else BASE.parents[2] / "assets/audio/scout"
    with wave.open(str(target / name), "wb") as file:
        file.setnchannels(channels)
        file.setframerate(RATE)
        file.setsampwidth(2)
        file.writeframes(data.tobytes())


def airframe():
    # 1950 rpm, three blades. Small periodic speed ripple plus bearing whine and intake roar.
    samples = array.array("f")
    wind = 0.
    hush = 0.
    for i in range(-RATE, RATE * T):
        t = i / RATE * math.tau
        rpm = 32.5 * t + .12 * math.sin(.625*t) + .11 * math.sin(.375*t) + .016 * math.sin(5.5*t)
        p = 3. * rpm
        blade = sum(level * math.sin(n*p + phase) for n, level, phase in (
            (1, .77, 0), (2, .38, 1.1), (3, .21, -.18), (4, .17, -.44),
            (5, .091, .4), (7, .084, 2.), (11, .047, .73), (14, .024, -.5)))
        noise = RNG.uniform(-1, 1)
        wind += .18 * (noise - wind)
        hush += .027 * (wind - hush)
        wash = (wind - hush) * (.44 + .18*math.sin(p+.9))
        motor = (.27 * math.sin(2*rpm) + .22 * math.sin(4*rpm+.5) + .12 * math.sin(8*rpm+1.6)
                 + .046 * math.sin(19*rpm+2.7) + .032 * math.sin(38*rpm-.7))
        y = blade*(.95 + .115*math.sin(rpm+.2) + .083*math.sin(1.25*t)) + motor + wash
        if i >= 0:
            samples.append(.755*math.tanh(y*.73))
    # Match the non-periodic part of the airflow across the seam.
    seam = samples[-1] - samples[0]
    for i in range(120):
        samples[i] += seam * (1.-i/120.)**2
    return samples


def passby(loop):
    filtered = 0.
    for i in range(12 * RATE):
        t = i / RATE
        x = (t-6)*44.
        distance = math.sqrt(x*x + 58**2)
        bearing = .94*x/distance
        gain = min(1., t/.45, (12.-t)/.45) * min(1., 58./distance)
        source = (t - distance / 343) * RATE % len(loop)
        index = int(source)
        sample = loop[index] + (source-index) * (loop[(index+1) % len(loop)] - loop[index])
        filtered += (sample-filtered) * min(.94, 29/distance)
        yield filtered * gain * math.sqrt(.5-.5*bearing)
        yield filtered * gain * math.sqrt(.5+.5*bearing)


if __name__ == "__main__":
    loop = airframe()
    wavefile("scout-engine.wav", 1, loop)
    wavefile("scout-pass.wav", 2, passby(loop))
