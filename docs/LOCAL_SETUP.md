# PalmSense local setup

The application requires this new backend. The older PalmSense server uses a different API contract.

The independent Python environment is in `.venv-ai`; Dart packages are in `.pub-cache`.
Connect the Samsung phone by USB, then use `scripts/start-local-ai.ps1 -RunApp` in PowerShell.
The script checks the new service identity and model readiness, forwards USB port 8000, and starts Flutter.
Use `-SkipDevice` without `-RunApp` to start only the backend.
Logs are in `.runtime/ai-stdout.log` and `.runtime/ai-stderr.log`.
The server binds localhost for USB development.

## Theme transition fix - 2026-10-23

Profile settings text/icons, shared text styles and bottom navigation now use
interpolated theme colors instead of selecting fixed colors from brightness.
Previously those colors snapped at the animation midpoint while backgrounds and
borders were already fading. The existing light/dark palette and default theme
animation duration are retained; only the sun/moon glyph remains a discrete swap.

Offline widget tests reproduced the previous failure in both directions before
the fix. All 43 Flutter tests now pass, including intermediate-frame color checks
and changing direction during the transition. Physical-device frame timing still
needs a visual check when the phone is reconnected. Relaunch the app with `-RunApp`
to load this UI change; restarting the AI backend is not required.

## Display preferences - 2026-10-24

Theme and language choices now persist on the device. Startup loads them before
constructing the Flutter UI, so its first frame uses the saved theme and language.
New installations still default to light mode and English. The native Android
launch screen is unchanged. Display settings survive signing out; session and
avatar storage keys are not changed by this implementation.

Writes are serialized to preserve the latest selection during rapid switching.
Missing or invalid values fall back independently for each setting. Storage
failures are logged without breaking subsequent display-setting writes; a failed
write cannot guarantee persistence. This is not a general offline profile fix.

All 49 Flutter tests passed, including fresh app reconstruction after clearing
the preferences cache, both theme/language directions, delayed writes, malformed
values, storage failures and the existing theme-transition checks. The touched
Dart files passed targeted analysis. Physical-device force-close/reopen and
visual smoothness remain to be checked when the phone is reconnected:

1. Relaunch the updated app using `scripts/start-local-ai.ps1 -RunApp`.
2. Choose dark mode and Arabic; close the app completely, then reopen it.
3. Confirm both choices remain. Repeat with light mode and English.

No AI backend restart is needed for these UI changes. The other persistence
findings of that time are in HANDOFF.md, "Known bugs and cautions" (items 1-4).

## Fresh installation

Use Python 3.12, create `.venv-ai`, install CPU PyTorch/torchvision from the official CPU wheel index,
then install `backend_ai/requirements.txt`. Install `httpx` for backend tests.
Use the project-local `.pub-cache` as `PUB_CACHE` when running Flutter commands.

## Changes for this checkout

- Scan errors and timeouts no longer become successful mock diagnoses.
- The timeout covers discovery, upload and response body. Connections close after completion or cancellation.
- Unknown classes and inconsistent model probabilities are rejected.
- Results display actual model confidence and distinguish general advice from photo observations.
- Readiness identifies the new API. Checkpoint loading is restricted and image decoding has limits.
- Gradle 8.14.3, AGP 8.11.1 and Kotlin 2.2.20 match the previously working setup.

The trained weights, four-view inference and existing Black Scorch score adjustment are unchanged.
Photo-specific AI explanation setup is documented in `PHOTO_ANALYSIS_SETUP.md`.
It is separate from classification and requires a key and available quota for the
selected service (Groq or Gemini). Follow PHOTO_ANALYSIS_SETUP.md to select a
provider and save its key locally; keys are never embedded in the Android app.
Automated checks do not establish diagnostic accuracy or live provider availability.
Account and persistence review findings remain separate work. This development service is not prepared for public deployment.

## Verification

Run `python -B -m unittest discover -s backend_ai/tests -v` inside the Python environment.
Run `flutter test test/scan_flow_test.dart test/results_prediction_test.dart` with the local PUB_CACHE.

Verified on 2026-10-17: 16 Flutter tests and 8 backend tests passed; targeted Dart analysis had no diagnostics.
The real EfficientNet-B3 checkpoint loaded and returned five probabilities on a synthetic test image.
The running localhost service passed the new identity/readiness check. The checkpoint SHA-256 remains
`92030b598b977d6d4eefc737167257482a3ebf44fc103acacb38cf189f6e8107`.

The user subsequently confirmed Android launch and camera/gallery selection from
their normal PowerShell session. The automated sandbox build had encountered a
Windows access error on a generated Android plugin R.jar; that was not a Dart
compilation error. New photo-analysis behavior still needs a live phone check.
