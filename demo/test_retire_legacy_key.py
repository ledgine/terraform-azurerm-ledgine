import contextlib
import io
import json
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch
import urllib.error

SCRIPT = Path(__file__).with_name("retire-legacy-key.py")


class Response:
    def __init__(self, status, body=b""):
        self.status, self.body = status, body

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def read(self):
        return self.body


class RetirementTests(unittest.TestCase):
    def run_job(self, entries, delete_status=204, final_status=401, list_status=200):
        calls = []

        def send(req, timeout):
            path = req.full_url.removeprefix("https://api.test/api/v1")
            calls.append((req.method, path))
            if req.method == "GET" and path == "/api-keys":
                status, body = list_status, json.dumps(entries).encode()
            elif req.method == "DELETE":
                status, body = delete_status, b""
            else:
                status, body = final_status, b""
            if status >= 400:
                raise urllib.error.HTTPError(req.full_url, status, "refused", {}, None)
            return Response(status, body)

        env = {"API_URL": "https://api.test", "BOOTSTRAP_API_KEY": "cellar_00000000_" + "test" * 10}
        output = io.StringIO()
        with patch.dict("os.environ", env), patch("urllib.request.urlopen", side_effect=send):
            with contextlib.redirect_stdout(output):
                try:
                    runpy.run_path(str(SCRIPT))
                    error = None
                except RuntimeError as caught:
                    error = caught
        return calls, output.getvalue(), error

    def entry(self, **changes):
        return {"id": "target", "prefix": "00000000", "name": "bootstrap", "scope": "admin", "domain_ids": []} | changes

    def test_revokes_only_exact_credential_and_checks_refusal(self):
        calls, output, error = self.run_job([self.entry(), self.entry(id="unrelated", prefix="11111111")])
        self.assertIsNone(error)
        self.assertEqual(calls, [("GET", "/api-keys"), ("DELETE", "/api-keys/target"), ("GET", "/domains?limit=1")])
        self.assertEqual(json.loads(output), {"retired_bootstrap_keys": 1, "old_credential_status": 401})
        self.assertNotIn("cellar_", output)

    def test_refuses_unverified_list(self):
        calls, _, error = self.run_job([], list_status=401)
        self.assertIsNotNone(error)
        self.assertEqual(calls, [("GET", "/api-keys")])

    def test_refuses_missing_or_ambiguous_prefix(self):
        for entries in [[], [self.entry(), self.entry(id="duplicate")]]:
            with self.subTest(entries=len(entries)):
                calls, _, error = self.run_job(entries)
                self.assertIsNotNone(error)
                self.assertEqual(calls, [("GET", "/api-keys")])

    def test_refuses_other_names_scopes_and_domains(self):
        for changes in [{"name": "person key"}, {"scope": "read"}, {"domain_ids": ["demo"]}]:
            with self.subTest(changes=changes):
                calls, _, error = self.run_job([self.entry(**changes)])
                self.assertIsNotNone(error)
                self.assertEqual(calls, [("GET", "/api-keys")])

    def test_does_not_claim_success_after_failed_revoke(self):
        calls, output, error = self.run_job([self.entry()], delete_status=404)
        self.assertIsNotNone(error)
        self.assertEqual(len(calls), 2)
        self.assertEqual(output, "")

    def test_requires_unauthorized_after_revocation(self):
        for status in [200, 403, 500]:
            with self.subTest(status=status):
                _, output, error = self.run_job([self.entry()], final_status=status)
                self.assertIsNotNone(error)
                self.assertEqual(output, "")


if __name__ == "__main__":
    unittest.main()
