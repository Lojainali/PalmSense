"""The models the server runs, and how a photo becomes their input.

Since 2026-11-02 the server runs the three models of the team's paper,
trained by Lojy (her models.ipynb): a Vision Transformer (ViT-B/16), YOLO11
(yolo11n-cls) and a CNN + SVM (ResNet-50 ImageNet features and an RBF SVM).
scripts/convert_paper_models.py turns them into ONNX files in
backend_ai/models/, checks each against the original, and lists them in
backend_ai/models/models.json. The server runs those files with onnxruntime,
on the PC and on Vercel alike; PyTorch, Ultralytics and scikit-learn are only
needed for the conversion. Nothing here imports them.

The models predict four classes. Rachis Blight was left out of training
because the models kept confusing it with another class; the Library still
describes it, and older scans keep it.
"""
import json
import os
from dataclasses import dataclass, field

import numpy as np
from PIL import Image

MODELS_DIR = os.path.join(os.path.dirname(__file__), "models")
MANIFEST = "models.json"
# ResNet-50 features of training photos (scripts/build_reference_bank.py).
REFERENCE_BANK = "reference_bank.npz"
# Similarity is the mean cosine similarity to this many nearest training photos.
NEAREST = 5
MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32).reshape(3, 1, 1)
STD = np.array([0.229, 0.224, 0.225], dtype=np.float32).reshape(3, 1, 1)

# Training folder names -> the names the app, the server and the assistant use.
CLASS_NAMES = {
    "Black_Scorch": "4. Black Scorch",
    "Fusarium_Wilt": "6. Fusarium Wilt",
    "Healthy": "Healthy sample",
    "Leaf_Spots": "Leaf spots",
}
# The five classes the app knows. Apps from before 2026-11-02 refuse a result
# that lacks one, so a class the models do not predict is listed at 0%.
APP_CLASSES = ["4. Black Scorch", "6. Fusarium Wilt", "7. Rachis Blight", "Healthy sample", "Leaf spots"]
# How each kind of model turns a photo into class probabilities.
KINDS = {"vit", "yolo", "cnn_svm"}


@dataclass
class LoadedModel:
    name: str
    kind: str
    sessions: list = field(repr=False)
    # Where each shared class sits in this model's own output.
    positions: list = field(default_factory=list)
    reported: dict = field(default_factory=dict)


def _resize_short_side(image, size):
    width, height = image.size
    short, long = (width, height) if width <= height else (height, width)
    new_short, new_long = size, int(size * long / short)
    new_size = (new_short, new_long) if width <= height else (new_long, new_short)
    return image if new_size == image.size else image.resize(new_size, Image.BILINEAR)


def _center_crop(image, size):
    width, height = image.size
    top, left = int(round((height - size) / 2.0)), int(round((width - size) / 2.0))
    return image.crop((left, top, left + size, top + size))


def imagenet_input(image) -> np.ndarray:
    """The paper's test transform for the ViT and the CNN: Resize((224, 224)),
    ToTensor and the ImageNet Normalize, as one batch of one."""
    resized = image if image.size == (224, 224) else image.resize((224, 224), Image.BILINEAR)
    array = np.asarray(resized, dtype=np.float32).transpose(2, 0, 1) / 255.0
    return np.ascontiguousarray(((array - MEAN) / STD)[None], dtype=np.float32)


def yolo_input(image) -> np.ndarray:
    """Ultralytics' classification transform: the short side to 224, a 224
    center crop, and values from 0 to 1 with no Normalize."""
    cropped = _center_crop(_resize_short_side(image, 224), 224)
    array = np.asarray(cropped, dtype=np.float32).transpose(2, 0, 1) / 255.0
    return np.ascontiguousarray(array[None], dtype=np.float32)


def softmax(logits: np.ndarray) -> np.ndarray:
    shifted = np.exp(logits - logits.max(axis=-1, keepdims=True))
    return shifted / shifted.sum(axis=-1, keepdims=True)


def aligned(probabilities: np.ndarray, model_classes, shared_classes) -> np.ndarray:
    """A model's probabilities in the shared class order. A class the others
    lack (YOLO's Rachis_Blight) is dropped and the rest rescaled to sum to 1."""
    kept = probabilities[..., [list(model_classes).index(name) for name in shared_classes]]
    return kept / kept.sum(axis=-1, keepdims=True)


def session(path):
    import onnxruntime
    options = onnxruntime.SessionOptions()
    options.intra_op_num_threads = min(4, os.cpu_count() or 1)
    return onnxruntime.InferenceSession(path, options, providers=["CPUExecutionProvider"])


def run(model_session, batch: np.ndarray, output: str | None = None) -> np.ndarray:
    names = [output] if output else None
    return model_session.run(names, {model_session.get_inputs()[0].name: batch})[0]


def _try_load_vit_pytorch(folder: str):
    candidate_paths = [
        os.path.join(folder, "palmsense_vit.pth"),
        os.path.join(os.path.dirname(folder), "palmsense_vit.pth"),
        r"C:\Users\Lojy\OneDrive\Desktop\grad\practecal\backend_ai\palmsense_vit.pth",
    ]
    pth_path = next((p for p in candidate_paths if os.path.exists(p)), None)
    if not pth_path:
        return None
    try:
        import torch
        from torchvision import models
        checkpoint = torch.load(pth_path, map_location="cpu")
        classes = checkpoint.get("class_names", ["Black_Scorch", "Fusarium_Wilt", "Healthy", "Leaf_Spots"])
        vit = models.vit_b_16()
        vit.heads.head = torch.nn.Linear(vit.heads.head.in_features, len(classes))
        state = checkpoint.get("model_state", checkpoint)
        vit.load_state_dict(state)
        vit.eval()
        return vit
    except Exception as e:
        print(f"PyTorch ViT fallback failed: {e}")
        return None


def load_models(folder: str = MODELS_DIR):
    """The listed models, and the class names in their output order."""
    with open(os.path.join(folder, MANIFEST), "r", encoding="utf-8") as source:
        manifest = json.load(source)
    shared = manifest["source_classes"]
    models = []
    for entry in manifest["models"]:
        if entry["kind"] not in KINDS:
            raise ValueError(f"Unknown model kind: {entry['kind']}")
        own = entry.get("classes", shared)
        try:
            sessions = [session(os.path.join(folder, name)) for name in entry["files"]]
            models.append(LoadedModel(entry["name"], entry["kind"], sessions,
                                      [own.index(name) for name in shared], entry.get("reported", {})))
        except Exception as exc:
            if entry["kind"] == "vit":
                torch_model = _try_load_vit_pytorch(folder)
                if torch_model is not None:
                    models.append(LoadedModel(entry["name"], "vit_torch", [torch_model],
                                              [own.index(name) for name in shared], entry.get("reported", {})))
                    print(f"   [PyTorch Fallback] Loaded {entry['name']} successfully!")
                    continue
            print(f"WARNING: Skipping {entry['name']} due to load error: {exc}")
    return models, [CLASS_NAMES.get(name, name) for name in shared]


def normalized_features(feature_session, image) -> np.ndarray:
    """The ResNet-50 ImageNet features of a photo (as the CNN + SVM sees it),
    scaled to length 1 so that a dot product is a cosine similarity."""
    features = run(feature_session, imagenet_input(image))[0].astype(np.float32)
    return features / max(float(np.linalg.norm(features)), 1e-12)


def similarity(bank: np.ndarray, features: np.ndarray) -> float:
    """How close a photo is to the training photos: the mean cosine similarity
    to its NEAREST most similar reference photos."""
    scores = bank @ features
    nearest = min(NEAREST, scores.shape[0])
    return float(np.sort(scores)[-nearest:].mean())


@dataclass
class ReferenceBank:
    features: np.ndarray = field(repr=False)
    threshold: float = 0.0
    feature_session: object = field(default=None, repr=False)

    def score(self, image) -> float:
        return similarity(self.features, normalized_features(self.feature_session, image))


def load_reference_bank(models, folder: str = MODELS_DIR):
    """The training-photo reference, or None when it or the CNN + SVM is missing."""
    path = os.path.join(folder, REFERENCE_BANK)
    cnn = next((model for model in models if model.kind == "cnn_svm"), None)
    if cnn is None or not os.path.exists(path):
        return None
    with np.load(path) as saved:
        return ReferenceBank(saved["features"].astype(np.float32), float(saved["threshold"]), cnn.sessions[0])


def probabilities(model: LoadedModel, image) -> np.ndarray:
    """One model's class probabilities for an RGB photo, in the shared class order."""
    if model.kind == "vit":
        raw = softmax(run(model.sessions[0], imagenet_input(image)))[0]
    elif model.kind == "vit_torch":
        import torch
        inp = torch.from_numpy(imagenet_input(image))
        with torch.no_grad():
            out = model.sessions[0](inp)
            raw = torch.softmax(out, dim=-1).squeeze(0).numpy()
    elif model.kind == "yolo":
        # The exported YOLO head already ends in a softmax.
        raw = run(model.sessions[0], yolo_input(image))[0]
    else:
        features = run(model.sessions[0], imagenet_input(image))
        raw = run(model.sessions[1], features, output="probabilities")[0]
    kept = raw[model.positions]
    return kept / kept.sum()
