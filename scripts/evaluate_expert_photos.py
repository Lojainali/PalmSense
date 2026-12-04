"""Test the app's models on new photos labelled by an agricultural expert.

Since 2026-11-04 this tests what the app runs: the paper's three models
(backend_ai/model_files.py: ViT-B/16, YOLO11 and CNN + SVM) on four classes,
each seeing the photo as in the paper, and their equal-weight average, as
predict_image in backend_ai/main.py computes it. Each model is also scored on
its own, and the result is split by whether the three agreed.

Put each photo in the folder named after the expert's diagnosis (see
model_test_photos/README.md), then run this script. Photos are only read: they
are not changed, uploaded or sent to any online service. Every photo gets the
app's upload checks first. The models cannot answer Rachis Blight, so photos
in that folder and in "Other" are reported, not scored.

Results go to a new folder: report.md (readable summary), predictions.csv (one
row per photo) and metrics.json (all numbers).
"""
import argparse
from collections import Counter, defaultdict
import csv
import datetime
import hashlib
import io
import json
import math
from pathlib import Path
import sys
import time

import numpy as np

PROJECT = Path(__file__).resolve().parents[1]
try:
    from scripts import audit_model_dataset as inventory
    from scripts import evaluate_model_dataset as evaluation
except ImportError:  # Run directly as scripts/evaluate_expert_photos.py.
    import audit_model_dataset as inventory
    import evaluate_model_dataset as evaluation
    sys.path.insert(0, str(PROJECT))
from backend_ai import model_files

DEFAULT_PHOTOS = PROJECT / 'model_test_photos'
DEFAULT_MODELS = Path(model_files.MODELS_DIR)
DEFAULT_TRAINING_MANIFEST = PROJECT / '.runtime' / 'model-audit' / '2026-10-19' / 'manifest.json'

# Folder name (any letter case) -> the class the models answer.
FOLDER_LABELS = {
    'black scorch': '4. Black Scorch',
    'fusarium wilt': '6. Fusarium Wilt',
    'healthy': 'Healthy sample',
    'leaf spots': 'Leaf spots',
}
# Diagnoses the models cannot answer: Rachis Blight was left out of their
# training, and "Other" holds problems that are none of the five. Their photos
# always get a wrong name, so they are reported separately, not scored.
OUTSIDE_FOLDERS = ['Rachis Blight', 'Other']
FOLDER_NAMES = ['Black Scorch', 'Fusarium Wilt', 'Healthy', 'Leaf Spots'] + OUTSIDE_FOLDERS
DISPLAY = {FOLDER_LABELS[name.lower()]: name for name in FOLDER_NAMES[:4]}
PHOTO_EXTENSIONS = inventory.IMAGE_EXTENSIONS | {'.heic', '.heif', '.gif', '.avif'}

# The same upload checks as predict_image in backend_ai/main.py (a test keeps
# them in step), so a photo the app would refuse is listed, not scored.
MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_IMAGE_PIXELS = 25_000_000
MAX_IMAGE_SIDE = 12000
APP_FORMATS = ('JPEG', 'PNG', 'WEBP')

CONFIDENCE_STEPS = (50, 60, 70, 80, 90)
SMALL_SAMPLE = 30


def collect_photos(root):
    """List photos in the diagnosis folders; reject unknown folders and loose photos."""
    outside = {name.lower(): name for name in OUTSIDE_FOLDERS}
    folders, unknown = [], []
    for child in sorted(root.iterdir()):
        if not child.is_dir() or child.name.startswith('.'):
            continue
        key = child.name.strip().lower()
        if key in FOLDER_LABELS or key in outside:
            label = FOLDER_LABELS.get(key)
            folders.append((child, label, DISPLAY[label] if label else outside[key]))
        else:
            unknown.append(child.name)
    if unknown:
        raise ValueError('Unknown folders: ' + ', '.join(unknown) + '. Use only: ' + ', '.join(FOLDER_NAMES))
    loose = sorted(p.name for p in root.iterdir() if p.is_file() and p.suffix.lower() in PHOTO_EXTENSIONS)
    if loose:
        raise ValueError('Put these photos inside a diagnosis folder: ' + ', '.join(loose))
    photos, ignored = [], []
    for folder, label, expert in folders:
        for path in sorted(folder.rglob('*')):
            if not path.is_file():
                continue
            relative = path.relative_to(root)
            if path.suffix.lower() not in PHOTO_EXTENSIONS:
                ignored.append(relative.as_posix())
                continue
            photos.append({'path': relative.as_posix(), 'folder': folder.name, 'label': label, 'expert': expert,
                           'tree': relative.parts[1] if len(relative.parts) > 2 else ''})
    return photos, ignored


def open_like_app(data):
    """Return (RGB image, None), or (None, the app's refusal message)."""
    from PIL import Image, ImageOps, UnidentifiedImageError
    if not data:
        return None, 'Empty image file.'
    if len(data) > MAX_IMAGE_BYTES:
        return None, 'Image must be 10 MB or smaller.'
    try:
        with Image.open(io.BytesIO(data)) as source:
            if source.width * source.height > MAX_IMAGE_PIXELS or max(source.size) > MAX_IMAGE_SIDE:
                return None, 'Image dimensions are too large.'
            if source.format not in APP_FORMATS or getattr(source, 'is_animated', False):
                return None, 'Use a still JPEG, PNG or WebP image.'
            image = ImageOps.exif_transpose(source).convert('RGB')
    except Image.DecompressionBombError:
        return None, 'Image dimensions are too large.'
    except (UnidentifiedImageError, OSError, ValueError):
        return None, 'The image could not be read.'
    return image, None


def load_training_index(manifest_path):
    """Fingerprints of the training collection, from audit_model_dataset.py's manifest."""
    manifest = json.loads(Path(manifest_path).read_text(encoding='utf-8'))
    pixels, dhashes = {}, {}
    for row in manifest:
        if row.get('status') == 'ok':
            pixels.setdefault(row['pixel_sha256'], row['path'])
            dhashes.setdefault(row['dhash'], row['path'])
    return {'images': len(manifest), 'pixels': pixels, 'dhashes': dhashes}


def average(answers):
    """The app's result: the equal-weight average of the models' probabilities,
    as predict_image in backend_ai/main.py computes it."""
    total = np.sum(answers, axis=0) / len(answers)
    return total / total.sum()


def run_models(rows, root, models, classes, predict, log):
    """Fingerprint each photo and keep every model's answer for the ones the app accepts."""
    start = time.monotonic()
    for index, row in enumerate(rows, 1):
        data = (root / row['path']).read_bytes()
        row['sha256'] = hashlib.sha256(data).hexdigest()
        image, refusal = open_like_app(data)
        if image is None:
            row['reason'] = 'The app would refuse it: ' + refusal
        else:
            row['pixel_sha256'] = inventory.pixel_hash(image)
            row['dhash'] = inventory.difference_hash(image)
            row['answers'] = {}
            for model in models:
                probabilities = np.asarray(predict(model, image), dtype=float)
                if probabilities.shape != (len(classes),) or not np.isfinite(probabilities).all():
                    raise ValueError(f'{model.name} returned invalid probabilities')
                row['answers'][model.name] = probabilities
            row['probabilities'] = average(list(row['answers'].values()))
        if index % 25 == 0 or index == len(rows):
            log(f'Checked {index} of {len(rows)} photos ({time.monotonic() - start:.0f} s)')


def mark_excluded(rows, training):
    """Score each photo once, and never a photo the models may have trained on."""
    for row in rows:
        if row.get('reason') or not training:
            continue
        if row['pixel_sha256'] in training['pixels']:
            row['reason'] = 'Same photo as training image ' + training['pixels'][row['pixel_sha256']]
        elif row['dhash'] in training['dhashes']:
            row['reason'] = ('Looks like training image ' + training['dhashes'][row['dhash']]
                             + ' (same dHash); check by eye')
    copies = defaultdict(list)
    for row in rows:
        if not row.get('reason'):
            copies[row['pixel_sha256']].append(row)
    for group in copies.values():
        if len(group) < 2:
            continue
        if len({row['label'] for row in group}) > 1:
            for row in group:
                row['reason'] = 'Same photo is in two folders: ' + ', '.join(r['path'] for r in group)
            continue
        keep = min(group, key=lambda r: r['path'])
        for row in group:
            if row is not keep:
                row['reason'] = 'Copy of ' + keep['path']
    for row in rows:
        row['status'] = 'excluded' if row.get('reason') else 'scored'


def wilson_interval(successes, total, z=1.96):
    """95% range for a proportion; honest for small counts and for 0% or 100%."""
    if total == 0:
        return None
    p = successes / total
    denominator = 1 + z * z / total
    centre = (p + z * z / (2 * total)) / denominator
    margin = z * math.sqrt(p * (1 - p) / total + z * z / (4 * total * total)) / denominator
    return [max(0.0, centre - margin), min(1.0, centre + margin)]


def summarize(rows, classes, names):
    for row in rows:
        if 'probabilities' in row:
            row['prediction'] = classes[int(row['probabilities'].argmax())]
            row['confidence'] = float(row['probabilities'].max())
            row['model_results'] = {name: classes[int(row['answers'][name].argmax())] for name in names}
            row['models_agree'] = len(set(row['model_results'].values())) == 1
    scored = [r for r in rows if r['status'] == 'scored']
    in_scope = [r for r in scored if r['label']]
    outside = [r for r in scored if not r['label']]
    summary = {'photos_found': len(rows), 'scored_four_classes': len(in_scope),
               'scored_outside': len(outside), 'not_scored': len(rows) - len(scored),
               'outside_predictions': {folder: dict(Counter(DISPLAY[r['prediction']] for r in outside
                                                            if r['expert'] == folder))
                                       for folder in OUTSIDE_FOLDERS if any(r['expert'] == folder for r in outside)},
               'look_alike_groups_in_test': inventory.duplicate_groups(
                   [{'path': r['path'], 'label': r['expert'], 'dhash': r['dhash']} for r in scored], 'dhash')}
    if not in_scope:
        return summary
    targets = [classes.index(r['label']) for r in in_scope]

    def scored_metrics(probabilities):
        result = evaluation.metrics(targets, probabilities, classes)
        result['accuracy'] = result.pop('folder_label_agreement')
        cm = result['confusion_matrix_true_rows_predicted_columns']
        result['accuracy_95_range'] = wilson_interval(sum(cm[i][i] for i in range(len(classes))), len(targets))
        for i, row in enumerate(result['per_class']):
            row['folder'] = DISPLAY[row['label']]
            row['recall_95_range'] = wilson_interval(cm[i][i], row['support'])
            row['precision_95_range'] = wilson_interval(cm[i][i], row['predicted'])
            row['trees'] = len({r['tree'] for r in in_scope if r['label'] == row['label'] and r['tree']})
        return result

    summary['app'] = scored_metrics([r['probabilities'] for r in in_scope])
    summary['each_model'] = {name: scored_metrics([r['answers'][name] for r in in_scope]) for name in names}
    summary['agreement'] = []
    for agree in (True, False):
        group = [r for r in in_scope if r['models_agree'] == agree]
        correct = sum(r['prediction'] == r['label'] for r in group)
        summary['agreement'].append({'models_agree': agree, 'photos': len(group), 'correct': correct,
                                     'accuracy': correct / len(group) if group else None,
                                     'accuracy_95_range': wilson_interval(correct, len(group))})
    summary['confidence'] = []
    for step in CONFIDENCE_STEPS:
        sure = [r for r in in_scope if r['confidence'] * 100 >= step]
        correct = sum(r['prediction'] == r['label'] for r in sure)
        summary['confidence'].append({
            'at_least_percent': step, 'photos': len(sure), 'share': len(sure) / len(in_scope),
            'correct': correct, 'accuracy': correct / len(sure) if sure else None,
            'outside_photos': sum(r['confidence'] * 100 >= step for r in outside)})
    return summary


def pct(value):
    return '—' if value is None else f'{value * 100:.1f}%'


def span(pair):
    return '—' if pair is None else f'{pair[0] * 100:.0f}–{pair[1] * 100:.0f}%'


def cell(text):
    return str(text).replace('|', '\\|')


def photo_link(root, path):
    return f'[{cell(path)}](<{(root / path).as_posix()}>)'


def write_report(path, root, rows, ignored, summary, info, classes):
    lines = ['# PalmSense model test on expert-labelled photos', '',
             f'- Date: {info["date"]}',
             f'- Models: {", ".join(info["models"])} (`{info["models_manifest"]}`, SHA-256 '
             f'`{info["models_manifest_sha256"][:16]}…`)',
             f'- Photos folder: `{root.as_posix()}`',
             '- Processing: the same as the app (upload checks, each model\'s own input, '
             'the equal-weight average of the three)']
    training = info['training_manifest']
    lines.append(f'- Training-photo check: against `{training}` ({info["training_images"]:,} images)' if training
                 else '- Training-photo check: **not done** (no training manifest); copies of training '
                      'photos would inflate the result')
    lines += ['', '## Summary', '', '| | Photos |', '| --- | ---: |',
              f'| Found | {summary["photos_found"]} |',
              f'| Scored in the four classes | {summary["scored_four_classes"]} |',
              f'| In Rachis Blight or "Other" (reported, not scored) | {summary["scored_outside"]} |',
              f'| Not scored (see "Not scored") | {summary["not_scored"]} |', '']
    app = summary.get('app')
    if app:
        cm = app['confusion_matrix_true_rows_predicted_columns']
        correct = sum(cm[i][i] for i in range(len(classes)))
        lines += [f'**Accuracy: {pct(app["accuracy"])}** ({correct} of {app["images"]} correct; '
                  f'95% range {span(app["accuracy_95_range"])}).', '',
                  f'- Balanced recall (each class counts the same): {pct(app["balanced_recall"])}',
                  f'- Macro F1: {pct(app["macro_f1"])}',
                  f'- Diseased photos the app called Healthy: {app["diseased_label_predicted_healthy"]}',
                  f'- Healthy photos the app called diseased: {app["healthy_label_predicted_disease"]}', '',
                  '## Per class', '',
                  '| Expert label | Photos | Trees | Correct | Recall | 95% range | App said this | '
                  'Precision | 95% range | F1 |',
                  '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |']
        for i, row in enumerate(app['per_class']):
            lines.append(f'| {row["folder"]} | {row["support"]} | {row["trees"] or "—"} | {cm[i][i]} | '
                         f'{pct(row["recall"]) if row["support"] else "—"} | {span(row["recall_95_range"])} | '
                         f'{row["predicted"]} | {pct(row["precision"]) if row["predicted"] else "—"} | '
                         f'{span(row["precision_95_range"])} | {pct(row["f1"]) if row["support"] else "—"} |')
        none = [row['folder'] for row in app['per_class'] if not row['support']]
        few = [row['folder'] for row in app['per_class'] if 0 < row['support'] < SMALL_SAMPLE]
        lines += ['', 'Recall: of the photos with this expert label, the share the app got right. '
                  'Precision: when the app gives this label, how often the expert agrees. '
                  'The 95% range assumes the photos are independent; several photos of one tree are not.']
        if none:
            lines += ['', f'No photos yet: {", ".join(none)}. Balanced recall and macro F1 leave them out.']
        if few:
            lines += ['', f'Fewer than {SMALL_SAMPLE} photos: {", ".join(few)}. Their numbers can change a lot '
                      'with more photos; read the 95% range, not the single figure.']
        names = [DISPLAY[c] for c in classes]
        lines += ['', '## Confusion matrix', '', 'Rows: expert label. Columns: the app\'s result.', '',
                  '| Expert \\ App | ' + ' | '.join(names) + ' |',
                  '| --- | ' + ' | '.join('---:' for _ in names) + ' |']
        lines += [f'| {names[i]} | ' + ' | '.join(str(v) for v in cm[i]) + ' |' for i in range(len(names))]
        lines += ['', '## Each model alone', '',
                  'The app shows the average of the three; these rows score each model\'s own answer on the '
                  'same photos.', '',
                  '| Model | Accuracy | 95% range | Balanced recall | Macro F1 |',
                  '| --- | ---: | ---: | ---: | ---: |']
        for name, result in summary['each_model'].items():
            lines.append(f'| {cell(name)} | {pct(result["accuracy"])} | {span(result["accuracy_95_range"])} | '
                         f'{pct(result["balanced_recall"])} | {pct(result["macro_f1"])} |')
        lines += ['', '## When the models agree', '',
                  'The app warns when the three models choose different classes. These rows show how often the '
                  'app was right in each case.', '',
                  '| The three models | Photos | Correct | Accuracy | 95% range |',
                  '| --- | ---: | ---: | ---: | ---: |']
        for row in summary['agreement']:
            lines.append(f'| {"agree" if row["models_agree"] else "disagree (the app warns)"} | {row["photos"]} | '
                         f'{row["correct"]} | {pct(row["accuracy"])} | {span(row["accuracy_95_range"])} |')
    else:
        lines += ['No photos in the four class folders were scored, so there is no accuracy figure.']
    outside = [r for r in rows if r['status'] == 'scored' and not r['label']]
    if outside:
        lines += ['', '## Photos in Rachis Blight or "Other"', '',
                  'The models answer only Black Scorch, Fusarium Wilt, Healthy and Leaf Spots, so each of these '
                  'gets a wrong name. A high confidence here means the app can sound sure about a problem it '
                  'does not know.', '',
                  '| Expert folder | App result | Photos | Average confidence |', '| --- | --- | ---: | ---: |']
        for folder, counts in summary['outside_predictions'].items():
            for name, count in Counter(counts).most_common():
                scores = [r['confidence'] for r in outside
                          if r['expert'] == folder and DISPLAY[r['prediction']] == name]
                lines.append(f'| {folder} | {name} | {count} | {pct(sum(scores) / len(scores))} |')
    if app:
        lines += ['', '## Confidence', '',
                  'How often the app is right when it shows at least this confidence. '
                  'Pick any "uncertain result" limit on part of the photos and check it on the rest; '
                  'choosing and checking on the same photos overstates it.', '',
                  '| Confidence at least | Photos | Share of photos | Accuracy | Rachis Blight or "Other" photos |',
                  '| ---: | ---: | ---: | ---: | ---: |']
        for row in summary['confidence']:
            lines.append(f'| {row["at_least_percent"]}% | {row["photos"]} | {pct(row["share"])} | '
                         f'{pct(row["accuracy"])} | {row["outside_photos"]} |')
        wrong = sorted((r for r in rows if r['status'] == 'scored' and r['label'] and r['prediction'] != r['label']),
                       key=lambda r: (classes.index(r['label']), -r['confidence']))
        lines += ['', '## Wrong results', '']
        if wrong:
            lines += ['| Photo | Expert | App | Confidence | Models agree |', '| --- | --- | --- | ---: | --- |']
            lines += [f'| {photo_link(root, r["path"])} | {r["expert"]} | {DISPLAY[r["prediction"]]} | '
                      f'{pct(r["confidence"])} | {"yes" if r["models_agree"] else "no"} |' for r in wrong]
        else:
            lines.append('None.')
    if summary['look_alike_groups_in_test']:
        lines += ['', '## Look-alike photos inside the test', '',
                  'These scored photos look almost the same (same dHash). That is fine for different leaves; '
                  'burst shots of one leaf make the result look surer than it is.', '']
        lines += ['- ' + ', '.join(photo_link(root, p) for p in group['paths'])
                  for group in summary['look_alike_groups_in_test']]
    excluded = [r for r in rows if r['status'] == 'excluded']
    if excluded:
        lines += ['', '## Not scored', '', '| Photo | Folder | Reason |', '| --- | --- | --- |']
        lines += [f'| {photo_link(root, r["path"])} | {cell(r["folder"])} | {cell(r["reason"])} |' for r in excluded]
    if ignored:
        lines += ['', '## Ignored files (not photos)', ''] + [f'- {cell(p)}' for p in ignored]
    lines += ['', '## Limits', '',
              '- The result is only as good as the expert labels. Labels must come from examining the palm, '
              'not from the app\'s answer.',
              '- This tests the classifier only, not the AI photo explanation or its "not a date palm" warning.',
              '- Photos from the training collection are not scored. A photo of the same palm from the '
              'internet or another source can still be related to training images without matching them.', '']
    path.write_text('\n'.join(lines), encoding='utf-8')


def write_predictions(path, rows, classes, names):
    fields = (['path', 'expert_folder', 'tree', 'status', 'reason', 'app_result', 'confidence_percent', 'correct',
               'models_agree'] + [f'score_{DISPLAY[c]}' for c in classes] + [f'{name} result' for name in names])
    with path.open('w', newline='', encoding='utf-8-sig') as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            out = {'path': row['path'], 'expert_folder': row['folder'], 'tree': row['tree'],
                   'status': row['status'], 'reason': row.get('reason', '')}
            if 'prediction' in row:
                out.update({'app_result': DISPLAY[row['prediction']],
                            'confidence_percent': round(row['confidence'] * 100, 2),
                            'models_agree': 'yes' if row['models_agree'] else 'no',
                            **{f'score_{DISPLAY[c]}': round(float(row['probabilities'][i]) * 100, 2)
                               for i, c in enumerate(classes)},
                            **{f'{name} result': DISPLAY[row['model_results'][name]] for name in names}})
                if row['status'] == 'scored' and row['label']:
                    out['correct'] = 'yes' if row['prediction'] == row['label'] else 'no'
            writer.writerow(out)


def run(photos_root, output, models, classes, training_manifest=None, info=None, log=print, predict=None):
    root = Path(photos_root).resolve(strict=True)
    output = Path(output).resolve()
    if output == root or root in output.parents:
        raise ValueError('Output must be outside the photos folder')
    if (output / 'report.md').exists():
        raise ValueError('The output folder already has a report; use a new folder')
    if sorted(classes) != sorted(FOLDER_LABELS.values()):
        raise ValueError('Model classes do not match the test folders: ' + ', '.join(classes))
    if not models:
        raise ValueError('No models to test')
    rows, ignored = collect_photos(root)
    if not rows:
        raise ValueError(f'No photos found. Put them in these folders inside {root}: ' + ', '.join(FOLDER_NAMES))
    training = load_training_index(training_manifest) if training_manifest else None
    names = [model.name for model in models]
    run_models(rows, root, models, classes, predict or model_files.probabilities, log)
    mark_excluded(rows, training)
    summary = summarize(rows, classes, names)
    info = {**(info or {}), 'date': datetime.datetime.now().strftime('%Y-%m-%d %H:%M'),
            'photos_folder': str(root), 'classes': classes, 'models': names,
            'result': 'equal-weight average of the models, as the app',
            'training_manifest': str(training_manifest) if training else None,
            'training_manifest_sha256': hashlib.sha256(Path(training_manifest).read_bytes()).hexdigest()
            if training else None,
            'training_images': training['images'] if training else 0,
            'script_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest()}
    info.setdefault('models_manifest', 'models passed in by caller')
    info.setdefault('models_manifest_sha256', '')
    output.mkdir(parents=True, exist_ok=True)
    write_predictions(output / 'predictions.csv', rows, classes, names)
    (output / 'metrics.json').write_text(json.dumps({
        **info, **summary,
        'not_scored': [{'path': r['path'], 'reason': r['reason']} for r in rows if r['status'] == 'excluded'],
        'ignored_files': ignored}, indent=2, ensure_ascii=False), encoding='utf-8')
    write_report(output / 'report.md', root, rows, ignored, summary, info, classes)
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--photos', type=Path, default=DEFAULT_PHOTOS)
    parser.add_argument('--models', type=Path, default=DEFAULT_MODELS,
                        help='folder with models.json and the model files (default: the app\'s, backend_ai/models)')
    parser.add_argument('--training-manifest', type=Path,
                        help='manifest.json from audit_model_dataset.py (default: the 2026-10-19 audit, if present)')
    parser.add_argument('--output', type=Path, help='new folder for the results (default: .runtime/model-test/<time>)')
    args = parser.parse_args()
    manifest = args.training_manifest
    if manifest is None and DEFAULT_TRAINING_MANIFEST.exists():
        manifest = DEFAULT_TRAINING_MANIFEST
    elif manifest is not None and not manifest.exists():
        parser.error(f'Training manifest not found: {manifest}')
    if manifest is None:
        print('Warning: no training manifest; copies of training photos cannot be detected.')
    output = args.output or PROJECT / '.runtime' / 'model-test' / datetime.datetime.now().strftime('%Y-%m-%d-%H%M%S')
    models_file = (args.models / model_files.MANIFEST).resolve()
    if not models_file.exists():
        parser.error(f'No {model_files.MANIFEST} in {args.models}')
    models, classes = model_files.load_models(str(args.models))
    info = {'models_manifest': models_file.relative_to(PROJECT).as_posix() if PROJECT in models_file.parents
            else str(models_file),
            'models_manifest_sha256': hashlib.sha256(models_file.read_bytes()).hexdigest()}
    try:
        summary = run(args.photos, output, models, classes, manifest, info)
    except (ValueError, FileNotFoundError) as error:
        parser.exit(1, f'Error: {error}\n')
    print(f'Done. {summary["scored_four_classes"]} photos scored in the four classes, '
          f'{summary["scored_outside"]} in Rachis Blight or Other, {summary["not_scored"]} not scored.')
    if 'app' in summary:
        low, high = summary['app']['accuracy_95_range']
        print(f'Accuracy: {summary["app"]["accuracy"] * 100:.1f}% (95% range {low * 100:.0f}-{high * 100:.0f}%)')
    print(f'Report: {Path(output).resolve() / "report.md"}')


if __name__ == '__main__':
    main()
