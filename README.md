# PalmSense

Graduation project for date-palm growers. A Flutter Android app sends a leaf
photo to a Python service (on Vercel; a local one for development). The three
models of the team's paper (ViT-B/16, YOLO11 and CNN + SVM) each predict one
of four classes (Black Scorch, Fusarium Wilt, Leaf Spots or Healthy); the app
shows their average and each model's answer, and keeps each account's scan
history. See [docs/MODEL_WORK_NOTES.md](docs/MODEL_WORK_NOTES.md) for the models. An
optional AI request describes visible details of
the same photo in English and Arabic and says whether they match the
prediction. Both are model output, not a confirmed diagnosis, and the
classifier's accuracy on real field photos has not been measured yet (see
[docs/MODEL_ACCURACY_REVIEW.md](docs/MODEL_ACCURACY_REVIEW.md)).

## Run it locally

The service runs on the development computer at `127.0.0.1:8000`, and the
phone reaches it through ADB USB port forwarding. Set up the Python
environment and Flutter as described in [docs/LOCAL_SETUP.md](docs/LOCAL_SETUP.md), then
start the service and the app from the project folder:

    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\start-local-ai.ps1 -RunApp

Photo explanations need a provider key; see
[docs/PHOTO_ANALYSIS_SETUP.md](docs/PHOTO_ANALYSIS_SETUP.md). Keys stay in the ignored
`.runtime/` folder, never in the app or in git.

## Tests

    .\.venv-ai\Scripts\python.exe -B -m unittest discover -s backend_ai/tests
    flutter test
    flutter analyze

[HANDOFF.md](HANDOFF.md) has the exact Windows commands used on this machine.

## Documentation

- [HANDOFF.md](HANDOFF.md): current state, decisions, known issues and next
  steps.
- [docs/LOCAL_SETUP.md](docs/LOCAL_SETUP.md): local setup and earlier verification
  notes.
- [docs/MODEL_ACCURACY_REVIEW.md](docs/MODEL_ACCURACY_REVIEW.md): dataset caveats and
  the planned independent evaluation.
- [docs/PHOTO_ANALYSIS_SETUP.md](docs/PHOTO_ANALYSIS_SETUP.md): photo-explanation
  providers and their configuration.
- [docs/MODEL_WORK_NOTES.md](docs/MODEL_WORK_NOTES.md): what the server
  expects of the models (Arabic).
- [model_test_photos/README.md](model_test_photos/README.md): how to test the
  models on expert-labelled photos (Arabic).
