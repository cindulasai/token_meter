"""Account-source regressions. No network, credentials or real account records."""
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch
import json
import tempfile

path = Path(__file__).resolve().parent.parent / "integrations/quota_monitor.py"
spec = importlib.util.spec_from_file_location("quota_monitor", path)
q = importlib.util.module_from_spec(spec)
spec.loader.exec_module(q)


class QuotaSourceTests(unittest.TestCase):
    def codex(self):
        return {"accountId": "account-A", "rateLimits": {"limitId": "codex", "primary": {"usedPercent": 7, "windowDurationMins": 300, "resetsAt": 2000000000}, "secondary": {"usedPercent": 63, "windowDurationMins": 10080, "resetsAt": 2000100000}}}

    def test_codex_both_windows_not_primary_position(self):
        data = self.codex(); r = data["rateLimits"]
        r["primary"], r["secondary"] = r["secondary"], r["primary"]
        windows = q.codex_windows(data)
        self.assertEqual([(x["minutes"], x["used_percent"]) for x in windows], [(300, 7), (10080, 63)])

    def test_codex_dedicated_limit_over_other_products(self):
        data = self.codex(); data["rateLimitsByLimitId"] = {"codex": data["rateLimits"]}
        data["rateLimits"] = {"limitId": "images", "primary": {"usedPercent": 99, "windowDurationMins": 300}}
        self.assertEqual(q.codex_windows(data)[0]["used_percent"], 7)

    def test_codex_wrong_product_rejected(self):
        data = self.codex(); data["rateLimits"]["limitId"] = "images"
        with self.assertRaises(q.QuotaError): q.codex_windows(data)

    def test_windows_are_atomic_not_carried_from_older_response(self):
        data = self.codex(); data["rateLimits"]["secondary"] = None
        self.assertEqual(len(q.codex_windows(data)), 1)
        data["rateLimits"]["primary"] = None
        self.assertEqual(q.codex_windows(data), [])

    def test_codex_malformed_values_rejected(self):
        for invalid in [True, -1, float("nan"), "20"]:
            data = self.codex(); data["rateLimits"]["primary"]["usedPercent"] = invalid
            with self.assertRaises(q.QuotaError): q.codex_windows(data)

    def test_claude_provider_percent_and_precision_not_confused(self):
        windows = q.claude_windows({"five_hour": {"utilization": 20, "utilization_precise": 19.5, "resets_at": "2030-01-01T00:00:00Z"}, "seven_day": {"utilization": 100, "resets_at": "2030-01-02T00:00:00Z"}})
        self.assertEqual(windows[0]["used_percent"], 20)
        self.assertEqual(windows[0]["precise_percent"], 19.5)
        self.assertEqual(windows[1]["used_percent"], 100)

    def test_claude_missing_window_is_not_zero(self):
        self.assertEqual(q.claude_windows({"five_hour": None, "seven_day": None}), [])

    def test_explicit_server_zero_without_reset_is_valid(self):
        windows = q.claude_windows({"five_hour": {"utilization": 0, "resets_at": None}})
        self.assertEqual(windows[0]["used_percent"], 0)
        self.assertIsNone(windows[0]["resets_at"])

    def test_claude_bad_percent_and_reset_fail_closed(self):
        for invalid in [True, -0.1, float("inf"), "85"]:
            with self.assertRaises(q.QuotaError): q.claude_windows({"five_hour": {"utilization": invalid, "resets_at": None}})
        with self.assertRaises(q.QuotaError): q.claude_windows({"seven_day": {"utilization": 50, "resets_at": "not a time"}})

    def test_over_100_is_preserved_not_clipped(self):
        self.assertEqual(q.claude_windows({"seven_day": {"utilization": 105.5, "resets_at": None}})[0]["used_percent"], 105.5)

    def test_retry_after_is_respected(self):
        self.assertGreaterEqual(q.retry_delay(2, "120", now=1000), 120)
        self.assertGreaterEqual(q.retry_delay(1, "Thu, 01 Jan 1970 00:20:00 GMT", now=1000), 200)
        self.assertGreaterEqual(q.retry_delay(6, None, now=1000), 60)

    def test_credentials_not_placed_in_errors(self):
        error = q.QuotaError("authentication", "Please sign in again")
        self.assertNotIn("Bearer", str(error))

    def test_cross_origin_redirects_refused(self):
        self.assertIsNone(q.NoRedirect().redirect_request(None, None, 302, "redirect", {}, "https://attacker.invalid"))

    def test_identity_mask_has_no_plain_email(self):
        self.assertNotEqual(q.mask_account("private@example.com"), "private@example.com")
        self.assertIn("example.com", q.mask_account("private@example.com"))

    def test_distinct_identity_fingerprints(self):
        self.assertNotEqual(q.fingerprint("account-A"), q.fingerprint("account-B"))

    def test_provider_cadence_protects_claude_endpoint(self):
        self.assertEqual(q.poll_interval("claude", 1), 15)
        self.assertEqual(q.poll_interval("codex", 1), 5)
        self.assertEqual(q.poll_interval("claude", 60), 60)

    def test_claude_credential_switch_during_fetch_rejected(self):
        client = q.ClaudeAPI()
        with patch.object(client, "credential", side_effect=["token-A", "token-B"]), patch.object(client, "request", side_effect=[{"account": {"uuid": "account-A", "email_address": "a@example.invalid"}}, {"five_hour": {"utilization": 20, "resets_at": None}}]):
            with self.assertRaises(q.QuotaError) as error: client.fetch()
        self.assertEqual(error.exception.kind, "account_changed")

    def test_claude_new_credential_reverifies_profile(self):
        client = q.ClaudeAPI()
        responses = [{"account": {"uuid": "A", "email_address": "a@example.invalid"}}, {"seven_day": {"utilization": 90, "resets_at": None}}, {"account": {"uuid": "B", "email_address": "b@example.invalid"}}, {"five_hour": {"utilization": 2, "resets_at": None}}]
        with patch.object(client, "credential", side_effect=["token-A", "token-A", "token-B", "token-B"]), patch.object(client, "request", side_effect=responses) as request:
            first, second = client.fetch(), client.fetch()
        self.assertNotEqual(first["account_key"], second["account_key"])
        self.assertEqual(second["quotas"], [{"minutes": 300, "used_percent": 2, "resets_at": None}])
        self.assertEqual(request.call_count, 4)

    def test_codex_account_changes_cannot_mix_windows(self):
        client = q.CodexRPC("/bin/true")
        before = {"account": {"type": "chatgpt", "email": "a@example.invalid"}}
        after = {"account": {"type": "chatgpt", "email": "b@example.invalid"}}
        with patch.object(client, "start"), patch.object(client, "close"), patch.object(client, "local_account_id", return_value="account-A"), patch.object(client, "call", side_effect=[before, self.codex(), after]):
            with self.assertRaises(q.QuotaError) as error: client.fetch()
        self.assertEqual(error.exception.kind, "account_changed")

    def test_codex_unidentified_quota_is_not_verified(self):
        client = q.CodexRPC("/bin/true")
        account = {"account": {"type": "chatgpt", "email": "a@example.invalid"}}
        payload = self.codex(); payload.pop("accountId")
        with patch.object(client, "start"), patch.object(client, "close"), patch.object(client, "local_account_id", return_value="account-A"), patch.object(client, "call", side_effect=[account, payload, account]):
            with self.assertRaises(q.QuotaError) as error: client.fetch()
        self.assertEqual(error.exception.kind, "identity")

    def test_codex_retry_metadata_reaches_scheduler(self):
        with self.assertRaises(q.QuotaError) as error:
            q.raise_rpc_error({"code": 429, "message": "rate limited", "data": {"retry_after_seconds": 120}})
        self.assertEqual(error.exception.kind, "rate_limited")
        self.assertGreaterEqual(q.retry_delay(1, error.exception.retry_after, now=1000), 120)

    def test_codex_same_email_wrong_account_id_rejected(self):
        client = q.CodexRPC("/bin/true")
        account = {"account": {"type": "chatgpt", "email": "a@example.invalid", "workspaceName": "Team A"}, "userId": "user-A"}
        with patch.object(client, "start"), patch.object(client, "close"), patch.object(client, "local_account_id", return_value="account-B"), patch.object(client, "call", side_effect=[account, self.codex(), account]):
            with self.assertRaises(q.QuotaError) as error: client.fetch()
        self.assertEqual(error.exception.kind, "account_changed")


if __name__ == "__main__": unittest.main()
