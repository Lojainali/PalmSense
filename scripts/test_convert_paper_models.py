import tempfile
import unittest
from pathlib import Path

import numpy as np

from backend_ai import model_files
from scripts import convert_paper_models as convert


class HalfWeightsTests(unittest.TestCase):
    def test_large_weights_are_stored_as_float16_and_computed_in_float32(self):
        import onnx
        from onnx import TensorProto, helper, numpy_helper

        rng = np.random.default_rng(0)
        weight = rng.normal(size=(64, 32)).astype(np.float32)
        bias = rng.normal(size=(32,)).astype(np.float32)  # under 1024 values: kept as it is
        graph = helper.make_graph(
            [helper.make_node("MatMul", ["x", "weight"], ["product"]),
             helper.make_node("Add", ["product", "bias"], ["y"])],
            "tiny", [helper.make_tensor_value_info("x", TensorProto.FLOAT, [None, 64])],
            [helper.make_tensor_value_info("y", TensorProto.FLOAT, [None, 32])],
            [numpy_helper.from_array(weight, "weight"), numpy_helper.from_array(bias, "bias")])
        # The IR version of opset 18; onnx's newest can be past onnxruntime's.
        model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 18)], ir_version=8)
        with tempfile.TemporaryDirectory() as folder:
            full, half = Path(folder) / "full.onnx", Path(folder) / "half.onnx"
            onnx.save(model, str(full))
            convert.half_weights(full, half)
            stored = onnx.load(str(half))
            types = {tensor.name: tensor.data_type for tensor in stored.graph.initializer}
            x = rng.normal(size=(3, 64)).astype(np.float32)
            got = model_files.run(model_files.session(str(half)), x)
        self.assertEqual(types, {"weight_fp16": TensorProto.FLOAT16, "bias": TensorProto.FLOAT})
        self.assertEqual(stored.graph.node[0].op_type, "Cast")
        self.assertEqual(got.dtype, np.float32)
        np.testing.assert_allclose(got, x @ weight + bias, atol=0.02)


if __name__ == "__main__":
    unittest.main()
