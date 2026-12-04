"""Offline bookkeeping tests, not tests of agricultural classification accuracy."""
from collections import Counter
from contextlib import redirect_stdout
import copy
import hashlib
import io
import json
import math
from pathlib import Path
import tempfile
import unittest

import numpy as np
from PIL import Image

from scripts import audit_model_dataset as inventory
from scripts import evaluate_model_dataset as evaluation

CLASSES = ['4. Black Scorch', '6. Fusarium Wilt', '7. Rachis Blight',
           'Healthy sample', 'Leaf spots']
TEMP_ROOT = Path(__file__).resolve().parents[1] / '.runtime' / 'tmp'


class DatasetInventoryTests(unittest.TestCase):
    def setUp(self):
        TEMP_ROOT.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(prefix='dataset-tools-', dir=TEMP_ROOT)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'dataset'
        self.root.mkdir()
        self.output = Path(self.temp.name) / 'audit'

    def add_image(self, relative, color, image_format='PNG'):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        with Image.new('RGB', (13, 9), color) as image:
            image.save(path, format=image_format)
        return path

    def snapshot(self):
        return {path.relative_to(self.root).as_posix():
                (path.read_bytes(), path.stat().st_mtime_ns)
                for path in self.root.rglob('*') if path.is_file()}

    def test_audit_maps_labels_deduplicates_pixels_and_preserves_originals(self):
        self.add_image('healty/nested/healthy.png', (25, 120, 30))
        self.add_image('Leaf spots+brown spots/nested/leaf.png', (85, 70, 10))
        self.add_image('4. Black Scorch/original.png', (50, 30, 20))
        self.add_image('4. Black Scorch/same-pixels.bmp', (50, 30, 20), 'BMP')
        before = self.snapshot()
        self.assertLess(sorted(inventory.CLASS_MAP).index('Leaf spots+brown spots'),
                        sorted(inventory.CLASS_MAP).index('healty'))
        with redirect_stdout(io.StringIO()):
            summary = inventory.audit(self.root, self.output)
        manifest = json.loads((self.output / 'manifest.json').read_text(encoding='utf-8'))
        by_path = {row['path']: row for row in manifest}
        self.assertEqual(by_path['healty/nested/healthy.png']['label'], CLASSES[3])
        self.assertEqual(by_path['Leaf spots+brown spots/nested/leaf.png']['label'], CLASSES[4])
        original = by_path['4. Black Scorch/original.png']
        duplicate = by_path['4. Black Scorch/same-pixels.bmp']
        self.assertNotEqual(original['sha256'], duplicate['sha256'])
        self.assertEqual(original['pixel_sha256'], duplicate['pixel_sha256'])
        self.assertEqual(summary['valid_images'], 4)
        self.assertEqual(summary['pixel_duplicate_groups'], 1)
        self.assertEqual(summary['pixel_duplicate_extra_copies'], 1)
        self.assertEqual(summary['byte_duplicate_groups'], 0)
        self.assertEqual(summary['cross_label_exact_groups'], 0)
        self.assertEqual(self.snapshot(), before)

    def test_audit_rejects_output_inside_dataset_before_writing(self):
        self.add_image('healty/leaf.png', (25, 120, 30))
        before = self.snapshot()
        for output in [self.root, self.root / 'generated-audit']:
            with self.subTest(output=output):
                with self.assertRaisesRegex(ValueError, 'outside the original dataset'):
                    inventory.audit(self.root, output)
        self.assertFalse((self.root / 'generated-audit').exists())
        self.assertEqual(self.snapshot(), before)

    def test_verify_sources_rejects_changed_file_even_with_cached_pixel_key(self):
        path = self.add_image('healty/leaf.png', (25, 120, 30))
        row = {'path': 'healty/leaf.png', 'pixel_sha256': 'already-cached-key',
               'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}
        evaluation.verify_sources(self.root, [row])
        path.write_bytes(b'changed synthetic fixture')
        with self.assertRaisesRegex(ValueError, 'Dataset changed since inventory'):
            evaluation.verify_sources(self.root, [row])

    def test_verify_sources_rejects_path_outside_dataset(self):
        outside = self.root.parent / 'outside.bin'
        outside.write_bytes(b'synthetic sibling fixture')
        row = {'path': '../outside.bin',
               'sha256': hashlib.sha256(outside.read_bytes()).hexdigest()}
        with self.assertRaisesRegex(ValueError, 'escaped dataset root'):
            evaluation.verify_sources(self.root, [row])


class EvaluationSelectionTests(unittest.TestCase):
    @staticmethod
    def manifest():
        rows = [{'status': 'ok', 'label': label,
                 'pixel_sha256': f'{index}-{sample}', 'path': f'{index}/sample-{sample}.png'}
                for index, label in enumerate(CLASSES) for sample in range(3)]
        rows.append({**rows[0], 'path': '0/z-duplicate.bmp'})
        rows.extend([
            {'status': 'ok', 'label': CLASSES[3], 'pixel_sha256': 'conflict',
             'path': 'healthy/conflict.png'},
            {'status': 'ok', 'label': CLASSES[4], 'pixel_sha256': 'conflict',
             'path': 'leaf/conflict.png'},
            {'status': 'invalid', 'label': CLASSES[0], 'path': 'broken.png'},
        ])
        return rows

    def test_selection_is_balanced_unique_deterministic_and_excludes_conflicts(self):
        manifest = self.manifest()
        before = copy.deepcopy(manifest)
        selected = evaluation.select_images(manifest, CLASSES, 2, 42)
        self.assertEqual(Counter(row['label'] for row in selected),
                         Counter({label: 2 for label in CLASSES}))
        self.assertEqual(len({row['pixel_sha256'] for row in selected}), 10)
        self.assertNotIn('conflict', {row['pixel_sha256'] for row in selected})
        self.assertEqual(selected, evaluation.select_images(manifest, CLASSES, 2, 42))
        self.assertEqual(selected, evaluation.select_images(list(reversed(manifest)), CLASSES, 2, 42))
        all_unique = evaluation.select_images(manifest, CLASSES, 0, 42)
        self.assertEqual(len(all_unique), 15)
        representative = next(row for row in all_unique if row['pixel_sha256'] == '0-0')
        self.assertEqual(representative['path'], '0/sample-0.png')
        self.assertEqual(manifest, before)

    def test_unknown_valid_label_is_rejected(self):
        manifest = self.manifest()
        manifest.append({'status': 'ok', 'label': 'unmapped',
                         'pixel_sha256': 'new', 'path': 'unmapped.png'})
        with self.assertRaisesRegex(ValueError, 'label missing from checkpoint'):
            evaluation.select_images(manifest, CLASSES, 2, 42)


class EvaluationMathTests(unittest.TestCase):
    def test_metrics_match_hand_computed_confusion_and_healthy_errors(self):
        classes = ['Healthy sample', '4. Black Scorch', 'Leaf spots']
        targets = [0, 0, 0, 1, 1, 2, 2]
        predictions = [0, 0, 1, 0, 2, 2, 2]
        result = evaluation.metrics(targets, np.eye(3)[predictions], classes)
        self.assertEqual(result['confusion_matrix_true_rows_predicted_columns'],
                         [[2, 1, 0], [1, 0, 1], [0, 0, 2]])
        self.assertAlmostEqual(result['folder_label_agreement'], 4 / 7)
        self.assertAlmostEqual(result['balanced_recall'], 5 / 9)
        self.assertAlmostEqual(result['macro_f1'], 22 / 45)
        self.assertEqual(result['diseased_label_predicted_healthy'], 1)
        self.assertEqual(result['healthy_label_predicted_disease'], 1)
        healthy, scorch, leaf = result['per_class']
        self.assertEqual((healthy['support'], healthy['predicted']), (3, 3))
        self.assertAlmostEqual(healthy['precision'], 2 / 3)
        self.assertAlmostEqual(healthy['recall'], 2 / 3)
        self.assertEqual((scorch['precision'], scorch['recall'], scorch['f1']), (0, 0, 0))
        self.assertAlmostEqual(leaf['precision'], 2 / 3)
        self.assertEqual(leaf['recall'], 1)
        self.assertAlmostEqual(leaf['f1'], 0.8)

    def test_offset_tracks_reordered_black_scorch_and_does_not_mutate_logits(self):
        classes = ['Leaf spots', 'Healthy sample', '4. Black Scorch']
        logits = np.array([[0., 0., 2.]] * 4 + [[math.log(2), math.log(3), math.log(5)]])
        before = logits.copy()
        result = evaluation.pipeline_probabilities(logits, classes)
        raw = np.array([1., 1., math.exp(2)]) / (2 + math.exp(2))
        np.testing.assert_allclose(result['direct_resize_raw'], raw)
        np.testing.assert_allclose(result['current_tta_no_offset'], raw)
        np.testing.assert_allclose(result['current_app_tta_offset'], [1 / 3] * 3)
        np.testing.assert_allclose(result['notebook_validation_raw'], [.2, .3, .5])
        raw_odds = result['current_tta_no_offset'][2] / result['current_tta_no_offset'][0]
        shifted_odds = result['current_app_tta_offset'][2] / result['current_app_tta_offset'][0]
        self.assertAlmostEqual(shifted_odds / raw_odds, math.exp(-2))
        np.testing.assert_array_equal(logits, before)

    def test_tta_averages_view_probabilities_instead_of_logits(self):
        classes = ['Healthy sample', 'Leaf spots', '4. Black Scorch']
        logits = np.zeros((5, 3))
        logits[0, 0] = math.log(3)
        logits[1, 1] = math.log(2)
        result = evaluation.pipeline_probabilities(logits, classes)
        expected_raw = (np.array([.6, .2, .2]) + np.array([.25, .5, .25]) + 2 / 3) / 4
        np.testing.assert_allclose(result['current_tta_no_offset'], expected_raw)
        penalty = math.exp(-2)
        expected_shifted = (
            np.array([3, 1, penalty]) / (4 + penalty)
            + np.array([1, 2, penalty]) / (3 + penalty)
            + 2 * np.array([1, 1, penalty]) / (2 + penalty)
        ) / 4
        np.testing.assert_allclose(result['current_app_tta_offset'], expected_shifted)
        np.testing.assert_allclose(result['notebook_validation_raw'], [1 / 3] * 3)


if __name__ == '__main__':
    unittest.main()
