import io
import json

import numpy as np
import pytest
from pg_support import DYNAMIC, NCHW, NHWC, image_bytes, noise_png
from PIL import Image

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import image, runner
from adapters.onnx_runtime.sessions import SessionCache


def meta(shape, dtype="float32", name="input"):
    return {"name": name, "dtype": dtype, "shape": shape}


NCHW_2 = meta(["b", 3, 2, 2])
NHWC_2 = meta(["b", 2, 2, 3], name="px")
GRAY_2 = meta(["b", 1, 2, 2])


def tensor(img, options, inputs):
    plan, array = image.preprocess(img, options, inputs)
    return array


def quad():
    """2x2 image: red, green / blue, white."""
    img = Image.new("RGB", (2, 2))
    img.putdata([(255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 255)])
    return img


def fails(img, options, inputs, code="INVALID_REQUEST"):
    with pytest.raises(AdapterError) as error:
        image.preprocess(img, options, inputs)
    assert error.value.code == code
    return str(error.value)


def test_nchw_unit_is_the_default():
    out = tensor(quad(), {}, [NCHW_2])
    assert out.shape == (1, 3, 2, 2) and out.dtype == np.float32
    assert out[0, :, 0, 0].tolist() == [1.0, 0.0, 0.0]  # red pixel, channel-first
    assert out[0, :, 1, 1].tolist() == [1.0, 1.0, 1.0]


def test_nhwc_layout():
    out = tensor(quad(), {}, [NHWC_2])
    assert out.shape == (1, 2, 2, 3)
    assert out[0, 0, 1].tolist() == [0.0, 1.0, 0.0]


def test_layout_option_overrides_detection():
    out = tensor(quad(), {"layout": "NHWC"}, [meta(["b", 2, 2, 3])])
    assert out.shape == (1, 2, 2, 3)
    fails(quad(), {"layout": "CHWN"}, [NCHW_2])


def test_bgr_swaps_channels():
    out = tensor(quad(), {"channel_order": "bgr"}, [NCHW_2])
    assert out[0, :, 0, 0].tolist() == [0.0, 0.0, 1.0]


@pytest.mark.parametrize(
    ("normalize", "expected"),
    [
        ({"preset": "none"}, [255.0, 0.0, 0.0]),
        ({"preset": "unit"}, [1.0, 0.0, 0.0]),
        ({"preset": "minus1_1"}, [1.0, -1.0, -1.0]),
        (
            {"preset": "imagenet"},
            [(1 - 0.485) / 0.229 * 0 + (1 - 0.485) / 0.229, -0.456 / 0.224, -0.406 / 0.225],
        ),
        (
            {"preset": "custom", "scale": 0.5, "mean": [10, 20, 30], "std": [2, 2, 2]},
            [(127.5 - 10) / 2, (0 - 20) / 2, (0 - 30) / 2],
        ),
    ],
)
def test_normalization_presets(normalize, expected):
    out = tensor(quad(), {"normalize": normalize}, [NCHW_2])
    # The red pixel in rgb order is channel values (255, 0, 0).
    assert out[0, :, 0, 0] == pytest.approx(expected, rel=1e-5)


def test_imagenet_uses_per_channel_stats_in_bgr_order():
    rgb = tensor(quad(), {"normalize": {"preset": "imagenet"}}, [NCHW_2])
    bgr = tensor(quad(), {"normalize": {"preset": "imagenet"}, "channel_order": "bgr"}, [NCHW_2])
    assert bgr[0, 2, 0, 0] == pytest.approx(rgb[0, 0, 0, 0])  # red value, red stats


def test_bad_normalization():
    fails(quad(), {"normalize": {"preset": "wild"}}, [NCHW_2])
    fails(quad(), {"normalize": {"preset": "custom", "std": [0]}}, [NCHW_2])
    fails(quad(), {"normalize": {"preset": "custom", "mean": [1, 2]}}, [NCHW_2])
    fails(quad(), {"normalize": {"preset": "custom", "scale": "x"}}, [NCHW_2])


def test_uint8_input_gets_raw_pixels():
    out = tensor(quad(), {}, [meta(["b", 2, 2, 3], "uint8", "px")])
    assert out.dtype == np.uint8 and out[0, 0, 0].tolist() == [255, 0, 0]
    out = tensor(quad(), {"normalize": {"preset": "imagenet"}}, [meta(["b", 2, 2, 3], "uint8")])
    assert out.dtype == np.uint8 and out.max() == 255


def test_float16_input():
    out = tensor(quad(), {}, [meta(["b", 3, 2, 2], "float16")])
    assert out.dtype == np.float16 and out[0, 0, 0, 0] == 1.0


def test_grayscale_for_one_channel_models():
    out = tensor(quad(), {"normalize": {"preset": "none"}}, [GRAY_2])
    assert out.shape == (1, 1, 2, 2)
    assert out[0, 0, 0, 0] == pytest.approx(76, abs=1)  # luma of pure red
    assert out[0, 0, 1, 1] == 255


def test_grayscale_option_replicates_channels():
    out = tensor(quad(), {"grayscale": True, "normalize": {"preset": "none"}}, [NCHW_2])
    assert out.shape == (1, 3, 2, 2)
    assert (out[0, 0] == out[0, 1]).all() and (out[0, 1] == out[0, 2]).all()


def wide():
    """4x2 image whose columns are four distinct grays."""
    img = Image.new("L", (4, 2))
    img.putdata([10, 20, 30, 40, 10, 20, 30, 40])
    return img.convert("RGB")


GRAY_SQUARE = meta(["b", 1, 2, 2])


def test_crop_takes_the_centre():
    out = tensor(wide(), {"resize": "crop", "normalize": {"preset": "none"}}, [GRAY_SQUARE])
    assert out[0, 0].tolist() == [[20, 30], [20, 30]]


def test_letterbox_pads_and_keeps_aspect():
    box = meta(["b", 1, 4, 4])
    out = tensor(wide(), {"resize": "letterbox", "normalize": {"preset": "none"}}, [box])
    assert out[0, 0, 0].tolist() == [114] * 4 and out[0, 0, 3].tolist() == [114] * 4
    assert out[0, 0, 1].tolist() == [10, 20, 30, 40]


def test_stretch_changes_aspect():
    out = tensor(wide(), {"resize": "stretch", "normalize": {"preset": "none"}}, [GRAY_SQUARE])
    assert out.shape == (1, 1, 2, 2) and out[0, 0, 0, 0] < out[0, 0, 0, 1]


def test_bad_resize_and_channel_options():
    fails(quad(), {"resize": "zoom"}, [NCHW_2])
    fails(quad(), {"channel_order": "gbr"}, [NCHW_2])


def test_dynamic_sizes_come_from_options():
    dynamic = meta(["b", 3, "h", "w"])
    assert "dynamic height" in fails(quad(), {}, [dynamic])
    assert "dynamic width" in fails(quad(), {"height": 4}, [dynamic])
    out = tensor(quad(), {"height": 4, "width": 6}, [dynamic])
    assert out.shape == (1, 3, 4, 6)
    fails(quad(), {"height": 0, "width": 6}, [dynamic])
    fails(quad(), {"height": "4", "width": 6}, [dynamic])
    fails(quad(), {"height": 10**7, "width": 6}, [dynamic])


def test_static_sizes_win_but_conflicts_are_errors():
    assert tensor(quad(), {"height": 2, "width": 2}, [NCHW_2]).shape == (1, 3, 2, 2)
    assert "fixes it to 2" in fails(quad(), {"height": 5}, [NCHW_2])


def test_input_selection():
    other = meta(["b", 4], name="scale")
    assert image.plan_for({}, [other, NCHW_2]).input["name"] == "input"
    fails(quad(), {"input": "nope"}, [NCHW_2])
    fails(quad(), {}, [other])
    fails(quad(), {"input": "scale"}, [other])


def test_decode_png_jpeg_and_alpha():
    for fmt in ("PNG", "JPEG", "BMP", "GIF", "WEBP", "TIFF"):
        decoded = image.decode(image_bytes(fmt=fmt))
        assert decoded.size == (64, 48), fmt
    rgba = Image.new("RGBA", (2, 2), (255, 0, 0, 0))  # fully transparent red
    flat = image.to_tensor(rgba, image.plan_for({"normalize": {"preset": "none"}}, [NCHW_2]))
    assert flat[0, :, 0, 0].tolist() == [255, 255, 255]


def test_exif_orientation_is_applied():
    source = Image.new("RGB", (4, 2), (10, 20, 30))
    exif = source.getexif()
    exif[0x0112] = 6  # rotate 90 degrees clockwise to display
    buffer = io.BytesIO()
    source.save(buffer, "JPEG", exif=exif)
    assert image.decode(buffer.getvalue()).size == (2, 4)


@pytest.mark.parametrize("data", [b"", b"not an image", b"\x89PNG\r\n\x1a\n" + b"junk" * 10])
def test_undecodable_images(data):
    with pytest.raises(AdapterError) as error:
        image.decode(data)
    assert error.value.code == "INVALID_REQUEST"


def test_truncated_image_is_invalid():
    data = image_bytes((200, 200), fmt="PNG")
    with pytest.raises(AdapterError) as error:
        image.decode(data[: len(data) // 2])
    assert error.value.code == "INVALID_REQUEST"


def test_unlisted_format_is_refused():
    buffer = io.BytesIO()
    Image.new("RGB", (8, 8)).save(buffer, "ICO")
    with pytest.raises(AdapterError) as error:
        image.decode(buffer.getvalue())
    assert error.value.code == "INVALID_REQUEST"


def test_encoded_size_limit():
    with pytest.raises(AdapterError) as error:
        image.decode(b"\x00" * (25 * 1024 * 1024 + 1))
    assert error.value.code == "RESOURCE_EXHAUSTED"


def test_decoded_pixel_limit(monkeypatch):
    big = image_bytes((9000, 9000), color=0, mode="L")  # 81 megapixels, tiny when encoded
    assert len(big) < 1024 * 1024
    with pytest.raises(AdapterError) as error:
        image.decode(big)
    assert error.value.code == "RESOURCE_EXHAUSTED" and "megapixels" in str(error.value)
    assert Image.MAX_IMAGE_PIXELS != 64_000_000  # the global guard is restored


def test_run_each_resize_mode_changes_the_result():
    cache = SessionCache()
    data = noise_png((80, 40))
    seen = set()
    for resize in ("stretch", "crop", "letterbox"):
        result = runner.run(str(NCHW), "image", json.dumps({"resize": resize}), data, cache=cache)
        assert result["inputs"][0]["shape"] == [1, 3, 32, 32]
        seen.add(tuple(e["score"] for e in result["predictions"][0]["top_k"]))
    assert len(seen) == 3


def test_run_result_shape_and_labels():
    result = runner.run(str(NCHW), "image", "", noise_png(), cache=SessionCache())
    assert set(result) >= {"provider", "timings_ms", "inputs", "outputs", "predictions", "notes"}
    assert set(result["timings_ms"]) == {"preprocess", "inference", "postprocess", "total"}
    prediction = result["predictions"][0]
    assert prediction["kind"] == "classification" and prediction["softmax_applied"] is True
    assert len(prediction["top_k"]) == 5
    assert prediction["top_k"][0]["label"] in {"ant", "bee", "cat", "dog", "eel"}
    scores = [e["score"] for e in prediction["top_k"]]
    assert scores == sorted(scores, reverse=True) and sum(scores) == pytest.approx(1.0)
    assert result["outputs"][0]["shape"] == [1, 5] and result["outputs"][0]["stats"]["exact"]
    assert "tokens" not in result


def test_different_images_give_different_outputs():
    cache = SessionCache()
    a = runner.run(str(NCHW), "image", "", noise_png(seed=1), cache=cache)
    b = runner.run(str(NCHW), "image", "", noise_png(seed=2), cache=cache)
    assert a["outputs"][0]["first_values"] != b["outputs"][0]["first_values"]


def test_top_k_and_label_override():
    options = '{"top_k": 2, "labels": ["a", "b", "c", "d", "e"]}'
    result = runner.run(str(NCHW), "image", options, noise_png(), cache=SessionCache())
    top = result["predictions"][0]["top_k"]
    assert len(top) == 2 and top[0]["label"] in "abcde"
    result = runner.run(
        str(NCHW), "image", '{"labels": ["only"]}', noise_png(), cache=SessionCache()
    )
    labelled = [e for e in result["predictions"][0]["top_k"] if "label" in e]
    assert [e["index"] for e in labelled] == [0]  # labels beyond the list are omitted


@pytest.mark.parametrize("options", ['{"top_k": 0}', '{"top_k": "x"}', "[1]", "{bad"])
def test_bad_options(options):
    with pytest.raises(AdapterError) as error:
        runner.run(str(NCHW), "image", options, noise_png(), cache=SessionCache())
    assert error.value.code == "INVALID_REQUEST"


def test_uint8_nhwc_model_runs():
    result = runner.run(str(NHWC), "image", "", noise_png(), cache=SessionCache())
    assert result["inputs"][0] == {"name": "pixels", "dtype": "uint8", "shape": [1, 16, 16, 3]}
    assert result["predictions"][0]["top_k"][0]["index"] in range(4)


def test_dynamic_model_needs_and_uses_sizes():
    cache = SessionCache()
    with pytest.raises(AdapterError) as error:
        runner.run(str(DYNAMIC), "image", "", noise_png(), cache=cache)
    assert "height" in str(error.value)
    result = runner.run(
        str(DYNAMIC), "image", '{"height": 24, "width": 40}', noise_png(), cache=cache
    )
    assert result["inputs"][0]["shape"] == [1, 3, 24, 40]


def test_extra_model_inputs_must_be_described(tmp_path):
    import numpy as np
    from onnx import TensorProto, helper
    from pg_support import write_model

    graph = helper.make_graph(
        [helper.make_node("Mul", ["x", "s"], ["y"])],
        "g",
        [
            helper.make_tensor_value_info("x", TensorProto.FLOAT, ["b", 3, 4, 4]),
            helper.make_tensor_value_info("s", TensorProto.FLOAT, [1]),
        ],
        [helper.make_tensor_value_info("y", TensorProto.FLOAT, ["b", 3, 4, 4])],
    )
    path = str(write_model(tmp_path / "m.onnx", graph))
    cache = SessionCache()
    with pytest.raises(AdapterError) as error:
        runner.run(path, "image", "", noise_png(), cache=cache)
    assert error.value.code == "INVALID_REQUEST" and "s" in str(error.value)
    options = json.dumps(
        {
            "other_inputs": {"s": {"fill": "constant", "value": 0.5}},
            "normalize": {"preset": "none"},
        }
    )
    result = runner.run(path, "image", options, image_bytes((4, 4), (100, 100, 100)), cache=cache)
    assert result["outputs"][0]["stats"]["max"] == pytest.approx(50.0)
    assert np  # fed values: 100 * 0.5
