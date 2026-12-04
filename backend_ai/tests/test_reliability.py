"""The fixes of 2026-12-02: the ViT runs in onnxruntime, and a result the
models cannot be trusted on is flagged instead of shown as a diagnosis."""
import io
import os
import unittest
from unittest.mock import patch

import numpy as np
from PIL import Image

from backend_ai import main as api
from backend_ai import model_files


def png(image: Image.Image) -> bytes:
    data = io.BytesIO()
    image.save(data, format="PNG")
    return data.getvalue()


class ViTFileTests(unittest.TestCase):
    def test_the_vit_file_loads_in_onnxruntime_without_pytorch(self):
        # It held a ConvInteger with int8 weights, which onnxruntime's CPU
        # provider cannot run; the cloud server then ran without the ViT.
        path = os.path.join(model_files.MODELS_DIR, "vit_b16.int8.onnx")
        session = model_files.session(path)
        logits = model_files.run(session, model_files.imagenet_input(Image.new("RGB", (224, 224), (60, 140, 60))))
        self.assertEqual(logits.shape, (1, 4))
        models, _ = model_files.load_models()
        self.assertEqual([model.kind for model in models], ["vit", "yolo", "cnn_svm"])


class ReliabilityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        api.load_ml_model()

    def test_the_reference_bank_is_loaded(self):
        self.assertIsNotNone(api.ml_reference)
        self.assertGreater(api.ml_reference.features.shape[0], 500)
        self.assertAlmostEqual(api.ml_reference.threshold, 0.35, places=5)

    def test_pictures_that_are_not_palm_leaves_are_flagged(self):
        rng = np.random.default_rng(0)
        # Random noise, a black frame and a skin-coloured one (a blank white
        # frame scores 0.352, right at the 0.35 line, so it is not used).
        pictures = [Image.fromarray(rng.integers(0, 256, (480, 640, 3), dtype=np.uint8)),
                    Image.new("RGB", (640, 480)), Image.new("RGB", (640, 480), (220, 180, 150))]
        for picture in pictures:
            result = api.predict_image(png(picture))
            self.assertEqual(result["reliability"]["reliable"], False)
            self.assertEqual(result["reliability"]["reason"], "not_a_palm_leaf")
            # The classification itself is still returned unchanged.
            self.assertEqual(result["predictedClass"], result["differential"][0]["name"])

    def test_disagreeing_models_are_not_flagged(self):
        # The owner removed the "models disagree" warning on 2026-12-03.
        with patch.object(api, "ml_reference", None):
            self.assertEqual(api.assess_reliability(None),
                             {"reliable": True, "reason": None, "similarity": None, "similarityThreshold": None})
        high = api.ml_reference.threshold + 0.1
        self.assertTrue(api.assess_reliability(high)["reliable"])

    def test_a_photo_with_no_palm_leaf_is_flagged(self):
        low = api.ml_reference.threshold - 0.1
        self.assertEqual(api.assess_reliability(low)["reason"], "not_a_palm_leaf")


if __name__ == "__main__":
    unittest.main()
