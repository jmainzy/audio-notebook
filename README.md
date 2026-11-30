# audionotebook

Transcription tool with:

- sparse transcription
- note-taking
- search
- listening mode

## Automatic Transcription (ASR)

The transcription model (Automatic Speech Recognition) must be prepared locally once.

**Installing**  
First, download the model (will be a zip or directory of several files including `model.onnx` and `model.onnx_data`). Unzip if needed. In the application, select Settings and under ASR model, choose the location of the directory containing the onnx model files.

**Sharing**  
To share the model, `python_tools/bundle_onnx.py <input_dir> <output_dir>` packs the weights into a single `model.onnx_data` file next to `model.onnx` and copies the tokenizer files.

**Updating**  
To update the model from the raw mms-1b weights, run the script  
`sh export_mms.sh /path/to/model/mms-1b`

This will export to the subfolder `onnx_model`. Update the path in the application to use the updated model.

## Voice activity detection (VAD)

Speech detection runs offline using Silero VAD v4 ONNX model
(the [k2-fsa export](https://github.com/k2-fsa/sherpa-onnx), based on
[Silero VAD](https://github.com/snakers4/silero-vad), MIT licensed). It comes bundled with the app.

## Language Identification (LID)

Detection labels each segment with the language head of
[Whisper tiny](https://huggingface.co/onnx-community/whisper-tiny) (MIT,
about 40 MB int8) after speech detection.

Download the model files and place them at the `whisper-lid` path shown in the error message when the model is missing:

```sh
python3 python_tools/download_whisper_lid.py /path/to/whisper-lid
```

