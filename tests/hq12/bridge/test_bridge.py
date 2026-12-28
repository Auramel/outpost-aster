"""Static tests only. Include the same synthetic order, noise and refusal cases as B."""
import textwrap
import unittest

import probe as d
from hq12.sand.test_selection import Selection


class Bridge(unittest.TestCase):
    def test_isolated_targets(self):
        self.assertEqual(d.commands.B, d.HQ / 'D/source')
        self.assertEqual(d.observer.BENCH, d.HQ / 'bridge/bench')
        self.assertEqual(d.commands.RESULTS, d.HQ / 'bridge/results')

    def test_constants(self):
        red = (d.A / d.RED).read_text()
        for token in ('LIFT := .12', 'MIN_UP := .85', 'MARCH_STEP := .18', 'WADI_WALK_END := 220.0', '2.0 * LIFT'):
            with self.subTest(token=token), self.assertRaises((ValueError, AssertionError)):
                d.constants(red.replace(token, token + '0' if token == '2.0 * LIFT' else token + '1'))

    def test_solver(self):
        files = d.sources()
        cpp = files[d.NATIVE]
        self.assertNotIn('GDCLASS(', cpp)
        self.assertNotIn('GDREGISTER_CLASS', cpp)
        self.assertEqual(cpp.count('ClassDB::bind_static_method('), 1)
        self.assertEqual(cpp.count('->test_move('), 1)
        self.assertEqual(cpp.count('->intersect_shape('), 1)
        self.assertNotIn('configure_sand', files[d.RED])
        self.assertIn('AsterGroundSpacing.query_sand(', files[d.RED])
        self.assertEqual(files[d.RED].count('.new()'), (d.A / d.RED).read_text().count('.new()'))
        original = (d.A / d.GATEWAY).read_text()
        self.assertEqual(files[d.GATEWAY].split('void register_aster_order();')[1],
                         original.split('void register_aster_order();')[1])
        def body(code):
            begin = code.index('if (!body ||')
            end = code.index('return reply(status, from.origin, normal, point);')
            return textwrap.dedent(code[code.rfind('\n', 0, begin):end]).strip()
        self.assertEqual(body(cpp), body(d.parent_sources()[d.NATIVE]))


if __name__ == '__main__':
    unittest.main()
