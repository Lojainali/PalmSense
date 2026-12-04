"""Bookkeeping tests for the expert-photo test, not a measure of diagnosis accuracy."""
from contextlib import redirect_stdout
import csv
import io
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import numpy as np
from PIL import Image

from scripts import audit_model_dataset as inventory
from scripts import evaluate_expert_photos as expert

# The app's four classes, in the order backend_ai/model_files.py returns them.
CLASSES = ['4. Black Scorch', '6. Fusarium Wilt', 'Healthy sample', 'Leaf spots']
TEMP_ROOT = Path(__file__).resolve().parents[1] / '.runtime' / 'tmp'
MODELS = [SimpleNamespace(name=name) for name in ('Model A', 'Model B', 'Model C')]


def colour_answer(model, image):
    """Red photos -> Black Scorch, blue -> Leaf Spots, green -> Fusarium Wilt,
    except that Model C calls green Healthy."""
    red, green, blue = np.asarray(image, dtype=float).mean(axis=(0, 1))
    if red >= max(green, blue):
        return np.array([.9, .05, .03, .02])
    if blue >= green:
        return np.array([.05, .05, .1, .8])
    return np.array([.1, .2, .6, .1]) if model.name == 'Model C' else np.array([.1, .8, .05, .05])


def encoded(image_format, size=(26, 18), **options):
    buffer = io.BytesIO()
    with Image.new('RGB', size, (200, 30, 40)) as image:
        image.save(buffer, format=image_format, **options)
    return buffer.getvalue()


def animated(image_format):
    buffer = io.BytesIO()
    frames = [Image.new('RGB', (8, 8), colour) for colour in ('red', 'blue')]
    frames[0].save(buffer, format=image_format, save_all=True, append_images=frames[1:])
    return buffer.getvalue()


class AppParityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with redirect_stdout(io.StringIO()):
            from backend_ai import main as api
        cls.api = api

    def predict_with_app(self, data, answers=None):
        """The app's predict_image with stand-in models; each answers from answers, or evenly."""
        api = self.api
        answers = answers or {'Stand-in': np.full(len(CLASSES), 1 / len(CLASSES))}
        models = {name: SimpleNamespace(name=name) for name in answers}
        with patch.object(api, 'model_ready', True), patch.object(api, 'ml_models', models), \
                patch.object(api, 'ml_weights', {name: 1 / len(models) for name in models}), \
                patch.object(api, 'ml_class_names', CLASSES), \
                patch.object(api, 'probabilities', side_effect=lambda model, _: answers[model.name]), \
                redirect_stdout(io.StringIO()):
            return api.predict_image(data)

    def app_refusal(self, data):
        from fastapi import HTTPException
        try:
            self.predict_with_app(data)
        except HTTPException as error:
            return error.detail
        return None

    def test_upload_checks_refuse_the_same_photos_as_the_app(self):
        self.assertEqual(expert.MAX_IMAGE_BYTES, self.api.MAX_IMAGE_BYTES)
        self.assertEqual(expert.MAX_IMAGE_PIXELS, self.api.MAX_IMAGE_PIXELS)
        payloads = {'png': encoded('PNG'), 'jpeg': encoded('JPEG'), 'webp': encoded('WEBP'),
                    'bmp': encoded('BMP'), 'gif': animated('GIF'), 'animated webp': animated('WEBP'),
                    'empty': b'', 'not an image': b'not an image'}
        for name, data in payloads.items():
            with self.subTest(name):
                image, refusal = expert.open_like_app(data)
                self.assertEqual(refusal, self.app_refusal(data))
                self.assertEqual(image is None, refusal is not None)
        self.assertIsNone(expert.open_like_app(payloads['png'])[1])
        self.assertIsNotNone(expert.open_like_app(payloads['bmp'])[1])
        for limit, value in [('MAX_IMAGE_BYTES', 10), ('MAX_IMAGE_PIXELS', 100)]:
            with self.subTest(limit), patch.object(expert, limit, value), patch.object(self.api, limit, value):
                image, refusal = expert.open_like_app(payloads['png'])
                self.assertIsNone(image)
                self.assertEqual(refusal, self.app_refusal(payloads['png']))

    def test_the_result_is_the_app_average_of_the_models(self):
        answers = {'A': np.array([.7, .1, .1, .1]), 'B': np.array([.2, .5, .2, .1]),
                   'C': np.array([.1, .1, .1, .7])}
        app = self.predict_with_app(encoded('PNG'), answers)
        mine = expert.average(list(answers.values()))
        self.assertEqual(app['predictedClass'], CLASSES[int(mine.argmax())])
        self.assertEqual({row['name']: row['confidence'] for row in app['differential'] if row['name'] in CLASSES},
                         {name: round(float(mine[i]) * 100, 2) for i, name in enumerate(CLASSES)})

    def test_photos_are_turned_upright_as_the_app_does(self):
        pixels = np.random.default_rng(3).integers(0, 256, (90, 140, 3), dtype=np.uint8)
        exif = Image.Exif()
        exif[0x0112] = 6  # Phone held upright: the app turns the photo before reading it.
        buffer = io.BytesIO()
        Image.fromarray(pixels).save(buffer, format='JPEG', exif=exif)
        image, refusal = expert.open_like_app(buffer.getvalue())
        self.assertIsNone(refusal)
        self.assertEqual(image.size, (90, 140))


class ExclusionTests(unittest.TestCase):
    def test_training_photos_copies_and_conflicts_are_not_scored(self):
        scorch, healthy, spots = CLASSES[0], CLASSES[2], CLASSES[3]
        rows = [
            {'path': 'Healthy/1.jpg', 'label': healthy, 'pixel_sha256': 'p-train', 'dhash': 'x1'},
            {'path': 'Healthy/2.jpg', 'label': healthy, 'pixel_sha256': 'p2', 'dhash': 'd-train'},
            {'path': 'Healthy/3.jpg', 'label': healthy, 'pixel_sha256': 'p3', 'dhash': 'x3'},
            {'path': 'Healthy/sub/3-copy.png', 'label': healthy, 'pixel_sha256': 'p3', 'dhash': 'x3'},
            {'path': 'Black Scorch/4.jpg', 'label': scorch, 'pixel_sha256': 'p4', 'dhash': 'x4'},
            {'path': 'Other/4.jpg', 'label': None, 'pixel_sha256': 'p4', 'dhash': 'x4'},
            {'path': 'Leaf Spots/5.heic', 'label': spots, 'reason': 'The app would refuse it: x'},
            {'path': 'Other/6.jpg', 'label': None, 'pixel_sha256': 'p6', 'dhash': 'x6'},
        ]
        training = {'images': 2, 'pixels': {'p-train': 'healty/a.png'}, 'dhashes': {'d-train': 'healty/b.png'}}
        expert.mark_excluded(rows, training)
        reasons = {row['path']: row.get('reason') for row in rows}
        self.assertEqual(reasons['Healthy/1.jpg'], 'Same photo as training image healty/a.png')
        self.assertIn('Looks like training image healty/b.png', reasons['Healthy/2.jpg'])
        self.assertIsNone(reasons['Healthy/3.jpg'])
        self.assertEqual(reasons['Healthy/sub/3-copy.png'], 'Copy of Healthy/3.jpg')
        self.assertIn('two folders', reasons['Black Scorch/4.jpg'])
        self.assertIn('two folders', reasons['Other/4.jpg'])
        self.assertEqual(reasons['Leaf Spots/5.heic'], 'The app would refuse it: x')
        self.assertEqual({row['path'] for row in rows if row['status'] == 'scored'},
                         {'Healthy/3.jpg', 'Other/6.jpg'})

    def test_without_training_manifest_only_copies_are_dropped(self):
        rows = [{'path': 'Healthy/1.jpg', 'label': CLASSES[2], 'pixel_sha256': 'p1', 'dhash': 'x'}]
        expert.mark_excluded(rows, None)
        self.assertEqual(rows[0]['status'], 'scored')

    def test_wilson_interval_matches_hand_computation(self):
        low, high = expert.wilson_interval(8, 10)
        self.assertAlmostEqual(low, .4902, places=4)
        self.assertAlmostEqual(high, .9433, places=4)
        self.assertEqual(expert.wilson_interval(10, 10)[1], 1.0)
        self.assertEqual(expert.wilson_interval(0, 10)[0], 0.0)
        self.assertIsNone(expert.wilson_interval(0, 0))


class FolderRunTests(unittest.TestCase):
    def setUp(self):
        TEMP_ROOT.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(prefix='expert-test-', dir=TEMP_ROOT)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'photos'
        self.root.mkdir()
        self.output = Path(self.temp.name) / 'results'
        self.rng = np.random.default_rng(11)

    def add_photo(self, relative, colour, image_format='PNG'):
        """A colour with light noise, so photos differ in pixels and dHash."""
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        noise = self.rng.integers(-20, 21, (24, 32, 3))
        pixels = np.clip(np.array(colour) + noise, 0, 255).astype(np.uint8)
        Image.fromarray(pixels).save(path, format=image_format)
        return path

    def snapshot(self):
        return {p.relative_to(self.root).as_posix(): (p.read_bytes(), p.stat().st_mtime_ns)
                for p in self.root.rglob('*') if p.is_file()}

    def run_test(self, output=None, manifest=None):
        return expert.run(self.root, output or self.output, MODELS, CLASSES, manifest,
                          log=lambda _: None, predict=colour_answer)

    def test_folders_map_any_letter_case_and_record_trees(self):
        self.add_photo('black scorch/tree-01/a.png', (220, 20, 20))
        self.add_photo('HEALTHY/b.png', (20, 220, 20))
        self.add_photo('Other/c.png', (20, 20, 220))
        self.add_photo('rachis blight/d.png', (20, 20, 220))
        (self.root / 'HEALTHY' / 'notes.txt').write_text('expert notes', encoding='utf-8')
        (self.root / 'README.md').write_text('instructions', encoding='utf-8')
        photos, ignored = expert.collect_photos(self.root)
        by_path = {row['path']: row for row in photos}
        self.assertEqual(set(by_path), {'black scorch/tree-01/a.png', 'HEALTHY/b.png', 'Other/c.png',
                                        'rachis blight/d.png'})
        self.assertEqual(by_path['black scorch/tree-01/a.png']['label'], CLASSES[0])
        self.assertEqual(by_path['black scorch/tree-01/a.png']['tree'], 'tree-01')
        self.assertEqual(by_path['HEALTHY/b.png']['label'], CLASSES[2])
        self.assertEqual(by_path['HEALTHY/b.png']['tree'], '')
        # The models cannot answer these two, so they are reported, not scored.
        self.assertEqual([(by_path[p]['label'], by_path[p]['expert']) for p in ('Other/c.png', 'rachis blight/d.png')],
                         [(None, 'Other'), (None, 'Rachis Blight')])
        self.assertEqual(ignored, ['HEALTHY/notes.txt'])

    def test_unknown_folder_or_loose_photo_is_rejected(self):
        self.add_photo('Brown Spots/a.png', (90, 60, 20))
        with self.assertRaisesRegex(ValueError, 'Unknown folders: Brown Spots'):
            expert.collect_photos(self.root)
        (self.root / 'Brown Spots' / 'a.png').unlink()
        (self.root / 'Brown Spots').rmdir()
        self.add_photo('loose.png', (90, 60, 20))
        with self.assertRaisesRegex(ValueError, 'inside a diagnosis folder: loose.png'):
            expert.collect_photos(self.root)

    def test_run_scores_photos_writes_results_and_leaves_photos_untouched(self):
        self.add_photo('Black Scorch/tree-1/red1.png', (230, 10, 10))
        self.add_photo('Black Scorch/tree-2/red2.jpg', (210, 30, 20), 'JPEG')
        self.add_photo('Healthy/green.png', (20, 220, 30))
        self.add_photo('Other/blue.png', (20, 30, 220))
        self.add_photo('Rachis Blight/blue2.png', (30, 20, 210))
        self.add_photo('Fusarium Wilt/photo.bmp', (20, 220, 30), 'BMP')
        training_copy = self.add_photo('Healthy/from-training.png', (30, 200, 40))
        (self.root / 'Leaf Spots').mkdir()
        (self.root / 'Leaf Spots' / 'notes.txt').write_text('not a photo', encoding='utf-8')
        with Image.open(training_copy) as image:
            fingerprint = inventory.pixel_hash(image.convert('RGB'))
        manifest = Path(self.temp.name) / 'manifest.json'
        manifest.write_text(json.dumps([{'status': 'ok', 'path': 'healty/x.png',
                                         'pixel_sha256': fingerprint, 'dhash': 'no-match'}]), encoding='utf-8')
        before = self.snapshot()
        with self.assertRaisesRegex(ValueError, 'outside the photos folder'):
            self.run_test(self.root / 'results')
        summary = self.run_test(manifest=manifest)
        self.assertEqual(self.snapshot(), before)

        self.assertEqual((summary['photos_found'], summary['scored_four_classes'],
                          summary['scored_outside'], summary['not_scored']), (7, 3, 2, 2))
        app = summary['app']
        self.assertAlmostEqual(app['accuracy'], 2 / 3)
        cm = app['confusion_matrix_true_rows_predicted_columns']
        self.assertEqual(cm[0], [2, 0, 0, 0])
        self.assertEqual(cm[2], [0, 1, 0, 0])
        self.assertEqual(app['diseased_label_predicted_healthy'], 0)
        self.assertEqual(app['healthy_label_predicted_disease'], 1)
        self.assertEqual(app['per_class'][0]['trees'], 2)
        # Model C alone called the green Healthy photo right; the average did not.
        self.assertEqual({name: round(result['accuracy'], 3) for name, result in summary['each_model'].items()},
                         {'Model A': .667, 'Model B': .667, 'Model C': 1.0})
        self.assertEqual([(row['models_agree'], row['photos'], row['correct']) for row in summary['agreement']],
                         [(True, 2, 2), (False, 1, 0)])
        self.assertEqual(summary['outside_predictions'], {'Rachis Blight': {'Leaf Spots': 1},
                                                          'Other': {'Leaf Spots': 1}})

        with (self.output / 'predictions.csv').open(encoding='utf-8-sig', newline='') as stream:
            rows = {row['path']: row for row in csv.DictReader(stream)}
        self.assertEqual(len(rows), 7)
        self.assertEqual(rows['Black Scorch/tree-1/red1.png']['correct'], 'yes')
        self.assertEqual(rows['Healthy/green.png']['correct'], 'no')
        self.assertEqual(rows['Healthy/green.png']['app_result'], 'Fusarium Wilt')
        self.assertEqual(rows['Healthy/green.png']['models_agree'], 'no')
        self.assertEqual(rows['Healthy/green.png']['Model C result'], 'Healthy')
        self.assertEqual(rows['Other/blue.png']['correct'], '')
        self.assertEqual(rows['Healthy/from-training.png']['status'], 'excluded')
        self.assertIn('refuse', rows['Fusarium Wilt/photo.bmp']['reason'])
        metrics = json.loads((self.output / 'metrics.json').read_text(encoding='utf-8'))
        self.assertEqual(metrics['ignored_files'], ['Leaf Spots/notes.txt'])
        self.assertEqual(metrics['training_images'], 1)
        self.assertEqual(metrics['models'], ['Model A', 'Model B', 'Model C'])
        report = (self.output / 'report.md').read_text(encoding='utf-8')
        for text in ['**Accuracy: 66.7%** (2 of 3 correct', 'No photos yet: Fusarium Wilt, Leaf Spots',
                     'Same photo as training image healty/x.png', 'Leaf Spots/notes.txt',
                     '| Rachis Blight | Leaf Spots | 1 |', '| Model C | 100.0% |',
                     '| disagree (the app warns) | 1 | 0 | 0.0% |']:
            self.assertIn(text, report)

        with self.assertRaisesRegex(ValueError, 'already has a report'):
            self.run_test(manifest=manifest)

    def test_empty_folders_give_clear_error(self):
        (self.root / 'Healthy').mkdir()
        with self.assertRaisesRegex(ValueError, 'No photos found'):
            self.run_test()
        self.assertFalse(self.output.exists())


if __name__ == '__main__':
    unittest.main()
