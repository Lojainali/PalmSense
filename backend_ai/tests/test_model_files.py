"""The paper's models as the server runs them (backend_ai/model_files.py)."""
import json
import os
import unittest

import numpy as np
from PIL import Image

from backend_ai import model_files


def leaf_photo(width, height, seed=0) -> Image.Image:
    pixels = np.random.default_rng(seed).integers(0, 256, (height, width, 3), dtype=np.uint8)
    return Image.fromarray(pixels, "RGB")


SIZES = [(32, 48), (640, 480), (300, 900), (224, 224), (256, 300), (257, 255), (1601, 1200)]


class InputTests(unittest.TestCase):
    def test_vit_and_cnn_input_is_the_papers_test_transform(self):
        from torchvision import transforms
        paper = transforms.Compose([transforms.Resize((224, 224)), transforms.ToTensor(),
                                    transforms.Normalize([0.485, 0.456, 0.406], [0.229, 0.224, 0.225])])
        for size in SIZES:
            with self.subTest(size=size):
                image = leaf_photo(*size)
                got = model_files.imagenet_input(image)
                self.assertEqual((got.shape, got.dtype), ((1, 3, 224, 224), np.float32))
                self.assertLess(float(np.abs(got[0] - paper(image).numpy()).max()), 1e-5)

    def test_yolo_input_is_ultralytics_classification_transform(self):
        from torchvision import transforms
        ultralytics_like = transforms.Compose([transforms.Resize(224), transforms.CenterCrop(224),
                                               transforms.ToTensor()])
        for size in SIZES:
            with self.subTest(size=size):
                image = leaf_photo(*size)
                got = model_files.yolo_input(image)
                self.assertLess(float(np.abs(got[0] - ultralytics_like(image).numpy()).max()), 1e-5)

    def test_a_class_only_one_model_has_is_dropped(self):
        yolo = np.array([0.1, 0.2, 0.3, 0.2, 0.2])  # with Rachis_Blight last
        got = model_files.aligned(yolo, ["Black_Scorch", "Fusarium_Wilt", "Healthy", "Leaf_Spots", "Rachis_Blight"],
                                  ["Black_Scorch", "Fusarium_Wilt", "Healthy", "Leaf_Spots"])
        np.testing.assert_allclose(got, [0.125, 0.25, 0.375, 0.25])


class PaperModelTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.models, cls.classes = model_files.load_models()

    def test_the_three_models_and_four_classes_are_loaded(self):
        self.assertEqual([model.kind for model in self.models], ["vit", "yolo", "cnn_svm"])
        self.assertEqual(self.classes, ["4. Black Scorch", "6. Fusarium Wilt", "Healthy sample", "Leaf spots"])

    def test_each_model_gives_four_probabilities(self):
        for seed, model in enumerate(self.models):
            with self.subTest(model=model.name):
                got = model_files.probabilities(model, leaf_photo(640, 480, seed))
                self.assertEqual(got.shape, (4,))
                self.assertTrue(np.isfinite(got).all())
                self.assertAlmostEqual(float(got.sum()), 1.0, places=5)

    def test_the_conversion_was_checked_against_the_originals(self):
        with open(os.path.join(model_files.MODELS_DIR, model_files.MANIFEST), encoding="utf-8") as source:
            manifest = json.load(source)
        for entry in manifest["models"]:
            with self.subTest(model=entry["name"]):
                check = entry["conversion_check"]
                self.assertGreaterEqual(check.get("agreement", check.get("int8_agreement")), 0.97)
                for name in entry["files"]:
                    self.assertTrue(os.path.isfile(os.path.join(model_files.MODELS_DIR, name)), name)


if __name__ == "__main__":
    unittest.main()
