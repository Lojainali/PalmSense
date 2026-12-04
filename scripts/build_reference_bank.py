r"""Builds backend_ai/models/reference_bank.npz: how the training photos look to
the ResNet-50, so the server can tell when a photo looks like none of them.

A classifier always answers with one of its four classes, even for a
keyboard, a wall or a face; those photos came out as Fusarium Wilt most of
the time. The server compares the ResNet-50 features of each scan (the
CNN + SVM computes them anyway) with these reference features, and a photo
below THRESHOLD is reported as "no palm leaf found" instead of a disease.

THRESHOLD was measured on 2026-12-02: 172 ordinary non-palm photos found on
the PC (stock photos, wallpapers) scored 0.13-0.39 (95% below 0.34), and 346
full-size palm-leaf photos not in this bank (the dataset's Raw photos and the
insect dataset) scored 0.44-0.97; a keyboard scanned with the app scored 0.16
and the owner's leaf scans 0.37-0.50. The first threshold, 0.589 (the 3rd
percentile of held-out training close-ups), flagged every real phone photo
of a leaf, so it was replaced. Re-measure it if the bank or the ResNet-50
changes.

It keeps up to PER_CLASS photos of each trained class and sets aside HOLDOUT
of them to report how training-like photos score.

From the project folder (needs only the server's packages):

    python -B scripts\build_reference_bank.py "<palmsense_fungal_master folder>"
"""
import json
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend_ai import model_files  # noqa: E402

# Dataset folder words -> training class (as in convert_paper_models.py).
FOLDER_CLASSES = {"black scorch": "Black_Scorch", "fusarium": "Fusarium_Wilt", "healty": "Healthy",
                  "healthy": "Healthy", "leaf spots": "Leaf_Spots"}
PER_CLASS = 450
HOLDOUT = 0.25
THRESHOLD = 0.35
SEED = 42


def photos(dataset: Path) -> dict[str, list[Path]]:
    by_class: dict[str, list[Path]] = {}
    for path in sorted(dataset.rglob("*")):
        if path.suffix.lower() not in (".jpg", ".jpeg", ".png", ".webp", ".bmp"):
            continue
        folder = path.relative_to(dataset).parts[0].lower()
        label = next((name for word, name in FOLDER_CLASSES.items() if word in folder), None)
        if label:
            by_class.setdefault(label, []).append(path)
    return by_class


def features(feature_session, path: Path) -> np.ndarray | None:
    try:
        with Image.open(path) as source:
            image = ImageOps.exif_transpose(source).convert("RGB")
    except OSError:
        return None
    return model_files.normalized_features(feature_session, image)


def main():
    dataset = Path(sys.argv[1])
    manifest = json.loads((Path(model_files.MODELS_DIR) / model_files.MANIFEST).read_text(encoding="utf-8"))
    entry = next(item for item in manifest["models"] if item["kind"] == "cnn_svm")
    feature_session = model_files.session(str(Path(model_files.MODELS_DIR) / entry["files"][0]))

    rng = random.Random(SEED)
    bank, held = [], []
    for label, paths in sorted(photos(dataset).items()):
        rng.shuffle(paths)
        paths = paths[:PER_CLASS]
        split = int(len(paths) * (1 - HOLDOUT))
        for target, chosen in ((bank, paths[:split]), (held, paths[split:])):
            target += [f for f in (features(feature_session, p) for p in chosen) if f is not None]
        print(f"{label}: {split} reference, {len(paths) - split} held out", flush=True)

    bank_array = np.stack(bank).astype(np.float32)
    scores = np.array([model_files.similarity(bank_array, f) for f in held])
    out = Path(model_files.MODELS_DIR) / model_files.REFERENCE_BANK
    np.savez_compressed(out, features=bank_array.astype(np.float16), threshold=np.float32(THRESHOLD))
    print(f"Held-out photos: similarity median {np.median(scores):.3f}, lowest {scores.min():.3f}; "
          f"{np.mean(scores >= THRESHOLD):.1%} pass {THRESHOLD}. Wrote {out} ({out.stat().st_size / 1e6:.1f} MB).")


if __name__ == "__main__":
    main()
