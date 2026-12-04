# Photo-specific analysis

PalmSense keeps the model classification (since 2026-11-02 the average of the
paper's three models) and adds a separate
vision request that describes the actual uploaded image, using explicitly selected
Groq or Gemini. The classifier label and confidence are not sent. The result contains English and
Arabic observations, approximate textual locations, interpretation, limitations,
and next steps. It is an AI interpretation, not a confirmed plant diagnosis.

The classification appears first. The optional explanation has its own deadline
and retry control, so an unavailable service does not turn a completed scan into
a failure. No generic disease description is substituted for missing observations.
Successful explanations are saved with the scan and reused without another call.

## Recurring failures and diagnostics - 2026-10-22

The user reported two failed attempts on a new photograph followed by a successful
third attempt. The current server log contains a Groq response rejected as invalid
JSON (`finish_reason=stop`, 464 completion tokens), followed by HTTP 429
`rate_limit_exceeded`. The log has no exact photo/tap correlation, so it does not
prove which response belongs to each of the user's attempts. A completed generation
is not necessarily valid JSON. This is separate from a Codex usage-limit interruption.

One isolated live probe applied Groq's strict JSON Schema mode to the current flat
wire schema, using the existing spotted-leaf reference and free account. It returned
HTTP 400 `json_validate_failed` in approximately 2.3 seconds. Production remains in
text mode with strict local validation; the probe did not establish a reliability fix.
Previously saved complete fenced responses were already accepted by the parser.
There is no evidence to justify accepting prose, incomplete reports or multiple
JSON blocks as an explanation.

This update adds an explicit English/Arabic message for `invalid_response`, distinct
from the quota message. Classification stays visible and retries still require a
tap. Rejected responses now log fixed JSON shape/syntax labels and bounded character
counts and error positions, in addition to existing completion/schema metadata.
The diagnostic does not log generated content, unknown field names, credentials or
provider exception text. Deeply nested content cannot make the new diagnostic mask
the original validation failure. Parser acceptance, model weights, prompt, quota
handling and request count are unchanged.

Verification: all 61 backend tests and all 40 Flutter tests passed. Targeted Dart
analysis found no issues. New regressions cover safe syntax diagnostics, deeply
nested invalid JSON, both-language error messages, preserved classification and
explicit-only retry. These tests use mocked provider responses; they do not prove
live service reliability. The intermittent malformed-generation issue remains open.

The user's successful screenshot also contains a claim that the image is a stitched
composite. This is not established by the displayed thumbnail; the original image
is needed to assess that claim. No photo-specific answer or diagnosis was inserted.

Activation is pending a backend restart and Flutter hot restart/relaunch. An already
saved explanation remains cached; use a new scan to exercise the current request
path. After activation, a new failure will provide the more specific diagnostic
needed to decide the next fix, without repeatedly spending quota on speculative
provider configurations.

## Interpretation update — 2026-10-21

After the reliability update, the user successfully obtained explanations for two
photos on the phone. Screenshots showed photo-dependent observations, but the
interpretation mostly repeated “leaf tissue damage” and the diagnosis disclaimer.
The second original photo has pale/tan spot centres, dark brown borders, irregular
larger connected patches and surrounding green tissue. “Fibrous” texture and the
claim of several leaves were not clearly supported by that image.

The Groq prompt now allows up to 30 words per language for interpretation (previously
15), asking for one or two sentences that connect listed observations to their
pattern or possible significance. It explicitly avoids forcing a disease or cause,
inferring progression from one frame, or counting leaf segments as separate leaves.
Image-specific limitations stay separate from the standard uncertainty notice;
the next step should address evidence missing from the particular photo. The
wire schema, 900-token cap, image-only request, abstention checks, retry cooldown,
Flutter interface and classifier are unchanged.

Validation: all 40 provider/strict-report/cooldown tests passed. The test runner
initialized its writable temporary folder before credential-isolation fixtures
cleared environment variables; no real credentials were used by these tests.
One live check with the first spotted-leaf reference succeeded in 3.47 seconds.
It related spotted areas and dead-looking tissue to tentative injury/infection,
while saying the visual evidence did not identify a certain cause. English and
Arabic retained that uncertainty. This is qualitative evidence from one request,
not an accuracy measurement or proof that the model always follows the prompt.
The second photo was visually reviewed from the attachment, but its temporary
file path was unavailable for a direct live check; phone verification is pending.

Agricultural reference for the limits of visual interpretation: UF/IFAS,
[Leaf Spots and Leaf Blights of Palm](https://ask.ifas.ufl.edu/publication/PP142).
Similar-looking leaf spots can have different causes; identifying the pathogen
requires more than the overall spot appearance. This source was used for review,
not to inject a diagnosis or predetermined symptoms into the production prompt.

To load this prompt update, restart only the backend using the normal PowerShell
command below. No Flutter restart is needed for this change. Create a **new scan**
of the second photo; a successful historical explanation is cached and deliberately
not overwritten by a later prompt update.

## Reliability update — 2026-10-21

The current session reproduced two separate failures in the server log: Groq
returned invalid nested field types or omitted required fields; subsequent requests
received HTTP 429 `rate_limit_exceeded`. These logs do not identify the exact tap
or photo responsible for each response. The integration has no automatic retry loop.

- Groq now receives a strict flat bilingual wire schema. Locations, descriptions,
  summary, interpretation, one limitation and one next step have required string
  fields. Validated text is mapped to the unchanged public `schemaVersion: 1`
  report; old saved reports and Gemini's request contract remain supported.
  Missing or malformed content is rejected, never filled or repaired. The same
  visible-evidence and non-leaf abstention checks still apply.
- A provider HTTP 429 starts a process-local wait shared across scans for the
  same provider, model and credential digest. Numeric or HTTP-date `Retry-After`
  headers are honored. Without a usable header, a 60-second suggested pause is
  marked `retryAfterIsEstimate: true`; it does not promise quota availability.
  Public `retryAfterSeconds` is bounded to one day, but a longer valid provider
  deadline stays enforced internally. No requests are automatically sent on expiry.
- The result screen counts down and disables Retry during this wait, while the
  classification stays visible. Leaving the screen cancels its timer. Ready cached
  reports still bypass the provider. Already in-flight requests are not canceled by
  another request's 429; this cooldown applies to subsequent sends. It is not a
  distributed or persistent quota tracker and cannot increase a provider's quota.

Verification: 57 backend tests passed as a suite, followed by the new endpoint
metadata test (58 total). All 38 Flutter tests passed; targeted Dart analysis of
the changed production files and photo-analysis tests found no issues. The stale
Flutter template counter test now verifies the real app's fresh-install sign-in
screen. Mocked tests cover strict field validation, abstention, bounded waits,
cross-photo cooldown, header parsing, deadline expiry, unchanged classification,
and English/Arabic retry controls without automatic requests.

Two limited live Groq checks used the existing free account: the previously
supplied spotted-leaf reference returned a valid report on the first request in
2.66 seconds (three image-specific observations); a plain-green synthetic image
returned no visible leaf, zero observations and exact abstention in 1.56 seconds.
These checks demonstrate working examples, not guaranteed reliability or disease
accuracy. No model weights, classifier label mappings or billing settings changed.

The user activated this reliability update on the phone and supplied successful
results from two scans. Windows denies port-process inspection from the agent
session, so backend restarts use this command in a normal PowerShell window.
Leave Flutter running in its existing terminal:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\TiTo\Documents\PalmSense\scripts\start-local-ai.ps1" -SkipDevice -RestartAI
```

## One-time local setup

1. Open https://console.groq.com/keys, sign in and create a key named PalmSense.
   Keep the key dialog open while starting the setup command below.
2. Stay on the **Free plan**. Do not enable billing or attach a payment method
   for this trial. Free quota and eligibility are determined by the provider
   and can change; unlimited usage is not promised.
3. In a **second PowerShell window**, run the following. Leave Flutter running in
   its original window.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\TiTo\Documents\PalmSense\scripts\configure-photo-ai.ps1" -Provider groq -FromClipboard
```

4. Wait for the command to ask you to copy the key. Return to Groq, copy only
   the full API key, then return to PowerShell and press Enter **without pasting**.
   Do not paste the key into chat. The script reads it privately from the clipboard
   and rejects whitespace/control characters. It saves `.runtime/groq-api-key.txt`
   and `.runtime/photo-ai-provider.txt`, both excluded by `.gitignore`, and restarts
   only a verified server belonging to this project. Without `-FromClipboard`,
   a hidden prompt is available; use right-click to paste into Windows PowerShell.
   The key stays on the backend; it is not embedded in the Android application.
5. Return to the original Flutter window and press uppercase **R** for hot restart
   after this first update (the result screen now owns asynchronous loading state).
   Start a **new scan** and choose the original leaf image from Gallery.

If the server cannot be verified, the restart stops with a message instead of
killing an unrelated process. If needed, rerun the usual launcher with `-RunApp`
after the server has restarted. Keep the USB connection in place.

For Gemini, use `-Provider gemini` and obtain a free-tier project key from
https://aistudio.google.com/api-keys. It remains supported, but the current Google
project returned HTTP 403 (project access denied) during a live diagnostic. Repeated
retries or changing Google models do not resolve that project restriction.

Operators can set `PALMSENSE_PHOTO_AI_PROVIDER` to `groq` or `gemini` to override
the provider file. An unknown selection fails closed. Keys can be provided with
`PALMSENSE_GROQ_API_KEY` or `PALMSENSE_GEMINI_API_KEY`; generic keys are never
discovered. Groq uses `qwen/qwen3.8-27b` (Preview), while Gemini defaults to
`gemini-3.8-flash` with an optional `PALMSENSE_GEMINI_MODEL` override. Existing
installations without a provider selection keep Gemini. Only the selected provider
receives the request and its own key. There is no automatic provider fallback,
model switch, retry loop or billing upgrade.

## Data and limits

- The selected service receives a resized copy of the submitted leaf photo and the analysis
  prompt. EXIF metadata, account email, farm details and classifier scores are
  not included in the vision request.
- Google's free-tier terms permit content to be used to improve its products.
  Use non-sensitive agricultural test images for this trial.
- Groq normally does not retain inference content, but may keep reliability/abuse
  logs for up to 30 days. Zero Data Retention can be enabled in its Data Controls.
  Sending `store: false` is not supported by Groq chat completions; the integration
  makes no zero-retention guarantee. Groq training use requires explicit permission
  under its services agreement.
- Groq's free token limit can be reached after only a few image requests in a
  minute. A quota message is a reason to wait, not to retry rapidly.
- The current project returned a limit of 1,000 output tokens per minute. New
  Groq reports request at most three observations, one image-specific limitation
  and one next step, with a 900-token output cap. The app adds its standard
  uncertainty notice. This reduces oversized requests; available quota still
  depends on recent usage and the account's limits.
- The scan keeps a SHA-256 of the original upload. The explanation endpoint
  accepts only that same file for the scan, avoiding explanations attached to a
  different photo. Older scans without a hash require a new scan.
- Non-leaf or unusable images are marked unsuitable for interpreting the disease
  classification. Uncertain or limited images must describe their limitations.
- Textual locations are approximate observations, not measured lesion boundaries.
  No disease severity percentage, confirmed pathogen identification or chemical
  treatment prescription is generated by this feature.
- Missing key, timeout, quota limit and invalid AI output remain explicit
  unavailable states. Retry is manual; there is no paid fallback.

## Verification before demonstration

Backend automated tests use mocked provider responses and temporary scan files.
They do not consume quota, upload a user image or establish agricultural accuracy.
Flutter tests exercise the photo-analysis states separately from classification.

Verified on 2026-10-18: 47 backend tests passed after the response-format fix.
The 33 Flutter tests and targeted Dart analysis passed earlier; this fix changes
only the backend and its tests. A setup-script smoke test used only fake keys
in an isolated fixture and checked clipboard input, key validation, provider
selection and preservation of existing keys on invalid input. Provider tests
cover key isolation, clean image uploads, Groq response validation and safe access
errors. They mock external services and do not establish live Groq access or
explanation quality.

A live Gemini diagnostic accepted the corrected key for model listing, but image
analysis was denied at project level. It used a synthetic image, not a user's photo.
After saving the Groq key, a live diagnostic with a synthetic plain-green image
returned a valid bilingual report identifying that no leaf was visible. The first
attempt returned HTTP 400; a second diagnostic request succeeded without changing
the request format. This confirms access, not reliability or leaf-analysis accuracy.
No user's photograph was sent by that initial diagnostic.

The user subsequently supplied the spotted-leaf image again. Its SHA-256 matched
the phone's upload exactly. Both a direct Groq request (completed, 1,101 output
tokens) and the running server's photo-analysis endpoint returned a valid bilingual
report. The latter was saved with the existing scan. Observations covered dark
spots, a pale-centred brown lesion near the right-centre, and dry brown tissue.
The cause of the earlier unavailable responses was not captured and remains
unconfirmed; these successful checks do not establish reliability or diagnosis.

Fresh requests subsequently reproduced both wrong field nesting in otherwise
valid JSON and HTTP 400 `json_validate_failed`. Groq's strict JSON Schema mode
also produced malformed responses in live tests, including with an inline schema.
The final integration therefore requests compact JSON as text, supplying the full
schema in the prompt, and validates the entire result locally. It accepts bare
JSON or one complete enclosing JSON code fence. It never extracts JSON from prose,
repairs truncated output, or salvages a provider's `failed_generation` field.

The final request format returned valid leaf reports in fresh requests, including
a live endpoint check with isolated test storage. That check verified persistence
and a second cached read with only one provider call. A separate live request with
the Flutter logo correctly returned no visible leaf, no symptom observations, and
the required abstention. These checks establish working examples, not guaranteed
provider reliability or agricultural accuracy. The user's second leaf photograph
was not available locally for this round of testing.

The running backend was then restarted after verifying its executable, exact
uvicorn arguments, project-venv parent and creation times. A fresh request through
the running HTTP service completed in 2.41 seconds and saved an explanation for
the previously failed original-photo scan. No Flutter rebuild was required for
this backend-only change.

Failures log their application-owned reason, bounded completion metadata, and
allowlisted provider/validation error codes. Raw model text, credentials and
provider exception messages are excluded. HTTP 429 remains a usage-limit response;
there are no automatic retries, provider switches, or paid fallbacks.

After changing backend code, restart the service before testing a new scan. An
already saved explanation can display correctly even while an older server is
still running. If needed, use a separate normal PowerShell window:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\TiTo\Documents\PalmSense\scripts\start-local-ai.ps1" -SkipDevice -RestartAI
```

The Windows restart helper now recognizes a base-Python listener through its
verified project-venv parent, exact executable paths and process creation times.
Twelve isolated process-identity checks passed without stopping real processes.
If Windows denies process inspection, run the launcher from normal PowerShell;
the script never treats a PID file alone as permission to stop a process.

A live demonstration still requires a configured key and available free quota.
Compare two different leaf images, plus a non-leaf and a blurry image. Check the
actual observations against each photo, especially if classification and visual
description disagree. Retain the limitations when presenting this to a reviewer.

Official references (checked 2026-10-18):
- https://console.groq.com/docs/vision
- https://console.groq.com/docs/model/qwen/qwen3.8-27b
- https://console.groq.com/docs/structured-outputs
- https://console.groq.com/docs/rate-limits
- https://console.groq.com/docs/your-data
- https://console.groq.com/docs/legal/services-agreement
- https://ai.google.dev/gemini-api/docs/pricing
- https://ai.google.dev/gemini-api/docs/api-key
- https://ai.google.dev/gemini-api/docs/image-understanding
- https://ai.google.dev/gemini-api/docs/structured-output
