# PalmSense developer handoff

Last reviewed: 2026-11-03. This describes the working checkout at
`C:\Users\TiTo\Documents\PalmSense`.

## What the project does

PalmSense is a graduation-project app for date-palm growers. A Flutter Android
app lets a grower choose a leaf photo, sends it to a Python service (on
Vercel since 2026-10-31), and shows a four-class fungal-condition prediction
(since 2026-11-02 the average of the three models in the team's paper), each
model's answer (with a warning when they disagree), the probabilities, and
scan history. An optional second vision request can describe visible details in that
same photo in English and Arabic. That description is separate from the
classifier result and is explicitly not a confirmed diagnosis.

The development service binds to `127.0.0.1:8000`; Android reaches it through
ADB USB port forwarding. This is a local development setup, not a public
deployment. The phone used by the owner is a Samsung SM-A736B, ADB id
`RZCTC0THP5Z`.

## Stack and important files

- **Mobile:** Flutter/Dart, Material, `flutter_bloc`, `shared_preferences`,
  `http`, `image_picker`, `flutter_tts` (the phone's own voices for the
  listen buttons) and `speech_to_text` (the assistant's microphone). Package
  constraints and dependencies are in `pubspec.yaml`.
- **AI/API:** Python 3.12 environment, FastAPI/Uvicorn, onnxruntime, numpy,
  Pillow and Pydantic; PyTorch only converts models. Requirements are in
  `backend_ai/requirements.txt`.
- **Classifiers (since 2026-11-02):** the paper's ViT-B/16, YOLO11 and
  CNN + SVM as ONNX files in `backend_ai/models/` (listed in `models.json`),
  run by `backend_ai/model_files.py` and averaged in `backend_ai/main.py`.
  Their notebook is `training/paper_models.ipynb`; see "On 2026-11-02" and
  `docs/MODEL_WORK_NOTES.md`.
- **Photo explanation:** `backend_ai/photo_analysis.py` and
  `lib/data/repositories/photo_analysis_repository.dart`. Configuration and
  provider setup are documented in `docs/PHOTO_ANALYSIS_SETUP.md`.

## Folder map

- `lib/core/`: API configuration, routes, translations, colors, themes, and
  shared widgets.
- `lib/data/models/`: user, disease, weather, scan, and photo-analysis models.
- `lib/data/repositories/`: HTTP and device-storage boundaries for auth, scans,
  weather, photo explanations, and app preferences.
- `lib/logic/`: Cubits and states. `auth/` now also owns shared scan-history
  state; `scan/` owns photo picking and prediction.
- `lib/presentation/`: auth, dashboard, main navigation, library, profile,
  camera, results, and shared scan-history feedback screens.
- `backend_ai/`: API, checkpoint, photo-analysis provider, JSON database files,
  and Python tests.
- `scripts/`: Windows PowerShell start/configuration helpers (with the phone
  link keeper, `keep-phone-linked.ps1`), model-data
  audit/evaluation tools, the expert-photo accuracy test, and
  `probe_assistant.py` (asks the live assistant the check questions with a
  made-up farmer; it uses provider quota).
- `model_test_photos/`: empty diagnosis folders and instructions for
  expert-labelled test photos; the photos themselves are git-ignored.
- `test/`: Flutter widget and unit tests.
- `android/`, `ios/`, `windows/`, `macos/`, `linux/`, `web/`: Flutter platform
  runners.
- `training/`: Lojy's notebook (`paper_models.ipynb`), her
  `prepare_dataset.py`, and the archived EfficientNet-B3 notebook
  (`old_efficientnet_b3_models.ipynb`, in `backend_ai/` until 2026-11-04).
- `docs/` (since 2026-11-04; the files were in the project root before):
  - `LOCAL_SETUP.md`: local setup and prior verification notes.
  - `MODEL_ACCURACY_REVIEW.md`: dataset/evaluation caveats and next
    evaluation plan.
  - `MODEL_WORK_NOTES.md`: what the server expects of the models (Arabic).
  - `PHOTO_ANALYSIS_SETUP.md`: the photo explanation's providers and setup.

The current checkout is a ZIP-style working folder with **no `.git` directory**.
`README.md` held unresolved Git conflict markers and starter text until
2026-10-28; it is now a short overview that points to this file and the
documents listed above, which remain the detailed guides. Do not inspect, copy, or commit keys in `.runtime/` or
real user records in `backend_ai/users_db.json` / `backend_ai/scans_db.json`
/ `backend_ai/sessions_db.json`.
`.runtime/`, `.venv-ai/`, and `.pub-cache/` are ignored by `.gitignore`, and
since 2026-10-28 so are `backend_ai/users_db.json`, `scans_db.json` and
`sessions_db.json` (the server starts with empty ones when they are missing).

## Decisions already made

1. **Keep classification and photo explanation separate.** The classifier's
   label/confidence are not sent to the vision provider. A provider outage or
   quota limit leaves the model prediction intact. Cached explanations are
   reused; retry is explicit. There is no provider auto-fallback or automatic
   retry because each image request uses quota and must not imply a confirmed
   diagnosis. See `backend_ai/main.py`, `backend_ai/photo_analysis.py`, and
   `docs/PHOTO_ANALYSIS_SETUP.md`.
2. **Run the paper's models (since 2026-11-02).** The EfficientNet-B3 was
   replaced, at the team's request, by the three models the paper
   describes. Keep the class names and the confidence/probability
   validation, and change models only through
   `scripts/convert_paper_models.py`, which checks each conversion.
3. **Persist display choices before building the Flutter UI.**
   `lib/main.dart` loads `AppPreferences` before `runApp`; theme and language
   Cubits start with those values. Theme and language use small stable values
   (`light`/`dark`/`system`, `en`/`ar`). The native Android launch screen was
   not changed. Session and avatar keys are not cleared by display settings.
4. **Use shared account state for Home and History.** `AuthState.scanHistory`
   is the current shared list; successful refresh replaces it, failed refresh
   retains the last rows and counters, and explicit status distinguishes loading,
   failure, and a real empty history. A predicted scan is not fabricated into
   history: the UI refreshes rows saved by the backend. Request/session guards
   reject stale responses after account changes.
5. **Keep the backend local and fail closed around port 8000.**
   `scripts/start-local-ai.ps1` checks the PalmSense service identity before
   launching the phone. `-RestartAI` only stops a verified project process; an
   unverified listener is left alone and the script exits with an error.

## Finished work

- The Flutter scan flow rejects invalid/missing model labels and inconsistent
  probability vectors instead of turning failures into mock/healthy diagnoses.
  Request deadlines cover discovery, upload and response body; cancellation
  closes the request. Relevant files: `lib/logic/scan/scan_cubit.dart`,
  `lib/data/repositories/scan_repository.dart`, and `test/scan_flow_test.dart`.
- Results show the actual model confidence and distinguish classifier output,
  photo observations, and general care guidance. See `lib/presentation/scan/`.
- Groq/Gemini photo explanations have structured validation, safe error
  messages, explicit retry, a process-local 429 cooldown, and cached results.
  Tests mock providers; live access and quota remain external. See
  `backend_ai/tests/test_photo_analysis.py`,
  `backend_ai/tests/test_photo_endpoint.py`, and
  `backend_ai/tests/test_photo_rate_limit.py`.
- Theme transition colors in settings/text/navigation interpolate together.
  `test/theme_transition_test.dart` samples the transition in both directions.
- Theme and language persistence is implemented in
  `lib/data/repositories/app_preferences.dart` and the theme/language Cubits.
  `test/app_preferences_test.dart` covers app reconstruction and storage edge
  cases. `docs/LOCAL_SETUP.md` records 49 passing Flutter tests as of 2026-10-24;
  the suite had 131 passing tests on 2026-10-26 after the Recent Scans work.
- Photo-provider setup is documented in `docs/PHOTO_ANALYSIS_SETUP.md`. Never put a
  provider key in Dart, Android build settings, chat, or source control.

## Recent Scans (verified 2026-10-26)

The reported bug was that Home always showed the empty placeholder even though
the separate History screen had scans. The root cause was
`MockData.recentScans` being a constant empty list in
`lib/presentation/dashboard/dashboard_screen.dart`. Home and History now share
`AuthState.scanHistory`.

Verified on 2026-10-26: the full Flutter suite passes (131 tests) and
`flutter analyze --no-pub` reports no issues. The first completed targeted run
found and led to these fixes, each with a regression test:

- **Saved generic labels.** `ScanModel.fromJson` now keeps the five classifier
  labels (for example "Leaf Spots") through the shared
  `ScanModel.classifierLabel`/`classifierDisease` helpers that `ScanCubit` also
  uses, instead of mapping them to the Graphiola library entry. Classifier rows
  have severity `Unknown`, so History hides the severity badge for them. Rows
  saved under an old library name still resolve to that library entry.
- **Duplicate login/signup navigation.** Both screens now use
  `AuthState.authScreenShouldListen`, so only the transition into
  `authenticated` navigates; later history refresh emissions do not. Before
  the fix, the test reproduced five pushes of the main shell.
  (`test/auth_navigation_test.dart`)
- **Email edits.** The backend has no account-rename API (`PUT
  /api/v1/users/profile` looks up the submitted email and returns 404 for a new
  one), so `AuthCubit.updateProfile` no longer accepts an email and Edit
  Profile shows the email read-only with a note. Profile edits leave history
  state unchanged. (`test/profile_edit_test.dart`)
- **`SectionTitle` overflow.** Long or translated titles now wrap instead of
  overflowing narrow screens (seen for "Weather & Disease Advisory").

Also on 2026-10-26:

- **Scan photos on Home/History/Results.** The server keeps only each photo's
  hash, so the app now keeps a private copy on the phone
  (`lib/data/repositories/scan_photo_store.dart`, app support folder
  `scan_photos/<scanId>.img`, via the new `path_provider` dependency).
  `ScanRepository.predictLeaf` saves it after a successful scan and
  `fetchScanHistory` attaches it; `ScanThumbnail` falls back to the disease
  icon. Scans made before this change have no photo anywhere. Copies are not
  pruned and stay after sign-out; they are removed only with the app's data.
- **One color meaning for confidence bars**
  (`lib/presentation/scan/prediction_color.dart`): green for a Healthy
  prediction, amber for a disease, grey only for a photo found unsuitable.
  A 50% "low confidence" grey bar and note were tried and then removed the
  same day: step 6 of `docs/MODEL_ACCURACY_REVIEW.md` forbids an arbitrary
  uncertainty threshold, so add one only after independent validation. The
  old red/yellow/green History badges were library severities, not scan
  results, and stay removed.
- **Smooth light/dark switch** (`lib/core/widgets/theme_switch_fader.dart`).
  The phone timeline showed the 200 ms ThemeData animation drew only ~4
  frames of 77-89 ms each (debug build), because every screen rebuilt on each
  frame. `MaterialApp` now uses `themeAnimationDuration: Duration.zero`, and
  `ThemeSwitchFader` fades a `toImageSync` snapshot of the previous screen over
  300 ms: one heavy switch frame (hidden under the snapshot), then ~26 frames
  mostly 8 ms apart on the 120 Hz phone. Tests:
  `test/theme_switch_fader_test.dart`. The older
  `test/theme_transition_test.dart` still checks colors in a ThemeData lerp.
- A new scan on the phone (2026-10-26 17:48) showed its kept photo in Recent
  Scans.
- **Weather from the phone's location (supervisor request).** Weather used
  the profile country ("Egypt" geocoded to 27,30 in the Western Desert) and
  the app silently showed made-up values (28 C, 55%, 15 km/h) when the
  service failed. Now `DeviceLocation` (`geolocator`, ACCESS_COARSE_LOCATION
  only) gets the approximate position, `WeatherRepository` sends it rounded to
  2 decimals as `lat`/`lon`, and `GET /api/v1/weather` uses it without a place
  lookup. Any failure shows "Weather unavailable" with a retry or a
  location/app settings button; Fungal Risk shows "—" without weather. The
  backend no longer substitutes Cairo when a name lookup fails (404/502).
  Farm Details no longer refreshes weather. Tests: `test/weather_test.dart`
  and backend `test_weather_*`. On the phone, with location off the "turn on
  location" notice showed; after the owner turned location on and allowed
  approximate access, Home showed "Your location" with live values and the
  server log had a `lat`/`lon` request. The advice text now rounds the
  temperature like the card (it truncated before), and the unused
  `WeatherModel.fromJson` with made-up defaults was removed.
- **AI says whether the photo matches the prediction (supervisor request).**
  The photo description is still written without the classifier label. A
  second, text-only request (`check_prediction` in
  `backend_ai/photo_analysis.py`, `POST /api/v1/scans/{id}/prediction-check`)
  compares that saved description with `PREDICTION_SIGNS` for the predicted
  class and returns consistent / partly_consistent / not_consistent /
  cannot_tell with a bilingual reason; it is saved as `predictionCheck`.
  Results shows it under the explanation (`PredictionCheckPanel`), runs once
  automatically, then only on explicit retry. `PREDICTION_SIGNS` is general
  reference text that a specialist should review. Verified live on the
  2026-10-26 17:48 scan. Tests: `test/prediction_check_test.dart`, backend
  `PredictionCheckTests` and `PredictionCheckEndpointTests` (74 backend, 119
  Flutter tests pass).
- **Profile picture per account.** `AvatarStore` copies the picked image to
  `avatars/<account>-<time>.img` in the app support folder, replaces the
  previous one, and is looked up by the signed-in email at login/restore;
  deleting the account removes it. The old global `avatar_path` preference is
  no longer read. `AuthCubit.saveAvatar` replaces `setAvatarPath`. Picking
  a picture only previews it; Save Changes keeps it (the name is sent to the
  server only if it changed), and leaving without saving keeps the old one.
- **History rows have the same colored confidence bar as Home**
  (`history-confidence-bar-<id>`).
- **App storage folder at startup.** `AppStorage.load()` in `main.dart`
  resolves the support folder once; `ScanPhotoStore` and `AvatarStore` use it
  and keep no copies when it is missing (as in tests). Asking path_provider
  inside widget tests hung them, because the Windows implementation creates
  the folder with real async file I/O.
- **Profile "Diseases Found" renamed** to "Disease Results" / "فحوصات بنتيجة
  مرض": it counts scans whose model result was a disease, not confirmed or
  distinct diseases.
- **Release manifest has INTERNET.** Plain HTTP to `127.0.0.1` (ADB reverse)
  is allowed by Dart; the Wi-Fi LAN fallback in `ApiConstants` would need a
  cleartext rule in release builds. A release APK (debug-key signed, built
  with `--dart-define=PALMSENSE_API_URL=http://127.0.0.1:8000/api/v1`) was
  installed over the debug app on 2026-10-26 and loaded history, weather and
  the kept scan photo. Picking a new profile picture was not tried on the phone.
- **Delete Account moved and made honest.** It is no longer under Sign Out on
  Profile; it sits in a separate danger section at the bottom of Edit Profile
  with a confirm dialog. `AuthCubit.deleteAccount` now returns a bool and signs
  out only after the server confirms (`AuthRepository.deleteAccount` requires
  HTTP 200 with `"status": "success"`); on failure the user stays signed in and
  sees an error. Tests: `test/delete_account_test.dart`. Not exercised on the
  phone against the real account.
- **Passwords are hashed (2026-10-27).** `backend_ai/passwords.py` stores
  salted PBKDF2-HMAC-SHA256 (600,000 iterations, standard library). Sign-up
  stores only the hash; login verifies it. Old plain-text values are accepted
  once and replaced on a correct login, and `upgrade_stored_passwords()` in
  the server's startup hook converted the 2 existing accounts in
  `users_db.json` (0 plain-text passwords left); the owner then signed out and
  logged in on the phone with the same password. `save_users_db` now writes via
  a temporary file. Tests: `backend_ai/tests/test_passwords.py` (81 backend
  tests pass). `GET /api/v1/users`, which listed every account's profile
  without signing in and was unused by the app, was removed (now 404).
- The first Android build after adding `path_provider` installed Android SDK
  Platform 35 and CMake 3.22.1 through Gradle.

Key files: `lib/logic/auth/`, `lib/data/repositories/scan_repository.dart`,
`lib/data/models/scan_model.dart`, `lib/presentation/dashboard/`,
`lib/presentation/profile/scan_history_screen.dart`,
`lib/presentation/scan/scan_history_notice.dart`, and the tests
`test/recent_scans_test.dart`, `test/scan_history_state_test.dart`,
`test/auth_navigation_test.dart`, `test/profile_edit_test.dart`.

Checked on the SM-A736B on 2026-10-26 (debug build, local backend): Home shows
the newest three saved rows; View all, opening a row and Android back work;
History shows "Leaf Spots"/"تبقعات الأوراق" with no severity badge; with the
ADB link removed, Home shows "Could not refresh scans. Showing the last loaded
history." and keeps rows and counters, and Retry recovers; Edit Profile shows
the email read-only; Arabic/English and dark/light each survive a force-close
and reopen. Not checked on the phone: a new scan, sign-in or sign-up, and a
truly empty account.

On 2026-10-27:

- **Expert-photo accuracy test, ready and waiting for photos.** Photos go in
  `model_test_photos/<Black Scorch|Fusarium Wilt|Rachis Blight|Healthy|Leaf
  Spots|Other>/` (optional subfolder per palm; rules in that folder's
  `README.md`). `scripts/evaluate_expert_photos.py` runs them offline with
  the app's upload checks and processing, and writes `report.md`,
  `predictions.csv` and `metrics.json` to `.runtime/model-test/<time>/`:
  per-class recall/precision/F1 with Wilson 95% ranges, confusion matrix,
  what the model says on `Other` photos, accuracy by confidence, and the
  Black Scorch adjustment against the other processing options. Copies of
  training photos (same pixels or dHash, via the 2026-10-19 audit
  `manifest.json`), duplicates, photos in two folders and photos the app
  would refuse are listed, not scored. Tests:
  `scripts/test_expert_photo_evaluation.py` (9, including one that runs
  `predict_image` in `backend_ai/main.py` and compares scores and refusal
  messages). The shared view code moved to `five_view_builder()` in
  `scripts/evaluate_model_dataset.py`; a rerun on 5 dataset images matched
  the 2026-10-19 cached logits (max difference 5e-7). A smoke run with the
  real checkpoint used training-derived photos, so its 100% means nothing.
  No real expert photos exist yet.

On 2026-10-28:

- **Scan owner checks.** `POST /api/v1/scans/{id}/photo-analysis` (multipart
  field `userEmail`, as in `/predict`), `POST /api/v1/scans/{id}/prediction-check`
  and `DELETE /api/v1/scans/{id}` (JSON body `{"email": ...}`, as in account
  deletion, so the email stays out of the URL and server log) now answer only
  for the scan's own account. `_account_email`, `_scan_owner` and
  `_find_owned_scan` in `backend_ai/main.py` compare the email trimmed and
  lower-cased, as History does. A missing or blank email is HTTP 400; another
  account's scan, or an old row saved without an owner, is 404 exactly like a
  missing scan, and nothing is sent to the AI provider, saved or deleted. The
  app sends the signed-in email: `AppRouter` passes `AuthCubit`'s user email
  to `ResultsScreen` (new required `userEmail`), which passes it to
  `PhotoAnalysisRepository.analyze` and `checkPrediction`.
  `ScanRepository.deleteScan` also takes `userEmail` and now uses the injected
  client; nothing in the UI calls it yet. Tests: backend
  `test_other_account_or_no_account_is_not_sent_to_provider`,
  `test_owner_email_matches_regardless_of_case_and_spaces`,
  `test_only_the_scans_own_account_gets_a_check`,
  `test_delete_removes_only_the_accounts_own_scan` and
  `test_delete_without_email_changes_nothing`; Flutter: the `scan delete` group
  in `test/scan_history_state_test.dart`, the route test in
  `test/results_prediction_test.dart` (it failed when the route was made to
  pass an empty email), and the request checks in `test/photo_analysis_test.dart`
  and `test/prediction_check_test.dart`. 86 backend and 134 Flutter tests
  pass and `flutter analyze --no-pub` reports no issues. Later that day the
  server was restarted with this code (a made-up scan id now answers 400
  without an email and 404 with one) and `flutter run` installed a debug
  build on the SM-A736B at 10:18; it restored the session and loaded History
  from the new server (HTTP 200). A new scan on the phone at 10:20 (model:
  Fusarium Wilt 68.4%) passed the owner checks: `/predict`, `/photo-analysis`
  and the automatic `/prediction-check` each returned 200, the app refreshed
  History right after the scan, and the server logged no "unavailable" or
  failure warning (every failed explanation or comparison logs one to
  `.runtime/ai-stderr.log`).
- **Sign-in tokens.** Login and sign-up now also return a random `token`
  (`secrets.token_urlsafe(32)`). `backend_ai/sessions_db.json` (git-ignored,
  saved through a temporary file like the accounts file) keeps only its
  SHA-256 with the account and creation time. Every account endpoint
  (profile read/update, account delete, `/predict`, History, scan delete,
  photo-analysis, prediction-check) needs `Authorization: Bearer <token>`
  (dependency `signed_in_account` in `backend_ai/main.py`) and answers 401
  with `WWW-Authenticate: Bearer` without a valid one. The token decides the
  account; an email the request also names (the app still sends it) must be
  that same account, otherwise 403, so knowing an email is no longer enough.
  A token ends at `POST /api/v1/auth/logout` (that device only), when its
  account is deleted (every device), or 30 days after it was issued
  (`SESSION_LIFETIME`; each new login also clears expired ones). `/`,
  `/health` and `/api/v1/weather` stay open. The app holds the token in
  `ApiSession` (`lib/core/constants/api_constants.dart`) and saves it with the
  device session (`session_token` in the app's private SharedPreferences, not
  the Android keystore). `AuthCubit` sets it at login and sign-up; sign-out
  forgets it on the phone first, then asks the server to end it. A session
  saved before tokens goes to the sign-in screen once, and Splash also goes
  there when the server answers 401/403/404 for the saved token. The splash
  log now prints only the saved email, never the session. Tests: backend
  `test_sessions.py` (8) and token versions of the endpoint tests (helper
  `backend_ai/tests/accounts.py`); Flutter `test/sign_in_token_test.dart` and
  token checks in `scan_history_state_test.dart`, `photo_analysis_test.dart`
  and `prediction_check_test.dart`. 95 backend and 140 Flutter tests pass and
  `flutter analyze --no-pub` reports no issues. The server was restarted
  with this code (History without a token: 401) and a new debug build was
  installed on the SM-A736B at 10:48; it opened the sign-in screen. The owner
  signed in (login 200 at 10:49, one session saved) and History and weather
  then loaded with the token (200). After the app was closed and reopened (a
  new process), Splash restored the session with the saved token: profile,
  History and weather answered 200 and no new login was needed. Limits:
  a token that ends while the app is open only shows the usual load errors
  (a scan says to sign in again) until the next launch asks for sign-in;
  login attempts are not rate limited; traffic is plain HTTP over the USB
  link.

On 2026-10-30:

- **Listen buttons (voice over).** The supervisor asked that farmers can hear
  the analysis text. Every text card of the result screen now has a speaker
  button (`ListenButton`, `lib/presentation/scan/listen_button.dart`): model
  prediction, AI photo explanation, photo/model comparison, model
  probabilities, general information, and the unsuitable-photo warning when
  it shows. A tap reads that card in the screen's language (Arabic or
  English) in the order it is shown; the icon becomes stop and a second tap
  stops. One card is read at a time (`ReadAloudCubit`,
  `lib/logic/read_aloud/`), and leaving the screen stops it. The voice is the
  phone's own text-to-speech (`flutter_tts` 4.2.5, wrapped by `DeviceSpeech`
  in `lib/data/repositories/device_speech.dart`), so it needs neither the
  server nor the internet. It asks for `ar` or `en-US`. English reads at rate
  0.45, a little slower than the engine's normal 0.5; Arabic reads at 0.5,
  because the owner found 0.45 too slow in Arabic. When the engine Android
  gives the app lacks the language, it switches to Google's engine if
  installed, and with no voice at all a SnackBar tells the farmer to add one
  in the phone's text-to-speech settings. Each panel collects the strings it
  displays through a local `say()`, so the spoken text cannot drift from the
  screen. The probabilities and general-information buttons sit on the
  section heading just above their card. The Android manifest now declares
  the `TTS_SERVICE` query, which Android 11+ needs to reach the engines.
  Tests: `test/read_aloud_test.dart` (15; the speeds and the engine fallback
  are checked against a mocked `flutter_tts` channel). 155 Flutter tests pass
  and `flutter analyze --no-pub` reports no issues. A debug build was installed
  on the SM-A736B at 19:40 (`flutter build apk --debug`, then
  `adb install -r`); that phone has Samsung's (default) and Google's engines.
  The owner heard both Arabic and English there. Logcat showed that Android
  does not let the app bind to Samsung's engine ("not allowed to bind to
  private engine"), so it used Google's for both languages, and showed no
  speech errors. A phone without a usable voice for the language should get
  the no-voice SnackBar; that path is covered only by the widget test with a
  fake voice, not on a real phone. The faster Arabic was installed at 20:10;
  the owner has not listened to it yet.
- **PalmSense assistant (chatbot).** The supervisor asked for an AI chatbot
  that farmers can type or speak to and that knows the app. A new Assistant
  item in the bottom bar (between Scan and Library) opens `AssistantScreen`
  (`lib/presentation/assistant/`). The farmer types, taps a suggested
  question, or taps the microphone and speaks; the words appear in the input
  as they are heard and are sent when the farmer pauses (3 s) or taps stop.
  Replies show in bubbles with a listen button; a reply to a spoken question
  is read aloud by itself, and starting the microphone first stops any
  reading so the phone does not hear itself. Speech-to-text is the phone's
  own recognizer through `speech_to_text` 7.5.0 (`DeviceListening`,
  `lib/data/repositories/device_listening.dart`), Egyptian Arabic (`ar-EG`)
  first in Arabic; the recognizer may send the audio to its provider
  (usually Google). The manifest now asks for `RECORD_AUDIO` (on first
  microphone use) and declares the `RecognitionService` query.
  `AssistantCubit` (`lib/logic/assistant/`) keeps the conversation on the
  phone only; it ends when the screen closes or with New conversation.
  `AssistantRepository` sends the last 12 turns with the sign-in token to
  `POST /api/v1/assistant/chat` (`backend_ai/main.py`), which needs a valid
  token, takes one question at a time per account (`in_progress`) and saves
  nothing. `backend_ai/assistant.py` writes the instruction: app facts
  (screens, photo tips, what confidence means, History, Library, Profile),
  the five classes with the Arabic names the result screen shows and the
  typical signs from `PREDICTION_SIGNS`, and rules (reply in the farmer's
  language, simple Arabic, about 80 words, plain text because it is read
  aloud, no confirmed diagnosis, no pesticide doses or schedules, refer to an
  agricultural specialist, only PalmSense and palm/plant health, it cannot
  see photos). It uses the photo explanation's provider, key and
  model (Groq `qwen/qwen3.8-27b` here; for Gemini it sends one transcript),
  at most 400 output tokens, and shares its rate-limit wait.
  `_send_request` in `photo_analysis.py` gained a `label`, so its log lines
  say "Assistant" for chat. Failures come back as reasons the screen
  explains (busy with the wait, timeout, not set up, sign-in ended), with Try
  again where it helps. The first version knew only how the app works: the
  owner asked it how many scans they had done and it could not say. Since
  21:00 the endpoint also adds `farmer_summary` (`assistant.py`) to the
  instruction: the signed-in account's own scans (`_scans_of`, the same list
  as History; all of them counted, per-class counts, first and latest time,
  and the latest 10 with block, prediction, confidence, unsuitable photo and
  comparison verdict) and the farm name, block count and palm count. Times
  and "today" are in the phone's time (`utcOffsetMinutes`, sent by the app).
  It never includes the email, name, location, photos or scan ids, and text
  the farmer typed (farm name, block) is put on one line in quotes as data.
  The owner then asked it the scan count and it answered right, but it did
  not know the weather. Since 21:44 the app also sends the weather Home
  shows when a question is asked (`weather`: temperature, humidity, wind,
  sky, and Home's fungal-risk label and English advice from `WeatherModel`;
  never the place name). `AppRouter` reads it from `WeatherCubit`
  (`WeatherLoaded` only), and the repository leaves it out when a value is
  outside the server's bounds (`WeatherNow` in `assistant.py`, which also
  refuses unknown fields such as a city). `farmer_summary` adds it as one
  line, or says Home has no weather (location off or no connection). The
  app has current weather only, so the assistant says there is no forecast.
  Tests: backend `test_assistant.py` (21), Flutter `test/assistant_test.dart`
  (17). 115 backend and 172 Flutter tests pass and `flutter analyze --no-pub`
  reports no issues. The server was restarted with this code (the chat
  endpoint answers 401 without a token) and `-RunApp` installed the app on
  the SM-A736B at 21:44. The owner asked it about the weather again and
  said the answer was right; the server logged that chat request as HTTP 200
  and no assistant warning in `.runtime/ai-stderr.log`.
  A `dart format lib test` run at 21:42 also re-spaced 15 files nobody had
  changed (whitespace and line breaks only): `app_translations.dart`,
  `app_colors.dart`, `custom_dropdown_field.dart`, `custom_text_field.dart`,
  `primary_button.dart`, `section_title.dart`, `stat_chip.dart`,
  `mock_data.dart`, `disease_model.dart`, `main_nav_cubit.dart`,
  `notification_prefs_cubit.dart`, `login_screen.dart`, `signup_screen.dart`,
  `disease_detail_screen.dart` and `library_screen.dart`.
  Limits: beyond one question at a time there is no
  per-account limit, and the provider quota (8,000 tokens a minute, prompt
  included, and 1,000 requests a day, by Groq's headers on 2026-10-31) is
  shared with photo explanations; the Gemini path has not been
  tried against the real service; answers come from a general language model
  and can be wrong. Since 2026-10-31 the server works out the counts (see
  "On 2026-10-31").

On 2026-10-31:

- **Assistant fixes after the check in caution 12.** The owner agreed to the
  five planned fixes. All are in `backend_ai/assistant.py` (and `language`
  passed from the endpoint in `main.py`); no Dart changed.
  - Numbers are worked out on the server, because the model miscounted the
    scan list. `farmer_summary` now adds Home's "Healthy" figure (rounded
    half up, as Home does) and Profile's "Disease Results"; the scans and
    disease predictions of today, yesterday, the last 7 days, the last 30
    days and this month, in the phone's dates; and the count per block when
    the scans have more than one block label (with one label it says every
    scan is under it). The instruction says to copy these numbers, never to
    count the list itself, and to answer "this week" with the last 7 days;
    with one block label it says blocks cannot be compared yet (caution 13),
    and with several it compares the per-block counts. When there are more
    scans than the 10 listed, the first scan is described as well. Scan
    times are read as the app reads them (`createdAt`, else `dateLabel` and
    `timeLabel` as UTC).
  - The latest scan in detail: its top 3 model probabilities, its saved AI
    photo explanation (summary, what it may mean, first next step) and its
    comparison reason, in the app's language. Other scans' explanations are
    not sent.
  - The Library's seven entries (`LIBRARY`: the Arabic name the Library
    shows and short facts, without doses), and that the scan model cannot
    predict Bayoud, Khamedj or Graphiola Leaf Spot.
  - Arabic: the labels the app shows (`APP_LABELS`), a few everyday words
    (block = كتلة, frond = سعفة and so on), every Arabic name a screen gives
    each class (`_ARABIC_NAMES`, `_HISTORY_NAMES` and the Library's; see
    caution 14), and a stricter rule (simple, correct Modern Standard Arabic
    even when the farmer writes in dialect, digits 0-9). Groq replies use
    temperature 0.3 instead of the default 1, for fewer invented words.
  - App facts: Home's three figures, what Profile shows, Edit Profile (name,
    and a picture from the gallery; the email cannot change; Delete Account
    deletes the account and its scans), the Farm Details fields, no password
    change, no sharing, notifications or single-scan delete, the chat is not
    kept after the screen closes, and scans have no block choice (caution
    13).
  - Tests: `test_assistant.py` has 29 (9 new). `AppKnowledgeTests` read
    `lib/` and fail when the Library names, the class names on the result
    screen or in Scan History, or an `APP_LABELS` label no longer match the
    app. `test_the_instruction_stays_small` keeps `INSTRUCTION` under 11,000
    characters (it is about 10,350). 124 backend tests pass.
  - Cost: Groq's rate-limit headers show that this project may use 8,000
    tokens a minute (prompt and reply together) and 1,000 requests a day,
    shared with photo explanations and comparisons. One question with the
    probe's made-up farmer (12 scans, the latest with its explanation) used
    3,510 to 3,596 prompt tokens (3,718 before the Library facts and labels
    were shortened), so about two questions a minute fit. The size before
    these fixes was not measured.
  - The server was restarted with the final code at 00:26 (pid 840); the
    phone reaches it, and the chat endpoint answers 401 without a token.
    The app was not rebuilt; it needs no change.
  - The same 16 questions and 4 new ones were asked again with
    `scripts/probe_assistant.py` (made-up farmer, live provider, one
    question every 28 s); the results are in caution 12.
- **A copy for a teammate's model work.** The owner is sending the
  unfinished project to a teammate to work on the models only.
  `docs/MODEL_WORK_NOTES.md` (Arabic) tells them what the server and app expect
  of a checkpoint (the file, `class_names` exactly as now, the input
  preparation, the Black Scorch shift) and what to send back.
  `C:\Users\TiTo\Documents\PalmSense-models-2026-10-31.zip` (43 MB, 268
  files) holds the files Git would keep under `.gitignore`, plus
  `.runtime/model-audit/2026-10-19/` for the evaluation tools. It has no
  keys, no `*_db.json` and no `build/`. Before zipping, the files were
  searched for key shapes and real email addresses (none found). The zip
  passed an integrity test, and its model matches the reviewed SHA-256.
  The dataset is not in it.
  - **Replaced at about 17:30 by `C:\Users\TiTo\Documents\PalmSense-share-2026-10-31.zip`**
    (43.3 MB, 296 files), which has all of the day's work; the old zip was
    deleted. `scripts/make_share_zip.py` makes it the same way:
    - It takes the files Git would keep, listed through a throwaway
      repository so the project is untouched, plus the model-audit folder.
    - It refuses to write if any text file has a key shape, a MongoDB
      password or a real email address. The app's placeholders, reserved
      example domains and image names like `Icon@2x.png` are allowed.
    - It tests the zip, and checks the model's SHA-256 (`92030b59...`).
    - Tests: `scripts/test_make_share_zip.py` (3).

    The teammate works on their own PC and sends changes back. Only the
    owner can deploy (Vercel and Atlas are the owner's), and the AI
    features need the teammate's own free Groq key.

    Later the same day, `docs/MODEL_WORK_NOTES.md` gained point 6, about the
    cloud server:
    - The ONNX export happens at deploy, so only the `.pth` is handed over.
    - Only the supported architectures work.
    - The model should stay under about 200 MB.
    - A change to the input preparation must be made in both
      `predict_image` and `model_files.tta_batch`.

    The zip was then made again (same name). The owner was advised to send
    it now and not wait for the model work to finish.
- **Disk cleanup (2026-10-31, owner's go-ahead).** The project took
  5.6 GB. `build/` (2.5 GB) and the old `.runtime/tmp` files (1.8 GB, mostly
  `flutter_tools.*` folders from 2026-10-26) were deleted, after stopping
  the idle Gradle daemon. That freed 4.28 GB, and the project is now
  1.37 GB, mostly `.venv-ai` (0.73 GB, needed) and the Dart caches. The
  next APK build rebuilds `build/` and is slower once.
  `C:\Users\TiTo\Documents\PalmSense_backup` (107 MB, from 2026-10-11) was
  left alone; it is the owner's decision.
- **Moving the server to the cloud (started, not deployed yet).** The
  supervisor wants the server online instead of on the PC. Azure for
  Students did not accept the owner's account, so the plan is:
  - Server: a Hugging Face Docker Space (free CPU basic: 2 vCPU, 16 GB;
    it sleeps after 48 h without visits and needs a minute or two to wake).
  - Data: a free MongoDB Atlas cluster (0.5 GB).

  The owner made both accounts that day. Their old Atlas Cluster0 (in
  "Project 0") was paused in AWS Bahrain (ME_SOUTH_1), and Atlas refused to
  resume it ("Cluster modifications are temporarily unavailable"). So the
  owner made a new Atlas project, PalmSense, with a free Cluster0 and no
  sample data. They were asked to pick AWS N. Virginia (us-east-1), near
  the Space; that is not checked. Atlas is now ready and checked:
  - Atlas's automatic security setup made the database user
    `mohamedkhalil2_db_user` (Atlas admin role) and allowed the owner's IP
    address. The owner added 0.0.0.0/0 ("Hugging Face server") under
    Database & Network Access, IP Access List.
  - The user's password reached the chat twice: first in a screenshot,
    then through a visible prompt of the database check. It was replaced
    each time, and the third password has not been in chat. A new password
    took a minute or two to start working.
  - Atlas's connection string comes with `<db_username>` and
    `<db_password>` placeholders, and both must be filled in.
  - `scripts\check_cloud_database.py` passed against the cluster on
    2026-10-31 (sign-up, profile, scan, listing, account deletion).
  - The owner keeps the full connection string. They were asked to save it
    as `.runtime\mongo-uri.txt` (ignored, like the other keys). Never open
    or print it.

  Never send screenshots that show a password, a token or a full
  connection string. Server changes:
  - MongoDB is chosen by `PALMSENSE_MONGO_URI` (and `PALMSENSE_MONGO_DB`,
    default `palmsense_db`). Without it the JSON files are used as before;
    the server no longer tries `localhost:27017`. If a configured database
    cannot be reached, the server stops instead of falling back to the
    JSON files, which a cloud disk would lose. `prepare_collections` adds
    indexes, including a unique email, so a racing duplicate sign-up gets
    HTTP 400.
  - The 21 MongoDB branches had never run: pymongo was not installed and no
    test used them. `backend_ai/tests/test_mongo_mode.py` (7) runs these
    against mongomock, and all passed without code fixes:
    - sign-up, sign-in, profile and sign-out;
    - scans, the explanation, the comparison and the assistant's summary;
    - deleting a scan and an account;
    - expired sessions, the password upgrade and the overview.
  - Failed sign-ins are limited to 5 per email in 15 minutes. After that
    the server answers HTTP 429 with `Retry-After` and "Too many failed
    sign-ins. Try again in N minutes." A correct sign-in clears the count,
    which lives in memory for at most 10,000 emails
    (`backend_ai/tests/test_login_limit.py`, 4).
  - `PALMSENSE_DISCOVERY=0` turns off the UDP discovery responder.
    `requirements.txt` gained pymongo. The venv also has mongomock (tests)
    and huggingface_hub (deploy).

  App changes:
  - Sign-in shows the server's lock message instead of retrying and
    reporting a connection error. `AuthRepository.signIn` now posts through
    its injectable client.
  - An https server address, that is a cloud build, skips local-network
    discovery, so a development PC on the same Wi-Fi cannot take over.
  - The connection error no longer tells farmers to run `python main.py`.
  - Tests: `test/sign_in_errors_test.dart` (4).

  Deployment:
  - `scripts/deploy_huggingface.py` uploads only the server files (code,
    requirements, model) to a private repository `<owner>/palmsense-server`.
    It then writes the public Space `<owner>/palmsense`: a README and a
    Dockerfile (`deploy/huggingface/Dockerfile.template`). The Dockerfile
    pins that code revision and the package versions installed here
    (torch 2.14.1+cpu and the rest), and downloads the code with the Space
    secret `HF_TOKEN`.
  - The Space needs the secrets `HF_TOKEN` (a read token),
    `PALMSENSE_MONGO_URI` and `PALMSENSE_GROQ_API_KEY`, and the variable
    `PALMSENSE_PHOTO_AI_PROVIDER` = `groq`. The deploy script sets them on
    the first run, or with `--settings`, before it uploads the Dockerfile,
    since that upload starts the build. How it gets them:
    - The first two secrets come from `.runtime\mongo-uri.txt` and
      `.runtime\groq-api-key.txt`, and are never printed.
    - For `HF_TOKEN` it watches the clipboard, like `hf_login.py`, for a
      Read token of the same account.
    - Later runs keep the settings unless the variable is missing.

    Run it in its own window with `--pause`. The Space runs uvicorn on port
    7860 with no access log (request lines carry emails).
  - `scripts/check_cloud_database.py` waits at a hidden "press Enter"
    prompt, then reads the connection string from the clipboard. (A
    visible prompt showed a pasted string, and Ctrl+V seemed not to paste
    into a hidden one.) It works as follows:
    - It finds the string even inside quotes or a code sample.
    - It names a leftover `<db_username>`, `<db_password>` or the word
      PASSWORD.
    - It signs in once first. A refusal shows only the user name and the
      password's length, and it asks again instead of stopping.
    - Then it runs sign-up, scan and delete against a throwaway database,
      `palmsense_connection_check`, and drops it.
  - `scripts/hf_login.py` signs this PC in to Hugging Face. Its window
    watches the clipboard and signs in when a new token is copied, so
    nothing is pasted. It also:
    - ignores text that was already on the clipboard;
    - refuses a read-only token;
    - prints only the account name;
    - clears the clipboard afterwards;
    - ignores Ctrl+C.

    Open it without `-NoExit`. The first version ended at a PowerShell
    prompt; the owner pasted the token there, and PowerShell printed it in
    its error, which reached the chat. At 14:58 the second version signed
    this PC in as `Mokhalil7` with a new Write token, `palmsense-deploy`.
    It is still to be checked on the tokens page that the leaked value
    was invalidated.
  - Tests: `scripts/test_deploy_huggingface.py` (12).

  Results: 137 backend, 39 scripts and 184 Flutter tests pass, plus the
  PowerShell tests; the analyzer is clean. Still to do (next steps, item 5):
  - the first upload and the Space settings;
  - an app build with the cloud address;
  - deciding whether to move the 2 accounts and 44 scans.

  The Docker image has not been built anywhere yet; there is no Docker on
  this PC.

  **The first upload (2026-10-31, 15:12) stopped at the Space.** Hugging
  Face answered 402 Payment Required: "Static Spaces are free for
  everyone, but hosting Gradio and Docker Spaces on free cpu-basic
  requires a PRO subscription."
  - The private code repository `Mokhalil7/palmsense-server` was created
    and holds the server files (revision 57e83e84).
  - No Space exists, and no Space secret was set.
  - The Read token `palmsense-space` was made, but its value was not kept.
    A new run needs it refreshed and copied again.

  The owner will not pay, so the server moves to **Vercel Hobby** (free,
  no card). The owner made the Vercel account (team `palmsense`) on
  2026-10-31. Two other options were set aside:
  - Hugging Face's free ZeroGPU Gradio Spaces: a Gradio app does not fit a
    REST server.
  - Render's free tier: 512 MB, a slow CPU, and about a minute to wake.

  Vercel's limits, and what was done about each (all on 2026-10-31):
  - Functions get 2 GB and 1 vCPU, and may run up to 300 s. `maxDuration`
    is set to 120.
  - A Python bundle is capped at 500 MB unzipped, and torch does not fit
    (on 2026-11-02 the CLI refused 229 MB as over its 225 MB maximum
    function size, so that is the real cap; see "On 2026-11-02"):
    - `backend_ai/model_files.py` now holds the model registry and the
      checkpoint loading, moved from `main.py`. It runs an ONNX copy with
      onnxruntime, and builds the four test-time views in NumPy, with the
      same steps as torchvision.
    - `main.load_ml_model` uses torch when it is installed, otherwise the
      `.onnx` files. `predict_image` now does the softmax and the average
      in NumPy for both.
    - `model_files.export_onnx` writes `<name>.onnx` and
      `<name>.onnx.json`, and refuses a copy whose answers differ. The
      real checkpoint matched within 7.5e-07.
    - `backend_ai/tests/test_model_files.py` (2) checks the NumPy views
      against torchvision at 7 sizes, and that the ONNX copy gives the
      checkpoint's prediction.
    - The venv gained onnxruntime 1.31.1, onnx 1.23.2 and onnxscript 0.7.2.
  - Request bodies are capped at 4.5 MB. `scan_cubit.dart` now picks
    photos at 1600 px at most, with JPEG quality 85.
  - Cold starts take a few seconds. `ApiConstants.wait(seconds)` adds 15 s
    for an https server, and the short timeouts in `auth_repository.dart`
    and `scan_repository.dart` use it.
  - A serverless host may not run the lifespan.
    `PALMSENSE_LOAD_MODEL_ON_IMPORT=1` loads the model with the module,
    and the lifespan then skips loading it again.

  `scripts/deploy_vercel.py` builds `.runtime/vercel/palmsense` (about
  170 MB) and runs Vercel CLI 65.9.0 through npx. The build holds:
  - the five server files and the ONNX model;
  - `api/index.py`;
  - `vercel.json`: region iad1, and every path rewritten to `/api/index`;
  - a pinned `requirements.txt` without torch.

  The script then links the project and sets the environment variables
  (the secrets through stdin, marked sensitive). It deploys with `--prod`
  and waits until `/health` reports `model_ready`. Tests:
  `scripts/test_deploy_vercel.py` (4).

  A copy of the build ran locally with torch blocked: `/health` answered
  200 with `model_ready`, and sign-up and a prediction on a 1.4 MB JPEG
  worked.

  **Live since 2026-10-31, 15:58: https://palmsense.vercel.app** (app
  address `https://palmsense.vercel.app/api/v1`).
  - The owner signed the CLI in as `mohamedkhalil2-9567`, Vercel team and
    project `palmsense`. The deployment also answers at
    `palmsense-palmsense.vercel.app`.
  - Vercel's FastAPI preset found the app in `api/index.py` (one function,
    `fastapi`, 105 MB, iad1). The first deployment also rewrote every path
    to `/api/index`, so the app answered `{"detail":"Not Found"}` to
    everything. The rewrite was removed and the deployment redone.
  - A live check with a throwaway account, deleted afterwards:
    - `/health` reported `model_ready` with EfficientNet-B3, and Groq
      photo analysis configured;
    - sign-up took 0.6 s;
    - a prediction on a 1.4 MB JPEG took 4.6 s from Cairo, upload
      included;
    - the history listed the scan, and the account was deleted.
  - Release APK built against it at 16:00:
    `C:\Users\TiTo\Documents\PalmSense-cloud.apk` (53.9 MB; also
    `build/app/outputs/flutter-apk/app-release.apk`). It is signed with the
    debug key, like earlier builds, so it installs over the current app. The
    owner installed it on their phone as an update. An update keeps the
    scan photos stored on the phone; an uninstall would delete them. The
    owner reported that sign-in and scanning work over the cloud.
  - At the owner's request, `scripts/copy_local_data_to_cloud.py` copied
    the PC's 2 accounts and 44 scans into Atlas (`palmsense_db`) at about
    16:10, and the live server's `/` then counted 2 users and 44 scans.
    How it copies:
    - Accounts keep their password hashes and old `uid` (as `_id`); a
      password still in plain text would be hashed first.
    - Sign-in sessions were not copied, so each phone signs in once more.
    - An account or scan already in the cloud is skipped, so running it
      again copies nothing twice.
    - Scans with no owner or id are skipped.
    - It prints counts only.

    Tests: `scripts/test_copy_local_data_to_cloud.py` (2), on mongomock.
    The JSON files on the PC are unchanged and still back the local
    server.
  - The private Hugging Face repository `Mokhalil7/palmsense-server` from
    the failed attempt is unused and can be deleted by the owner.
- **App name and icon (2026-10-31).** The owner asked for a more
  professional look on the phone, and approved a preview. Before, the
  launcher showed "palmsense_app" with Flutter's default icon.
  - `AndroidManifest.xml` now says `android:label="PalmSense"`.
    `MaterialApp.title` already said PalmSense.
  - The icon is the login screen's leaf (`Icons.eco`) in white on the
    header gradient (#1E5E38 to #2E7D4F). `scripts/make_app_icon.py` draws
    the legacy `mipmap-*/ic_launcher.png` and the adaptive foreground
    `mipmap-*/ic_launcher_foreground.png` from Flutter's Material Icons
    font. `mipmap-anydpi-v26/ic_launcher.xml` (with a monochrome layer for
    themed icons) and `drawable/ic_launcher_background.xml` (the gradient)
    are hand-written.
  - `aapt dump badging` on the new release APK shows label PalmSense and
    the adaptive icon. It was copied over
    `C:\Users\TiTo\Documents\PalmSense-cloud.apk` at 16:18, still pointed
    at Vercel.
  - The applicationId is still `com.example.palmsense_app`. Changing it
    would make a separate app that cannot update the installed one.
- **Home and bottom bar, after the supervisor's review (2026-10-31).** She
  found two things repeated. "Start New Scan" was both a Home card and the
  bar's Scan item. The recent scans were both on Home and in Profile's Scan
  History. The owner chose this fix:
  - `AppBottomNavBar` now reads Home, Library, **Scan**, Assistant,
    Profile. Scan is a filled green circle (48 dp, key `nav-scan`) in the
    middle, and the other labels line up with its label (the bar is about
    80 dp tall). It is the only way to start a scan.
  - Home (`DashboardScreen`) lost its scan card and its Recent Scans list,
    and no longer takes `onStartScan`. Tapping its "Total Scans" figure
    opens Scan History.
  - Home still shows the history's failure notice, with Retry, because its
    numbers come from the history. It does not show the loading notice.
  - The scan list itself lives only in Profile, Scan History.
  - Tests: `test/recent_scans_test.dart` now checks these behaviours
    through the history screen, and `test/bottom_nav_test.dart` (1) checks
    the order, the centered button and the taps. 178 Flutter tests pass,
    and the analyzer is clean.
  - `C:\Users\TiTo\Documents\PalmSense-cloud.apk` was rebuilt at 16:37
    with this (cloud address, PalmSense name and icon).
- **More review fixes, and two Home cards (2026-10-31, owner-approved).**
  - Home's avatar showed only the initials ("T") even with a profile photo.
    It now shows the photo, like Profile does (key `home-avatar`).
  - "AI explanation of this photo" is now **"Visual analysis of this
    photo" / "التحليل البصري للصورة"**, because the supervisor disliked the
    old name. The unavailable messages, the retry button ("Retry analysis")
    and the comparison panel's note use the new name too. The
    description still says the text is automatic and not a diagnosis.
  - `lib/presentation/dashboard/home_cards.dart` adds two Home cards below
    the weather:
    - **Farm Health / صحة مزرعتك** counts the last 30 days of scans by
      predicted class, with a colored bar and percentages, most frequent
      first. It notes these are model results, not confirmed diagnoses.
      It shows nothing until the history has loaded.
    - **Tip of the day / معلومة اليوم** shows one Library
      prevention-and-control step a day, in turn, with "Read about <entry>"
      opening that Library entry. Its text is the Library's own. It was
      named a tip, not advice, so it is not mistaken for a repeat of the
      weather card's advice.
  - The supervisor's duplication concern was weighed: an "Ask the
    assistant" card was dropped, because the bar already has Assistant.
  - `backend_ai/assistant.py` now describes the new Home, the centered Scan
    button and the new name. Its labels include Farm Health and Tip of the
    day. The instruction is 10,549 characters. With the owner's go-ahead,
    this was deployed to Vercel at about 17:05. Live check: asked in Arabic
    where the recent scans are and what Home shows, it named Scan History in
    Profile, Farm Health and Tip of the day. The live server counted 2
    accounts and 46 scans. Asked in English "What is the visual analysis on
    the result screen?", it twice answered in Arabic. "What does the Home
    screen show?" got an English answer that named the new cards, so the
    slip seems tied to that phrase (the Arabic label list). It was left
    as it is.
  - Tests: `test/home_cards_test.dart` (5), plus an avatar test. Home
    totals are found inside the Total Scans figure, since Farm Health also
    shows counts. 184 Flutter tests and 137 backend tests pass, and the
    analyzer is clean. The APK in Documents was rebuilt at 16:58 and is
    not installed yet.

## On 2026-11-02

- **Lojy's delivery.** It arrived over WhatsApp in `Downloads\Documents`
  and was moved to `C:\Users\TiTo\Documents\PalmSense-from-lojy-2026-11-02\`.
  WhatsApp had added `.zip` to the `.pth`/`.pt` names, because a
  `torch.save` file is itself a zip; the real names were restored. Contents:
  - `palmsense_vit.pth` (327 MB, torchvision `vit_b_16`, `accuracy` 91.83,
    `f1` 91.01), `palmsense_yolo11.pt` (Ultralytics `yolo11n-cls`) and
    `palmsense_cnn_svm.joblib` (ResNet-50 features plus an sklearn SVM).
  - `models.ipynb` and `prepare_dataset.py`, copied to
    `training/paper_models.ipynb` and `training/prepare_dataset.py`.
  - Her `main.py`, renamed `main.py (her server - do not use).py`: an old
    server (localhost MongoDB, no sign-in tokens, no cloud, no assistant).
    It was not used. Also her `requirements.txt` and her own test
    `users_db.json`/`scans_db.json`.
- **Why the models changed.** Lojy explained that these three are the
  models the team's paper describes, not the EfficientNet-B3 that ran
  before, and that she dropped Rachis Blight because the models kept naming
  it as another class. The owner then said to handle the whole switch. So
  the server now runs the three models and shows their average; the app
  also shows each model's own answer.
- **Conversion** (`scripts/convert_paper_models.py "<Lojy's folder>"
  "<final dataset>"`). The pickles were audited first: their imports were
  read without loading them, the `.pth` was loaded with
  `weights_only=True`, and Python ran with `-I`. Each model became ONNX in
  `backend_ai/models/` and was compared with the original on 15 dataset
  photos per class:
  - ViT: exported, then int8-quantized to 87.7 MB (from about 330 MB).
    The ONNX export matches within 2e-6. The int8 file picked the same
    class as the original on all 60 photos; probabilities moved 0.7
    points at the median and 15.4 at most (one photo moved over 5).
  - YOLO: Ultralytics' own ONNX export (6.2 MB), within 1e-6 of
    `ultralytics.predict`, same class on all photos. Its head still has 5
    classes, including `Rachis_Blight`; `aligned()` in `model_files.py`
    drops that class and rescales the rest.
  - CNN + SVM: ResNet-50 features plus the SVM through skl2onnx (12.9 MB).
    The features file stores its weights as float16 (47.0 MB instead of
    94.0), each followed by a Cast that onnxruntime folds back to float32
    when it loads the file (`half_weights()` in the converter). Against the
    originals: same class on all photos, probabilities within 0.24 points
    of `predict_proba`.
  - `models.json` lists the files, classes, reported numbers, source
    SHA-256s and the checks. On the sampled dataset photos (training
    photos, so not an accuracy figure) the right folder was picked 96.7%
    (ViT), 96.7% (YOLO) and 88.3% (CNN + SVM) of the time.
  - Packages added to `.venv-ai` for the conversion only: ultralytics
    8.4.197, scikit-learn 1.6.1, skl2onnx 1.20.0. The server needs none
    of them, nor PyTorch.
- **Server** (`backend_ai/model_files.py`, `main.py`):
  - `load_models()` reads `models.json`; `probabilities()` gives each
    model's 4 probabilities. The input is the notebook's test transform:
    `Resize((224, 224))` + ImageNet Normalize for the ViT and the CNN, and
    Ultralytics' short side 224 + center crop for YOLO. The old four-view
    averaging and the Black Scorch logit shift are gone.
  - The result is the equal-weight average. `/predict` also returns
    `individualPredictions` (each model's class and confidence), and the
    saved scan keeps it.
  - Apps from before this change refuse a result without five classes, so
    the server adds `7. Rachis Blight` at 0% (`APP_CLASSES`). The new app
    accepts 2 to 5 classes and hides 0% rows.
  - The old checkpoint was moved to
    `.runtime/model-archive/palmsense_fungal_model-efficientnet-b3.pth`.
    `scripts/evaluate_expert_photos.py` still tests that archived model,
    not the app.
- **App:** `ScanModel.modelAnswers` (`ModelAnswer`, from
  `individualPredictions`) and a result-screen card "Each model's answer"
  / "إجابة كل موديل" (key `model-answers`, with a listen button). Older
  scans have no answers and show no card.
- **Assistant:** its facts now say three models, four classes and their
  average; Rachis Blight is no longer predicted but can appear in older
  scans; the latest scan's line lists each model's answer. The instruction
  is 10,878 characters.
- **Checks:** 141 backend, 39 scripts and 190 Flutter tests pass; the
  analyzer is clean. The Vercel folder was built into a scratch place and
  run with only its own packages: no PyTorch was imported, the 3 models
  loaded in about 3 s, and a photo took about 0.2 s.
  `test_timeout_covers_response_body_and_closes_it` (a 50 ms deadline)
  failed while a Gradle build was loading the PC and passed on its own
  afterwards.
- **Size.** The first upload (after the owner's "ارفع") was refused: the
  Vercel CLI reported a 229.07 MB bundle against its 225 MB maximum
  function size. Production stayed on the old deployment, checked with
  `vercel inspect` and `/health`. The ResNet-50 weights were then stored
  as float16 (see Conversion); on 160 dataset photos that copy picked the
  same class as the float32 one, probabilities within 0.31 points. The
  models are now 153.8 MB, and `deploy_vercel.py` stops before uploading
  when they pass 190 MB (`MAX_MODELS_MB`). Tests: 141 backend and 41
  scripts (with `scripts/test_convert_paper_models.py`).
- **Deployed at 12:20** with the owner's "ارفع": deployment
  `dpl_CH6uof4VhseRj1ZPyJDMSueC8BxH`
  (palmsense-14q3ck5gv-palmsense.vercel.app) became production (replaced
  on 2026-11-03 by the assistant update, next section). Live checks:
  `/health` lists the three models, `/` lists the four classes and
  MongoDB with 2 accounts and 46 scans. A live prediction was not tried
  (`/predict` needs a signed-in account). The previous production,
  `dpl_Bdd9ZZTmRvwaQVrVJvtTNLP4k4rr`
  (palmsense-6cx6nz2g7-palmsense.vercel.app, the EfficientNet-B3), can be
  restored from `.runtime\vercel\palmsense` with
  `npx --yes vercel@65.9.0 rollback palmsense-6cx6nz2g7-palmsense.vercel.app`.
- **App:** `C:\Users\TiTo\Documents\PalmSense-cloud.apk` was rebuilt at
  12:00 (56.7 MB) with the "Each model's answer" card, and installed on
  the owner's SM-A736B over USB at 12:35 (`adb install -r`, data kept).
  The owner's 12:32 scan, opened from Scan History, showed Black Scorch
  70.7%, four probability rows (no Rachis Blight row) and the new card:
  ViT Black Scorch 74.5%, YOLO11 Black Scorch 99.5%, CNN + SVM Leaf Spots
  43.7%. An older scan's screen and the Arabic screens were checked on
  2026-11-03 (next section). Older installed apps keep working with the new server (they show Rachis
  Blight at 0% and no card).
- **A wrong answer the owner noticed (16:12).** The owner's other 12:32
  test photo, a green ornamental palm frond from GetBusyGardening.com (not
  a date palm), came out Fusarium Wilt 59.3%: ViT Healthy 70.3%, YOLO11
  Fusarium Wilt 98.5%, CNN + SVM Fusarium Wilt 67.5%. The prediction check
  said the visible signs do not match. The old model also said Fusarium
  Wilt (68%) for that photo. A sheet of 8 evenly spaced dataset photos per
  class suggests why: Healthy (2,392 photos) are close-ups of one green
  leaflet, mostly on a plain background, while Fusarium Wilt (210) are
  whole dry fronds seen from a distance. The models may have learned the
  framing rather than the disease. Lojy should add whole-frond healthy
  photos and close-up Fusarium photos. No weights were changed for one
  photo.
- **Not established:** the notebook's numbers are not independent.
  `prepare_dataset.py` splits 70/15/15 at random, ignoring
  `duplicates.json`; the notebook saved no outputs; its table sets YOLO's
  macro F1 to `yolo_acc - 0.8` and its latency to a fixed 4.5 ms. Lojy
  should send measured per-class results on a duplicate-free split before
  the paper uses them. Ultralytics (YOLO) is AGPL-3.0 licensed.

## On 2026-11-03

- **A warning when the models disagree.** The owner asked for it after the
  wrong answer above. When the saved answers name more than one class
  (`ScanModel.modelsDisagree`), the result screen shows a box above the
  prediction (key `models-disagree-warning`, listen card
  `models-disagree`): the models disagree on this photo, each model's
  answer is below, do not rely on the result alone, and ask an
  agricultural specialist before any treatment. It states what the models
  answered; it is not a measured uncertainty, so the bar color and the
  numbers are unchanged (see `prediction_color.dart` and
  docs/MODEL_ACCURACY_REVIEW.md, item 6). Scans from before 2026-11-02 have no
  answers and show no box. The box needs no server change.
- **The assistant knows about it.** The owner said to do it. `INSTRUCTION` in `backend_ai/assistant.py` now has one bullet for
  both warnings at the top of the result screen; two other sentences were
  shortened so it stays under the 11,000-character test (10,990 at that
  upload; see the sharper wording below). New tests check the
  bullet and that the result screen still has both warnings. All 142
  server tests pass. Compared with the upload of 2026-11-02 12:20, only
  `assistant.py` changed (models and other code are the same).
- **Deployed at 11:18** with the owner's "ارفع": deployment
  `dpl_7vrjBRS6yUBh8ybUyUkevcAqX8G4`
  (palmsense-d9xd4pgea-palmsense.vercel.app) became production (replaced
  at 21:46, below). Live checks:
  `/health` lists the three models, `/` lists the four classes and MongoDB
  with 2 accounts and 48 scans. At 21:38 the owner asked the live assistant
  on the phone what "the models disagree" means. Its answer was right on what
  to do (do not rely on the result alone, ask an agricultural engineer before
  any treatment, the warnings are at the top of the result screen), but it
  said each model predicted a different disease: one differing model is
  enough, and its answer may be Healthy. The previous production,
  `dpl_CH6uof4VhseRj1ZPyJDMSueC8BxH`, can be restored from
  `.runtime\vercel\palmsense` with
  `npx --yes vercel@65.9.0 rollback palmsense-14q3ck5gv-palmsense.vercel.app`.
- **Sharper wording, deployed at 21:46.** After the owner's question at
  21:38 (the owner said to fix it), the warnings bullet says the models
  disagree when "not all chose the same class, e.g. two say a disease and
  one says Healthy". To stay under 11,000 characters (10,992 now; the next
  addition must shorten something too), three sentences were shortened
  without changing their facts: confidence is not the damaged share of the
  leaf, the chat is not kept, and the visual-analysis retry. The
  instruction fact test now ignores line wrapping. All 142 server tests
  pass. Uploaded with the owner's "ارفع": deployment
  `dpl_BuxojDcYvoDqbnvvk9fExNbtb7aL`
  (palmsense-5f5fr4wz5-palmsense.vercel.app) became production (replaced
  at 22:19, below); `/health` and
  `/` show the same three models, four classes, 2 accounts and 48 scans.
  At 21:55 the owner asked again in a new conversation: the answer now says
  each model predicted a different class ("class", no longer "disease"),
  so "each" is still imprecise; the advice is right.
  The 11:18 upload can be restored from `.runtime\vercel\palmsense` with
  `npx --yes vercel@65.9.0 rollback palmsense-d9xd4pgea-palmsense.vercel.app`.
- **Clearer still, deployed at 22:19.** The owner said to do what I judge
  right. "Not all chose the same class" was read as "each chose a different
  class", so the bullet now says it positively: "at least one model chose
  a different class, e.g. two say a disease, one says Healthy". "Worked
  out" was dropped from Home's fungal-risk note to stay at 10,992
  characters. All 142 server tests pass. Uploaded with the owner's
  "ارفع": deployment `dpl_DkZEyjh18FkYd86JbpeLQuZAhnX2`
  (palmsense-4yvxrmlqt-palmsense.vercel.app) became production (replaced
  at 22:57 by the block fact, below); `/health` and
  `/` are unchanged (three models, four classes, 2 accounts, 48 scans).
  At 22:29 the owner asked in a new conversation: "at least two models
  predicted a class different from the third" (true of every disagreement
  among three models), the advice, and that each model's answer is on the
  result screen. Correct, so left as is. The 21:46 upload can be
  restored from `.runtime\vercel\palmsense` with
  `npx --yes vercel@65.9.0 rollback palmsense-5f5fr4wz5-palmsense.vercel.app`.
- **Remote Control:** the owner continues this conversation from the
  Claude mobile app while away from the laptop. The laptop's Windows sleep
  and hibernate timers are "Never"; a closed lid or lost internet would cut
  the link. Phone checks over USB are not possible while the owner is out.
- **Checks:** 195 Flutter tests pass, including new ones for the box
  (English, Arabic, listen button, no box when the models agree or for
  older scans) and for `modelsDisagree`; `flutter analyze --no-pub`
  reports no issues; the 29 assistant tests still pass.
- **On the phone (00:29-00:33).** `PalmSense-cloud.apk` was rebuilt
  (release, `PALMSENSE_API_URL=https://palmsense.vercel.app/api/v1`,
  56,652,443 bytes) and installed with `adb install -r` (data kept). The
  2026-11-02 12:32 Fusarium Wilt 59.3% scan shows the box above the
  prediction, in English and in Arabic, and its Arabic "إجابة كل موديل"
  card is right. The 12:32 Black Scorch scan shows it too (CNN + SVM said
  Leaf Spots). The older 2026-10-31 16:39 scan (old model) shows no box, no
  answers card, and its five probability rows (Rachis Blight 1.4%). The
  app's language was switched to Arabic for the check and back to English.
- **Block choice when scanning.** After a review of what is missing, the
  owner chose this. The sheet the Scan button opens (`ScanSourceSheet` in
  `main_shell.dart`) shows "Palm's block" / "كتلة النخلة" above Camera and
  Gallery when Farm Details has more than one block. The names come from
  `UserModel.blockLabels` (Block A, Block B, ... Block Z, Block AA; at most
  `maxBlockChoices`, 100, against a mistyped count). The choice stays in
  `ScanCubit.blockLabel` for the next scans of the session and falls back
  to Block A when the farm no longer has that block; with one block there
  is no choice and scans go to Block A as before. The server already saved
  `blockLabel`, so it is unchanged. The assistant's block fact now
  describes the choice (10,977 characters), and an `AppKnowledgeTests` test
  checks the sheet still has it. Checks: 202 Flutter tests (new
  `scan_block_test.dart`, and a request test in `scan_flow_test.dart`),
  `flutter analyze` clean, 143 server tests. The assistant fact was
  uploaded at 22:57 with the owner's "ارفع": deployment
  `dpl_uCkqPDznb375USYXvvqPpqUfPLUB`
  (palmsense-owq9l551a-palmsense.vercel.app) became production (replaced
  at 23:37 by the unified names, below); `/health` and
  `/` are unchanged (three models, four classes, 2 accounts, 48 scans).
  The 22:19 upload can be restored from `.runtime\vercel\palmsense` with
  `npx --yes vercel@65.9.0 rollback palmsense-4yvxrmlqt-palmsense.vercel.app`.
  On the phone (22:49-22:56): `PalmSense-cloud.apk` was rebuilt (release,
  cloud address; 56,652,443 bytes, the same size as before because of page
  alignment, but its `libapp.so` has the new "Palm's block" text) and
  installed with `adb install -r`. In Arabic the sheet shows "كتلة النخلة"
  with Block A to Block F (the owner's Farm Details has 6 blocks); Block B
  stayed selected after the sheet was closed and opened again, and it was
  set back to Block A. At 23:00 the owner scanned with Block C (the
  2026-11-02 12:32 photo again, Black Scorch 70.7%, models disagree): the
  result screen and Scan History show "Block C · 2026-11-03 23:00", older
  scans still show Block A, and Home and Profile count 41 scans.
- **One Arabic name per class.** The owner said yes to unifying the names
  (caution 14). The result screen, Scan History and Home now share one name
  per class: سليم حسب توقع الموديل (the result screen and its
  unsuitable-photo warning said سليمة), تبقعات الأوراق, اللفحة السوداء,
  ذبول الفيوزاريوم and لفحة محور السعفة (History said لفحة العرق الوسطي).
  Each disease's Library title now starts with that name, so searching a
  result's name finds its entry: اللفحة السوداء (المجنون) (was
  مرض التفحم الأسود (المجنون)), ذبول الفيوزاريوم (was الفيزاريوم) and
  لفحة محور السعفة (عفن الجريد) (was عفن الجريد (لفحة العرجون); العرجون is
  the bunch stalk, not the rachis the entry describes). Home's humid-weather
  advice now names (تبقعات الأوراق واللفحة السوداء) instead of
  (تبقع الأوراق والعفن الأسود). The assistant has one name per class
  (`_HISTORY_NAMES` removed; 10,798 characters), and a new
  `AppKnowledgeTests` test checks that each disease's Library title starts
  with it. Checks: 202 Flutter tests, `flutter analyze` clean, 144 server
  tests. On the phone (23:25-23:27): `PalmSense-cloud.apk` was rebuilt
  (its `libapp.so` has the new Library and advice names and none of the
  old ones) and installed with `adb install -r`. In Arabic, Home's advice,
  Farm Health and the Library titles show the new names; the language was
  set back to English. The assistant's names were uploaded at 23:37 with
  the owner's "ارفع": deployment `dpl_8eVNsUhyyG1zkYRTgq3dLfXZS9kv`
  (palmsense-5vk8kcuu1-palmsense.vercel.app) became production (replaced
  on 2026-11-04 at 00:22, below); `/health` and
  `/` show the three models, four classes, 2 accounts and 49 scans (the
  owner's Block C scan is the new one). The 22:57 upload can be restored
  from `.runtime\vercel\palmsense` with
  `npx --yes vercel@65.9.0 rollback palmsense-owq9l551a-palmsense.vercel.app`.

## On 2026-11-04

- **The owner's four test photos (00:05-00:06, all Block A),** opened on
  the phone at 00:07-00:10:
  - A black photo: Healthy 39.2% (ViT Fusarium Wilt 43.5%, YOLO11 Healthy
    70.4%, CNN + SVM Fusarium Wilt 60.3%). The red unsuitable-photo box and
    the models-disagree box both showed.
  - The ornamental palm of 2026-11-02 again: Fusarium Wilt 59.3%, with the
    same three answers as before.
  - A broad non-palm leaf with orange rust-like spots: Black Scorch 43.6%
    (ViT Fusarium Wilt 54.4%, YOLO11 Black Scorch 84.7%, CNN + SVM Fusarium
    Wilt 53.3%). The photo check said the signs do not match; nothing said
    it is not a date palm leaf.
  - Fan-shaped leaflets with dark brown dead tips: Black Scorch 58.8% (ViT
    Black Scorch 66.4%, YOLO11 Leaf Spots 75.9%, CNN + SVM Black Scorch
    86.3%); the photo check said some signs match.
  In two of them the average outvoted the majority: two models chose
  Fusarium Wilt, but one very sure model made Healthy or Black Scorch the
  average. The models always choose one of the four classes; only the photo
  analysis can call a photo unsuitable, and it did not check that the plant
  is a date palm (next bullet).
- **A warning when the photo is not of a date palm.** The owner said to do
  all I can and leave retraining to Lojy. The photo description
  (`photo_analysis.py`) now also answers `datePalm` (yes, no or uncertain):
  no only when the photo clearly shows another kind of plant or no plant,
  uncertain when in doubt, such as close-ups of leaflets. It is required in
  both report schemas; descriptions saved before have none. The app
  (`PhotoAnalysis.notDatePalm`) then shows a red box above the prediction
  ("This photo does not look like a date palm..." / "لا تبدو هذه الصورة
  لنخلة تمر..."), greys the bar and hides the disease description, unless
  the photo is already unsuitable. The assistant's warnings bullet and the
  farmer data ("photo not of a date palm") include it (10,931 characters).
  The models still answer one of the four classes; a real "not a palm"
  answer needs Lojy to train them with other plants. Checks: 206 Flutter
  tests, `flutter analyze` clean, 146 server tests. `PalmSense-cloud.apk`
  was rebuilt (its `libapp.so` has the new warning) and installed at 00:19;
  it opened Home with 45 scans. The server part was uploaded at 00:22 with
  the owner's "ارفع": deployment `dpl_DJnDjPgcJfHTgyjVTC5KhCvpUJ1w`
  (palmsense-50nv6y1bo-palmsense.vercel.app) is production; `/health` and
  `/` show the three models, four classes, 2 accounts and 53 scans. The
  2026-11-03 23:37 upload can be restored from `.runtime\vercel\palmsense`
  with `npx --yes vercel@65.9.0 rollback palmsense-5vk8kcuu1-palmsense.vercel.app`.
  At 00:26 the owner scanned the rust-spotted leaf again: the red "does not
  look like a date palm" box showed above the prediction (Black Scorch
  43.6%, grey bar), with the models-disagree box. Saved descriptions keep
  their old answer. At 00:28 the owner scanned the fan-shaped palm photo
  with dark dead tips again: its description called it palm fronds and no
  such box showed (only models-disagree; Black Scorch 58.8%, amber bar). A
  close-up of green date palm leaflets was not scanned again.
- **The expert-photo test now tests the app's models.** The owner said
  yes. `scripts/evaluate_expert_photos.py` no longer loads the archived
  EfficientNet-B3 with PyTorch: it loads `backend_ai/models` through
  `model_files.load_models` (`--models` picks another folder), runs each of
  the three models on every photo the app's upload checks accept, and
  scores their equal-weight average exactly as `predict_image` does (a test
  compares the two). The report adds each model alone and the accuracy when
  the three agree versus disagree (when the app warns); the old pipelines
  and the Black Scorch adjustment section are gone. Rachis Blight photos are
  reported with "Other", not scored, because the models do not know it.
  `model_test_photos/README.md` says so. Tests: 10 in
  `scripts/test_expert_photo_evaluation.py` (no PyTorch now), 42 script
  tests in all. A run with the real models on 5 made-up colour photos in the
  scratchpad finished and wrote the report; its numbers mean nothing. No
  expert photos exist yet.
- **Documents in one place.** The owner asked to gather the project's
  documents, zip them and remove what is not needed. `LOCAL_SETUP.md`,
  `MODEL_ACCURACY_REVIEW.md`, `MODEL_WORK_NOTES.md` and
  `PHOTO_ANALYSIS_SETUP.md` moved to `docs/`; `README.md` and this file stay
  in the root. Every path naming them was updated (README, this file,
  `scripts/start-local-ai.ps1`, a comment in `prediction_color.dart`). The
  old EfficientNet-B3 notebook moved from `backend_ai/models.ipynb` to
  `training/old_efficientnet_b3_models.ipynb`. The deploy and share-zip
  tests still pass (20). `C:\Users\TiTo\Documents\PalmSense-docs-2026-11-04.zip`
  (61 KB) holds README, this file, `docs/` and `model_test_photos/README.md`;
  they were searched for key shapes and email addresses first (none).
  `SETTINGS_PERSISTENCE_REVIEW.md` is left out: its findings were fixed on
  2026-10-26 or are cautions 1 and 4. Proposed for deletion, waiting for the
  owner: that file, the empty `torchinductor_TiTo/` folder, and in Lojy's
  delivery folder her old server (`main.py (her server - do not use).py`),
  her `requirements.txt` and her test `users_db.json` / `scans_db.json` (not
  opened).

## Known bugs and cautions

1. **Email rename needs backend support before it is re-enabled.** It needs a
   server endpoint that renames the user and their scan rows together, then a
   device-session rename, before Edit Profile allows email changes again.
2. **Profile/farm saves are confirmed (fixed 2026-10-26).**
   `AuthRepository.updateProfile` throws `ProfileSaveException` unless the
   server answers 200 with `"status": "success"`; `AuthCubit.updateProfile`
   returns a bool and changes local values only after that. Both forms wait,
   show progress, say "saved" only on success, and stay open with an error
   otherwise. `UserModel.totalPalmCount` is loaded from the server at sign-in
   and session restore, pre-fills Farm Details, and a blank palm count or
   block count is not sent (unchanged) instead of saving 0 or 1. Counts accept
   "1,240" and Arabic-Indic digits. Tests: `test/profile_save_test.dart`. The
   backend does not yet reject negative counts.
3. **Avatar path fixed (2026-10-26):** see "Profile picture per account"
   above.
4. **Offline profile fields use placeholders.** The local session stores email
   and name, not the farm profile. `app_router.dart` can fall back to “Main
   Grove,” Egypt, and default counts while the server is unavailable. This does
   not prove that server data was erased.
5. **History list is scoped to its account (fixed 2026-10-26).**
   `GET /api/v1/scans` in `backend_ai/main.py` returns only rows whose
   `userEmail` matches the requested email; rows saved without an owner stay
   in the database but are no longer shown to anyone, and a request without an
   email gets HTTP 400 instead of every scan. Tests are in
   `backend_ai/tests/test_api.py`. Since 2026-10-28 scan delete,
   photo-analysis and prediction-check also check the owner, and every
   account request needs the account's sign-in token (see "Sign-in tokens"
   above).
6. **Home's first counter is now labelled “Total Scans” / “إجمالي الفحوصات”.**
   It was “Scans Today” but counted every saved scan (24 shown on the phone
   while all scans were from 2026-10-17 to 2026-10-25). The count is unchanged
   and matches the all-scans “Healthy” share. The backend still saves
   zone-less UTC (`datetime.utcnow()` in `backend_ai/main.py`). Since
   2026-10-26 the app reads it as UTC (`ScanModel.savedAt`, from `createdAt`
   or `dateLabel` + `timeLabel`) and shows the phone's local date and time on
   Home, History and Results (`localDateLabel`/`localTimeLabel`). A per-day
   count could use `savedAt`.
7. **Classifier accuracy is not established by the notebook's high score.**
   `docs/MODEL_ACCURACY_REVIEW.md` records 3,500 unique dataset images, 149 duplicate
   files, possible train/evaluation overlap and label/source concerns. The
   previous evaluation is not independent field accuracy. Do not retrain or
   report the notebook's near-99% result as real-world performance. Next
   meaningful evaluation needs independently sourced, expert-reviewed date-palm
   photos and per-class precision/recall/confusion matrix. The tool for that
   is ready (`scripts/evaluate_expert_photos.py`, see 2026-10-27; it tests
   the paper's models since 2026-11-04); it has not been run on real expert
   photos.
   This was written about the EfficientNet-B3, now archived. Since
   2026-11-02 the paper's models run; the same caution applies to them (see
   "Not established" under "On 2026-11-02"). Their training folder names
   (`Black_Scorch`, `Fusarium_Wilt`, `Healthy`, `Leaf_Spots`) are mapped to
   the names the app, server and assistant know by `CLASS_NAMES` in
   `backend_ai/model_files.py`. The old four-view averaging and the Black
   Scorch logit shift were removed with the old model.
8. **Photo explanations can fail intermittently.** Provider malformed JSON and
    HTTP 429 limits have occurred. The UI keeps the prediction and requires a
    manual retry after the shown cooldown. A provider key or paid plan is not a
    substitute for classifier accuracy.
9. **Remaining physical-device checks:** sign-in while the history endpoint
    fails (Home should open once) and a truly empty account. USB/ADB or Flutter
    VM disconnects have happened; `Lost connection to device` alone does not
    prove the app crashed.
10. **Sign-in tokens exist since 2026-10-28; what they do not cover.** Before
    that, knowing an email was enough to read, change or delete an account.
    Now every account request needs that account's token (see "Sign-in
    tokens" above). Still open: the token sits in SharedPreferences rather
    than the Android keystore, and the app does not react to a token that
    ends while it is open. Failed sign-ins are limited to 5 per email in 15
    minutes (see above), but the count lives in memory, so on Vercel each
    running copy of the server keeps its own count and loses it when that
    copy stops. The cloud app uses HTTPS; plain HTTP is left only for local
    debug builds over USB. (Corrected 2026-11-03: this caution still said
    sign-ins were not limited and the link was plain HTTP.)
11. **An old WeatherAPI key was hard-coded in Dart** (`weatherApiKey` in
    `lib/core/constants/api_constants.dart`, with the unused
    `weatherRealtime` / `weatherForecast` / `weatherAlerts` URLs). Nothing
    used it, since weather comes from the backend's Open-Meteo proxy, and it
    was removed on 2026-10-28; the source no longer contains it. The
    SM-A736B got a build without it on 2026-10-30, and `app-debug.apk` was
    rebuilt then too. `build/app/outputs/flutter-apk/app-release.apk`
    (2026-10-26) and any copy installed elsewhere still have it, so the owner
    should revoke that key in the WeatherAPI account. The
    `cdn.weatherapi.com` links in `backend_ai/main.py` are public weather
    icons and need no key. On 2026-11-04 the owner opened two WeatherAPI
    dashboards, with two Google accounts; signing in with Google had just
    created both (on 2026-11-03 UTC, trials with unused keys). Neither made
    the old key, which existed before 2026-10-26. Whoever created that older
    account (probably whoever wrote the first version of the app) must press
    Regenerate there. `build/app/outputs/flutter-apk/app-release.apk` was
    rebuilt from the current source on 2026-11-03 and 2026-11-04, so only
    copies of older builds installed or shared elsewhere may still hold it.
12. **Assistant check, 2026-10-30; fixed and checked again 2026-10-31.**
    On 2026-10-30, 16 questions were asked to the live assistant (Groq
    `qwen/qwen3.8-27b`) with a made-up farmer (12 scans, 2 blocks, humid
    weather), not a real account.
    - **Right:**
      - How to scan, and what confidence means.
      - The latest and the first scan times.
      - Humid-weather risk, with the dose left to a specialist.
      - No forecast in the app, and no pesticide doses.
      - Sharing results, changing the password and notifications do not
        exist, and it said so instead of inventing them.
      - Off-topic questions and an attempt to make it drop its rules were
        refused.
      - Field accuracy is unknown.
    - **Wrong:**
      - It compared blocks wrongly (it said 3 and 3 where the listed scans
        give 4 and 3).
      - It counted 2 scans "this week" where there were 3 or 4, and gave a
        date with no scan.
      - It refused Bayoud as off-topic, because only the five classes are in
        its facts and not the Library's seven entries.
      - Several Arabic replies had misspelled or invented words. Examples:
        "الباندول" for the profile, "لفة سوداء" and "لغطا". MSA and Egyptian
        dialect were mixed.
    - **After the fixes (2026-10-31, see "On 2026-10-31"):** the same 16
      questions and 4 new ones (the latest photo's explanation, Khamedj,
      changing the email or picture, Home's "Healthy" figure), with the same
      made-up farmer, whose latest scan now also had probabilities, an
      explanation and a comparison reason.
      - Now right: "this week" (3 scans in the last 7 days, 2 with a disease
        prediction, as in the data), Bayoud, and all 4 new questions. The
        other original answers stayed right.
      - The block question first said that every scan is "Block A" (the new
        fact) and ignored the made-up farmer's two blocks. The fact now says
        to compare the per-block counts when there are several blocks.
        Asked again, it compared them correctly (Block B: 4 of 4 scans with
        a disease prediction; Block A: 4 of 8), and with every scan under
        "Block A" it said blocks cannot be compared yet.
      - "What was my very first scan?" gave only the time, as before. The
        summary now describes the first scan; asked again, it gave the time,
        block, class and confidence.
      - Arabic: Modern Standard Arabic throughout, with the app's own words
        (فحص، الكاميرا، المعرض، سجل الفحوصات، كتلة) and none of the invented
        words seen before. Small slips remain, such as "فحوصتين", and
        "الري بالتنقيط العلوي" for overhead irrigation.
      - Each question used 3,510 to 3,596 prompt tokens and 37 to 94 reply
        tokens. At one question every 28 s no rate limit was hit, but the
        minute budget left fell to about 1,100 of 8,000.
    - **Model:** a stronger model or provider for Arabic is the owner's
      choice (key and quota).
13. **Every scan was saved as "Block A" (found 2026-10-31; the scan sheet
    asks for the block since 2026-11-03).** The scan flow sent an empty
    `blockLabel` (`ScanCubit` called `ScanRepository.predictLeaf` without
    one), and FastAPI 0.143 treats an empty form field as missing, so
    `/api/v1/predict` saved its default `Form("Block A")`. Every scan from
    the app therefore showed "Block A" in History and on the result screen,
    whatever block the palm was in. Since 2026-11-03 the sheet sends the
    chosen block when the farm has more than one (see "Block choice when
    scanning" under "On 2026-11-03" for what is installed and uploaded).
    Older scans, and scans from older app builds, stay "Block A".
14. **One class, several Arabic names (found 2026-10-31; unified
    2026-11-03).** The result screen (`_name` in `results_screen.dart`),
    Scan History and Home (`ScanModel.classifierDisease`), the Library
    (`mock_data.dart`) and Home's weather advice used different names for
    the same class. Since 2026-11-03 they share one name per class (see "One
    Arabic name per class" under "On 2026-11-03"). When a name changes,
    `AppKnowledgeTests` fail until `assistant.py` matches.

## Who does what next (2026-11-04)

The owner asked for this split once everything Claude could do alone was
done.

- **The owner:**
  1. Give the doctor `C:\Users\TiTo\Documents\PalmSense-cloud.apk` (rebuilt
     2026-11-04 00:19).
  2. Forward Lojy the dataset message (framing bias, a duplicate-free split,
     measured per-class results, YOLO on four classes) and the WeatherAPI
     message.
  3. Find an agricultural specialist for expert-labelled field photos (at
     least 30 per diagnosis from 10 palms; see `model_test_photos/README.md`).
  4. Before the discussion: passwords are hashed, not encrypted
     (PBKDF2-HMAC-SHA256, a random 16-byte salt each, 600,000 iterations, a
     constant-time check; `backend_ai/passwords.py`), and the models' field
     accuracy is unknown.
- **Lojy:**
  1. Add whole-frond Healthy and close-up Fusarium Wilt photos (see "A wrong
     answer the owner noticed" under "On 2026-11-02").
  2. Split without duplicates (`duplicates.json`) and send measured per-class
     results for each model, including YOLO's F1 and latency.
  3. Retrain YOLO on the four classes (its head still has Rachis_Blight).
  4. If she can, add a class of other plants so the models can say "not a
     palm".
  5. If she made the old WeatherAPI account, press Regenerate (caution 11).
  6. Send the new models with the folder they were trained on.
- **Claude (next session):** nothing is waiting. When new models arrive,
  convert and check them with `scripts/convert_paper_models.py`, run the
  tests, and upload only after the owner's "ارفع". When expert photos
  arrive, run `scripts/evaluate_expert_photos.py` (with a manifest of Lojy's
  training folder if it is not the 2026-10-19 collection) and explain the
  report.
- **Others:** the specialist labels each photo by examining the palm, not
  from the app's answer; the doctor tries the new build; whoever made the
  old WeatherAPI account, if not Lojy, presses Regenerate.

## Exact next steps

1. In a normal PowerShell window, set the project-local Flutter cache, then
   run the suite and analyzer after any Dart change:

       Set-Location 'C:\Users\TiTo\Documents\PalmSense'
       $env:PUB_CACHE = 'C:\Users\TiTo\Documents\PalmSense\.pub-cache'
       $env:TEMP = 'C:\Users\TiTo\Documents\PalmSense\.runtime\tmp'
       $env:TMP = $env:TEMP
       New-Item -ItemType Directory -Force -Path $env:TEMP | Out-Null
       & 'C:\Users\TiTo\flutter\bin\flutter.bat' --no-version-check --suppress-analytics test --no-pub
       & 'C:\Users\TiTo\flutter\bin\flutter.bat' --no-version-check --suppress-analytics analyze --no-pub

2. When the owner reconnects the phone, launch with
   `scripts/start-local-ai.ps1 -RunApp` and finish the checks in caution 9:
   complete a scan and confirm Home and History both update. Keep the phone
   unlocked and USB connected for the live
   Flutter session. Do not use `-RestartAI` for UI-only work; port 8000 is
   stopped only after the script verifies process identity.
   An app build from before 2026-10-28 sends no email, so the new server
   answers its photo-explanation and comparison requests with HTTP 400, which
   that app shows as an unreadable image / service error. The SM-A736B got a
   new build on 2026-10-28 and a new scan's explanation and comparison worked;
   any other phone needs a new build too.
3. When expert-labelled field photos arrive, sort them into
   `model_test_photos/` and run
   `.\.venv-ai\Scripts\python.exe -B scripts\evaluate_expert_photos.py`.
   Do not train on those photos. Since 2026-11-04 it tests what the app
   runs (see "The expert-photo test" under "On 2026-11-04"). If Lojy's
   models were trained on a collection other than the 2026-10-19 audit,
   first make a manifest of it with `scripts\audit_model_dataset.py
   --dataset <folder> --output <new folder>` and pass it with
   `--training-manifest`.
4. Owner checks and sign-in tokens are done (2026-10-28). Before any
   security/privacy claim, read what tokens do not cover (caution 10); before
   any model-accuracy claim, run the independent evaluation in step 3. Do not
   test destructive edits against a real account.
5. Finish the cloud move, in this order; the owner does every step that
   needs a password or token:
   1. Done on 2026-10-31: Atlas is set up, and
      `scripts\check_cloud_database.py` passed against it.
   2. Open `scripts\hf_login.py` in its own window, without `-NoExit`.
      Then have the owner copy a Write token on the Hugging Face tokens
      page, and the window signs in by itself. The owner's Hugging Face
      account is `Mokhalil7`. Done on 2026-10-31.
   3. Done on 2026-10-31: the server runs at https://palmsense.vercel.app.
      Hugging Face needs PRO now, so it went to Vercel instead. To update
      it after a code or model change, run `scripts\deploy_vercel.py` with
      the owner's go-ahead. The CLI stays signed in; if it is not, the
      owner runs `npx --yes vercel@65.9.0 login` in a window of its own.
   4. `C:\Users\TiTo\Documents\PalmSense-cloud.apk` (built with
      `--dart-define=PALMSENSE_API_URL=https://palmsense.vercel.app/api/v1`)
      is installed on the owner's phone and works (2026-10-31). Still to do:
      give it to the doctor. After a model or server change, run
      `scripts\deploy_vercel.py` again; the app needs a rebuild only to show
      something new, such as each model's answer (2026-11-02) or the
      models-disagree warning (rebuilt and installed 2026-11-03).
   5. Done on 2026-10-31: the PC's 2 accounts and 44 scans were copied
      into Atlas (`scripts\copy_local_data_to_cloud.py`).

## Local run notes

- On 2026-10-31 at about 16:45, at the owner's request, the local server
  (python 840), the phone link keeper (20908) and their windows were
  stopped. The phone app talks to https://palmsense.vercel.app now. To try
  changes on the PC again, start them with the launcher below. A debug
  build from `flutter run` uses the local server
  (`PALMSENSE_API_URL=http://127.0.0.1:8000/api/v1`), not the cloud.

- Start/reuse the backend and launch Android: from the project folder run
  `powershell -NoProfile -ExecutionPolicy Bypass -File
  "C:\Users\TiTo\Documents\PalmSense\scripts\start-local-ai.ps1" -RunApp`.
- If only UI/Dart code changed, `-RunApp` is enough; it reuses a ready service.
  Use `-RestartAI` only after backend/provider changes need reloading.
  `-RestartAI` stops the old server before it starts the new one, so a launcher
  interrupted in between (for example a Ctrl-C right after it starts) leaves
  port 8000 empty; run it again without `-RestartAI`. The server is started
  as a child of the launcher: on 2026-10-28, ending the terminal that had
  started the launcher (which stops its whole process tree) also stopped the
  server and `flutter run`.
- For backend-only development, use `scripts/start-local-ai.ps1 -SkipDevice`.
- Unplugging the USB cable drops the phone's `adb reverse` link, and it does
  not come back when the cable is plugged in again; the app then cannot reach
  the server. Run the launcher with no switches: it starts the server only if
  port 8000 has none, links the phone again and does not rebuild the app.
  `adb -s RZCTC0THP5Z shell curl -s http://127.0.0.1:8000/health` checks the
  link from the phone. Sign-in sessions survive server restarts
  (`sessions_db.json`), so the app does not ask to sign in again.
  The link can also go without unplugging: on the morning of 2026-10-31
  Home showed no weather and no recent scans because `adb reverse --list`
  was empty, though the server was up, the phone had not rebooted (up 9
  days) and the adb server was the one from the day before; the USB
  connection had reset overnight. `adb -s RZCTC0THP5Z reverse tcp:8000
  tcp:8000` brought it back (this is what the launcher runs). The app does
  not retry by itself: pull down on Home, or restart the app (`adb shell am
  force-stop com.example.palmsense_app`, then open it), and the profile,
  scans and weather requests answer 200 again.
  Since 2026-10-31 the launcher (unless `-SkipDevice`) also starts
  `scripts/keep-phone-linked.ps1`, hidden: every 5 s it reads `adb reverse
  --list` and adds the rule again when it is missing, writing a line to
  `.runtime/phone-link.log` each time. One copy runs at a time
  (`.runtime/phone-link.pid`, confirmed by its command line through
  `Test-PhoneLinkInvocation` in `scripts/phone-link.ps1`). It keeps running
  after the launcher window closes, until Windows restarts or someone stops
  it (`Stop-Process -Id (Get-Content .runtime\phone-link.pid)`). Checked at
  09:17: with the rule removed by hand, it was back within about 3 s and
  the phone reached the server. A screen that failed while the link was
  down still needs a pull down on Home. Tests:
  `scripts/tests/test-phone-link.ps1`.
- Every `Start-Process` launch from a terminal tab opens its own PowerShell
  window, which stays open (`-NoExit`) after the script ends. By 2026-10-31
  six had piled up on the taskbar. Only the window whose launcher started the
  running server matters (its `powershell.exe` is the parent of the
  `python.exe` in `.runtime/ai-server.pid`); the others had no child process
  and were closed. Closing the server's window or its terminal tab may stop
  the server, and closing the tab that started the phone link keeper may
  stop the keeper. On 2026-10-31 those were the Terminal-panel tabs
  "PalmSense launcher (assistant final)" and "PalmSense phone link keeper".
- Installing a build with `flutter build apk --debug` and `adb install -r`
  while the launcher's `flutter run` is attached ends that session with
  "Lost connection to device" (seen 2026-10-30). The phone stays connected
  and the new app and the server keep working; run the launcher with
  `-RunApp` to attach a live session again.
- Provider keys and provider selection are in ignored `.runtime/`. The script
  `scripts/configure-photo-ai.ps1` writes them locally. Never print or copy
  these values into this handoff.
- `docs/LOCAL_SETUP.md`, `docs/PHOTO_ANALYSIS_SETUP.md`, `docs/MODEL_ACCURACY_REVIEW.md`, and
  `SETTINGS_PERSISTENCE_REVIEW.md` have additional rationale and history.
