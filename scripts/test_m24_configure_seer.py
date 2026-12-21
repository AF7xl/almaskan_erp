import unittest
from unittest.mock import patch, MagicMock
from m24_configure_seer import configure, DESIRED, PROJECT_ID, request, NoRedirect


def project(**settings):
    return {"id": PROJECT_ID, "slug": "infitbooks", **settings}


class SeerSetup(unittest.TestCase):
    def test_direct_regional_endpoint_and_no_redirect(self):
        with patch("m24_configure_seer.urllib.request.build_opener") as build:
            response = MagicMock()
            response.__enter__.return_value.read.return_value = '{"ok": true}'
            build.return_value.open.return_value = response
            self.assertEqual(request("synthetic-token", "GET"), {"ok": True})
            req = build.return_value.open.call_args.args[0]
            self.assertEqual(req.full_url, "https://de.sentry.io/api/0/projects/infitbooks/infitbooks/")
            self.assertEqual(req.get_method(), "GET")
            handler = build.call_args.args[0]
            self.assertIsInstance(handler, NoRedirect)
            self.assertIsNone(handler.redirect_request(req, None, 302, "", {}, "https://example.invalid/"))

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
