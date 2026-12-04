import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient
from backend_ai import main as api
from backend_ai.tests.accounts import bearer, use_test_accounts


class PhotoEndpointTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.db = Path(self.temp.name) / 'scans.json'
        self.image = b'original uploaded bytes'
        self.scan = {'id': 'scan-1', 'imageSha256': hashlib.sha256(self.image).hexdigest(),
                     'predictedClass': 'Healthy sample', 'confidence': 93.0,
                     'userEmail': 'farmer@example.com'}
        for item in [patch.object(api, 'use_mongo', False),
                     patch.object(api, 'persistent_scans', [self.scan]),
                     patch.object(api, 'SCANS_DB_FILE', str(self.db)),
                     patch.object(api, 'photo_analysis_in_progress', set())]:
            item.start()
            self.addCleanup(item.stop)
        use_test_accounts(self, self.temp.name)
        self.headers = bearer('farmer@example.com')
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)

    def upload(self, image=None, scan_id='scan-1', email='farmer@example.com', headers=None):
        # email=None names no account; the sign-in token alone decides it.
        return self.client.post(f'/api/v1/scans/{scan_id}/photo-analysis',
                                data={} if email is None else {'userEmail': email},
                                headers=self.headers if headers is None else headers,
                                files={'image': ('leaf.jpg', self.image if image is None else image, 'image/jpeg')})

    def test_same_image_explanation_is_saved_and_cached_without_reclassifying(self):
        result = {'status': 'ready', 'observations': [{'description': {'en': 'Brown spots', 'ar': 'بقع بنية'}}]}
        provider = AsyncMock(return_value=result)
        with patch.object(api, 'analyze_photo', provider):
            response = self.upload()
            cached = self.upload()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['photoAnalysis'], result)
        self.assertEqual(cached.json()['photoAnalysis'], result)
        provider.assert_awaited_once_with(self.image)
        saved = json.loads(self.db.read_text(encoding='utf-8'))[0]
        self.assertEqual(saved['photoAnalysis'], result)
        self.assertEqual(saved['predictedClass'], 'Healthy sample')
        self.assertEqual(saved['confidence'], 93.0)

    def test_failed_explanation_preserves_prediction_and_does_not_save_fake_analysis(self):
        with patch.object(api, 'analyze_photo', AsyncMock(return_value={
                'status': 'unavailable', 'reason': 'timeout'})):
            response = self.upload()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['photoAnalysis']['reason'], 'timeout')
        self.assertNotIn('photoAnalysis', self.scan)
        self.assertEqual(self.scan['confidence'], 93.0)
        self.assertFalse(self.db.exists())

    def test_other_image_is_rejected_before_any_external_request(self):
        with patch.object(api, 'analyze_photo', AsyncMock()) as provider:
            response = self.upload(b'different image')
        self.assertEqual(response.status_code, 409)
        provider.assert_not_awaited()

    def test_rate_limit_metadata_reaches_client_without_saving_failure(self):
        result = {'status': 'unavailable', 'reason': 'rate_limit',
                  'retryAfterSeconds': 60, 'retryAfterIsEstimate': True}
        with patch.object(api, 'analyze_photo', AsyncMock(return_value=result)):
            response = self.upload()
        self.assertEqual(response.json()['photoAnalysis'], result)
        self.assertEqual(self.scan['confidence'], 93.0)
        self.assertNotIn('photoAnalysis', self.scan)
        self.assertFalse(self.db.exists())

    def test_unexpected_provider_failure_does_not_leak_error_or_lose_prediction(self):
        with patch.object(api, 'analyze_photo', AsyncMock(side_effect=RuntimeError('private provider detail'))):
            response = self.upload()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['photoAnalysis'], {'status': 'unavailable', 'reason': 'service_error'})
        self.assertNotIn('private', response.text)
        self.assertEqual(self.scan['confidence'], 93.0)
        self.assertNotIn('scan-1', api.photo_analysis_in_progress)

    def test_historical_scan_without_image_hash_is_not_fabricated(self):
        self.scan.pop('imageSha256')
        with patch.object(api, 'analyze_photo', AsyncMock()) as provider:
            response = self.upload()
        self.assertEqual(response.json()['photoAnalysis']['reason'], 'legacy_scan')
        provider.assert_not_awaited()

    def test_missing_scan_is_not_sent_to_provider(self):
        with patch.object(api, 'analyze_photo', AsyncMock()) as provider:
            response = self.upload(scan_id='missing')
        self.assertEqual(response.status_code, 404)
        provider.assert_not_awaited()

    def test_only_the_signed_in_owner_reaches_the_provider(self):
        with patch.object(api, 'analyze_photo', AsyncMock()) as provider:
            for headers in ({}, {'Authorization': 'Bearer made-up'}):
                self.assertEqual(self.upload(headers=headers).status_code, 401)
            # Another account's sign-in cannot use this scan, even by naming its owner.
            other = bearer('other@example.com')
            self.assertEqual(self.upload(email=None, headers=other).status_code, 404)
            self.assertEqual(self.upload(headers=other).status_code, 403)
            self.assertEqual(self.upload(email='other@example.com').status_code, 403)
            # An old row saved without an owner belongs to no account.
            self.scan['userEmail'] = ''
            self.assertEqual(self.upload().status_code, 404)
        provider.assert_not_awaited()
        self.assertNotIn('photoAnalysis', self.scan)
        self.assertFalse(self.db.exists())

    def test_named_owner_matches_regardless_of_case_and_spaces(self):
        result = {'status': 'ready', 'observations': []}
        with patch.object(api, 'analyze_photo', AsyncMock(return_value=result)):
            response = self.upload(email=' Farmer@Example.COM ')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['photoAnalysis'], result)
        # Without a named email the token alone picks the account.
        self.assertEqual(self.upload(email=None).json()['photoAnalysis'], result)

    def test_empty_and_oversized_uploads_are_rejected(self):
        with patch.object(api, 'analyze_photo', AsyncMock()) as provider:
            self.assertEqual(self.upload(b'').status_code, 400)
            with patch.object(api, 'MAX_IMAGE_BYTES', 3):
                self.assertEqual(self.upload(b'1234').status_code, 413)
        provider.assert_not_awaited()

    def test_deleted_scan_is_not_restored_after_provider_returns(self):
        async def delete_during_request(image):
            api.persistent_scans.clear()
            return {'status': 'ready'}
        with patch.object(api, 'analyze_photo', side_effect=delete_during_request):
            response = self.upload()
        self.assertEqual(response.status_code, 404)
        self.assertFalse(api.persistent_scans)
        self.assertFalse(self.db.exists())
        self.assertNotIn('scan-1', api.photo_analysis_in_progress)

    def test_duplicate_in_flight_request_does_not_consume_more_quota(self):
        api.photo_analysis_in_progress.add('scan-1')
        with patch.object(api, 'analyze_photo', AsyncMock()) as provider:
            response = self.upload()
        self.assertEqual(response.json()['photoAnalysis']['reason'], 'in_progress')
        provider.assert_not_awaited()


class PredictionCheckEndpointTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.db = Path(self.temp.name) / 'scans.json'
        self.analysis = {'status': 'ready', 'observations': [
            {'description': {'en': 'Dark spots.', 'ar': 'بقع داكنة.'},
             'location': {'en': 'Centre.', 'ar': 'المنتصف.'}}],
            'summary': {'en': 'Spotted leaf.', 'ar': 'ورقة مبقعة.'}}
        self.scan = {'id': 'scan-1', 'predictedClass': '4. Black Scorch', 'confidence': 87.7,
                     'photoAnalysis': self.analysis, 'userEmail': 'farmer@example.com'}
        for item in [patch.object(api, 'use_mongo', False),
                     patch.object(api, 'persistent_scans', [self.scan]),
                     patch.object(api, 'SCANS_DB_FILE', str(self.db)),
                     patch.object(api, 'photo_analysis_in_progress', set())]:
            item.start()
            self.addCleanup(item.stop)
        use_test_accounts(self, self.temp.name)
        self.headers = bearer('farmer@example.com')
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)
        self.ready = {'status': 'ready', 'schemaVersion': 1, 'provider': 'groq', 'model': 'test',
                      'predictedClass': 'Black Scorch', 'verdict': 'partly_consistent',
                      'reason': {'en': 'Spots, but no scorch.', 'ar': 'بقع بلا احتراق.'}}

    def check(self, scan_id='scan-1', email='farmer@example.com', headers=None):
        # email=None sends no body; the sign-in token alone decides the account.
        return self.client.post(f'/api/v1/scans/{scan_id}/prediction-check',
                                json=None if email is None else {'email': email},
                                headers=self.headers if headers is None else headers)

    def test_check_uses_saved_description_and_canonical_label_then_is_cached(self):
        provider = AsyncMock(return_value=self.ready)
        with patch.object(api, 'check_prediction', provider):
            first = self.check()
            second = self.check()
        self.assertEqual(first.json()['predictionCheck'], self.ready)
        self.assertEqual(second.json()['predictionCheck'], self.ready)
        provider.assert_awaited_once_with(self.analysis, 'Black Scorch')
        saved = json.loads(self.db.read_text(encoding='utf-8'))
        self.assertEqual(saved[0]['predictionCheck'], self.ready)
        self.assertEqual(saved[0]['predictedClass'], '4. Black Scorch')

    def test_failures_are_returned_but_never_saved(self):
        limited = {'status': 'unavailable', 'reason': 'rate_limit', 'retryAfterSeconds': 30}
        with patch.object(api, 'check_prediction', AsyncMock(return_value=limited)):
            response = self.check()
        self.assertEqual(response.json()['predictionCheck'], limited)
        self.assertNotIn('predictionCheck', self.scan)
        with patch.object(api, 'check_prediction', AsyncMock(side_effect=RuntimeError('secret detail'))):
            response = self.check()
        self.assertEqual(response.json()['predictionCheck'], {'status': 'unavailable', 'reason': 'service_error'})
        self.assertNotIn('secret detail', response.text)

    def test_no_request_without_description_or_known_label(self):
        with patch.object(api, 'check_prediction', AsyncMock()) as provider:
            self.scan.pop('photoAnalysis')
            self.assertEqual(self.check().json()['predictionCheck']['reason'], 'analysis_not_ready')
            self.scan['photoAnalysis'] = self.analysis
            self.scan['predictedClass'] = 'Mystery'
            self.assertEqual(self.check().json()['predictionCheck']['reason'], 'unknown_prediction')
            self.assertEqual(self.check('missing').status_code, 404)
            provider.assert_not_called()

    def test_only_the_signed_in_owner_gets_a_check(self):
        with patch.object(api, 'check_prediction', AsyncMock()) as provider:
            for headers in ({}, {'Authorization': 'Bearer made-up'}):
                self.assertEqual(self.check(headers=headers).status_code, 401)
            other = bearer('other@example.com')
            self.assertEqual(self.check(email=None, headers=other).status_code, 404)
            self.assertEqual(self.check(headers=other).status_code, 403)
            self.assertEqual(self.check(email='other@example.com').status_code, 403)
            provider.assert_not_called()
        self.assertNotIn('predictionCheck', self.scan)
        self.assertFalse(self.db.exists())
        with patch.object(api, 'check_prediction', AsyncMock(return_value=self.ready)):
            response = self.check(email=' FARMER@example.com ')
        self.assertEqual(response.json()['predictionCheck'], self.ready)
        self.assertEqual(self.check(email=None).json()['predictionCheck'], self.ready)


if __name__ == '__main__':
    unittest.main()

