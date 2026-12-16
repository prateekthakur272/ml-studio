"""Image mode: decodes an image and turns it into a model input tensor."""

import io
import warnings
from dataclasses import dataclass

import numpy as np

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import roles
from adapters.onnx_runtime.common import (
    MAX_IMAGE_BYTES,
    MAX_IMAGE_PIXELS,
    MAX_SIDE,
    MAX_TENSOR_BYTES,
    as_int,
    finite_number,
    invalid,
)

FORMATS = ("PNG", "JPEG", "BMP", "GIF", "WEBP", "TIFF")
RESIZES = ("stretch", "crop", "letterbox")
PRESETS = ("none", "unit", "imagenet", "minus1_1", "custom")
IMAGENET_MEAN = (0.485, 0.456, 0.406)
IMAGENET_STD = (0.229, 0.224, 0.225)
LETTERBOX_FILL = 114
_FED_DTYPES = {"float32": np.float32, "float16": np.float16, "float64": np.float64}


@dataclass
class Plan:
    """What the options and the model's input say about how to prepare an image."""

    input: dict
    layout: str
    channels: int
    height: int
    width: int
    resize: str
    bgr: bool
    gray: bool
    preset: str
    custom: dict
    notes: list[str]


def decode(data: bytes):
    """Decodes an image with Pillow's decompression-bomb guard, EXIF-rotated, RGB or RGBA."""
    from PIL import Image, ImageOps

    if not data:
        raise invalid("No image was provided.")
    if len(data) > MAX_IMAGE_BYTES:
        raise AdapterError(
            "RESOURCE_EXHAUSTED", f"The image is larger than {MAX_IMAGE_BYTES >> 20} MiB."
        )
    previous = Image.MAX_IMAGE_PIXELS
    Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            image = Image.open(io.BytesIO(data), formats=FORMATS)
            width, height = image.size
            if width * height > MAX_IMAGE_PIXELS:
                raise AdapterError(
                    "RESOURCE_EXHAUSTED",
                    f"The image has more than {MAX_IMAGE_PIXELS // 1_000_000} megapixels.",
                )
            image.load()
            image = ImageOps.exif_transpose(image)
    except AdapterError:
        raise
    except (Image.DecompressionBombError, Image.DecompressionBombWarning) as error:
        raise AdapterError(
            "RESOURCE_EXHAUSTED",
            f"The image has more than {MAX_IMAGE_PIXELS // 1_000_000} megapixels.",
        ) from error
    except MemoryError as error:
        raise AdapterError(
            "RESOURCE_EXHAUSTED", "Not enough memory to decode the image."
        ) from error
    except Exception as error:
        raise invalid(
            "The image could not be decoded. Use PNG, JPEG, BMP, GIF, WebP or TIFF."
        ) from error
    finally:
        Image.MAX_IMAGE_PIXELS = previous
    return image


def _to_rgb(image):
    """RGB, with transparent areas flattened onto white."""
    from PIL import Image

    if image.mode in ("RGBA", "LA", "PA") or (image.mode == "P" and "transparency" in image.info):
        rgba = image.convert("RGBA")
        canvas = Image.new("RGB", rgba.size, (255, 255, 255))
        canvas.paste(rgba, mask=rgba.getchannel("A"))
        return canvas
    return image.convert("RGB")


def plan_for(options: dict, inputs: list[dict]) -> Plan:
    """Chooses the input and every preprocessing parameter."""
    notes: list[str] = []
    wanted = options.get("input")
    candidates = {m["name"]: m for m in inputs}
    if wanted is not None:
        if wanted not in candidates:
            raise invalid(f"The model has no input named '{wanted}'.")
        meta = candidates[wanted]
    else:
        meta = next((m for m in inputs if roles.image_layout(m)), None)
        if meta is None:
            raise invalid(
                "This model has no image-like input. Name one with 'input' or use tensors mode."
            )
    shape = meta["shape"]
    if shape is None or len(shape) != 4:
        raise invalid(f"Input '{meta['name']}' must have 4 dimensions (batch, channels, H, W).")
    if meta["dtype"] not in roles.IMAGE_DTYPES:
        raise invalid(
            f"Input '{meta['name']}' has type {meta['dtype']}, which is not an image type."
        )

    detected = roles.image_layout(meta)
    layout = options.get("layout") or (detected[0] if detected else "NCHW")
    if layout not in ("NCHW", "NHWC"):
        raise invalid("'layout' must be NCHW or NHWC.")
    c_axis, h_axis, w_axis = (1, 2, 3) if layout == "NCHW" else (3, 1, 2)
    channels = shape[c_axis] if isinstance(shape[c_axis], int) else 3
    if channels not in (1, 3):
        raise invalid(f"Input '{meta['name']}' has {channels} channels; only 1 or 3 are supported.")

    sizes = []
    for axis, key in ((h_axis, "height"), (w_axis, "width")):
        fixed = shape[axis] if isinstance(shape[axis], int) else None
        given = options.get(key)
        if given is not None:
            given = as_int(given, key, 1, MAX_SIDE)
        if fixed is not None and given is not None and fixed != given:
            raise invalid(f"'{key}' is {given}, but the model fixes it to {fixed}.")
        value = fixed if fixed is not None else given
        if value is None:
            raise invalid(f"This model has a dynamic {key}; give '{key}' in the options.")
        sizes.append(value)
    height, width = sizes
    if height * width * channels * 8 > MAX_TENSOR_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", "The requested image tensor is too large.")

    resize = options.get("resize", "stretch")
    if resize not in RESIZES:
        raise invalid("'resize' must be stretch, crop or letterbox.")
    order = options.get("channel_order", "rgb")
    if order not in ("rgb", "bgr"):
        raise invalid("'channel_order' must be rgb or bgr.")
    gray = bool(options.get("grayscale", False)) or channels == 1
    if channels == 1 and options.get("grayscale") is False:
        notes.append("The model takes 1 channel, so the image was converted to grayscale.")

    normalize = options.get("normalize")
    if normalize is None:
        preset = "unit"
        custom: dict = {}
    elif isinstance(normalize, dict) and normalize.get("preset", "unit") in PRESETS:
        preset = normalize.get("preset", "unit")
        custom = normalize
    else:
        raise invalid(f"'normalize.preset' must be one of: {', '.join(PRESETS)}.")
    if meta["dtype"] == "uint8" and normalize is not None and preset != "none":
        notes.append("The model takes uint8, so pixels were fed as 0..255 without normalisation.")
    return Plan(
        meta, layout, channels, height, width, resize, order == "bgr", gray, preset, custom, notes
    )


def _resize(image, plan: Plan):
    from PIL import Image

    size = (plan.width, plan.height)
    resample = Image.BILINEAR
    if plan.resize == "stretch":
        return image.resize(size, resample)
    iw, ih = image.size
    if plan.resize == "crop":
        scale = max(plan.width / iw, plan.height / ih)
        w, h = max(round(iw * scale), plan.width), max(round(ih * scale), plan.height)
        scaled = image.resize((w, h), resample)
        left, top = (w - plan.width) // 2, (h - plan.height) // 2
        return scaled.crop((left, top, left + plan.width, top + plan.height))
    scale = min(plan.width / iw, plan.height / ih)
    w, h = max(round(iw * scale), 1), max(round(ih * scale), 1)
    scaled = image.resize((min(w, plan.width), min(h, plan.height)), resample)
    fill = LETTERBOX_FILL if plan.gray else (LETTERBOX_FILL,) * 3
    canvas = Image.new("L" if plan.gray else "RGB", size, fill)
    canvas.paste(scaled, ((plan.width - scaled.width) // 2, (plan.height - scaled.height) // 2))
    return canvas


def _normalize(pixels: np.ndarray, plan: Plan) -> np.ndarray:
    """`pixels` is float32 HWC in 0..255 and in the model's channel order."""
    channels = pixels.shape[2]
    flip = plan.bgr and channels == 3

    def per_channel(values, name: str) -> np.ndarray:
        array = np.array([finite_number(v, name) for v in values], dtype=np.float32)
        if array.size == 1:
            array = np.repeat(array, channels)
        elif array.size != channels:
            raise invalid(f"'normalize.{name}' needs 1 or {channels} values.")
        return array

    if plan.preset == "none":
        return pixels
    if plan.preset == "unit":
        return pixels / 255.0
    if plan.preset == "minus1_1":
        return pixels / 127.5 - 1.0
    if plan.preset == "imagenet":
        mean = np.array(IMAGENET_MEAN, np.float32)
        std = np.array(IMAGENET_STD, np.float32)
        if channels == 1:
            mean, std = mean.mean(keepdims=True), std.mean(keepdims=True)
        elif flip:
            mean, std = mean[::-1], std[::-1]
        return (pixels / 255.0 - mean) / std
    scale = finite_number(plan.custom.get("scale", 1.0), "scale")
    mean = per_channel(plan.custom.get("mean", [0.0]), "mean")
    std = per_channel(plan.custom.get("std", [1.0]), "std")
    if np.any(std == 0):
        raise invalid("'normalize.std' must not contain 0.")
    return (pixels * scale - mean) / std


def to_tensor(image, plan: Plan) -> np.ndarray:
    """A decoded PIL image as the model input array, batch size 1."""
    prepared = _resize(image.convert("L") if plan.gray else _to_rgb(image), plan)
    pixels = np.asarray(prepared, dtype=np.uint8)
    if pixels.ndim == 2:
        pixels = pixels[:, :, None]
    if plan.gray and plan.channels == 3:
        pixels = np.repeat(pixels, 3, axis=2)
    if plan.bgr and pixels.shape[2] == 3:
        pixels = pixels[:, :, ::-1]
    dtype = plan.input["dtype"]
    if dtype == "uint8":
        array = np.ascontiguousarray(pixels)
    else:
        array = _normalize(pixels.astype(np.float32), plan).astype(_FED_DTYPES[dtype])
    if plan.layout == "NCHW":
        array = array.transpose(2, 0, 1)
    return np.ascontiguousarray(array[None])


def preprocess(image, options: dict, inputs: list[dict]) -> tuple[Plan, np.ndarray]:
    plan = plan_for(options, inputs)
    return plan, to_tensor(image, plan)
