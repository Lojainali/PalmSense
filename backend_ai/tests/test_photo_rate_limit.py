"""Provider-wire regressions and shared cooldowns; never uses real credentials."""
import json
import unittest
from datetime import datetime, timezone
from email.utils import format_datetime
from unittest.mock import patch

import httpx
from pydantic import ValidationError

from backend_ai import photo_analysis as photo
from backend_ai.tests.test_photo_analysis import completion, groq_report, image_bytes, report


class WireContractTests(unittest.TestCase):
    def test_flat_response_maps_to_existing_public_report(self):
        result = photo._decode_groq_report(json.dumps(completion()).encode())
        expected = report()
        expected['limitations'].append(photo.UNCERTAINTY)
        self.assertEqual(result, expected)

    def test_strict_wire_rejects_objects_missing_fields_extras_and_excess_observations(self):
        variants = []
        for bad in [{"en": "left"}, ["left"], 10, True, None, " "]:
            value = groq_report(); value['observations'][0]['location_en'] = bad; variants.append(value)
        for field in ['summary_ar', 'limitation_en', 'next_step_ar']:
            value = groq_report(); value.pop(field); variants.append(value)
        value = groq_report(); value['unrecognized'] = 'private'; variants.append(value)
        value = groq_report(); value['observations'] *= 4; variants.append(value)
        value = groq_report(); value['summary_en'] = 'a' * 601; variants.append(value)
        variants.append(report())  # The old nested wire contract is not silently repaired.
        for value in variants:
            with self.subTest(value=str(value)[:40]), self.assertRaises(ValidationError):
                photo._validate_groq_report(json.dumps(value))

    def test_nonleaf_uncertain_and_unusable_require_exact_abstention(self):
        for leaf, quality in [('no', 'adequate'), ('uncertain', 'limited'), ('yes', 'unusable')]:
            value = groq_report()
            value.update(leafVisible=leaf, quality=quality, observations=[])
            with self.assertRaises(ValidationError):
                photo._validate_groq_report(json.dumps(value))
            for key in ('summary', 'interpretation'):
                for lang in ('en', 'ar'):
                    value[f'{key}_{lang}'] = photo.ABSTENTION[lang]
            result = photo._validate_groq_report(json.dumps(value))
            self.assertEqual(result['observations'], [])
            self.assertEqual(result['summary'], photo.ABSTENTION)
            value['observations'] = groq_report()['observations']
            with self.assertRaises(ValidationError):
                photo._validate_groq_report(json.dumps(value))

    def test_usable_leaf_requires_observation(self):
        value = groq_report(); value['observations'] = []
        with self.assertRaises(ValidationError):
            photo._validate_groq_report(json.dumps(value))


class RateLimitTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.clock = 100.0
        self.wall = 1_800_000_000.0
        self.patches = [
            patch.dict(photo.os.environ, {'PALMSENSE_PHOTO_AI_PROVIDER': 'groq',
                                         'PALMSENSE_GROQ_API_KEY': 'fake-key'}, clear=True),
            patch.object(photo, '_monotonic', side_effect=lambda: self.clock),
            patch.object(photo, '_wall_time', side_effect=lambda: self.wall),
        ]
        for fixture in self.patches:
            fixture.start(); self.addCleanup(fixture.stop)
        photo._rate_limit_deadlines.clear()
        self.addCleanup(photo._rate_limit_deadlines.clear)
        self.real_client = httpx.AsyncClient
        self.identity = photo._cooldown_identity('groq', photo.GROQ_MODEL, 'fake-key')

    def client_patch(self, handler):
        transport = httpx.MockTransport(handler)
        return patch.object(photo.httpx, 'AsyncClient', side_effect=lambda **kwargs: self.real_client(transport=transport, **kwargs))

    def test_retry_after_numeric_date_and_invalid_headers(self):
        for header, expected in [('30', 30), ('1.2', 2), ('0', 1), (' 45 ', 45)]:
            self.assertEqual(photo._retry_after_seconds(header), expected)
        date = format_datetime(datetime.fromtimestamp(self.wall + 90, timezone.utc), usegmt=True)
        self.assertEqual(photo._retry_after_seconds(date), 90)
        for bad in [None, '', '-1', 'secret details', 'nan', '9' * 140, '9999999999']:
            self.assertIsNone(photo._retry_after_seconds(bad))

    async def test_429_blocks_different_photos_until_deadline_and_never_auto_retries(self):
        calls = []
        def handler(request):
            calls.append(request)
            return httpx.Response(429, headers={'Retry-After': '30'}) if len(calls) == 1 else httpx.Response(200, json=completion())
        with self.client_patch(handler):
            first = await photo.analyze_photo(image_bytes())
            self.assertEqual(first['retryAfterSeconds'], 30)
            self.assertFalse(first.get('retryAfterIsEstimate', False))
            self.clock += 10
            second = await photo.analyze_photo(image_bytes(color=(200, 0, 0)))
            self.assertEqual(second['retryAfterSeconds'], 20)
            self.assertEqual(len(calls), 1)
            self.clock += 20
            self.assertEqual(len(calls), 1)
            third = await photo.analyze_photo(image_bytes())
            self.assertEqual(third['status'], 'ready')
            self.assertEqual(len(calls), 2)

    async def test_missing_or_bad_header_uses_explicitly_estimated_local_pause(self):
        for header in [None, 'not-a-time']:
            photo._rate_limit_deadlines.clear()
            calls = []
            def handler(request):
                calls.append(request)
                return httpx.Response(429, headers={} if header is None else {'Retry-After': header})
            with self.client_patch(handler):
                result = await photo.analyze_photo(image_bytes())
                self.assertEqual(result, {'status': 'unavailable', 'reason': 'rate_limit',
                                          'retryAfterSeconds': 60, 'retryAfterIsEstimate': True})
                await photo.analyze_photo(image_bytes())
                self.assertEqual(len(calls), 1)

    def test_long_provider_wait_stays_enforced_beyond_bounded_client_segment(self):
        result = photo._remember_rate_limit(self.identity, '172800')
        self.assertEqual(result['retryAfterSeconds'], 86400)
        self.assertTrue(result['retryAfterIsEstimate'])
        self.clock += 86400
        self.assertEqual(photo._cooldown_result(self.identity)['retryAfterSeconds'], 86400)
        self.clock += 86400
        self.assertIsNone(photo._cooldown_result(self.identity))

    def test_cooldown_is_isolated_by_provider_model_and_key_and_does_not_expose_key(self):
        result = photo._remember_rate_limit(self.identity, '30')
        for other in [('gemini', photo.GROQ_MODEL, 'fake-key'), ('groq', 'other-model', 'fake-key'), ('groq', photo.GROQ_MODEL, 'other-key')]:
            self.assertIsNone(photo._cooldown_result(photo._cooldown_identity(*other)))
        self.assertNotIn('fake-key', repr(photo._rate_limit_deadlines) + repr(result))

    def test_late_response_cannot_shorten_existing_wait(self):
        photo._remember_rate_limit(self.identity, '120')
        self.clock += 10
        self.assertEqual(photo._remember_rate_limit(self.identity, '5')['retryAfterSeconds'], 110)


if __name__ == '__main__':
    unittest.main()
