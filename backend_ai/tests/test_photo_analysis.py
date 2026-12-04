import asyncio
import base64
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import mock_open, patch

import httpx
from PIL import Image

from backend_ai import photo_analysis as photo


def bilingual(en="Brown spots are visible.", ar="تظهر بقع بنية."):
    return {"en": en, "ar": ar}


def report():
    return {
        "imageAssessment": {"leafVisible": "yes", "quality": "adequate", "datePalm": "yes"},
        "summary": bilingual(),
        "observations": [{"description": bilingual(), "location": bilingual("On the left.", "ناحية اليسار.")}],
        "interpretation": bilingual("Several causes can look similar; this is not a diagnosis.", "قد تتشابه عدة أسباب؛ هذا ليس تشخيصا."),
        "limitations": [bilingual("The whole plant is outside the frame.", "النبات بالكامل خارج إطار الصورة.")],
        "nextSteps": [bilingual("Take a clear photo of the whole leaf.", "التقط صورة واضحة للورقة كاملة.")],
    }


def interaction(value=None, status="completed"):
    return {"status": status, "steps": [{"type": "model_output", "content": [
        {"type": "text", "text": json.dumps(value if value is not None else report(), ensure_ascii=False)}
    ]}]}


def groq_report():
    nested = report()
    return {
        **nested['imageAssessment'],
        **{f'{key}_{lang}': nested[key][lang]
           for key in ('summary', 'interpretation') for lang in ('en', 'ar')},
        'observations': [{f'{key}_{lang}': item[key][lang]
                          for key in ('description', 'location') for lang in ('en', 'ar')}
                         for item in nested['observations']],
        **{f'{flat}_{lang}': nested[key][0][lang]
           for flat, key in [('limitation', 'limitations'), ('next_step', 'nextSteps')]
           for lang in ('en', 'ar')},
    }


def completion(value=None, finish="stop"):
    return {"choices": [{"finish_reason": finish, "message": {
        "role": "assistant", "content": json.dumps(value if value is not None else groq_report(), ensure_ascii=False),
    }}]}


def image_bytes(size=(64, 48), color=(20, 140, 40), metadata=False):
    output = io.BytesIO()
    image = Image.new("RGB", size, color)
    exif = Image.Exif()
    if metadata:
        exif[270] = "Private filename and user location"
        exif[274] = 6  # Verify orientation is applied before metadata is dropped.
    image.save(output, "JPEG", exif=exif)
    return output.getvalue()


class SlowBody(httpx.AsyncByteStream):
    closed = False

    async def __aiter__(self):
        yield b'{'
        await asyncio.sleep(10)
        yield b'}'

    async def aclose(self):
        self.closed = True


class PhotoAnalysisTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        photo._rate_limit_deadlines.clear()
        self.addCleanup(photo._rate_limit_deadlines.clear)
        self.env = patch.dict(photo.os.environ, {
            "PALMSENSE_GEMINI_API_KEY": "test-key-not-real",
            "PALMSENSE_PHOTO_AI_PROVIDER": "gemini",
        }, clear=True)
        self.env.start()
        self.addCleanup(self.env.stop)
        # Never read the operator's real credentials or provider selection.
        self.runtime = tempfile.TemporaryDirectory(prefix="photo-provider-test-")
        self.addCleanup(self.runtime.cleanup)
        for name, filename in [("KEY_FILE", "gemini.txt"), ("GROQ_KEY_FILE", "groq.txt"), ("PROVIDER_FILE", "provider.txt")]:
            fixture = patch.object(photo, name, Path(self.runtime.name) / filename)
            fixture.start()
            self.addCleanup(fixture.stop)
        self.real_client = httpx.AsyncClient

    def client_patch(self, handler):
        transport = httpx.MockTransport(handler)
        return patch.object(photo.httpx, "AsyncClient", side_effect=lambda **kwargs: self.real_client(transport=transport, **kwargs))

    async def test_no_key_never_creates_network_client(self):
        with patch.dict(photo.os.environ, {"PALMSENSE_GEMINI_API_KEY": ""}), patch.object(photo.httpx, "AsyncClient") as client:
            self.assertEqual(await photo.analyze_photo(b"not inspected"), {"status": "unavailable", "reason": "not_configured"})
            self.assertFalse(photo.configuration_status()["configured"])
            client.assert_not_called()

    def test_unrelated_google_keys_are_never_used(self):
        with patch.dict(photo.os.environ, {"GEMINI_API_KEY": "unrelated", "GOOGLE_API_KEY": "unrelated"}, clear=True), patch.object(type(photo.KEY_FILE), "open", side_effect=FileNotFoundError):
            self.assertFalse(photo.configuration_status()["configured"])

    def test_project_key_file_is_read_without_disclosing_secret(self):
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "gemini"}, clear=True), patch.object(type(photo.KEY_FILE), "open", mock_open(read_data="project-secret\n")) as source:
            status = photo.configuration_status()
            self.assertTrue(status["configured"])
            self.assertNotIn("project-secret", str(status))
            source.assert_called_once_with("r", encoding="utf-8-sig")

    async def test_hidden_control_characters_never_enter_request_headers(self):
        for invalid in ["AQ.a\x16b", "a b", "a\tb", "a\x00b", "a\x7fb", "a\u200bb", "a" * 513]:
            photo.KEY_FILE.write_text(invalid, encoding="utf-8")
            with self.subTest(key_type=repr(invalid[:10])), patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "gemini"}, clear=True), patch.object(photo.httpx, "AsyncClient") as client:
                self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "not_configured"})
                client.assert_not_called()
        with patch.dict(photo.os.environ, {"PALMSENSE_GEMINI_API_KEY": "AQ.new.auth-key.with.dots"}):
            self.assertEqual(photo._read_key(), "AQ.new.auth-key.with.dots")

    def test_provider_file_defaults_and_environment_override(self):
        with patch.dict(photo.os.environ, {}, clear=True):
            self.assertEqual(photo._provider(), "gemini")
            photo.PROVIDER_FILE.write_text("groq\n", encoding="utf-8-sig")
            self.assertEqual(photo._provider(), "groq")
            photo.GROQ_KEY_FILE.write_text("project-groq-secret\n", encoding="utf-8-sig")
            status = photo.configuration_status()
            self.assertEqual(status, {"configured": True, "provider": "groq", "model": photo.GROQ_MODEL})
            with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "gemini"}):
                self.assertEqual(photo._provider(), "gemini")
                self.assertFalse(photo.configuration_status()["configured"])
            photo.PROVIDER_FILE.write_text("unexpected-provider", encoding="utf-8")
            self.assertEqual(photo.configuration_status(), {"configured": False, "provider": "unconfigured", "model": None})

    async def test_groq_missing_key_never_falls_back_to_google_or_generic_keys(self):
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "GROQ_API_KEY": "unrelated-secret"}), patch.object(photo.httpx, "AsyncClient") as client:
            self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "not_configured"})
            client.assert_not_called()

    async def test_project_denial_and_invalid_key_are_specific_without_secret_leaks(self):
        for status, message, reason in [
            (403, "Your project has been denied access. Please contact support.", "project_restricted"),
            (400, "API key not valid. Please pass a valid API key.", "auth_error"),
        ]:
            secret = "fake-secret-must-not-appear-in-logs"
            def handler(request):
                return httpx.Response(status, json={"error": {"message": message, "details": secret}})
            with self.subTest(status=status), self.client_patch(handler), self.assertLogs(photo.logger, level="WARNING") as logs:
                result = await photo.analyze_photo(image_bytes())
            self.assertEqual(result, {"status": "unavailable", "reason": reason})
            self.assertNotIn(secret, str(logs.output) + str(result))
            self.assertNotIn(message, str(logs.output) + str(result))
            self.assertIn(f"http_status={status}", logs.output[0])

    async def test_groq_sends_clean_image_to_selected_provider_and_validates_report(self):
        requests = []
        def handler(request):
            requests.append(request)
            self.assertEqual(str(request.url), photo.GROQ_API_URL)
            self.assertEqual(request.headers["authorization"], "Bearer fake-groq-key")
            self.assertNotIn("x-goog-api-key", request.headers)
            body = json.loads(request.content)
            self.assertEqual(body["model"], photo.GROQ_MODEL)
            self.assertNotIn("response_format", body)
            schema = json.loads(body["messages"][0]["content"].split("(do not output the schema itself):\n", 1)[1])
            self.assertEqual(schema["properties"]["observations"]["maxItems"], 3)
            self.assertEqual(schema["properties"]["limitation_en"]["type"], "string")
            self.assertEqual(schema["properties"]["next_step_ar"]["type"], "string")
            self.assertEqual(schema, photo._GroqReport.model_json_schema())
            self.assertNotIn("bilingual object", body["messages"][0]["content"])
            self.assertEqual(photo._PhotoReport.model_json_schema()["properties"]["observations"]["maxItems"], 6)
            self.assertLessEqual(body["max_completion_tokens"], 1000)
            # The schema sent in the prompt matches the closed local contract;
            # a text response still has to pass every local validation rule.
            def check_objects(node):
                if isinstance(node, dict):
                    if node.get("type") == "object":
                        self.assertIs(node["additionalProperties"], False)
                        self.assertEqual(set(node["required"]), set(node["properties"]))
                    for child in node.values():
                        check_objects(child)
                elif isinstance(node, list):
                    for child in node:
                        check_objects(child)
            check_objects(schema)
            self.assertEqual(body["reasoning_effort"], "none")
            self.assertNotIn("store", body)
            self.assertNotIn("test-key-not-real", request.content.decode())
            self.assertNotIn("prediction", body)
            for private in ["userEmail", "Black Scorch", "56.3", "Private filename"]:
                self.assertNotIn(private, request.content.decode())
            data_url = body["messages"][1]["content"][1]["image_url"]["url"]
            self.assertTrue(data_url.startswith("data:image/jpeg;base64,"))
            with Image.open(io.BytesIO(base64.b64decode(data_url.split(",", 1)[1]))) as image:
                self.assertEqual(image.size, (640, 1280))
                self.assertEqual(dict(image.getexif()), {})
            return httpx.Response(200, json=completion())
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(handler):
            result = await photo.analyze_photo(image_bytes((2400, 1200), metadata=True))
        self.assertEqual(len(requests), 1)
        self.assertEqual(result["status"], "ready")
        self.assertEqual(result["provider"], "groq")
        self.assertEqual(result["observations"], report()["observations"])
        self.assertIn(photo.UNCERTAINTY, result["limitations"])

    async def test_groq_rejects_incomplete_refusal_tools_and_invalid_report(self):
        bad_schema = groq_report(); bad_schema.pop("summary_ar")
        invalids = [completion(finish="length"), completion(finish="tool_calls"), {"choices": []}, completion(bad_schema), {"error": {"message": "private"}}]
        for changes in [{"role": "user"}, {"refusal": "private"}, {"tool_calls": [{}]}, {"content": "not json"}, {"content": None}]:
            value = completion(); value["choices"][0]["message"].update(changes); invalids.append(value)
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}):
            for value in invalids:
                with self.subTest(value=value), self.client_patch(lambda request: httpx.Response(200, json=value)):
                    self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})

    async def test_groq_accepts_only_whole_response_json_fences(self):
        for language, newline in [("json", "\n"), ("", "\r\n")]:
            body = completion()
            text = body["choices"][0]["message"]["content"]
            body["choices"][0]["message"]["content"] = f" ```{language}{newline}{text}{newline}``` \n"
            with self.subTest(language=language), patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(lambda request: httpx.Response(200, json=body)):
                result = await photo.analyze_photo(image_bytes())
            self.assertEqual(result["status"], "ready")
            self.assertEqual(result["summary"], report()["summary"])

    async def test_groq_does_not_extract_or_repair_incomplete_fenced_reports(self):
        valid = json.dumps(groq_report())
        missing_language = groq_report(); missing_language.pop("summary_ar")
        variants = [
            "Here is the result:\n```json\n" + valid + "\n```",
            "```json\n" + valid + "\n```\nMore advice follows.",
            "```json\n" + valid,
            "```json\n" + valid[:-1] + "\n```",
            "```json\n" + valid + "\n```\n```json\n" + valid + "\n```",
            "```python\n" + valid + "\n```",
            "```json\n" + json.dumps(missing_language) + "\n```",
        ]
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}):
            for text in variants:
                body = completion()
                body["choices"][0]["message"]["content"] = text
                with self.subTest(text=text[:40]), self.client_patch(lambda request: httpx.Response(200, json=body)):
                    self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})
            for finish in ["length", "content_filter", "tool_calls"]:
                body = completion(finish=finish)
                body["choices"][0]["message"]["content"] = "```json\n" + valid + "\n```"
                with self.subTest(finish=finish), self.client_patch(lambda request: httpx.Response(200, json=body)):
                    self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})

    async def test_groq_access_or_quota_failure_never_retries_or_switches_provider(self):
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}):
            for status, reason in [(401, "auth_error"), (429, "rate_limit"), (503, "service_error")]:
                photo._rate_limit_deadlines.clear()
                calls = []
                def handler(request):
                    calls.append(str(request.url))
                    return httpx.Response(status, text="private failure")
                with self.subTest(status=status), self.client_patch(handler):
                    result = await photo.analyze_photo(image_bytes())
                self.assertEqual(result["status"], "unavailable")
                self.assertEqual(result["reason"], reason)
                self.assertEqual(calls, [photo.GROQ_API_URL])

    async def test_groq_json_generation_failure_is_rejected_without_exposing_or_salvaging_it(self):
        secret = "FAKE_PRIVATE_PROVIDER_CONTENT"
        calls = []
        def handler(request):
            calls.append(request)
            return httpx.Response(400, json={"error": {
                "code": "json_validate_failed", "message": secret,
                "failed_generation": json.dumps(report()),
            }})
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(handler), self.assertLogs(photo.logger, level="WARNING") as logs:
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "invalid_response"})
        self.assertEqual(len(calls), 1)
        self.assertIn("error_code=json_validate_failed", "\n".join(logs.output))
        self.assertNotIn(secret, str(logs.output) + str(result))
        self.assertNotIn(report()["summary"]["en"], str(logs.output) + str(result))

    async def test_unknown_provider_error_codes_are_redacted(self):
        secret = "FAKE_SECRET_ERROR_CODE"
        for code in [secret, [secret], {secret: secret}, None]:
            with self.subTest(code=code), self.client_patch(lambda request: httpx.Response(400, json={"error": {"code": code, "message": secret}})), self.assertLogs(photo.logger, level="WARNING") as logs:
                result = await photo.analyze_photo(image_bytes())
            self.assertEqual(result, {"status": "unavailable", "reason": "service_error"})
            self.assertIn("error_code=unknown", "\n".join(logs.output))
            self.assertNotIn(secret, str(logs.output) + str(result))

    async def test_groq_rejects_observation_structure_in_bilingual_lists(self):
        # Real failure: JSON object mode wrapped these _Text fields in a
        # description object even though only observations use that structure.
        value = report()
        for field in ["limitations", "nextSteps"]:
            value[field] = [{"description": text} for text in value[field]]
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(lambda request: httpx.Response(200, json=completion(value))):
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "invalid_response"})

    async def test_sends_real_resized_image_without_metadata_classifier_or_account(self):
        captured = []

        def handler(request):
            self.assertEqual(str(request.url), photo.API_URL)
            self.assertEqual(request.headers["x-goog-api-key"], "test-key-not-real")
            body = json.loads(request.content)
            captured.append(body)
            self.assertFalse(body["store"])
            self.assertEqual(body["model"], photo.DEFAULT_MODEL)
            self.assertEqual(body["response_format"]["mime_type"], "application/json")
            self.assertNotIn("userEmail", body)
            self.assertNotIn("prediction", body)
            self.assertNotIn("Black Scorch", request.content.decode())
            self.assertNotIn("56.3", request.content.decode())
            encoded = body["input"][0]
            self.assertEqual(encoded["mime_type"], "image/jpeg")
            with Image.open(io.BytesIO(base64.b64decode(encoded["data"]))) as image:
                self.assertLessEqual(max(image.size), 1280)
                self.assertEqual(image.size, (640, 1280))
                self.assertEqual(dict(image.getexif()), {})
                self.assertNotIn("icc_profile", image.info)
            return httpx.Response(200, json=interaction())

        with self.client_patch(handler):
            result = await photo.analyze_photo(image_bytes((2400, 1200), metadata=True))
        self.assertEqual(len(captured), 1)
        self.assertEqual(result["status"], "ready")
        self.assertEqual(result["schemaVersion"], 1)
        self.assertEqual(result["observations"], report()["observations"])
        self.assertIn(photo.UNCERTAINTY, result["limitations"])

    async def test_two_photo_responses_preserve_distinct_observations(self):
        first = report()
        second = report()
        second["summary"] = bilingual("The leaf appears green.", "تبدو الورقة خضراء.")
        second["observations"][0]["description"] = bilingual("No obvious patches are visible.", "لا تظهر مناطق متغيرة واضحة.")
        responses = iter([first, second])
        images = []

        def handler(request):
            images.append(json.loads(request.content)["input"][0]["data"])
            return httpx.Response(200, json=interaction(next(responses)))

        with self.client_patch(handler):
            result1 = await photo.analyze_photo(image_bytes(color=(100, 40, 10)))
            result2 = await photo.analyze_photo(image_bytes(color=(10, 140, 30)))
        self.assertNotEqual(images[0], images[1])
        self.assertNotEqual(result1["observations"], result2["observations"])

    async def test_status_errors_do_not_retry_or_expose_provider_body(self):
        for status, reason in [(429, "rate_limit"), (401, "auth_error"), (403, "auth_error"), (500, "service_error"), (302, "service_error")]:
            photo._rate_limit_deadlines.clear()
            with self.subTest(status=status):
                calls = []

                def handler(request):
                    calls.append(request)
                    return httpx.Response(status, text="secret/provider detail")

                with self.client_patch(handler):
                    result = await photo.analyze_photo(image_bytes())
                self.assertEqual(result["status"], "unavailable")
                self.assertEqual(result["reason"], reason)
                self.assertEqual(len(calls), 1)

    async def test_schema_diagnostics_redact_unknown_field_names_and_values(self):
        secret = "FAKE_SECRET_SHOULD_NOT_BE_LOGGED"
        value = groq_report()
        value[secret] = secret
        value["quality"] = secret
        value["summary_ar"] = 123
        body = completion(value)
        body["usage"] = {"completion_tokens": 1101}
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(lambda request: httpx.Response(200, json=body)), self.assertLogs(photo.logger, level="WARNING") as logs:
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "invalid_response"})
        text = "\n".join(logs.output)
        self.assertNotIn(secret, text)
        self.assertIn("summary_ar:string_type", text)
        self.assertIn("quality:literal_error", text)
        self.assertIn("unknown:extra_forbidden", text)
        self.assertIn("completion_tokens=1101", text)

    async def test_truncation_diagnostics_keep_only_safe_metadata(self):
        body = completion(finish="length")
        body["usage"] = {"completion_tokens": 3072}
        body["choices"][0]["message"]["content"] = "FAKE_SECRET_RESPONSE_TEXT"
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(lambda request: httpx.Response(200, json=body)), self.assertLogs(photo.logger, level="WARNING") as logs:
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result["reason"], "invalid_response")
        text = "\n".join(logs.output)
        self.assertIn("finish_reason=length completion_tokens=3072", text)
        self.assertNotIn("FAKE_SECRET_RESPONSE_TEXT", text)

    async def test_json_syntax_diagnostics_distinguish_failures_without_logging_content(self):
        secret = "FAKE_SECRET_PRIVATE_PHOTO_DESCRIPTION"
        cases = [
            ('{"' + secret + '" "value"}', "bare_object", "missing_colon"),
            ('```json\n{"summary_en": "' + secret + '\n```', "whole_json_fence", "unterminated_string"),
            ('```json\n{"summary_en": "' + secret + '"}', "unmatched_fence", "missing_value"),
            ('{"summary_en": "' + secret + '"} extra', "bare_object", "trailing_content"),
        ]
        for content, shape, syntax in cases:
            body = completion()
            body["choices"][0]["message"]["content"] = content
            calls = []

            def respond(request):
                calls.append(request)
                return httpx.Response(200, json=body)

            with self.subTest(shape=shape, syntax=syntax), patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(respond), self.assertLogs(photo.logger, level="WARNING") as logs:
                result = await photo.analyze_photo(image_bytes())
            self.assertEqual(result, {"status": "unavailable", "reason": "invalid_response"})
            self.assertEqual(len(calls), 1)
            text = "\n".join(logs.output)
            self.assertIn("output_shape=" + shape, text)
            self.assertIn("json_syntax=" + syntax, text)
            self.assertRegex(text, r"offset=\d+ line=\d+ column=\d+")
            self.assertNotIn(secret, text)
            self.assertNotIn("fake-groq-key", text)

    async def test_deep_json_diagnostics_do_not_mask_invalid_response(self):
        body = completion()
        body["choices"][0]["message"]["content"] = '[' * 5000 + '"FAKE_PRIVATE_TEXT"' + ']' * 5000
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(lambda request: httpx.Response(200, json=body)), self.assertLogs(photo.logger, level="WARNING") as logs:
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "invalid_response"})
        text = "\n".join(logs.output)
        self.assertIn("output_shape=unavailable", text)
        self.assertNotIn("FAKE_PRIVATE_TEXT", text)

    def test_json_diagnostics_are_bounded_and_ignore_unexpected_envelopes(self):
        for raw in [b'invalid', b'[]', b'{"choices":[]}', b'{"choices":[{"message":{"content":42}}]}']:
            with self.subTest(raw=raw):
                self.assertEqual(photo._safe_json_diagnostics(raw, "groq"), "output_shape=unavailable")
        body = completion()
        body["choices"][0]["message"]["content"] = '{"x":"' + 'x' * (photo.MAX_RESPONSE_BYTES + 10) + '"}'
        text = photo._safe_json_diagnostics(json.dumps(body).encode(), "groq")
        self.assertEqual(text, f"output_shape=bare_object chars={photo.MAX_RESPONSE_BYTES} json_syntax=valid_object")
        self.assertEqual(photo._safe_json_diagnostics(b'invalid', "gemini"), "")

    async def test_untrusted_completion_metadata_is_not_logged(self):
        secret = "FAKE_SECRET_COMPLETION_METADATA"
        for tokens in [secret, True, -1, 1_000_001]:
            body = completion(finish=secret)
            body["usage"] = {"completion_tokens": tokens}
            with self.subTest(tokens=tokens), patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "groq", "PALMSENSE_GROQ_API_KEY": "fake-groq-key"}), self.client_patch(lambda request: httpx.Response(200, json=body)), self.assertLogs(photo.logger, level="WARNING") as logs:
                result = await photo.analyze_photo(image_bytes())
            self.assertEqual(result["reason"], "invalid_response")
            text = "\n".join(logs.output)
            self.assertIn("finish_reason=unknown completion_tokens=unknown", text)
            self.assertNotIn(secret, text)

    async def test_timeout_covers_response_body_and_closes_it(self):
        stream = SlowBody()
        with self.client_patch(lambda request: httpx.Response(200, stream=stream)), patch.object(photo, "TOTAL_TIMEOUT_SECONDS", 0.05):
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "timeout"})
        self.assertTrue(stream.closed)

    async def test_connection_timeout_returns_safe_reason(self):
        def handler(request):
            raise httpx.ConnectTimeout("secret-provider-detail", request=request)

        with self.client_patch(handler):
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "timeout"})

    async def test_transport_error_returns_safe_reason(self):
        def handler(request):
            raise httpx.ConnectError("secret-provider-detail", request=request)

        with self.client_patch(handler):
            result = await photo.analyze_photo(image_bytes())
        self.assertEqual(result, {"status": "unavailable", "reason": "service_error"})

    async def test_malformed_refusal_and_incomplete_results_are_rejected(self):
        invalids = [
            b"not json", json.dumps(interaction(status="incomplete")).encode(),
            json.dumps({"status": "completed", "steps": [{"type": "model_output", "content": [{"type": "refusal", "refusal": "No"}]}]}).encode(),
            json.dumps({"status": "completed", "steps": [{"type": "model_output", "content": [{"type": "text", "text": "I cannot help."}]}]}).encode(),
            json.dumps({**interaction(), "continuation_token": "unfinished"}).encode(),
        ]
        for content in invalids:
            with self.subTest(content=content[:60]), self.client_patch(lambda request: httpx.Response(200, content=content)):
                self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})

    async def test_response_size_is_bounded(self):
        with self.client_patch(lambda request: httpx.Response(200, content=b"x" * 2048)), patch.object(photo, "MAX_RESPONSE_BYTES", 1024):
            self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})

    async def test_invalid_image_does_not_send_network_request(self):
        with patch.object(photo.httpx, "AsyncClient") as client:
            self.assertEqual(await photo.analyze_photo(b"not an image"), {"status": "unavailable", "reason": "invalid_response"})
            client.assert_not_called()

    async def test_nonleaf_and_unusable_image_require_abstention(self):
        for assessment in [{"leafVisible": "no", "quality": "adequate", "datePalm": "no"},
                           {"leafVisible": "yes", "quality": "unusable", "datePalm": "uncertain"},
                           {"leafVisible": "uncertain", "quality": "limited", "datePalm": "uncertain"}]:
            value = report()
            value["imageAssessment"] = assessment
            value["observations"] = []
            value["summary"] = dict(photo.ABSTENTION)
            value["interpretation"] = dict(photo.ABSTENTION)
            with self.subTest(assessment=assessment), self.client_patch(lambda request: httpx.Response(200, json=interaction(value))):
                result = await photo.analyze_photo(image_bytes())
            self.assertEqual(result["status"], "ready")
            self.assertEqual(result["observations"], [])

    def test_the_date_palm_answer_is_required_and_kept(self):
        # The app warns only on "no", which the instruction keeps for clear cases.
        self.assertIn("When in doubt, choose uncertain", photo.GROQ_SYSTEM_INSTRUCTION)
        for answer in ["yes", "no", "uncertain"]:
            value = groq_report()
            value["datePalm"] = answer
            self.assertEqual(photo._validate_groq_report(json.dumps(value))["imageAssessment"]["datePalm"], answer)
        missing = groq_report()
        missing.pop("datePalm")
        unknown = groq_report()
        unknown["datePalm"] = "maybe"
        for value in [missing, unknown]:
            with self.assertRaises(photo.ValidationError):
                photo._validate_groq_report(json.dumps(value))

    async def test_semantically_inconsistent_nonleaf_is_rejected(self):
        for keep_observations in [True, False]:
            value = report()
            value["imageAssessment"]["leafVisible"] = "no"
            if not keep_observations:
                value["observations"] = []
            with self.client_patch(lambda request: httpx.Response(200, json=interaction(value))):
                self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})

    async def test_strict_schema_rejects_missing_language_extra_fields_and_bounds(self):
        variants = []
        value = report(); value["summary"].pop("ar"); variants.append(value)
        value = report(); value["confidence"] = 99; variants.append(value)
        value = report(); value["observations"] *= 7; variants.append(value)
        value = report(); value["summary"]["en"] = "a" * 601; variants.append(value)
        value = report(); value["summary"]["ar"] = " "; variants.append(value)
        value = report(); value["limitations"] *= 4; variants.append(value)
        for value in variants:
            with self.subTest(value=str(value)[:80]), self.client_patch(lambda request: httpx.Response(200, json=interaction(value))):
                self.assertEqual(await photo.analyze_photo(image_bytes()), {"status": "unavailable", "reason": "invalid_response"})


if __name__ == "__main__":
    unittest.main()


class PredictionCheckTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        photo._rate_limit_deadlines.clear()
        self.addCleanup(photo._rate_limit_deadlines.clear)
        self.env = patch.dict(photo.os.environ, {
            "PALMSENSE_GROQ_API_KEY": "fake-groq-key",
            "PALMSENSE_PHOTO_AI_PROVIDER": "groq",
        }, clear=True)
        self.env.start()
        self.addCleanup(self.env.stop)
        self.runtime = tempfile.TemporaryDirectory(prefix="photo-provider-test-")
        self.addCleanup(self.runtime.cleanup)
        for name, filename in [("KEY_FILE", "gemini.txt"), ("GROQ_KEY_FILE", "groq.txt"), ("PROVIDER_FILE", "provider.txt")]:
            fixture = patch.object(photo, name, Path(self.runtime.name) / filename)
            fixture.start()
            self.addCleanup(fixture.stop)
        self.real_client = httpx.AsyncClient
        self.analysis = {"status": "ready", **report()}

    def client_patch(self, handler):
        transport = httpx.MockTransport(handler)
        return patch.object(photo.httpx, "AsyncClient", side_effect=lambda **kwargs: self.real_client(transport=transport, **kwargs))

    def check_reply(self, **overrides):
        value = {"verdict": "partly_consistent",
                 "reason_en": "Brown spots are described, but no blackened scorch.",
                 "reason_ar": "توجد بقع بنية، لكن لا يوجد احتراق أسود."}
        value.update(overrides)
        return completion({key: item for key, item in value.items() if item is not None})

    async def test_groq_gets_only_the_blind_description_and_predicted_class(self):
        requests = []

        def handler(request):
            requests.append(request)
            self.assertEqual(str(request.url), photo.GROQ_API_URL)
            body = json.loads(request.content)
            self.assertNotIn("image_url", request.content.decode())
            self.assertLessEqual(body["max_completion_tokens"], 300)
            system, user = body["messages"]
            schema = json.loads(system["content"].split("(do not output the schema itself):\n", 1)[1])
            self.assertEqual(schema, photo._MatchCheck.model_json_schema())
            sent = json.loads(user["content"])
            self.assertEqual(sent["predictedClass"], "Black Scorch")
            self.assertEqual(sent["typicalVisibleSigns"], photo.PREDICTION_SIGNS["Black Scorch"])
            self.assertEqual(sent["photoObservations"], [{"sign": "Brown spots are visible.", "where": "On the left."}])
            self.assertNotIn("confidence", user["content"])
            return httpx.Response(200, json=self.check_reply())

        with self.client_patch(handler):
            result = await photo.check_prediction(self.analysis, "Black Scorch")
        self.assertEqual(len(requests), 1)
        self.assertEqual(result["status"], "ready")
        self.assertEqual(result["provider"], "groq")
        self.assertEqual(result["predictedClass"], "Black Scorch")
        self.assertEqual(result["verdict"], "partly_consistent")
        self.assertEqual(result["reason"]["ar"], "توجد بقع بنية، لكن لا يوجد احتراق أسود.")

    async def test_unknown_verdicts_missing_text_and_extra_fields_are_rejected(self):
        for reply in (self.check_reply(verdict="confirmed"),
                      self.check_reply(reason_ar=None),
                      completion({"verdict": "consistent", "reason_en": "x", "reason_ar": "س", "treatment": "spray"})):
            with self.client_patch(lambda request, reply=reply: httpx.Response(200, json=reply)):
                result = await photo.check_prediction(self.analysis, "Leaf Spots")
            self.assertEqual(result, {"status": "unavailable", "reason": "invalid_response"})

    async def test_no_request_without_observations_label_or_key(self):
        with patch.object(photo.httpx, "AsyncClient") as client:
            empty = {**self.analysis, "observations": []}
            self.assertEqual((await photo.check_prediction(empty, "Healthy"))["reason"], "no_observations")
            self.assertEqual((await photo.check_prediction(self.analysis, "Bayoud"))["reason"], "unknown_prediction")
            with patch.dict(photo.os.environ, {"PALMSENSE_GROQ_API_KEY": ""}):
                self.assertEqual((await photo.check_prediction(self.analysis, "Healthy"))["reason"], "not_configured")
            client.assert_not_called()

    async def test_rate_limit_is_shared_and_blocks_the_next_request(self):
        calls = []

        def handler(request):
            calls.append(request)
            return httpx.Response(429, headers={"retry-after": "20"}, json={"error": {"message": "slow down"}})

        with self.client_patch(handler):
            first = await photo.check_prediction(self.analysis, "Healthy")
            second = await photo.check_prediction(self.analysis, "Healthy")
        self.assertEqual(first["reason"], "rate_limit")
        self.assertEqual(second["reason"], "rate_limit")
        self.assertEqual(len(calls), 1)

    async def test_gemini_uses_the_same_text_only_contract(self):
        with patch.dict(photo.os.environ, {"PALMSENSE_PHOTO_AI_PROVIDER": "gemini",
                                           "PALMSENSE_GEMINI_API_KEY": "fake-gemini-key"}):
            def handler(request):
                body = json.loads(request.content)
                self.assertEqual(body["input"][0]["type"], "text")
                self.assertEqual(len(body["input"]), 1)
                self.assertEqual(body["response_format"]["schema"], photo._MatchCheck.model_json_schema())
                return httpx.Response(200, json=interaction({
                    "verdict": "not_consistent", "reason_en": "Only green leaflets are described.",
                    "reason_ar": "وُصفت وريقات خضراء فقط."}))

            with self.client_patch(handler):
                result = await photo.check_prediction(self.analysis, "Fusarium Wilt")
        self.assertEqual(result["provider"], "gemini")
        self.assertEqual(result["verdict"], "not_consistent")
