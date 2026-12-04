"""Read-only inventory of labelled images; writes metadata only to --output.

Folder labels are supplied labels, not verified agricultural diagnoses. Exact
pixel matches are duplicates; equal perceptual hashes are review candidates.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import time

from PIL import Image, ImageOps

CLASS_MAP = {
    "4. Black Scorch": "4. Black Scorch",
    "6. Fusarium Wilt": "6. Fusarium Wilt",
    "7. Rachis Blight": "7. Rachis Blight",
    "healty": "Healthy sample",
    "Leaf spots+brown spots": "Leaf spots",
}
IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".bmp", ".webp", ".tif", ".tiff", ".jfif"}
NOTEBOOK_COUNTS = [106, 210, 402, 2392, 539]


def difference_hash(image):
    pixels = list(image.convert("L").resize((9, 8), Image.Resampling.LANCZOS).getdata())
    value = 0
    for row in range(8):
        for col in range(8):
            value = (value << 1) | (pixels[row * 9 + col] > pixels[row * 9 + col + 1])
    return f"{value:016x}"


def pixel_hash(image):
    """Fingerprint of decoded RGB pixels; equal for the same photo saved in another format."""
    return hashlib.sha256(f'{image.width}x{image.height}:RGB:'.encode() + image.tobytes()).hexdigest()


def duplicate_groups(records, key):
    groups = defaultdict(list)
    for row in records:
        if row.get(key):
            groups[row[key]].append(row)
    return [
        {"hash": value, "labels": sorted({r["label"] for r in rows}),
         "paths": [r["path"] for r in rows]}
        for value, rows in sorted(groups.items()) if len(rows) > 1
    ]


def audit(root, output):
    root, output = root.resolve(strict=True), output.resolve()
    if output == root or root in output.parents:
        raise ValueError("Output must be outside the original dataset")
    unknown = [p.name for p in root.iterdir() if p.is_dir() and not p.name.startswith('.') and p.name not in CLASS_MAP]
    if unknown:
        raise ValueError("Unmapped class folders: " + ", ".join(sorted(unknown)))
    files = sorted(p for p in root.rglob('*') if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS)
    rows = []
    start = time.monotonic()
    for index, path in enumerate(files, 1):
        relative = path.relative_to(root)
        if len(relative.parts) < 2 or relative.parts[0] not in CLASS_MAP:
            raise ValueError("Image is outside the mapped class folders")
        row = {"path": relative.as_posix(), "label": CLASS_MAP[relative.parts[0]],
               "folder": relative.parts[0], "bytes": path.stat().st_size}
        raw = path.read_bytes()
        row["sha256"] = hashlib.sha256(raw).hexdigest()
        try:
            with Image.open(path) as source:
                row.update({"format": source.format, "width": source.width, "height": source.height,
                            "frames": getattr(source, 'n_frames', 1)})
                if source.width * source.height > 25_000_000:
                    raise ValueError("Image exceeds current application pixel limit")
                image = ImageOps.exif_transpose(source).convert('RGB')
                image.load()
                row['pixel_sha256'] = pixel_hash(image)
                row['dhash'] = difference_hash(image)
                row['status'] = 'ok'
        except (OSError, ValueError, Image.DecompressionBombError) as exc:
            row.update({'status': 'invalid', 'error_type': type(exc).__name__})
        rows.append(row)
        if index % 500 == 0 or index == len(files):
            print(json.dumps({'stage': 'inventory', 'processed': index, 'total': len(files),
                              'seconds': round(time.monotonic() - start, 1)}), flush=True)
    exact = duplicate_groups(rows, 'pixel_sha256')
    byte_groups = duplicate_groups(rows, 'sha256')
    candidates = duplicate_groups(rows, 'dhash')
    conflicts = [g for g in exact if len(g['labels']) > 1]
    summary = {
        'dataset_root': str(root), 'total_images': len(rows),
        'total_bytes': sum(r['bytes'] for r in rows),
        'class_counts': dict(Counter(r['label'] for r in rows)),
        'valid_images': sum(r['status'] == 'ok' for r in rows),
        'invalid_images': [r['path'] for r in rows if r['status'] != 'ok'],
        'byte_duplicate_groups': len(byte_groups),
        'pixel_duplicate_groups': len(exact),
        'pixel_duplicate_extra_copies': sum(len(g['paths']) - 1 for g in exact),
        'cross_label_exact_groups': len(conflicts),
        'equal_dhash_candidate_groups': len(candidates),
        'class_counts_match_saved_training_notebook':
            [sum(r['label'] == label for r in rows) for label in CLASS_MAP.values()] == NOTEBOOK_COUNTS,
        'evaluation_status': 'No independent test split is supplied. These class counts match the training dataset only if the count check is true; membership is not proven.',
        'label_mapping': CLASS_MAP,
    }
    output.mkdir(parents=True, exist_ok=True)
    (output / 'manifest.json').write_text(json.dumps(rows, indent=2, ensure_ascii=False), encoding='utf-8')
    (output / 'inventory.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding='utf-8')
    (output / 'duplicates.json').write_text(json.dumps({
        'exact_bytes': byte_groups, 'exact_pixels': exact, 'cross_label_exact': conflicts,
        'equal_dhash_review_candidates': candidates,
    }, indent=2, ensure_ascii=False), encoding='utf-8')
    print(json.dumps(summary, ensure_ascii=True), flush=True)
    return summary


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dataset', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    audit(args.dataset, args.output)
