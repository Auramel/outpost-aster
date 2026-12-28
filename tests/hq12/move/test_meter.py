"""Tiny, synthetic protocol tests. No game, queries or native code."""
import json
import unittest

from probe import SITES, REASONS, check_source, tables
from hq12.move.audit import EVENT, INPUT, CONTACT, ACTIVE, analyse, UP, ZERO


def sample(fmt, *fields):
    return fmt.unpack(fmt.pack(*fields))


def fixture():
    records, inputs, contacts, actors = [], [], [], []
    def add(tick, site, reason, points=(), serial=0):
        index = len(records)
        if not serial:
            actors.append(sample(ACTIVE, tick, 0, 0, 912, 1, 1))
        ok, full = reason == 'applied', REASONS.index(reason) >= REASONS.index('missing')
        boxed = full or reason == 'clearance'
        attempt = boxed or reason == 'mask_speed'
        if full:
            inputs.append(sample(INPUT, index, 1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1, .001, 65, 123, 0, 0 if reason == 'missing' else -.12, 0))
        start = len(contacts)
        if full and reason != 'missing' or reason == 'clearance':
            normal = (0., .87, .4) if reason == 'normal' else UP
            contacts.append(sample(CONTACT, index, 0, -1 if full else -2, 0, *normal, *ZERO))
        for group, n in enumerate(points):
            for j in range(n):
                contacts.append(sample(CONTACT, index, 0, group, j, *UP, *ZERO))
        records.append(sample(EVENT, tick, 0, 0, 912, 1, 912, 1, SITES.index(site), REASONS.index(reason),
                              3 | (32 if points else 0), 0 if ok else 8, 12 if attempt else 0, int(boxed),
                              7 if full else 0, int(ok), len(points), len(contacts)-start, *ZERO, *ZERO, *ZERO,
                              *UP, *UP, *ZERO, *UP, int(boxed), 2))
    add(1, 'walk', 'applied')
    add(2, 'walk', 'normal', (2, 1))
    add(3, 'walk', 'missing')
    add(4, 'walk', 'clearance', (1,))
    add(5, 'stop', 'mask_speed')
    add(5, 'burrow', 'none', serial=1)
    add(6, 'walk', 'no_sand')
    raw = dict(ticks=6, n=len(records), q=len(inputs), kinds=['GROUND', 'SUPER_TANK'], states=['incoming'],
               sites=SITES, reasons=REASONS, objects=[{'static': True, 'path': '/RedCanyon/Ground/sand', 'layer': 1}],
               a=len(actors), active_us=55, calibration=[[2100, 1050]])
    return raw, records, actors, contacts, inputs


def run(data):
    raw, *streams = data
    return analyse({}, raw, *map(iter, streams))


class MeterTest(unittest.TestCase):
    def test_records(self):
        r = run(fixture())
        self.assertEqual(r['summary']['adjacent_exact'], 2)
        self.assertEqual(r['stages']['vertical_rejected']['chain']['us'], 40)
        self.assertEqual(r['stages']['no_path']['attempt']['calls'], 0)
        self.assertEqual(r['stages']['early']['slide']['calls'], 1)
        self.assertEqual(r['slices']['multiple']['contacts'], 3)
        self.assertFalse(r['kinds']['SUPER_TANK']['present'])
        self.assertEqual(r['multiple']['stop + burrow'], 1)
        self.assertEqual(r['operations']['slide']['calls'], 5)
        self.assertEqual(r['operations']['slide']['groups'], 3)
        json.dumps(r, allow_nan=False)
        r['release'] = dict(run='mock', fps=12, p95=12, p99=12, normalized=39, rss=1000, clock_error_ms=3)
        r['objects'][0].update(node='Sand', type='Concave', shape=0)
        self.assertIn('SUPER_TANK отсутствует', tables(r))

    def test_corruption(self):
        for stream in (1, 2, 3, 4):
            data = fixture()
            data[stream].pop()
            with self.assertRaises((ValueError, StopIteration)):
                run(data)
        data = fixture()
        data[4][0] = (1, *data[4][0][1:])
        with self.assertRaises(ValueError):
            run(data)

    def test_anchors(self):
        patches = check_source()
        self.assertEqual(sum(text.count(':= move_and_slide()') for text in patches.values()), 8)
        self.assertEqual(sum(text.count(':= other.move_and_collide(') for text in patches.values()), 1)
        self.assertEqual(patches['scripts/red_canyon.gd'].count('body.test_move('), 1)
        self.assertNotIn('@', patches['hq12_move.gd'])


if __name__ == '__main__':
    unittest.main()
