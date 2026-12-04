"""Compare existing inference pipelines without training or changing the app.

This supplied collection may have trained the checkpoint. Results measure
agreement with its folder labels, NOT independent generalization accuracy.
"""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path
import random
import time

import numpy as np

PIPELINE_VERSION = 'b3-224-fiveviews-v1'


def select_images(manifest, classes, max_per_class, seed):
    by_hash = defaultdict(list)
    for row in manifest:
        if row['status'] == 'ok':
            if row['label'] not in classes:
                raise ValueError('Dataset label missing from checkpoint')
            by_hash[row['pixel_sha256']].append(row)
    by_class = defaultdict(list)
    for rows in by_hash.values():
        if len({r['label'] for r in rows}) != 1:
            continue  # Ambiguous labels cannot be used as evaluation truth.
        row = min(rows, key=lambda r: r['path'])
        by_class[row['label']].append(row)
    selected = []
    rng = random.Random(seed)
    for label in classes:
        rows = sorted(by_class[label], key=lambda r: r['pixel_sha256'])
        rng.shuffle(rows)
        selected.extend(rows[:max_per_class] if max_per_class else rows)
    # Interleave classes so partial progress does not represent just one disease.
    rng.shuffle(selected)
    return selected


def five_view_builder():
    """Views in the order pipeline_probabilities expects: the app's four, then the notebook's."""
    import torch
    from torchvision import transforms
    norm = transforms.Normalize([.485, .456, .406], [.229, .224, .225])
    direct = transforms.Compose([transforms.Resize((224, 224)), transforms.ToTensor(), norm])
    crop = transforms.Compose([transforms.Resize(256), transforms.CenterCrop(224), transforms.ToTensor(), norm])
    notebook = transforms.Compose([transforms.Resize((256, 256)), transforms.CenterCrop(224), transforms.ToTensor(), norm])

    def views(image):
        a, b = direct(image), crop(image)
        return [a, b, torch.flip(a, [2]), torch.flip(b, [2]), notebook(image)]
    return views


def pipeline_probabilities(logits, classes):
    logits = np.asarray(logits, dtype=np.float64)
    if logits.shape != (5, len(classes)) or not np.isfinite(logits).all():
        raise ValueError('Invalid five-view logits')
    def softmax(x):
        exp = np.exp(x - np.max(x, axis=-1, keepdims=True))
        return exp / np.sum(exp, axis=-1, keepdims=True)
    shifted = logits[:4].copy()
    indexes = [i for i, name in enumerate(classes) if 'Black Scorch' in name]
    if len(indexes) != 1:
        raise ValueError('Expected exactly one Black Scorch label')
    shifted[:, indexes[0]] -= 2.0
    return {
        'notebook_validation_raw': softmax(logits[4]),
        'direct_resize_raw': softmax(logits[0]),
        'current_tta_no_offset': softmax(logits[:4]).mean(axis=0),
        'current_app_tta_offset': softmax(shifted).mean(axis=0),
    }


def metrics(targets, probabilities, classes):
    targets = np.asarray(targets, dtype=int)
    probs = np.asarray(probabilities, dtype=float)
    if len(targets) == 0 or probs.shape != (len(targets), len(classes)):
        raise ValueError('No samples or invalid probability dimensions')
    if not np.isfinite(probs).all() or np.any(probs < 0) or not np.allclose(probs.sum(axis=1), 1):
        raise ValueError('Invalid probabilities')
    predictions = probs.argmax(axis=1)
    cm = np.zeros((len(classes), len(classes)), dtype=int)
    np.add.at(cm, (targets, predictions), 1)
    rows = []
    for i, name in enumerate(classes):
        tp, support, predicted = int(cm[i, i]), int(cm[i].sum()), int(cm[:, i].sum())
        precision = tp / predicted if predicted else 0.0
        recall = tp / support if support else 0.0
        rows.append({'label': name, 'support': support, 'predicted': predicted,
                     'precision': precision, 'recall': recall,
                     'f1': 2 * precision * recall / (precision + recall) if precision + recall else 0.0})
    result = {'images': len(targets), 'folder_label_agreement': float((predictions == targets).mean()),
              'balanced_recall': float(np.mean([r['recall'] for r in rows if r['support']])),
              'macro_f1': float(np.mean([r['f1'] for r in rows if r['support']])),
              'confusion_matrix_true_rows_predicted_columns': cm.tolist(), 'per_class': rows}
    if 'Healthy sample' in classes:
        h = classes.index('Healthy sample')
        result['diseased_label_predicted_healthy'] = int(cm[:, h].sum() - cm[h, h])
        result['healthy_label_predicted_disease'] = int(cm[h].sum() - cm[h, h])
    return result


def verify_sources(root, selected):
    """Cached predictions are valid only while the inventoried files still match."""
    for row in selected:
        path = (root / row['path']).resolve(strict=True)
        if root not in path.parents:
            raise ValueError('Manifest path escaped dataset root')
        if hashlib.sha256(path.read_bytes()).hexdigest() != row['sha256']:
            raise ValueError('Dataset changed since inventory: ' + row['path'])


def evaluate(args):
    import torch
    from torchvision import models, __version__ as torchvision_version
    from PIL import Image, ImageOps, __version__ as pillow_version
    torch.set_num_threads(args.threads)
    root = args.dataset.resolve(strict=True)
    output = args.output.resolve()
    if output == root or root in output.parents:
        raise ValueError('Output must be outside dataset')
    output.mkdir(parents=True, exist_ok=True)
    checkpoint_hash = hashlib.sha256(args.checkpoint.read_bytes()).hexdigest()
    checkpoint = torch.load(args.checkpoint, map_location='cpu', weights_only=True)
    classes = checkpoint['class_names']
    if checkpoint['model_state']['classifier.1.weight'].shape[1] != 1536:
        raise ValueError('This audit supports the supplied EfficientNet-B3 checkpoint only')
    model = models.efficientnet_b3(weights=None)
    model.classifier[1] = torch.nn.Linear(model.classifier[1].in_features, len(classes))
    model.load_state_dict(checkpoint['model_state'])
    model.eval()
    manifest_bytes = args.manifest.read_bytes()
    manifest = json.loads(manifest_bytes)
    selected = select_images(manifest, classes, args.max_per_class, args.seed)
    if not selected:
        raise ValueError('No eligible images in the supplied manifest')
    verify_sources(root, selected)
    cache_metadata = {'checkpoint_sha256': checkpoint_hash, 'pipeline_version': PIPELINE_VERSION,
                      'torch': torch.__version__, 'torchvision': torchvision_version,
                      'pillow': pillow_version, 'classes': classes}
    metadata_path, cache_path = output / 'logits-metadata.json', output / 'logits.jsonl'
    cache = {}
    if metadata_path.exists():
        if json.loads(metadata_path.read_text(encoding='utf-8')) != cache_metadata:
            raise ValueError('Existing logits cache uses a different model or pipeline')
        if cache_path.exists():
            for line in cache_path.read_text(encoding='utf-8').splitlines():
                try:
                    row = json.loads(line)
                    cache[row['pixel_sha256']] = row['logits']
                except json.JSONDecodeError:
                    raise ValueError('Incomplete logits cache; preserve it and use a fresh output folder')
    else:
        if cache_path.exists():
            raise ValueError('Logits cache lacks provenance')
        metadata_path.write_text(json.dumps(cache_metadata, indent=2), encoding='utf-8')
    five_views = five_view_builder()
    pending = [r for r in selected if r['pixel_sha256'] not in cache]
    start = time.monotonic()
    print(json.dumps({'stage': 'evaluation', 'selected': len(selected), 'new_images': len(pending),
                      'scope': 'training-source diagnostic, not an independent test'}), flush=True)
    with cache_path.open('a', encoding='utf-8') as target, torch.inference_mode():
        for offset in range(0, len(pending), args.batch_images):
            batch = pending[offset:offset + args.batch_images]
            views = []
            for row in batch:
                path = (root / row['path']).resolve(strict=True)
                if root not in path.parents:
                    raise ValueError('Manifest path escaped dataset root')
                if hashlib.sha256(path.read_bytes()).hexdigest() != row['sha256']:
                    raise ValueError('Dataset changed since inventory: ' + row['path'])
                with Image.open(path) as source:
                    image = ImageOps.exif_transpose(source).convert('RGB')
                views.extend(five_views(image))
            logits = model(torch.stack(views)).reshape(len(batch), 5, len(classes)).cpu().numpy()
            if not np.isfinite(logits).all():
                raise ValueError('Model returned non-finite logits')
            for row, values in zip(batch, logits):
                cache[row['pixel_sha256']] = values.tolist()
                target.write(json.dumps({'pixel_sha256': row['pixel_sha256'], 'logits': values.tolist()}) + '\n')
            target.flush()
            done = min(offset + len(batch), len(pending))
            if offset == 0 or done % 40 == 0 or done == len(pending):
                print(json.dumps({'stage': 'inference', 'completed_new': done, 'total_new': len(pending),
                                  'seconds': round(time.monotonic() - start, 1)}), flush=True)
    all_probs = defaultdict(list)
    targets, predictions = [], []
    for row in selected:
        target = classes.index(row['label'])
        targets.append(target)
        variants = pipeline_probabilities(cache[row['pixel_sha256']], classes)
        for name, probs in variants.items():
            all_probs[name].append(probs)
            pred = int(probs.argmax())
            predictions.append({'path': row['path'], 'pixel_sha256': row['pixel_sha256'],
                                'supplied_label': row['label'], 'pipeline': name,
                                'prediction': classes[pred], 'model_score': float(probs[pred]),
                                'matches_folder_label': pred == target,
                                **{f'score_{label}': float(probs[i]) for i, label in enumerate(classes)}})
    summary = {**cache_metadata, 'manifest_sha256': hashlib.sha256(manifest_bytes).hexdigest(),
               'evaluation_script_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
               'scope': 'diagnostic on supplied training-source collection; not independent accuracy',
               'supplied_labels_are_not_expert_revalidated': True, 'seed': args.seed,
               'max_per_class': args.max_per_class, 'selected_images': len(selected),
               'selected_class_counts': dict(Counter(r['label'] for r in selected)),
               'selection': 'one path per exact decoded-pixel hash; conflicting-label hashes excluded',
               'pipelines': {name: metrics(targets, probs, classes) for name, probs in all_probs.items()}}
    name = 'full' if args.max_per_class == 0 else f'balanced-{args.max_per_class}'
    (output / f'{name}-metrics.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding='utf-8')
    with (output / f'{name}-predictions.csv').open('w', newline='', encoding='utf-8-sig') as stream:
        writer = csv.DictWriter(stream, fieldnames=list(predictions[0]))
        writer.writeheader()
        writer.writerows(predictions)
    print(json.dumps({'selected_images': len(selected), 'pipelines': {
        name: {k: value for k, value in values.items() if k not in {'per_class', 'confusion_matrix_true_rows_predicted_columns'}}
        for name, values in summary['pipelines'].items()}}), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ['dataset', 'manifest', 'checkpoint', 'output']:
        parser.add_argument('--' + name, type=Path, required=True)
    parser.add_argument('--max-per-class', type=int, default=50, help='0 evaluates all eligible unique images')
    parser.add_argument('--seed', type=int, default=42)
    parser.add_argument('--threads', type=int, default=4)
    parser.add_argument('--batch-images', type=int, default=4)
    args = parser.parse_args()
    if args.max_per_class < 0 or args.threads < 1 or args.batch_images < 1:
        parser.error('Invalid sample or execution limits')
    evaluate(args)
