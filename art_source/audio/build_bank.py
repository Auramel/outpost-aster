"""Edit and mix the Outpost Aster bank from the licensed recordings in AUDIO_ASSETS.md."""

import argparse
from dataclasses import dataclass
from fractions import Fraction
from functools import lru_cache
import json
from pathlib import Path
import subprocess

import numpy as np
import soundfile as sf
from scipy.signal import butter, find_peaks, resample_poly, sosfiltfilt

RATE = 48000


@dataclass(frozen=True)
class Take:
    data: np.ndarray
    edit: str


def frames(seconds):
    return round(RATE * seconds)


def db(value):
    return 10 ** (value / 20)


def resample(data, multiplier):
    ratio = Fraction(multiplier).limit_denominator(350)
    if ratio == 1:
        return data
    return resample_poly(data, ratio.numerator, ratio.denominator, axis=0).astype(np.float32)


def equalize(data, low, high):
    if low:
        data = sosfiltfilt(butter(2, low, 'highpass', fs=RATE, output='sos'), data, axis=0)
    if high:
        data = sosfiltfilt(butter(2, high, 'lowpass', fs=RATE, output='sos'), data, axis=0)
    return data.astype(np.float32)


def fade(data, head, tail):
    data = data.copy()
    count = min(len(data) // 2, frames(head))
    if count:
        data[:count] *= np.linspace(0, 1, count)[:, None]
    count = min(len(data) // 2, frames(tail))
    if count:
        data[-count:] *= np.linspace(1, 0, count)[:, None]
    return data


def peak(data, target):
    return data * (db(target) / max(float(np.max(np.abs(data))), 0.00001))


def dynamics(data, target):
    # Compress only the largest individual transients. The game has its own output limiter.
    data = peak(data, -1.0)
    amplitude = np.abs(data)
    compressed = np.sign(data) * (np.minimum(amplitude, 0.54) + np.maximum(amplitude - 0.54, 0) * 0.62)
    return peak(compressed, target)


class Bank:
    def __init__(self, sources, output, ffmpeg):
        self.sources = sources
        self.output = output
        self.ffmpeg = ffmpeg
        self.registry = {}
        self.library = sources / 'firearm-library' / 'Prepared SFX Library'

    @lru_cache(maxsize=24)
    def read(self, key):
        if key.startswith('voice/'):
            path = self.sources / 'speech' / (key.removeprefix('voice/') + '.wav')
        elif key.endswith('P'):
            path = next(self.library.glob(f'*/{key}.wav'))
        else:
            path = next(p for p in (self.sources / 'raw').glob(key + '.*') if p.suffix in {'.wav', '.ogg', '.flac', '.mp3'})
        data, sample_rate = sf.read(path, dtype='float32', always_2d=True)
        return resample(data, RATE / sample_rate)

    def take(self, key, start, duration, *, speed=1.0, low=38, high=13000, stereo=False, head=0.004, tail=0.07):
        data = self.read(key)[frames(start):frames(start + duration)]
        if len(data) < frames(0.025):
            raise ValueError(f'Selection out of bounds: {key}, {start:.3f}s for {duration:.3f}s')
        if not stereo:
            data = data.mean(axis=1, keepdims=True)
        data = equalize(resample(data, 1.0 / speed), low, high)
        data = fade(data, head, tail)
        return Take(data, f'{key} [{start:.3f}–{start+duration:.3f} s, ×{speed:.3f}, {low}–{high} Hz]')

    def hits(self, key, count, *, duration, lead=0.03, separation=0.33, within=None, speed=1., low=38, high=13000, tail=0.07):
        audio = self.read(key)
        bins = frames(0.0075)
        begin, end = within or (0, len(audio) / RATE)
        audio = audio[frames(begin):frames(end)]
        power = np.max(np.abs(audio), axis=1)
        blocks = len(power) // bins
        envelope = power[:blocks * bins].reshape(blocks, bins).max(axis=1)
        indexes, _ = find_peaks(envelope, distance=max(1, int(separation / 0.0075)), prominence=max(0.0005, envelope.max() * 0.055))
        possible = sorted(indexes, key=lambda index: envelope[index], reverse=True)
        selected = sorted(possible[:count])
        if not selected:
            selected = [int(np.argmax(envelope))]
        return [self.take(key, max(0.0, begin + index * 0.0075 - lead), duration,
            speed=speed, low=low, high=high, head=min(0.004, lead * 0.3), tail=tail) for index in selected]

    def gun(self, key, duration, speed=1.0, low=42, high=14500):
        audio = self.read(key)
        envelope = np.max(np.abs(audio), axis=1)
        threshold = max(0.07, float(np.max(envelope)) * 0.13)
        index = int(np.argmax(envelope > threshold))
        return self.take(key, max(0, index / RATE - 0.009), duration, speed=speed, low=low, high=high, head=0.0015, tail=0.14)

    def write(self, name, take, target=-3.0, *, loop=False, music=False):
        if not len(take.data) or float(np.max(np.abs(take.data))) < 0.00001:
            raise ValueError(f'No usable audio in {name}: {take.edit}')
        path = self.output / name
        if path.suffix == '.wav':
            data = dynamics(take.data, target)
            sf.write(path, data, RATE, subtype='PCM_16')
        else:
            data = peak(take.data, target)
            if loop:
                count = min(frames(1.7 if len(data) > frames(18) else 0.22), len(data) // 4)
                window = np.linspace(0, 1, count, endpoint=False)[:, None]
                # Put the join inside overlapping recorded material. The wrap matches adjacent samples.
                data = np.concatenate((data[count:-count], data[-count:] * (1.0 - window) + data[:count] * window))
            subprocess.run([self.ffmpeg, '-hide_banner', '-loglevel', 'error', '-nostdin', '-y', '-f', 'f32le', '-ar', str(RATE),
                            '-ac', str(data.shape[1]), '-i', 'pipe:0', '-c:a', 'libvorbis', '-q:a', '6' if music else '5', str(path)],
                           input=data.astype('<f4').tobytes(), check=True)
        self.registry[name] = {'seconds': round(len(data) / RATE, 3), 'peak_dbfs': round(float(20*np.log10(np.max(np.abs(data)))), 2), 'edit': take.edit}

    def variants(self, stem, takes, count, target=-4.5):
        for index in range(count):
            self.write(f'{stem}_{index + 1:02d}.wav', takes[index % len(takes)], target)


def mix(*layers):
    size = max(frames(delay) + len(take.data) for take, delay, _ in layers)
    channels = max(take.data.shape[1] for take, _, _ in layers)
    merged = np.zeros((size, channels), dtype=np.float32)
    recipe = []
    for take, delay, level in layers:
        start = frames(delay)
        merged[start:start + len(take.data)] += peak(take.data, level)
        recipe.append(f'{take.edit} +{delay:.3f} s @ {level:.1f} dB')
    return Take(merged, ' | '.join(recipe))


def color(take, low, high, head=0.0, tail=0.12):
    return Take(fade(equalize(take.data, low, high), head, tail), f'{take.edit}; EQ {low}–{high} Hz')


def arrange_weapons(bank, foley, field):
    mechanical = foley['mechanical']
    rubble = foley['rock']
    mortar, navy, cannon, ignition = (field[key] for key in ('mortar', 'navy', 'cannon', 'rocket'))
    weapons = {
        'rifle': (['D_32P', 'D_32P', 'U_14P', 'D_32P'], ['D_24P', 'D_24P', 'U_19P', 'D_24P'], [1.01, .985, 1.06, 1.025], .42, 75, 13500),
        't1': (['C_28P', 'C_28P', 'U_14P', 'G_31P'], ['C_31P', 'C_31P', 'C_31P', 'G_20P'], [.99, .955, 1.015, .88], .32, 63, 13500),
        't3': (['M_21P', 'O_21P', 'M_21P', 'O_21P'], ['M_26P', 'O_17P', 'M_26P', 'O_17P'], [1.04, .94, .98, 1.02], .29, 49, 10800),
    }
    for family, (near, mid, rates, length, low, high) in weapons.items():
        for index, speed in enumerate(rates):
            dry = bank.gun(near[index], length, speed, low, high)
            field_shot = bank.gun(mid[index], length + .21, speed, low, 8100)
            distant = color(field_shot, 100, 2350 if family != 't3' else 1850)
            cycle = mechanical[index % len(mechanical)]
            far_delay = 0.052 if family != 't3' else .078
            bank.write(f'{family}_near_{index+1:02d}.wav', mix((dry, 0, -2.), (cycle, .033, -15.0), (field_shot, far_delay, -14.0)), -2.0)
            bank.write(f'{family}_mid_{index+1:02d}.wav', mix((field_shot, 0, -3.), (color(dry, 90, 4900), .006, -9.)), -3.1)
            bank.write(f'{family}_far_{index+1:02d}.wav', mix((distant, .014, -3.), (color(field_shot, 55, 960), .102, -12.0)), -5.2)
    for i in range(3):
        trade = bank.gun(['B_24P', 'W_29P', 'M_21P'][i], .60, [.82, .78, .83][i], 49, 9500)
        blow = cannon[i % len(cannon)]
        sea = navy[i % len(navy)]
        tube = ignition[i % len(ignition)]
        aux = mechanical[i % len(mechanical)]
        # The Stinger keeps a single clear impulse. The servo and terrain reflection follow it.
        t2 = mix((trade, 0, -2.), (color(blow, 39, 460, tail=.22), .014, -10.0), (aux, .047, -12.0),
                 (color(mortar[(i+1) % len(mortar)], 78, 3400, tail=.24), .23, -18.0))
        bank.write(f't2_near_{i+1:02d}.wav', t2, -1.8)
        bank.write(f't2_mid_{i+1:02d}.wav', mix((color(trade, 64, 4100), 0.011, -3.),
            (color(mortar[i % len(mortar)], 42, 3200, tail=.31), .112, -11.2), (aux, .071, -17.5)), -2.9)
        bank.write(f't2_far_{i+1:02d}.wav', mix((color(trade, 75, 1900), .015, -6.0),
            (color(mortar[i % len(mortar)], 49, 1620, tail=.55), .18, -8.7)), -5.0)
        bank.write(f't4_near_{i+1:02d}.wav', mix((tube, 0, -4.), (aux, .05, -16.0)), -2.8)
        bank.write(f't4_mid_{i+1:02d}.wav', color(tube, 46, 5800, tail=.18), -3.7)
        bank.write(f't4_far_{i+1:02d}.wav', color(tube, 42, 1980, tail=.30), -6.0)
        bank.write(f't5_near_{i+1:02d}.wav', mix((sea, 0, -2.0), (color(blow, 25, 370), .018, -5.1),
            (aux, .055, -11.0), (color(mortar[i], 52, 1260, tail=.40), .32, -14.2)), -1.8)
        bank.write(f't5_mid_{i+1:02d}.wav', mix((color(sea, 28, 3200), .01, -3.0),
            (color(blow, 28, 580), .072, -6.9), (color(mortar[i], 44, 1660, tail=.48), .44, -15.0)), -2.6)
        bank.write(f't5_far_{i+1:02d}.wav', mix((color(sea, 28, 1500, tail=.65), .02, -4.7),
            (color(mortar[i], 34, 900, tail=.55), .41, -11.0)), -4.5)
        near = mix((color(blow, 32, 7200), 0, -2.8), (rubble[i], .073, -6.6), (color(mortar[i], 60, 1300), .21, -16.0))
        shell = mix((color(sea, 27, 5400), 0, -3.0), (rubble[i], .13, -8.3),
                    (color(blow, 29, 460), .051, -6.0), (color(mortar[i], 42, 1840), .35, -13.1))
        for label, sound in [('blast', near), ('shell_blast', shell)]:
            for suffix, high, level in [('near', 12000, -2.0), ('mid', 4200, -3.5), ('far', 1750, -5.7)]:
                bank.write(f'{label}_{suffix}_{i+1:02d}.wav', color(sound, 29, high, tail=.24), level)
    for i in range(2):
        sea = navy[i % len(navy)]
        big = retime(navy[(i+1) % len(navy)], .81)
        shot = cannon[(i+1) % len(cannon)]
        battery = mix((color(sea, 25, 2680), 0., -3.3), (color(big, 27, 760), .073, -6.8),
            (color(shot, 30, 540), .145, -8.6), (color(mortar[i], 36, 1320, tail=.70), .74, -12.2))
        orbital = mix((color(shot, 27, 4700), 0., -2.4), (color(big, 24, 680), .08, -6.6), (rubble[i], .18, -11.),
            (color(mortar[2-i], 52, 1800, tail=.58), .57, -14.4))
        for label, sound in [('battery', battery), ('orbital_blast', orbital)]:
            for suffix, high, level in [('near', 9700, -1.8), ('mid', 3200, -2.7), ('far', 1160, -4.8)]:
                bank.write(f'{label}_{suffix}_{i+1:02d}.wav', color(sound, 25, high, tail=.4), level)
    bank.variants('incendiary_impact', [mix((foley['sand'][i], 0, -4.), (foley['chitin'][i], .024, -9.5)) for i in range(2)], 2)
    bank.variants('piercing_impact', [mix((foley['scrap'][i], 0, -3.), (foley['chitin'][i], .019, -11.)) for i in range(2)], 2)
    bank.variants('fragmentation_impact', [mix((rubble[i], 0, -3.), (foley['casings'][i], .031, -10.5), (rubble[i+1], .105, -11.7)) for i in range(2)], 2)
    bank.variants('cluster_impact', [mix((cannon[i], 0, -3.), (rubble[i], .10, -9.7), (mortar[i], .22, -9.)) for i in range(2)], 2, -3.2)


def retime(take, speed):
    return Take(resample(take.data, 1.0/speed), f'{take.edit}; stretch ×{speed}')


def collect_foley(bank):
    return {
        'sand': bank.hits('gravel_steps', 5, duration=.40, low=105, high=9500, separation=.37),
        'concrete': bank.hits('concrete_steps', 6, duration=.29, low=60, high=11300, separation=.35),
        'mechanical': bank.hits('gate', 4, duration=.26, low=110, high=9150, separation=.65, within=(1, 28)),
        'casings': bank.hits('casings', 5, duration=.29, low=380, high=11700, separation=.55),
        'scrap': bank.hits('scrap', 5, duration=.68, low=64, high=11200, separation=1.6),
        'rock': bank.hits('rocks', 5, duration=.49, low=57, high=9600, separation=.87),
        'chitin': bank.hits('celery', 6, duration=.32, low=118, high=10500, separation=.32),
        'gravel': bank.hits('gravel', 4, duration=.59, low=79, high=11200, separation=.72),
        'cloth': bank.hits('clothes', 6, duration=.32, low=140, high=10900, separation=.52),
        'breath': bank.hits('breath', 6, duration=.64, low=210, high=7000, separation=.73, within=(2, 12.5)),
    }


def arrange_player_and_impacts(bank, foley, field):
    bank.variants('concrete_step', foley['concrete'], 6, -7.0)
    bank.variants('gear', foley['cloth'], 3, -9.0)
    bank.variants('breath', foley['breath'], 4, -6.0)
    bank.variants('player_jump', [mix((foley['cloth'][i], 0, -4.0), (foley['breath'][i], .06, -13.)) for i in range(2)], 2)
    bank.variants('player_fall', foley['cloth'][2:4], 2)
    bank.variants('empty', [color(take, 330, 8700) for take in foley['mechanical'][:2]], 2, -7.)
    grunt = bank.take('grunt', .02, .87, low=120, high=5100)
    bank.variants('player_hurt', [mix((retime(grunt, speed), 0, -3.), (foley['cloth'][i], .03, -11.)) for i, speed in enumerate([1., 1.10, .96])], 3)
    bank.variants('player_death', [mix((retime(grunt, speed), 0, -3.), (foley['cloth'][i], .065, -10.),
                    (foley['concrete'][i], .53, -11.)) for i, speed in enumerate([.87, .92])], 2)
    bank.variants('player_heal', [mix((foley['cloth'][i+1], 0, -5.), (foley['mechanical'][i], .08, -11.)) for i in range(2)], 2)
    bank.variants('player_respawn', [mix((foley['cloth'][2], .0, -8.), (foley['breath'][1], .12, -9.5), (foley['metal_short'][2], .09, -12.))], 1)
    bank.variants('casing', foley['casings'], 4, -7.)
    bank.variants('impact_sand', foley['sand'], 3)
    bank.variants('impact_concrete', [mix((foley['rock'][i], 0., -3.), (foley['gravel'][i], .035, -13.)) for i in range(3)], 3)
    bank.variants('impact_metal', [mix((foley['metal_short'][i], 0., -3.), (foley['casings'][i], .018, -9.)) for i in range(3)], 3)
    bank.variants('pass_round', [bank.take('cicada_wings', at, .15, speed=1.42, low=2100, high=11100, tail=.06) for at in [1.72, 8.3]], 2, -7.)
    bank.variants('pass_shell', [color(take, 180, 6400, head=.07, tail=.25) for take in field['flight']], 2, -6.)


def arrange_creatures(bank, foley, field):
    bark = bank.hits('alligator', 5, duration=.83, low=75, high=8900, separation=.68)
    flutter = bank.hits('cicada_wings', 6, duration=.44, low=150, high=9800, separation=.72)
    names = ['ground', 'climber', 'flyer', 'tank', 'catapult', 'kamikaze', 'transporter', 'ram', 'shooter', 'supertank']
    recipes = [(1., 0.94, -4, -8), (1.20, 1.15, -12, -4), (1.06, 1.22, -14, -3), (.72, .68, -3, -14),
               (.83, .91, -5, -12), (1.25, 1.37, -16, -2), (.86, .59, -9, -4), (.68, .87, -4, -10),
               (1.10, 1.47, -10, -6), (.57, .56, -2, -16)]
    for family, (name, recipe) in enumerate(zip(names, recipes)):
        throat, wings, vocal_gain, wing_gain = recipe
        for action, (name_action, urgency) in enumerate([('call', 1.), ('hurt', 1.19), ('death', .81), ('attack', 1.11)]):
            for index in range(2):
                animal = retime(bark[(family + action * 2 + index) % len(bark)], throat * urgency * (1.0 + index * .07))
                texture = retime(flutter[(index + family * 2 + action) % len(flutter)], wings * urgency)
                crunch = foley['chitin'][(family + 2 * index + action) % len(foley['chitin'])]
                tail = .12 if name_action == 'call' else .045
                cue = mix((animal, 0.021, vocal_gain), (texture, 0.007, wing_gain), (crunch, tail, -13 - action))
                bank.write(f'bug_{name}_{name_action}_{index+1:02d}.wav', color(cue, 70 if throat > .75 else 32, 10100, tail=.13), -5.0)
    steps = {
        'bug_step_hard': [mix((foley['concrete'][i], 0, -5.), (foley['chitin'][i], .01, -11.)) for i in range(4)],
        'bug_step_sand': [mix((foley['sand'][i], 0, -5.), (foley['chitin'][i], .016, -10.)) for i in range(4)],
        'bug_step_heavy': [mix((retime(foley['rock'][i], .72), 0, -3.), (foley['gravel'][i], .029, -10.),
            (retime(foley['chitin'][i], .84), .07, -13.)) for i in range(4)],
    }
    for key, takes in steps.items():
        bank.variants(key, takes, 4, -5.4)
    combinations = {
        'bug_armor': ('chitin', 'metal_short', .008, -10, 3), 'bug_flesh': ('chitin', 'cloth', .025, -8, 3),
        'bug_organ': ('chitin', 'chitin', .085, -5, 3), 'bug_bite': ('chitin', 'gravel', .017, -8, 3),
        'bug_body': ('rock', 'chitin', .053, -13, 3), 'wing_lift': ('flutter', 'cloth', .058, -11, 2),
        'wing_fall': ('gravel', 'flutter', .061, -12, 2), 'rock_pickup': ('gravel', 'rock', .087, -12, 2),
        'rock_throw': ('flutter', 'rock', .039, -11, 2), 'rock_impact': ('rock', 'gravel', .045, -8, 3),
        'quill_shot': ('chitin', 'flutter', .017, -9, 3), 'quill_impact': ('chitin', 'rock', .021, -12, 3),
        'quill_pass': ('flutter', 'cloth', .063, -15, 2),
        'carry_grab': ('chitin', 'flutter', .031, -12, 2), 'carry_drop': ('cloth', 'gravel', .049, -9, 2),
        'ram_hit': ('collapse', 'rock', .08, -8, 3), 'kamikaze_blast': ('mortar', 'chitin', .04, -9, 3),
    }
    all_sources = {**foley, **field, 'flutter': flutter}
    for name, (first, second, delay, gain, count) in combinations.items():
        takes = [mix((all_sources[first][i % len(all_sources[first])], 0., -3.), (all_sources[second][(i+1) % len(all_sources[second])], delay, gain)) for i in range(count)]
        bank.variants(name, takes, count, -4.)
    for name, at, speed, low, high in [('flyer', 2.8, .91, 135, 8700), ('kamikaze', 8.4, 1.34, 245, 10900), ('transporter', 12.5, .61, 58, 5100)]:
        wing = bank.take('cicada_wings', at, 2.45, speed=speed, low=low, high=high, head=0, tail=0)
        bank.write(f'wing_{name}.ogg', wing, -7.5, loop=True)
    bank.write('rock_flight.ogg', bank.take('desert_gust', 52.75, 5.2, speed=1.44, low=130, high=4800, head=0, tail=0), -10., loop=True)


def arrange_machines(bank, foley, field):
    short = foley['mechanical']
    crafts = field['collapse']
    transients = {
        'servo_start': (short[0:2], 2), 'servo_stop': (short[2:4], 2),
        'turret_seat': ([mix((foley['scrap'][i], 0., -6.), (short[i], .055, -5.), (foley['casings'][i], .11, -11.)) for i in range(2)], 2),
        'turret_reload': ([mix((short[i], 0., -4.), (foley['scrap'][i+1], .10, -9.)) for i in range(2)], 2),
        'turret_empty': ([color(take, 150, 4900) for take in short[1:3]], 2),
        'machine_break': ([mix((foley['scrap'][i], 0., -2.), (crafts[i], .055, -8.)) for i in range(3)], 3),
        'structure_break': ([mix((crafts[i], 0., -3.), (bank.take('debris', .33, 3.5, speed=.76, low=43), .07, -7.)) for i in range(2)], 2),
        'structure_crack': ([mix((foley['rock'][i], 0., -4.), (foley['chitin'][i], .032, -9.)) for i in range(3)], 3),
        'repair': ([mix((short[i+1], 0., -7.), (foley['metal_short'][i], .017, -9.)) for i in range(2)], 2),
        'work_done': ([mix((short[i], 0., -5.), (foley['metal_short'][i+1], .12, -10.)) for i in range(2)], 2),
        'drone_depart': ([bank.take('rotor', at, 1.0, speed=speed, low=90, tail=.25) for at, speed in [(5.1, .80), (17.2, .88)]], 2),
        'drone_land': ([mix((foley['concrete'][i], 0., -7.), (foley['metal_short'][i+1], .055, -10.)) for i in range(2)], 2),
        'drone_load': (short[1:3], 2),
        'gate_start': ([mix((short[i], 0., -5.), (retime(foley['scrap'][i], .67), .10, -10.)) for i in range(2)], 2),
        'gate_stop': ([mix((retime(foley['scrap'][i], .76), 0., -4.), (short[i+1], .12, -11.)) for i in range(2)], 2),
        'cargo_land': ([mix((crafts[i], 0., -4.), (foley['scrap'][i], .085, -8.)) for i in range(2)], 2),
        'siren': ([bank.take('siren', 38.8, 3.9, speed=.90, low=130, high=3700, head=.17, tail=.66)], 1),
        'orbital_pass': ([mix((field['flight'][0], 0., -7.), (retime(field['rocket'][1], .72), .15, -10.))], 1),
    }
    for name, (takes, count) in transients.items():
        bank.variants(name, takes, count)
    motors = [
        ('servo_light', 'hydraulic', 8.3, 2.9, 1.13, 160, 5100),
        ('servo_heavy', 'hydraulic', 9.0, 4.0, .74, 74, 4700),
        ('servo_air', 'rotor', 5.2, 3.3, 1.12, 150, 5500),
        ('servo_battery', 'hydraulic', 12.2, 5.1, .60, 50, 3900),
        ('drone_flight', 'drone', .1, 6.93, 1.0, 95, 6900),
        ('engineer_flight', 'rotor', 17., 4.0, .77, 65, 6900),
        ('gate_motor', 'hydraulic', 8.1, 6.1, .66, 55, 3900),
        ('lift_motor', 'hydraulic', 11.1, 4.4, .94, 99, 4600),
        ('engineer_tool', 'hydraulic', 2.6, 3.9, 1.28, 250, 6800),
        ('cargo_flight', 'rotor', 19.0, 5.3, .46, 41, 4100),
        ('vent', 'hydraulic', 7.8, 4.0, .66, 56, 960),
    ]
    for name, key, at, duration, speed, low, high in motors:
        bank.write(name + '.ogg', bank.take(key, at, duration, speed=speed, low=low, high=high, head=0, tail=0), -8., loop=True)
    bank.write('rocket_flight.ogg', field['flight'][0], -7.0, loop=True)
    for name, (selection, count) in {
            'ui_button': ('mechanical', 3), 'ui_terminal': ('metal_short', 2), 'ui_purchase': ('casings', 2),
            'ui_error': ('chitin', 2), 'ui_hit': ('metal_short', 2), 'ui_upgrade': ('scrap', 2),
            'ui_radio': ('mechanical', 2), 'ui_warning': ('metal_short', 2)}.items():
        bank.variants(name, [color(take, 205, 5100, tail=.095) for take in foley[selection]], count, -8.3)


def arrange_weather_and_music(bank):
    for name, key, start, duration, low, high in [
        ('canyon_wind', 'desert_wind', 50., 52., 43, 12500), ('canyon_day', 'desert_day', 23., 58., 91, 12500),
        ('canyon_night', 'desert_night', 74., 62., 82, 12500), ('storm_wind', 'desert_gust', 40., 66., 41, 14000),
        ('storm_grit', 'desert_gust', 116., 38., 880, 11300),
    ]:
        sound = bank.take(key, start, duration, low=low, high=high, stereo=True, head=0., tail=0.)
        if name == 'storm_grit':
            grit = bank.take('gravel', 2.0, 8.5, low=460, high=10400, head=.095, tail=.45)
            sound = mix((sound, 0, -6.), (grit, 4.2, -15.), (grit, 21.6, -17.))
        bank.write(name + '.ogg', sound, -5., loop=True)
    for mode, variants in {
        'menu': [('score_outpost', 0., 62.), ('score_silent', 18., 55.)],
        'calm': [('score_calm', 5., 62.), ('score_outpost', 32., 67.)],
        'contact': [('score_armstwo', 0., 35.), ('score_arms', 15., 39.)],
        'siege': [('score_arms', 37., 59.), ('score_armstwo', 28., 60.)],
        'supertank': [('score_armstwo', 57., 49.), ('score_arms', 179., 43.)],
        'critical': [('score_silent', 76., 44.), ('score_calm', 105., 58.)],
        'defeat': [('score_defeat', 0., 32.), ('score_defeat', 42., 33.)],
    }.items():
        for i, (key, at, length) in enumerate(variants):
            bank.write(f'score_{mode}_{i+1:02d}.ogg', bank.take(key, at, length, low=31, high=17000,
                       stereo=True, head=.54, tail=1.25), -4.3, music=True)


def voice(bank, actor, output):
    output.mkdir(exist_ok=True, parents=True)
    for path in sorted((bank.sources / 'speech' / actor).glob('*.wav')):
        data = bank.read(f'voice/{actor}/{path.stem}')
        onset = np.flatnonzero(np.max(np.abs(data), axis=1) > 0.015)
        if not len(onset):
            raise ValueError(f'No speech in {path.name}')
        start = max(0., onset[0]/RATE - .055)
        stop = min(len(data)/RATE, onset[-1]/RATE + .11)
        clip = bank.take(f'voice/{actor}/{path.stem}', start, stop-start, low=140, high=6100, head=.009, tail=.04)
        out = bank.output
        bank.output = output
        bank.write(f'voice_{path.stem}.wav', clip, -4.8)
        bank.output = out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sources', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--registry', type=Path, required=True)
    parser.add_argument('--ffmpeg', default='ffmpeg')
    parser.add_argument('--alternate-voice', type=Path)
    args = parser.parse_args()
    args.output.mkdir(exist_ok=True, parents=True)
    bank = Bank(args.sources, args.output, args.ffmpeg)
    foley = collect_foley(bank)
    foley['metal_short'] = bank.hits('scrap', 4, duration=.20, low=265, high=10500, separation=1.6)
    field = {
        'mortar': [bank.take('mortars', at, 1.65, low=38, high=4100, head=.07, tail=.29)
                   for at in (22.52, 29.01, 45.42, 52.06, 68.12)],
        'navy': [bank.take('navy', at, 2.45, speed=.82, low=28, high=11200, head=.009, tail=.53) for at in (25.35, 29.52, 34.21)],
        'cannon': [bank.take('howitzer', at, 2.30, speed=.91, low=28, high=12200, head=.008, tail=.35) for at in (2.31, 26.70, 29.78)],
        'rocket': [bank.take('rocket', at, 1.36, low=42, high=11400, head=.009, tail=.20) for at in (221.29, 248.62, 288.65)],
        'collapse': [bank.take('concrete_break', 15.14, 1.15, speed=.81),
                     bank.take('concrete_break', 55.72, 1.18, speed=.75),
                     bank.take('debris', .05, .94, speed=.79)],
        'flight': [bank.take('rocket', at, dur, speed=.90, low=47, high=7400, head=.035, tail=.085) for at, dur in [(289.24, 1.10), (249.21, 1.02)]],
    }
    if args.alternate_voice:
        voice(bank, 'dmitri-reviewed', args.alternate_voice)
        bank.registry.clear()
    voice(bank, 'denis', args.output)
    arrange_weapons(bank, foley, field)
    arrange_player_and_impacts(bank, foley, field)
    arrange_creatures(bank, foley, field)
    arrange_machines(bank, foley, field)
    arrange_weather_and_music(bank)
    args.registry.write_text(json.dumps(bank.registry, ensure_ascii=False, indent=2)+'\n')
    print(f'{len(bank.registry)} mastered files in {args.output}')


if __name__ == '__main__':
    main()
