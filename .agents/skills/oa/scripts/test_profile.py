import unittest
from oa_profile import ALIASES, PROFILES, resolve


class ProfileTest(unittest.TestCase):
    def test_existing(self):
        for path in PROFILES.glob("*.toml"):
            if path.stem != "director":
                with self.subTest(role=path.stem):
                    spec = resolve(path.stem)
                    self.assertEqual(spec["fork_turns"], "none")
                    self.assertTrue(spec["model"] and spec["reasoning_effort"])

    def test_roles(self):
        for task, role in ALIASES.items():
            self.assertEqual(resolve(task), dict(resolve(role), task_name=task))
        self.assertEqual(resolve("other", "qa"), dict(resolve("qa"), task_name="other"))

    def test_no_fallback(self):
        for task in ("director", "unknown_task", "../qa", "", "foo/bar"):
            with self.assertRaises(ValueError):
                resolve(task)
        with self.assertRaises(ValueError):
            resolve("other", "../qa")


if __name__ == "__main__":
    unittest.main()
