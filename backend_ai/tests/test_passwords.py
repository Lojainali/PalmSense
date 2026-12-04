import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient
from backend_ai import main as api
from backend_ai import passwords


class PasswordHashTests(unittest.TestCase):
    def setUp(self):
        fast = patch.object(passwords, 'ITERATIONS', 1000)
        fast.start()
        self.addCleanup(fast.stop)

    def test_hash_is_salted_and_verifies_only_the_right_password(self):
        first = passwords.hash_password('palm-secret')
        second = passwords.hash_password('palm-secret')
        self.assertTrue(first.startswith('pbkdf2_sha256$1000$'))
        self.assertNotEqual(first, second)
        self.assertNotIn('palm-secret', first)
        self.assertTrue(passwords.verify_password('palm-secret', first))
        self.assertFalse(passwords.verify_password('palm-secreT', first))
        self.assertFalse(passwords.needs_upgrade(first))

    def test_plain_text_still_verifies_but_needs_upgrade(self):
        self.assertTrue(passwords.verify_password('old-pass', 'old-pass'))
        self.assertFalse(passwords.verify_password('wrong', 'old-pass'))
        self.assertTrue(passwords.needs_upgrade('old-pass'))
        with patch.object(passwords, 'ITERATIONS', 2000):
            self.assertTrue(passwords.needs_upgrade(passwords.hash_password('x').replace('$2000$', '$1000$')))

    def test_malformed_or_missing_values_never_verify(self):
        for stored in ('pbkdf2_sha256$x$y$z', 'pbkdf2_sha256$1000$***$***', '', None, 123):
            self.assertFalse(passwords.verify_password('anything', stored))


class PasswordApiTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.users_file = Path(self.temp.name) / 'users.json'
        self.users = {}
        for item in [patch.object(api, 'use_mongo', False),
                     patch.object(api, 'persistent_users', self.users),
                     patch.object(api, 'USERS_DB_FILE', str(self.users_file)),
                     patch.object(api, 'persistent_sessions', {}),
                     patch.object(api, 'SESSIONS_DB_FILE', str(Path(self.temp.name) / 'sessions.json')),
                     patch.object(passwords, 'ITERATIONS', 1000)]:
            item.start()
            self.addCleanup(item.stop)
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)

    def saved(self):
        return json.loads(self.users_file.read_text(encoding='utf-8'))

    def signup(self, password='palm-secret'):
        return self.client.post('/api/v1/auth/signup', json={
            'fullName': 'Fixture farmer', 'email': 'Farmer@Example.com', 'password': password,
            'farmName': 'Fixture farm', 'location': 'Egypt'})

    def login(self, password):
        return self.client.post('/api/v1/auth/login',
                                json={'email': 'farmer@example.com', 'password': password})

    def test_signup_stores_only_a_hash_and_login_checks_it(self):
        response = self.signup()
        self.assertEqual(response.status_code, 200)
        self.assertNotIn('password', response.json()['user'])
        raw = self.users_file.read_text(encoding='utf-8')
        self.assertNotIn('palm-secret', raw)
        self.assertTrue(self.saved()['farmer@example.com']['password'].startswith('pbkdf2_sha256$'))
        ok = self.login('palm-secret')
        self.assertEqual(ok.status_code, 200)
        self.assertNotIn('pbkdf2', ok.text)
        self.assertEqual(self.login('wrong-pass').status_code, 401)

    def test_old_plain_text_account_logs_in_and_is_upgraded(self):
        self.users['farmer@example.com'] = {'password': 'old-pass', 'doc': {'email': 'farmer@example.com'}}
        self.assertEqual(self.login('wrong-pass').status_code, 401)
        self.assertEqual(self.users['farmer@example.com']['password'], 'old-pass')
        self.assertEqual(self.login('old-pass').status_code, 200)
        stored = self.saved()['farmer@example.com']['password']
        self.assertTrue(stored.startswith('pbkdf2_sha256$'))
        self.assertNotIn('old-pass', self.users_file.read_text(encoding='utf-8'))
        self.assertEqual(self.login('old-pass').status_code, 200)

    def test_startup_upgrade_hashes_every_plain_text_password_once(self):
        already = passwords.hash_password('kept-pass')
        self.users.update({
            'one@example.com': {'password': 'first-pass', 'doc': {'email': 'one@example.com'}},
            'two@example.com': {'password': already, 'doc': {'email': 'two@example.com'}},
        })
        self.assertEqual(api.upgrade_stored_passwords(), 1)
        saved = self.saved()
        self.assertTrue(saved['one@example.com']['password'].startswith('pbkdf2_sha256$'))
        self.assertEqual(saved['two@example.com']['password'], already)
        self.assertNotIn('first-pass', self.users_file.read_text(encoding='utf-8'))
        self.assertEqual(api.upgrade_stored_passwords(), 0)
        self.assertEqual(self.client.post('/api/v1/auth/login', json={
            'email': 'one@example.com', 'password': 'first-pass'}).status_code, 200)

    def test_profile_never_includes_password_and_accounts_are_not_listed(self):
        token = self.signup().json()['token']
        profile = self.client.get('/api/v1/users/profile?email=farmer@example.com',
                                  headers={'Authorization': f'Bearer {token}'})
        self.assertEqual(profile.status_code, 200)
        self.assertNotIn('pbkdf2', profile.text)
        self.assertNotIn('palm-secret', profile.text)
        # Every account's profile is no longer listed to anyone who asks.
        listing = self.client.get('/api/v1/users')
        self.assertEqual(listing.status_code, 404)
        self.assertNotIn('farmer@example.com', listing.text)


if __name__ == '__main__':
    unittest.main()
