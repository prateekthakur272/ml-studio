"""Scores a model over a dataset, on the project's own Python.

Run as `python evaluate.py config.json`. It prints one JSON object per line: `progress`, then `done`
(with the result file) or `error`. It needs numpy, onnx, onnxruntime and pillow in that environment,
and pycocotools or pyyaml for the datasets that use them.
"""

import json
import sys
from pathlib import Path

MINIMUM = (3, 11)


def say(event: str, **facts) -> None:
    print(json.dumps({"event": event, **facts}), flush=True)


def main() -> int:
    if sys.version_info < MINIMUM:
        say("error", message="Evaluation needs Python 3.11 or newer in this project.")
        return 1
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))  # for `adapters`
    try:
        from adapters import evaluation
        from adapters.base.errors import AdapterError

        config = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
        try:
            output = evaluation.evaluate(config, lambda value: say("progress", value=value))
        except AdapterError as error:
            say("error", message=str(error))
            return 1
    except ModuleNotFoundError as error:
        say(
            "error",
            message=f"This project's Python environment is missing '{error.name}'. "
            "Add it in Python packages, then try again.",
        )
        return 1
    say("done", output=str(output))
    return 0


if __name__ == "__main__":
    sys.exit(main())
