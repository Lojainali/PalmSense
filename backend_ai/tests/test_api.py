import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException
from fastapi.testclient import TestClient
from PIL import Image
from backend_ai import main as api
from backend_ai.tests.accounts import bearer, use_test_accounts


class BackendTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.db = Path(self.temp.name) / 'scans.json'
        self.patches = [
            patch.object(api, 'use_mongo', False),
            patch.object(api, 'persistent_scans', []),
            patch.object(api, 'SCANS_DB_FILE', str(self.db)),
        ]
        for item in self.patches:
            item.start()
            self.addCleanup(item.stop)
        use_test_accounts(self, self.temp.name,
                          ('farmer@example.com', 'other@example.com', 'new@example.com'))
        self.headers = bearer('farmer@example.com')
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)

    def predict(self, image=b'x', headers=None, **data):
        return self.client.post('/api/v1/predict', data=data,
                                headers=self.headers if headers is None else headers,
                                files={'image': ('leaf.png', image, 'image/png')})

    def test_health_rejects_unready_model(self):
        with patch.object(api, 'model_ready', False):
            response = self.client.get('/health')
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()['service_id'], 'palmsense-graduation-update')
        self.assertFalse(response.json()['model_ready'])

    def test_health_identifies_new_api(self):
        with patch.object(api, 'model_ready', True):
            response = self.client.get('/health')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['api_version'], '3.0.0')

    def test_empty_upload_is_not_saved(self):
        response = self.predict(b'')
        self.assertEqual(response.status_code, 400)
        self.assertFalse(self.db.exists())

    def test_oversize_upload_is_rejected(self):
        with patch.object(api, 'MAX_IMAGE_BYTES', 10):
            response = self.predict(b'x' * 11)
        self.assertEqual(response.status_code, 413)
        self.assertFalse(self.db.exists())

    def test_invalid_image_is_not_saved(self):
        with patch.object(api, 'model_ready', True), patch.object(api, 'ml_models', {'test': object()}):
            response = self.predict(b'not an image')
        self.assertEqual(response.status_code, 400)
        self.assertFalse(self.db.exists())

    def test_no_model_returns_503_without_mock(self):
        with patch.object(api, 'model_ready', False):
            response = self.predict()
        self.assertEqual(response.status_code, 503)
        self.assertNotIn('prediction', response.json())
        self.assertFalse(self.db.exists())

    def test_predict_needs_sign_in_and_cannot_save_for_another_account(self):
        with patch.object(api, 'predict_image') as model:
            self.assertEqual(self.predict(headers={}).status_code, 401)
            self.assertEqual(self.predict(headers={'Authorization': 'Bearer made-up'}).status_code, 401)
            response = self.predict(userEmail='other@example.com')
        self.assertEqual(response.status_code, 403)
        model.assert_not_called()
        self.assertFalse(self.db.exists())

    def test_history_shows_only_own_scans_and_hides_unowned_rows(self):
        rows = [
            {'id': 'mine-old', 'userEmail': 'farmer@example.com', 'createdAt': '2026-10-20T10:00:00'},
            {'id': 'legacy', 'userEmail': '', 'createdAt': '2026-10-21T10:00:00'},
            {'id': 'no-owner', 'createdAt': '2026-10-22T10:00:00'},
            {'id': 'other', 'userEmail': 'other@example.com', 'createdAt': '2026-10-23T10:00:00'},
            {'id': 'mine-new', 'userEmail': 'farmer@example.com', 'createdAt': '2026-10-24T10:00:00'},
        ]
        api.persistent_scans.extend(rows)
        response = self.client.get('/api/v1/scans', params={'email': ' Farmer@Example.com '},
                                   headers=self.headers)
        self.assertEqual(response.status_code, 200)
        self.assertEqual([s['id'] for s in response.json()['scans']], ['mine-new', 'mine-old'])
        self.assertEqual(response.json()['total'], 2)
        other = self.client.get('/api/v1/scans', params={'email': 'other@example.com'},
                                headers=bearer('other@example.com'))
        self.assertEqual([s['id'] for s in other.json()['scans']], ['other'])
        stranger = self.client.get('/api/v1/scans', headers=bearer('new@example.com'))
        self.assertEqual(stranger.json()['scans'], [])
        # Unowned rows are hidden, not deleted.
        self.assertEqual(len(api.persistent_scans), 5)
        self.assertFalse(self.db.exists())

    def test_history_needs_sign_in_and_only_the_signed_in_account(self):
        api.persistent_scans.append({'id': 'mine', 'userEmail': 'farmer@example.com'})
        for headers in ({}, {'Authorization': 'Bearer made-up'}, {'Authorization': 'Basic abc'}):
            for params in ({}, {'email': 'farmer@example.com'}):
                response = self.client.get('/api/v1/scans', params=params, headers=headers)
                self.assertEqual(response.status_code, 401, (headers, params))
                self.assertNotIn('scans', response.json())
        # Knowing another account's email is no longer enough.
        response = self.client.get('/api/v1/scans', params={'email': 'farmer@example.com'},
                                   headers=bearer('other@example.com'))
        self.assertEqual(response.status_code, 403)
        self.assertNotIn('scans', response.json())
        # Without an email the token alone picks the account.
        response = self.client.get('/api/v1/scans', headers=self.headers)
        self.assertEqual([s['id'] for s in response.json()['scans']], ['mine'])

    def delete_scan(self, scan_id, body, headers=None):
        return self.client.request('DELETE', f'/api/v1/scans/{scan_id}', json=body,
                                   headers=self.headers if headers is None else headers)

    def test_delete_removes_only_the_accounts_own_scan(self):
        api.persistent_scans.extend([
            {'id': 'mine', 'userEmail': 'farmer@example.com'},
            {'id': 'other', 'userEmail': 'other@example.com'},
            {'id': 'no-owner'},
        ])
        for scan_id in ('other', 'no-owner', 'missing'):
            response = self.delete_scan(scan_id, {'email': 'farmer@example.com'})
            self.assertEqual(response.status_code, 404, scan_id)
        self.assertEqual(self.delete_scan('mine', None, headers=bearer('other@example.com')).status_code, 404)
        self.assertEqual(len(api.persistent_scans), 3)
        self.assertFalse(self.db.exists())
        response = self.delete_scan('mine', {'email': ' Farmer@Example.com '})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['status'], 'success')
        self.assertEqual([s['id'] for s in api.persistent_scans], ['other', 'no-owner'])
        saved = json.loads(self.db.read_text(encoding='utf-8'))
        self.assertEqual([s['id'] for s in saved], ['other', 'no-owner'])

    def test_delete_needs_sign_in_of_the_named_account(self):
        api.persistent_scans.append({'id': 'mine', 'userEmail': 'farmer@example.com'})
        for headers in ({}, {'Authorization': 'Bearer made-up'}):
            for body in (None, {'email': 'farmer@example.com'}):
                self.assertEqual(self.delete_scan('mine', body, headers=headers).status_code, 401)
        response = self.delete_scan('mine', {'email': 'farmer@example.com'},
                                    headers=bearer('other@example.com'))
        self.assertEqual(response.status_code, 403)
        self.assertEqual(len(api.persistent_scans), 1)
        self.assertFalse(self.db.exists())
        # Without an email the token alone picks the account.
        self.assertEqual(self.delete_scan('mine', None).status_code, 200)
        self.assertEqual(api.persistent_scans, [])

    @staticmethod
    def _open_meteo(payload_by_host):
        """Fake urlopen: returns the JSON for the requested Open-Meteo host."""
        calls = []

        class Reply(io.BytesIO):
            def __enter__(self):
                return self

            def __exit__(self, *args):
                self.close()

        def urlopen(url, timeout=None):
            calls.append(url)
            for host, payload in payload_by_host.items():
                if host in url:
                    if isinstance(payload, Exception):
                        raise payload
                    return Reply(json.dumps(payload).encode())
            raise AssertionError(f'unexpected request {url}')
        return urlopen, calls

    FORECAST = {'current': {'temperature_2m': 31.44, 'relative_humidity_2m': 41,
                            'wind_speed_10m': 9.04, 'weather_code': 1}}

    def test_weather_uses_phone_coordinates_without_place_lookup(self):
        urlopen, calls = self._open_meteo({'api.open-meteo.com': self.FORECAST})
        with patch('urllib.request.urlopen', urlopen):
            response = self.client.get('/api/v1/weather', params={'lat': 30.04, 'lon': 31.24})
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body['location'], {'name': '', 'lat': 30.04, 'lon': 31.24})
        self.assertEqual(body['current']['temp_c'], 31.4)
        self.assertEqual(body['current']['humidity'], 41)
        self.assertEqual(len(calls), 1)
        self.assertIn('latitude=30.04', calls[0])
        self.assertIn('longitude=31.24', calls[0])

    def test_weather_rejects_missing_or_invalid_coordinates(self):
        urlopen, calls = self._open_meteo({})
        with patch('urllib.request.urlopen', urlopen):
            for params in ({'lat': 30.0}, {'lon': 31.0}, {'lat': 91, 'lon': 31},
                           {'lat': 30, 'lon': 181}, {}):
                response = self.client.get('/api/v1/weather', params=params)
                self.assertEqual(response.status_code, 400, params)
        self.assertEqual(calls, [])

    def test_weather_failures_are_errors_not_substitute_places(self):
        cases = [
            ({'geocoding-api.open-meteo.com': {'results': []}}, 404),
            ({'geocoding-api.open-meteo.com': OSError('offline')}, 502),
        ]
        for hosts, status in cases:
            urlopen, calls = self._open_meteo(hosts)
            with patch('urllib.request.urlopen', urlopen):
                response = self.client.get('/api/v1/weather', params={'location': 'Nowhere'})
            self.assertEqual(response.status_code, status)
            self.assertNotIn('current', response.json())
            self.assertFalse(any('api.open-meteo.com/v1/forecast' in url for url in calls))
        urlopen, _ = self._open_meteo({'api.open-meteo.com': OSError('offline')})
        with patch('urllib.request.urlopen', urlopen):
            response = self.client.get('/api/v1/weather', params={'lat': 30, 'lon': 31})
        self.assertEqual(response.status_code, 502)

    def test_api_preserves_prediction_and_saves_only_to_test_database(self):
        result = {'predictedClass': 'Healthy sample', 'confidence': 93.0,
                  'differential': [{'name': 'Healthy sample', 'confidence': 93.0}],
                  'modelsUsed': 1, 'individualPredictions': {}}
        with patch.object(api, 'predict_image', return_value=result):
            response = self.predict(userEmail=' Farmer@Example.com ', blockLabel='')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['prediction'], result)
        saved = json.loads(self.db.read_text(encoding='utf-8'))
        self.assertEqual(len(saved), 1)
        self.assertEqual(saved[0]['id'], response.json()['scan']['id'])
        # The scan belongs to the signed-in account.
        self.assertEqual(saved[0]['userEmail'], 'farmer@example.com')

    def test_z_the_papers_models_load_and_output_four_probabilities(self):
        api.load_ml_model()
        self.assertTrue(api.model_ready)
        self.assertEqual(list(api.ml_models), ['Vision Transformer (ViT-B/16)', 'YOLO11 (yolo11n-cls)',
                                               'CNN + SVM (ResNet-50 + SVM)'])
        image = io.BytesIO()
        Image.new('RGB', (32, 48), (40, 130, 50)).save(image, format='PNG')
        result = api.predict_image(image.getvalue())
        # Rachis Blight was left out of the paper's training; it stays listed at
        # 0% because apps from before 2026-11-02 refuse a result without it.
        self.assertEqual(len(result['differential']), 5)
        self.assertEqual(result['differential'][-1], {'name': '7. Rachis Blight', 'confidence': 0.0})
        self.assertEqual(list(result['individualPredictions']), list(api.ml_models))
        self.assertAlmostEqual(sum(row['confidence'] for row in result['differential']), 100, delta=0.1)
        self.assertEqual(result['predictedClass'], result['differential'][0]['name'])
        self.assertEqual(result['confidence'], result['differential'][0]['confidence'])
        # This verifies execution and schema, not diagnostic accuracy.


if __name__ == '__main__':
    unittest.main()
