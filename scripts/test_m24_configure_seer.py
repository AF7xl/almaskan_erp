import unittest
from m24_configure_seer import configure, DESIRED, PROJECT_ID


def project(**settings):
    return {"id": PROJECT_ID, "slug": "infitbooks", **settings}


class SeerSetup(unittest.TestCase):
    def test_default_read_only(self):
        calls = []
        def call(method, payload=None):
            calls.append((method, payload))
            return project(seerScannerAutomation=False, autofixAutomationTuning="off")
        before, after = configure(call)
        self.assertEqual(before, after)
        self.assertEqual(calls, [("GET", None)])

    def test_exact_update_and_readback(self):
        calls = []
        def call(method, payload=None):
            calls.append((method, payload))
            return project(**(DESIRED if len(calls) > 1 else
                             {"seerScannerAutomation": False, "autofixAutomationTuning": "off"}))
        self.assertEqual(configure(call, True)[1], DESIRED)
        self.assertEqual(calls, [("GET", None), ("PUT", DESIRED), ("GET", None)])

    def test_wrong_project_and_missing_settings_block_before_write(self):
        for data in [project(), dict(project(**DESIRED), id="999"), project(seerScannerAutomation="true", autofixAutomationTuning="low")]:
            calls = []
            def call(method, payload=None):
                calls.append(method)
                return data
            with self.assertRaises(ValueError):
                configure(call, True)
            self.assertEqual(calls, ["GET"])

    def test_noop_when_already_verified(self):
        calls = []
        def call(method, payload=None):
            calls.append(method)
            return project(**DESIRED)
        self.assertEqual(configure(call, True), (DESIRED, DESIRED))
        self.assertEqual(calls, ["GET"])

    def test_unconfirmed_write_fails(self):
        with self.assertRaises(ValueError):
            configure(lambda *args: project(seerScannerAutomation=False, autofixAutomationTuning="off"), True)

    def test_do_not_downgrade_stronger_existing_setting(self):
        with self.assertRaises(ValueError):
            configure(lambda *args: project(seerScannerAutomation=True, autofixAutomationTuning="high"), True)
