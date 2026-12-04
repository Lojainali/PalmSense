r"""Turns the paper's three models into the ONNX files the server runs.

Lojy trained them in Colab on 2026-11-01 (her models.ipynb): a ViT-B/16, YOLO11
(yolo11n-cls), and a CNN + SVM (ResNet-50 ImageNet features, a StandardScaler
and an RBF SVC). PyTorch, Ultralytics and scikit-learn do not fit on Vercel,
so each model is exported to ONNX here and checked against the original on
photos from the dataset; a copy that answers differently is refused. Vercel
refuses a function over 225 MB, packages included (229 MB was refused on
2026-11-02), so the ViT is stored with 8-bit weights and the ResNet-50 with
16-bit ones; those copies must pick the original's class on the checked photos.

It writes backend_ai/models/ (the .onnx files and models.json), which
backend_ai/model_files.py reads. It needs torch, torchvision, ultralytics,
scikit-learn 1.6 (the SVM's version) and skl2onnx, and downloads the ResNet-50
ImageNet weights the CNN + SVM was trained with. From the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\convert_paper_models.py "<folder with Lojy's files>" "<dataset folder>"
"""
import hashlib
import json
import shutil
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend_ai import model_files  # noqa: E402

OUT = ROOT / "backend_ai" / "models"
SOURCE_CLASSES = ["Black_Scorch", "Fusarium_Wilt", "Healthy", "Leaf_Spots"]
# Dataset folder words -> training class; Rachis Blight was not trained.
FOLDER_CLASSES = {"black scorch": "Black_Scorch", "fusarium": "Fusarium_Wilt", "healty": "Healthy",
                  "healthy": "Healthy", "leaf spots": "Leaf_Spots"}
PHOTOS_PER_CLASS = 15
MIN_AGREEMENT = 0.97


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def sample_photos(dataset: Path) -> list[tuple[Path, str]]:
    """Evenly spaced photos of each trained class, opened as the server opens them."""
    by_class: dict[str, list[Path]] = {}
    for path in sorted(dataset.rglob("*")):
        if path.suffix.lower() not in (".jpg", ".jpeg", ".png"):
            continue
        folder = path.relative_to(dataset).parts[0].lower()
        label = next((name for word, name in FOLDER_CLASSES.items() if word in folder), None)
        if label:
            by_class.setdefault(label, []).append(path)
    chosen = []
    for label in SOURCE_CLASSES:
        paths = by_class.get(label, [])
        step = max(1, len(paths) // PHOTOS_PER_CLASS)
        chosen += [(path, label) for path in paths[::step][:PHOTOS_PER_CLASS]]
    return chosen


def open_photo(path: Path):
    with Image.open(path) as source:
        return ImageOps.exif_transpose(source).convert("RGB")


def agreement(a: np.ndarray, b: np.ndarray) -> float:
    return float((a.argmax(1) == b.argmax(1)).mean())


def half_weights(source: Path, target: Path, smallest: int = 1024) -> None:
    """Stores the large float32 weights as float16, each followed by a Cast back
    to float32: the file is half the size, and onnxruntime folds the casts when
    it loads it, so it still computes in float32."""
    import onnx
    from onnx import TensorProto, helper, numpy_helper

    model = onnx.load(str(source))
    graph = model.graph
    kept, casts = [], []
    for tensor in graph.initializer:
        if tensor.data_type == TensorProto.FLOAT and int(np.prod(tensor.dims)) >= smallest:
            half = numpy_helper.to_array(tensor).astype(np.float16)
            kept.append(numpy_helper.from_array(half, tensor.name + "_fp16"))
            casts.append(helper.make_node("Cast", [tensor.name + "_fp16"], [tensor.name], to=TensorProto.FLOAT))
        else:
            kept.append(tensor)
    del graph.initializer[:]
    graph.initializer.extend(kept)
    for node in reversed(casts):
        graph.node.insert(0, node)
    onnx.checker.check_model(model)
    onnx.save(model, str(target))


def convert_vit(source: Path, work: Path, photos) -> tuple[Path, dict]:
    import torch
    import torchvision.models as models
    from onnxruntime.quantization import QuantType, quantize_dynamic

    checkpoint = torch.load(source, map_location="cpu", weights_only=True)
    assert checkpoint["class_names"] == SOURCE_CLASSES, checkpoint["class_names"]
    model = models.vit_b_16(weights=None)
    model.heads.head = torch.nn.Linear(model.heads.head.in_features, len(SOURCE_CLASSES))
    model.load_state_dict(checkpoint["model_state"])
    model.eval()
    fp32 = work / "vit_b16.fp32.onnx"
    torch.onnx.export(model, (torch.zeros(1, 3, 224, 224),), str(fp32), input_names=["image"], output_names=["logits"],
                      dynamic_axes={"image": {0: "batch"}, "logits": {0: "batch"}}, opset_version=18, dynamo=False)
    int8 = work / "vit_b16.int8.onnx"
    # Only the MatMuls: a quantized Conv becomes a ConvInteger with int8
    # weights, which onnxruntime's CPU provider cannot run, so the file did
    # not load and the server ran without the ViT (fixed 2026-12-02).
    quantize_dynamic(str(fp32), str(int8), weight_type=QuantType.QInt8, per_channel=True,
                     op_types_to_quantize=["MatMul"])

    batch = np.concatenate([model_files.imagenet_input(photo) for photo in photos])
    with torch.inference_mode():
        original = torch.softmax(model(torch.from_numpy(batch)), dim=1).numpy()
    exported = model_files.softmax(model_files.run(model_files.session(str(fp32)), batch))
    stored = model_files.softmax(model_files.run(model_files.session(str(int8)), batch))
    shift = np.abs(stored - original).max(axis=1)
    check = {"onnx_max_difference": float(np.abs(exported - original).max()),
             "int8_agreement": agreement(stored, original),
             "int8_max_probability_difference": float(shift.max()),
             "int8_median_probability_difference": float(np.median(shift)),
             "int8_photos_over_5_points": int((shift > 0.05).sum())}
    if check["onnx_max_difference"] > 1e-3 or check["int8_agreement"] < MIN_AGREEMENT:
        raise SystemExit(f"ViT copy refused: {check}")
    reported = {"accuracy": round(float(checkpoint["accuracy"]), 2), "macro_f1": round(float(checkpoint["f1"]), 2)}
    return int8, {"check": check, "reported": reported, "predictions": stored}


def convert_yolo(source: Path, work: Path, photos) -> tuple[Path, dict]:
    from ultralytics import YOLO

    copy = work / "palmsense_yolo11.pt"
    shutil.copy2(source, copy)
    yolo = YOLO(str(copy))
    # Unlike the other two, YOLO was trained with a fifth class, Rachis_Blight;
    # the server drops it and rescales the other four.
    names = [yolo.names[index] for index in sorted(yolo.names)]
    assert set(SOURCE_CLASSES) <= set(names), names
    exported = Path(yolo.export(format="onnx", imgsz=224, simplify=False, dynamic=False, verbose=False))
    onnx = model_files.session(str(exported))
    # Ultralytics opens photos with OpenCV (BGR); the server's PIL photo is RGB.
    original = np.stack([yolo.predict(np.asarray(photo)[:, :, ::-1], imgsz=224, verbose=False)[0].probs.data.numpy()
                         for photo in photos])
    copied = np.concatenate([model_files.run(onnx, model_files.yolo_input(photo)) for photo in photos])
    check = {"onnx_max_difference": float(np.abs(copied - original).max()), "agreement": agreement(copied, original)}
    if check["onnx_max_difference"] > 1e-3 or check["agreement"] < 1.0:
        raise SystemExit(f"YOLO copy refused: {check}")
    final = work / "yolo11n_cls.onnx"
    shutil.move(exported, final)
    return final, {"check": check, "reported": {}, "classes": names,
                   "predictions": model_files.aligned(copied, names, SOURCE_CLASSES)}


def convert_cnn_svm(source: Path, work: Path, photos) -> tuple[list[Path], dict]:
    import joblib
    import torch
    import torchvision.models as models
    from skl2onnx import convert_sklearn
    from skl2onnx.common.data_types import FloatTensorType
    from sklearn.svm import SVC

    saved = joblib.load(source)
    assert list(saved["class_names"]) == SOURCE_CLASSES, saved["class_names"]
    pipeline = saved["pipeline"]
    backbone = models.resnet50(weights=models.ResNet50_Weights.DEFAULT)
    backbone.fc = torch.nn.Identity()
    backbone.eval()
    full = work / "resnet50_features.fp32.onnx"
    torch.onnx.export(backbone, (torch.zeros(1, 3, 224, 224),), str(full), input_names=["image"],
                      output_names=["features"], dynamic_axes={"image": {0: "batch"}, "features": {0: "batch"}},
                      opset_version=18, dynamo=False)
    features_file = work / "resnet50_features.onnx"
    half_weights(full, features_file)
    svm = convert_sklearn(pipeline, initial_types=[("features", FloatTensorType([None, 2048]))],
                          options={SVC: {"zipmap": False}}, target_opset={"": 17, "ai.onnx.ml": 3})
    svm_file = work / "svm.onnx"
    svm_file.write_bytes(svm.SerializeToString())

    batch = np.concatenate([model_files.imagenet_input(photo) for photo in photos])
    with torch.inference_mode():
        torch_features = backbone(torch.from_numpy(batch)).numpy()
    original = pipeline.predict_proba(torch_features)
    onnx_features = model_files.run(model_files.session(str(features_file)), batch)
    copied = model_files.run(model_files.session(str(svm_file)), onnx_features, output="probabilities")
    shift = np.abs(copied - original).max(axis=1)
    check = {"weights": "float16",
             "features_max_difference": float(np.abs(onnx_features - torch_features).max()),
             "svm_max_probability_difference": float(shift.max()),
             "svm_median_probability_difference": float(np.median(shift)),
             "agreement": agreement(copied, original)}
    if check["svm_max_probability_difference"] > 5e-3 or check["agreement"] < 1.0:
        raise SystemExit(f"CNN + SVM copy refused: {check}")
    reported = {"accuracy": round(float(saved["accuracy"]), 2), "macro_f1": round(float(saved["f1"]), 2)}
    return [features_file, svm_file], {"check": check, "reported": reported, "predictions": copied}


def main():
    source, dataset = Path(sys.argv[1]), Path(sys.argv[2])
    files = {"vit": source / "palmsense_vit.pth", "yolo": source / "palmsense_yolo11.pt",
             "cnn_svm": source / "palmsense_cnn_svm.joblib"}
    missing = [str(path) for path in files.values() if not path.is_file()]
    if missing:
        raise SystemExit("Missing: " + ", ".join(missing))
    chosen = sample_photos(dataset)
    photos = [open_photo(path) for path, _ in chosen]
    truth = np.array([SOURCE_CLASSES.index(label) for _, label in chosen])
    print(f"Checking on {len(photos)} dataset photos ({PHOTOS_PER_CLASS} per class at most).")

    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        vit_file, vit = convert_vit(files["vit"], work, photos)
        print("ViT:", vit["check"])
        yolo_file, yolo = convert_yolo(files["yolo"], work, photos)
        print("YOLO11:", yolo["check"])
        svm_files, svm = convert_cnn_svm(files["cnn_svm"], work, photos)
        print("CNN + SVM:", svm["check"])

        entries = [
            ("Vision Transformer (ViT-B/16)", "vit", [vit_file], vit, files["vit"]),
            ("YOLO11 (yolo11n-cls)", "yolo", [yolo_file], yolo, files["yolo"]),
            ("CNN + SVM (ResNet-50 + SVM)", "cnn_svm", svm_files, svm, files["cnn_svm"]),
        ]
        if OUT.exists():
            shutil.rmtree(OUT)
        OUT.mkdir(parents=True)
        manifest = {"source_classes": SOURCE_CLASSES, "trained": "2026-11-01, Lojy's models.ipynb", "models": []}
        for name, kind, paths, result, original in entries:
            for path in paths:
                shutil.copy2(path, OUT / path.name)
            # On the dataset itself, which the models were trained on: a sanity
            # check of the conversion, not an accuracy.
            seen = float((result["predictions"].argmax(1) == truth).mean())
            manifest["models"].append({
                "name": name, "kind": kind, "files": [path.name for path in paths],
                "classes": result.get("classes", SOURCE_CLASSES),
                "reported": result["reported"], "source_file": original.name, "source_sha256": sha256(original),
                "conversion_check": result["check"], "dataset_photos_matching_folder": round(seen, 3),
            })
            print(f"{name}: {round(seen * 100)}% of the checked photos match their folder")
        (OUT / model_files.MANIFEST).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    sizes = {path.name: round(path.stat().st_size / 1e6, 1) for path in OUT.iterdir()}
    print(f"Wrote {OUT}: {sizes} MB")


if __name__ == "__main__":
    main()
