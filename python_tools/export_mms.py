"""Export a local MMS checkpoint to ONNX for offline inference."""

import argparse
import json
from pathlib import Path

import torch
from transformers import Wav2Vec2ForCTC


def load_vocab(checkpoint: Path, override: Path | None) -> dict:
    """Return vocab.json content in the app's {"mus": {token: id}} layout."""
    path = override or checkpoint / "vocab.json"
    if not path.is_file():
        raise FileNotFoundError(
            f"Missing {path}. Pass --vocab with the vocab.json used to train "
            "the model."
        )
    vocab = json.loads(path.read_text(encoding="utf-8"))
    if "mus" not in vocab:
        vocab = {"mus": vocab}
    return vocab


def load_tokenizer_config(checkpoint: Path, override: Path | None) -> str:
    path = override or checkpoint / "tokenizer_config.json"
    if not path.is_file():
        raise FileNotFoundError(
            f"Missing {path}. Pass --tokenizer-config with the "
            "tokenizer_config.json used to train the model."
        )
    return path.read_text(encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument(
        "--vocab",
        type=Path,
        help="vocab.json to use when the checkpoint has none (e.g. a "
        "fine-tuned MMS-300m without adapters)",
    )
    parser.add_argument(
        "--tokenizer-config",
        type=Path,
        help="tokenizer_config.json to use when the checkpoint has none",
    )
    args = parser.parse_args()

    if args.output.exists() and any(args.output.iterdir()):
        raise FileExistsError(f"Output directory is not empty: {args.output}")
    # MMS-1b style checkpoints ship a per-language adapter; plain fine-tuned
    # models (e.g. MMS-300m) have the language baked into the weights.
    use_adapter = (args.checkpoint / "adapter.mus.safetensors").is_file()
    vocab = load_vocab(args.checkpoint, args.vocab)
    tokenizer_config = load_tokenizer_config(args.checkpoint, args.tokenizer_config)
    model = Wav2Vec2ForCTC.from_pretrained(
        args.checkpoint, local_files_only=True, attn_implementation="eager"
    )
    if use_adapter:
        model.load_adapter("mus", local_files_only=True)
    elif getattr(model.config, "adapter_attn_dim", None):
        raise FileNotFoundError(
            "The checkpoint uses adapters but adapter.mus.safetensors is missing"
        )
    model.eval()
    expected = model.config.vocab_size
    # The app needs one token per model class; added tokens may overlap.
    token_ids = set(vocab["mus"].values()) | {
        int(i) for i in json.loads(tokenizer_config).get("added_tokens_decoder", {})
    }
    if "[PAD]" not in vocab["mus"] or expected < len(vocab["mus"]):
        raise ValueError("vocab.json does not match the model's CTC head")
    if len(token_ids) != expected:
        raise ValueError(
            f"vocab/tokenizer define {len(token_ids)} tokens but the model "
            f"has {expected} classes"
        )
    args.output.mkdir(parents=True, exist_ok=True)

    class Logits(torch.nn.Module):
        def __init__(self, base):
            super().__init__()
            self.base = base

        def forward(self, input_values):
            return self.base(input_values).logits

    torch.onnx.export(
        Logits(model),
        (torch.zeros(1, 16000),),
        str(args.output / "model.onnx"),
        input_names=["input_values"],
        output_names=["logits"],
        dynamic_axes={"input_values": {1: "samples"}, "logits": {1: "frames"}},
        opset_version=17,
        dynamo=False,
        external_data=True,
    )
    (args.output / "vocab.json").write_text(
        json.dumps(vocab, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    (args.output / "tokenizer_config.json").write_text(
        tokenizer_config, encoding="utf-8"
    )


if __name__ == "__main__":
    main()
