"""Sign-in tokens: issued at login, required by account requests, revocable."""
import datetime
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient
from backend_ai import main as api
from backend_ai import passwords


class SessionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.sessions_file = Path(self.temp.name) / 'sessions.json'
        self.users = {}
        self.sessions = {}
        for item in [patch.object(api, 'use_mongo', False),
                     patch.object(api, 'persistent_users', self.users),
                     patch.object(api, 'USERS_DB_FILE', str(Path(self.temp.name) / 'users.json')),
                     patch.object(api, 'persistent_sessions', self.sessions),
                     patch.object(api, 'SESSIONS_DB_FILE', str(self.sessions_file)),
                     patch.object(api, 'persistent_scans', []),
                     patch.object(api, 'SCANS_DB_FILE', str(Path(self.temp.name) / 'scans.json')),
                     patch.object(passwords, 'ITERATIONS', 1000)]:
            item.start()
            self.addCleanup(item.stop)
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)

    def signup(self, email='farmer@example.com'):
        return self.client.post('/api/v1/auth/signup', json={
            'fullName': 'Fixture farmer', 'email': email, 'password': 'palm-secret',
            'farmName': 'Fixture farm', 'location': 'Egypt'})

    def login(self, email='farmer@example.com'):
        return self.client.post('/api/v1/auth/login', json={'email': email, 'password': 'palm-secret'})

    @staticmethod
    def auth(token):
        return {'Authorization': f'Bearer {token}'}

    def history(self, token):
        return self.client.get('/api/v1/scans', headers=self.auth(token))

    def test_signup_and_login_return_tokens_stored_only_as_hashes(self):
        first = self.signup().json()['token']
        second = self.login().json()['token']
        self.assertGreaterEqual(len(first), 40)
        self.assertNotEqual(first, second)
        raw = self.sessions_file.read_text(encoding='utf-8')
        self.assertNotIn(first, raw)
        self.assertNotIn(second, raw)
        self.assertEqual({s['email'] for s in json.loads(raw).values()}, {'farmer@example.com'})
        self.assertEqual(self.history(first).status_code, 200)
        self.assertEqual(self.history(second).status_code, 200)
        # A wrong password gets no token.
        failed = self.client.post('/api/v1/auth/login', json={
            'email': 'farmer@example.com', 'password': 'wrong-pass'})
        self.assertEqual(failed.status_code, 401)
        self.assertNotIn('token', failed.json())
        self.assertEqual(len(self.sessions), 2)

    def test_account_requests_without_a_valid_token_are_refused(self):
        token = self.signup().json()['token']
        for headers in ({}, {'Authorization': token}, {'Authorization': f'Basic {token}'},
                        {'Authorization': 'Bearer '}, self.auth(token + 'x')):
            for request in (lambda: self.client.get('/api/v1/scans', headers=headers),
                            lambda: self.client.get('/api/v1/users/profile', headers=headers),
                            lambda: self.client.put('/api/v1/users/profile', headers=headers,
                                                    json={'email': 'farmer@example.com', 'fullName': 'X'}),
                            lambda: self.client.request('DELETE', '/api/v1/users/account', headers=headers,
                                                        json={'email': 'farmer@example.com'})):
                response = request()
                self.assertEqual(response.status_code, 401, headers)
                self.assertEqual(response.headers.get('www-authenticate'), 'Bearer')
        self.assertEqual(self.users['farmer@example.com']['doc']['fullName'], 'Fixture farmer')

    def test_an_expired_token_is_refused_and_forgotten(self):
        token = self.signup().json()['token']
        key = api._token_key(token)
        issued = datetime.datetime.fromisoformat(self.sessions[key]['createdAt'])
        old = issued - api.SESSION_LIFETIME - datetime.timedelta(minutes=1)
        self.sessions[key]['createdAt'] = old.isoformat()
        self.assertEqual(self.history(token).status_code, 401)
        self.assertNotIn(key, self.sessions)
        self.assertNotIn(key, json.loads(self.sessions_file.read_text(encoding='utf-8')))

    def test_new_logins_clear_expired_sessions(self):
        self.sessions['stale'] = {'email': 'farmer@example.com', 'createdAt': '2020-01-01T00:00:00'}
        self.sessions['broken'] = {'email': 'farmer@example.com', 'createdAt': 'not a date'}
        self.signup()
        self.assertEqual(len(self.sessions), 1)
        self.assertNotIn('stale', self.sessions)

    def test_logout_ends_only_that_session(self):
        phone = self.signup().json()['token']
        laptop = self.login().json()['token']
        response = self.client.post('/api/v1/auth/logout', headers=self.auth(phone))
        self.assertEqual(response.json(), {'status': 'success'})
        self.assertEqual(self.history(phone).status_code, 401)
        self.assertEqual(self.history(laptop).status_code, 200)
        # Signing out again, or with an unknown token, is not an error.
        self.assertEqual(self.client.post('/api/v1/auth/logout', headers=self.auth(phone)).status_code, 200)
        self.assertEqual(self.client.post('/api/v1/auth/logout').status_code, 401)

    def test_deleting_the_account_ends_all_its_sessions(self):
        phone = self.signup().json()['token']
        laptop = self.login().json()['token']
        other = self.signup('other@example.com').json()['token']
        response = self.client.request('DELETE', '/api/v1/users/account', headers=self.auth(phone),
                                       json={'email': 'farmer@example.com'})
        self.assertEqual(response.status_code, 200)
        self.assertNotIn('farmer@example.com', self.users)
        for token in (phone, laptop):
            self.assertEqual(self.history(token).status_code, 401)
        self.assertEqual(self.history(other).status_code, 200)
        self.assertEqual({s['email'] for s in self.sessions.values()}, {'other@example.com'})

    def test_a_token_whose_account_is_gone_is_refused(self):
        token = self.signup().json()['token']
        del self.users['farmer@example.com']
        self.assertEqual(self.history(token).status_code, 401)
        self.assertEqual(self.sessions, {})

    def test_profile_requests_reach_only_the_signed_in_account(self):
        mine = self.signup().json()['token']
        self.signup('other@example.com')
        profile = self.client.get('/api/v1/users/profile', params={'email': 'other@example.com'},
                                  headers=self.auth(mine))
        self.assertEqual(profile.status_code, 403)
        self.assertNotIn('user', profile.json())
        changed = self.client.put('/api/v1/users/profile', headers=self.auth(mine),
                                  json={'email': 'other@example.com', 'fullName': 'Taken over'})
        self.assertEqual(changed.status_code, 403)
        deleted = self.client.request('DELETE', '/api/v1/users/account', headers=self.auth(mine),
                                      json={'email': 'other@example.com'})
        self.assertEqual(deleted.status_code, 403)
        self.assertEqual(self.users['other@example.com']['doc']['fullName'], 'Fixture farmer')
        own = self.client.put('/api/v1/users/profile', headers=self.auth(mine),
                              json={'email': 'Farmer@Example.com', 'fullName': 'Renamed farmer'})
        self.assertEqual(own.status_code, 200)
        self.assertEqual(self.users['farmer@example.com']['doc']['fullName'], 'Renamed farmer')
        read = self.client.get('/api/v1/users/profile', headers=self.auth(mine))
        self.assertEqual(read.json()['user']['email'], 'farmer@example.com')


if __name__ == '__main__':
    unittest.main()
