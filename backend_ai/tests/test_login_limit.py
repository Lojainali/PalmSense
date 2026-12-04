import datetime
import tempfile
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient

from backend_ai import main as api
from backend_ai.passwords import hash_password
from backend_ai.tests.accounts import use_test_accounts


class LoginLimitTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        for item in [patch.object(api, "use_mongo", False), patch.object(api, "_failed_logins", {})]:
            item.start()
            self.addCleanup(item.stop)
        users = use_test_accounts(self, self.temp.name)
        for entry in users.values():
            entry["password"] = hash_password("right-password")
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)

    def login(self, password, email="farmer@example.com"):
        return self.client.post("/api/v1/auth/login", json={"email": email, "password": password})

    def test_five_failures_lock_that_email_for_a_while(self):
        for _ in range(api.MAX_FAILED_LOGINS):
            self.assertEqual(self.login("wrong").status_code, 401)
        locked = self.login("right-password")
        self.assertEqual(locked.status_code, 429)
        self.assertEqual(locked.json()["detail"], "Too many failed sign-ins. Try again in 15 minutes.")
        self.assertLessEqual(int(locked.headers["retry-after"]), 15 * 60)
        # Another account, and the same email in other letter cases, are judged on their own failures.
        self.assertEqual(self.login("right-password", "other@example.com").status_code, 200)
        self.assertEqual(self.login("right-password", "FARMER@example.com").status_code, 429)

    def test_the_lock_ends_when_the_failures_age_out(self):
        for _ in range(api.MAX_FAILED_LOGINS):
            self.login("wrong")
        aged = datetime.datetime.utcnow() - api.LOGIN_LOCK_WINDOW - datetime.timedelta(seconds=1)
        api._failed_logins["farmer@example.com"] = [aged] * api.MAX_FAILED_LOGINS
        self.assertEqual(self.login("right-password").status_code, 200)
        self.assertNotIn("farmer@example.com", api._failed_logins)

    def test_a_correct_sign_in_clears_earlier_failures(self):
        for _ in range(api.MAX_FAILED_LOGINS - 1):
            self.login("wrong")
        self.assertEqual(self.login("right-password").status_code, 200)
        for _ in range(api.MAX_FAILED_LOGINS - 1):
            self.assertEqual(self.login("wrong").status_code, 401)

    def test_unknown_emails_count_too_and_the_memory_is_bounded(self):
        for _ in range(api.MAX_FAILED_LOGINS):
            self.login("wrong", "nobody@example.com")
        self.assertEqual(self.login("wrong", "nobody@example.com").status_code, 429)
        old = datetime.datetime.utcnow() - api.LOGIN_LOCK_WINDOW
        with patch.object(api, "MAX_TRACKED_LOGIN_EMAILS", 3):
            api._failed_logins.update({f"old{n}@example.com": [old] for n in range(3)})
            self.login("wrong", "fresh@example.com")
        self.assertEqual(sorted(api._failed_logins), ["fresh@example.com", "nobody@example.com"])


if __name__ == "__main__":
    unittest.main()
