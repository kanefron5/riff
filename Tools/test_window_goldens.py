import unittest

from window_goldens import capture_theme, select_scenarios


class ScenarioSelectionTests(unittest.TestCase):
    def test_capture_theme_is_fixed(self):
        self.assertEqual(capture_theme(None), "dark")
        self.assertEqual(capture_theme({}), "dark")
        self.assertEqual(capture_theme({"theme": "light"}), "light")
        with self.assertRaises(ValueError):
            capture_theme({"theme": "system"})

    def setUp(self):
        self.features = [
            {"name": "example-feature", "flag": "developer.example"},
            {"name": "other", "flag": "developer.other"},
        ]

    def test_feature_branch_runs_only_its_enabled_scenario(self):
        self.assertEqual(select_scenarios("feature/example-feature", self.features),
                         [self.features[0]])

    def test_main_and_unregistered_branches_use_baseline(self):
        for branch in ("main", "feature/technical-fix", "", "release/1"):
            with self.subTest(branch=branch):
                self.assertEqual(select_scenarios(branch, self.features), [None])

    def test_push_can_check_baseline_and_feature(self):
        self.features[0]["checkBaselineOnPush"] = True
        self.assertEqual(select_scenarios("feature/example-feature", self.features, "push"),
                         [None, self.features[0]])
        self.assertEqual(select_scenarios("feature/example-feature", self.features),
                         [self.features[0]])
        self.assertEqual(select_scenarios("main", self.features, "push"), [None])

    def test_manual_modes(self):
        self.assertEqual(select_scenarios("feature/other", self.features, "baseline"), [None])
        self.assertEqual(select_scenarios("main", self.features, "all"), [None, *self.features])
        self.assertEqual(select_scenarios("main", self.features, "feature", "other"), [self.features[1]])
        with self.assertRaises(ValueError):
            select_scenarios("main", self.features, "feature", "missing")


if __name__ == "__main__":
    unittest.main()
