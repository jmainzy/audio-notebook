import onnx
import os
import argparse
import shutil

if __name__ == "__main__":

    parser = argparse.ArgumentParser()
    parser.add_argument("input_dir", help="Path to the input directory containing model.onnx")
    parser.add_argument("output_dir", help="Path to the output directory for the bundled model")
    args = parser.parse_args()
    dir=os.path.abspath(args.input_dir)
    model = onnx.load(f"{dir}/model.onnx")  # loads external data from the same directory
    output_dir = os.path.abspath(args.output_dir)
    os.makedirs(output_dir, exist_ok=True)
    onnx.save_model(
        model,
        f"{output_dir}/model.onnx",
        save_as_external_data=True,
        all_tensors_to_one_file=True,
        location="model.onnx_data",
        size_threshold=1024,
    )
    # The app also needs the tokenizer files next to the model.
    for name in ("vocab.json", "tokenizer_config.json"):
        shutil.copy(os.path.join(dir, name), os.path.join(output_dir, name))
