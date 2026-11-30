"""Download the int8 Whisper-tiny ONNX files used for English detection and transcription.

Usage: python download_whisper_lid.py /path/to/whisper-lid
"""

import sys
import urllib.request
from pathlib import Path

BASE = "https://huggingface.co/onnx-community/whisper-tiny/resolve/main/onnx/"
FILES = {
    "encoder_model_int8.onnx": "encoder.onnx",
    "decoder_model_int8.onnx": "decoder.onnx",
}


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    target = Path(sys.argv[1])
    target.mkdir(parents=True, exist_ok=True)
    vocab = target / "vocab.json"
    urllib.request.urlretrieve(
        "https://huggingface.co/onnx-community/whisper-tiny/resolve/main/vocab.json",
        vocab,
    )
    for remote, local in FILES.items():
        partial = target / (local + ".part")
        urllib.request.urlretrieve(BASE + remote, partial)
        partial.replace(target / local)
        print(f"Saved {target / local}")


if __name__ == "__main__":
    main()
