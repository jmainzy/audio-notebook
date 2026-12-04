#!/bin/bash

# Run from inside python_tools/
python -m venv .venv-mms-export
source .venv-mms-export/bin/activate
python -m pip install -r requirements-mms-export.txt

# export mms-asr model ($1 should be the path to /mms-1b)
model_path=$1
# base name of the model
model_name=$(basename "$model_path")
output_dir=./"$model_name"
python export_mms.py "$model_path" "$output_dir" "${@:2}"

# convert to bundled onnx format
onnx_dir=./onnx_"$model_name"
.venv-mms-export/bin/python bundle_onnx.py "$output_dir" "$onnx_dir"