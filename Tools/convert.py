"""Build from https://essentia.upf.edu/models/feature-extractors/discogs-effnet/discogs-effnet-bsdynamic-1.onnx
Python 3.11, coremltools 9, numpy 1.26, onnx 1.16, onnxruntime 1.32.
"""
import hashlib
import sys
import coremltools as ct
from coremltools.converters.mil import Builder as mb
import numpy as np
import onnx
import onnxruntime

path = sys.argv[1]
assert hashlib.sha256(open(path, 'rb').read()).hexdigest() == 'a280825b334797cf677939db8cd5762c0392aedd0ca6415dbc1cd083f045e43c'
graph = onnx.load(path).graph

@mb.program(input_specs=[mb.TensorSpec(shape=(1,128,96))])
def network(mel):
    values = {w.name: onnx.numpy_helper.to_array(w) for w in graph.initializer}
    values['melspectrogram'] = mel
    for node in graph.node:
        x, *args = [values[key] for key in node.input]
        attrs = {a.name: onnx.helper.get_attribute_value(a) for a in node.attribute}
        if node.op_type == 'Conv':
            y = mb.conv(x=x, weight=args[0], bias=args[1], strides=attrs['strides'],
                        groups=attrs['group'], pad_type='custom', pad=np.array(attrs['pads'])[[0,2,1,3]])
        elif node.op_type == 'Unsqueeze':
            y = mb.expand_dims(x=x, axes=[1])
        elif node.op_type == 'Sigmoid':
            y = mb.sigmoid(x=x)
        elif node.op_type == 'GlobalAveragePool':
            y = mb.reduce_mean(x=x, axes=[2,3], keep_dims=True)
        elif node.op_type in ('Mul','Add'):
            y = (mb.mul if node.op_type == 'Mul' else mb.add)(x=x, y=args[0])
        elif node.op_type == 'Flatten':
            return mb.reshape(x=x, shape=[1,1280], name='embedding')
        else:
            raise ValueError(node.op_type)
        values[node.output[0]] = y

model = ct.convert(network, convert_to='mlprogram', minimum_deployment_target=ct.target.macOS13)
model.author = 'Pablo Alonso, MTG-UPF'
model.license = 'CC BY-NC-SA 4.0'
model.short_description = 'Discogs-EffNet bsdynamic-1, embedding branch converted to Core ML FP16'
session = onnxruntime.InferenceSession(path)
for seed in range(3):
    data = np.random.default_rng(seed).uniform(0,6,(1,128,96)).astype('float32')
    ref = session.run(['embeddings'], {'melspectrogram':data})[0].flatten()
    out = model.predict({'mel':data})['embedding'].flatten()
    cosine = np.dot(out,ref)/np.linalg.norm(out)/np.linalg.norm(ref)
    print(cosine)
    assert cosine > .99
model.save('Sources/Data/Library/AudioModel/Discogs.mlpackage')
