"""Render the original Russian announcement lines with an approved offline Piper voice."""

import argparse
from pathlib import Path
import wave

from piper import PiperVoice, SynthesisConfig

LINES = {
    'contact': 'Внимание. Противник на подходе.',
    'heavy': 'Обнаружена тяжёлая цель.',
    'supertank': 'В долине замечен сверхтанк.',
    'perimeter': 'Периметр критически повреждён.',
    'gate': 'Гермоворота под угрозой.',
    'low_ammo': 'Внимание. Запас боеприпасов на исходе.',
    'supply': 'Орбитальный груз доставлен.',
    'upgrade': 'Модернизация завершена.',
    'barrage': 'Залп Дредноутов!',
    'orbital': 'Внимание. Орбитальный удар!',
    'storm': 'Приближается песчаная буря.',
}


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument('model', type=Path)
    args.add_argument('output', type=Path)
    args.add_argument('--length', type=float, default=1.03)
    options = args.parse_args()
    options.output.mkdir(exist_ok=True, parents=True)
    voice = PiperVoice.load(options.model)
    config = SynthesisConfig(length_scale=options.length, noise_scale=0.46, noise_w_scale=0.32)
    for key, text in LINES.items():
        with wave.open(str(options.output / f'{key}.wav'), 'wb') as wav:
            voice.synthesize_wav(text, wav, syn_config=config)


if __name__ == '__main__':
    main()
