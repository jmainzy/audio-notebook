#!/bin/bash

# Run from inside python_tools/
python -m venv .venv-mms-export
source .venv-mms-export/bin/activate
python -m pip install -r requirements-mms-export.txt

# export mms-asr model ($1 should be the path to /mms-1b)
model_path=$1
output_dir=./mms-asr
python export_mms.py "$model_path" "$output_dir"

# convert to bundled onnx format
onnx_dir=./onnx_model
.venv-mms-export/bin/python bundle_onnx.py "$output_dir" "$onnx_dir"