r"""Makes backend_ai/models/vit_b16.int8.onnx loadable by onnxruntime on CPU.

quantize_dynamic also quantized the ViT's first layer (the 16x16 patch
convolution, conv_proj) into a ConvInteger with int8 weights. onnxruntime's
CPU provider has no ConvInteger for int8 weights, so the file failed to load
("Could not find an implementation for ConvInteger(10)"). The server then
skipped the ViT, or on the PC fell back to a PyTorch copy of palmsense_vit.pth,
so the cloud server ran without its most accurate model.

This rewrites only that layer as an ordinary float Conv whose weights are the
stored int8 weights times their scale (the exact values the quantized layer
used); the 49 quantized MatMuls are untouched. The file grows by about 1.7 MB.
It needs the `onnx` package. From the project folder:

    python -B scripts\fix_vit_onnx.py
"""
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "backend_ai" / "models" / "vit_b16.int8.onnx"


def fix(path: Path) -> bool:
    import onnx
    from onnx import helper, numpy_helper

    model = onnx.load(str(path))
    graph = model.graph
    conv = next((node for node in graph.node if node.op_type == "ConvInteger"), None)
    if conv is None:
        print(f"{path.name}: no ConvInteger, nothing to do.")
        return False

    inits = {tensor.name: tensor for tensor in graph.initializer}
    x_quantized, w_quantized, _x_zero, w_zero = conv.input
    weights = numpy_helper.to_array(inits[w_quantized]).astype(np.float32)
    zero = numpy_helper.to_array(inits[w_zero]).astype(np.float32)

    def consumers(name):
        return [node for node in graph.node if name in node.input]

    def producer(name):
        return next(node for node in graph.node if name in node.output)

    cast = consumers(conv.output[0])
    assert len(cast) == 1 and cast[0].op_type == "Cast", cast
    scale_mul = consumers(cast[0].output[0])
    assert len(scale_mul) == 1 and scale_mul[0].op_type == "Mul", scale_mul
    scales = producer(next(name for name in scale_mul[0].input if name != cast[0].output[0]))
    assert scales.op_type == "Mul", scales.op_type
    weight_scale = numpy_helper.to_array(inits[next(name for name in scales.input if name in inits)]).astype(np.float32)
    quantize = producer(x_quantized)
    assert quantize.op_type == "DynamicQuantizeLinear", quantize.op_type
    float_input = quantize.input[0]

    shape = (-1, 1, 1, 1) if weight_scale.ndim else ()
    float_weights = (weights - zero.reshape(shape)) * weight_scale.reshape(shape)
    weight_name = w_quantized.replace("_quantized", "") + "_float"
    graph.initializer.append(numpy_helper.from_array(float_weights.astype(np.float32), weight_name))
    attributes = {attr.name: helper.get_attribute_value(attr) for attr in conv.attribute}
    new_conv = helper.make_node("Conv", [float_input, weight_name], [scale_mul[0].output[0]],
                                name=conv.name.replace("_quant", ""), **attributes)

    removed = {id(conv), id(cast[0]), id(scale_mul[0]), id(scales)}
    # The input quantizer only fed this layer; drop it if nothing else reads it.
    if all(consumers(output) in ([], [conv], [scales]) for output in quantize.output):
        removed.add(id(quantize))
    position = list(graph.node).index(conv)
    kept = [node for node in graph.node if id(node) not in removed]
    kept.insert(min(position, len(kept)), new_conv)
    del graph.node[:]
    graph.node.extend(kept)
    used = {name for node in graph.node for name in node.input}
    unused = [tensor for tensor in graph.initializer if tensor.name not in used]
    for tensor in unused:
        graph.initializer.remove(tensor)
    onnx.checker.check_model(model)
    onnx.save(model, str(path))
    print(f"{path.name}: replaced {conv.name} with a float Conv; removed {len(removed)} nodes, {len(unused)} initializers.")
    return True


if __name__ == "__main__":
    fix(Path(sys.argv[1]) if len(sys.argv) > 1 else TARGET)
