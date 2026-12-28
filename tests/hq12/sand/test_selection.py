"""Synthetic tests of the local gate. Uses no engine or compiler."""
import unittest

from analyse import analyze, ENTRY
from instrument import check


def run(case='heavy', *, ab=10, ba=10, ac=0, ca=0, mismatch=False, invalid_order=False, missing_commit=False):
    n = 4
    raw = bytearray()
    for tick in range(960):
        for seq in range(n):
            block = tick // 120
            code = (tick + block + (seq if block % 2 == 0 else -seq)) & 3
            if invalid_order and not tick and not seq:
                code ^= 1
            delta = (ab, ba, ac, ca)[code]
            flags = 11 if code < 2 else 15
            if mismatch and not tick and not seq:
                flags &= ~2
            raw.extend(ENTRY.pack(tick, code, 0, 100, 100 - delta, 11, 11, flags, 0, 10 + seq, 1, seq))
    data = dict(calls=960*n, counts=[n]*960, applied=1 if missing_commit else n*960, refused=0, errors={}, examples=[], max_origin_m=0,
                max_point_m=0, max_contact_m=0, max_normal=0)
    return analyze(case, data, raw, 0)['decision']


class Selection(unittest.TestCase):
    def test_isolation(self):
        check()

    def test_win(self):
        result = run(ab=30, ba=-10, ac=20, ca=-20)
        self.assertTrue(result['eligible'])
        self.assertEqual(result['median_ms']['adjusted'], .04)
        self.assertEqual(result['threshold_ms'], .021448)

    def test_order_and_noise(self):
        self.assertFalse(run(ab=20, ba=-20, ac=20, ca=-20)['eligible'])
        self.assertFalse(run(ab=40, ba=-10, ac=10, ca=0)['eligible'])
        self.assertFalse(run(ab=10, ba=10, ac=11, ca=11)['eligible'])

    def test_guardrails(self):
        with self.assertRaises(ValueError):
            run(missing_commit=True)
        self.assertFalse(run(mismatch=True)['eligible'])
        self.assertFalse(run('mixed', ab=-95, ba=-95)['eligible'])
        self.assertTrue(run('mixed', ab=-5, ba=4)['eligible'])
        with self.assertRaises(ValueError):
            run(invalid_order=True)


if __name__ == '__main__':
    unittest.main()
