# audionotebook

Transcription tool with:

- sparse transcription
- note-taking
- search
- listening mode

## Automatic Transcription (ASR)

The transcription model (Automatic Speech Recognition) must be prepared locally once.

To rerun ASR for one timed segment, select the refresh icon on its card. The
new result replaces that segment's transcription using its current language
label; notes and other segments are unchanged.

Click a segment in the waveform or list to select it, then press Delete or
Backspace to remove it. While editing text, these keys edit the text instead.

On the audio page, use **Save As...** in the save menu to choose a TSV file.
**Save** updates that file while the page remains open; choose Save As again
after reopening the page. The file includes empty and untimed segments, along
with their language and notes. Recorded comments are not included.

In Settings, **Language name** changes the displayed Mvskoke label. The name
is saved for future sessions; it does not change language detection or ASR.

**Installing**  
First, download the model (will be a zip or directory of several files including `model.onnx` and `model.onnx_data`). Unzip if needed. In the application, select Settings and under ASR model, choose the location of the directory containing the onnx model files.

**Sharing**  
To share the model, `python_tools/bundle_onnx.py <input_dir> <output_dir>` packs the weights into a single `model.onnx_data` file next to `model.onnx` and copies the tokenizer files.

**Updating**  
To update the model from the raw mms-1b weights, run the script  
`sh export_mms.sh /path/to/model/mms-1b`

This will export to the subfolder `onnx_model`. Update the path in the application to use the updated model.

For a fine-tuned model without adapters (such as one based on MMS 300M), the
checkpoint has no `adapter.mus.safetensors`. If it also lacks `vocab.json` and
`tokenizer_config.json`, pass the ones it was trained with:  
`sh export_mms.sh /path/to/mms-300m --vocab /path/vocab.json --tokenizer-config /path/tokenizer_config.json`

## Voice activity detection (VAD)

Speech detection runs offline using Silero VAD v4 ONNX model
(the [k2-fsa export](https://github.com/k2-fsa/sherpa-onnx), based on
[Silero VAD](https://github.com/snakers4/silero-vad), MIT licensed). It comes bundled with the app.

## Language Identification (LID)

Detection labels each segment with the language head of
[Whisper tiny](https://huggingface.co/onnx-community/whisper-tiny) (MIT,
about 40 MB int8) after speech detection.

Download in the app's Settings.

