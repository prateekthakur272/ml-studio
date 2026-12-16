"""Shared pieces of the TFLite adapter tests."""

import importlib.util
from pathlib import Path

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "formats" / "tflite"
FLOAT = str(FIXTURES / "image_float" / "model.tflite")
INT8 = str(FIXTURES / "image_int8" / "model.tflite")
UINT8 = str(FIXTURES / "image_uint8" / "model.tflite")
MULTI = str(FIXTURES / "multi" / "model.tflite")
TEXT = str(FIXTURES / "text" / "model.tflite")
CUSTOM = str(FIXTURES / "custom_op" / "model.tflite")


def _generator():
    path = FIXTURES.parents[1] / "make_tflite_fixtures.py"
    spec = importlib.util.spec_from_file_location("make_tflite_fixtures", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


Builder = _generator().Builder
