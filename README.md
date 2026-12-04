# Audio Notebook

Transcription tool with:

- automatic segmentation with voice activity detection
- language identification
- sparse transcription
- note-taking
- listening mode
- download clips
- export in many formats


<img width="800" height="589" alt="audio-notebook-screenshot" src="https://github.com/user-attachments/assets/613f4d83-c0db-4a3b-a106-06ad8890416c" />


## Installing
1. Get your ASR model. Use your own or contact me for one. 
First, download the model (will be a zip or directory of several files including `model.onnx` and `model.onnx_data`). Unzip if needed. If you have your own, see "Prepare ASR Model" below.
2. Go to [Releases](https://github.com/jmainzy/audio-notebook/releases) and download the dmg for Mac, and install the app.
3. When you open the program, got to audionotebook > Settings (Top left of the system bar), and under ASR Model, select the folder of your model.
4. Also in Settings, download the English ASR model.
5. Import a recording with the "+" button on the main screen.
6. Click on the recording to start transcribing! 

## Automatic Transcription (ASR)

The transcription model (Automatic Speech Recognition) must be prepared locally once.

**Prepare ASR Model**  
This program uses ONNX format to run inference locally. You'll need to convert a pytorch model to onnx.  If you are using Mvskoke, I've done that for you and you can ask me for the onnx model.  Otherwise, you'll need to convert yourself:  
run the script  
`sh export_mms.sh /path/to/model/mms-1b`

For a fine-tuned model without adapters (such as one based on MMS 300M), the
checkpoint has no `adapter.mus.safetensors`. If it also lacks `vocab.json` and
`tokenizer_config.json`, pass the ones it was trained with:  
`sh export_mms.sh /path/to/mms-300m --vocab /path/vocab.json --tokenizer-config /path/tokenizer_config.json`

This will export to the subfolder `onnx_model`. 

**Load Model into the program** 
Under Settings (top left of the system bar), select the folder where your onnx model is located. It will import and you're ready to go.  

**Sharing**  
To share the model, `python_tools/bundle_onnx.py <input_dir> <output_dir>` packs the weights into a single `model.onnx_data` file next to `model.onnx` and copies the tokenizer files.

## Voice activity detection (VAD)

Speech detection runs offline using Silero VAD v4 ONNX model
(the [k2-fsa export](https://github.com/k2-fsa/sherpa-onnx), based on
[Silero VAD](https://github.com/snakers4/silero-vad), MIT licensed). It comes bundled with the app.  

## Language Identification (LID)

Detection labels each segment with the language head of
[Whisper tiny](https://huggingface.co/onnx-community/whisper-tiny) (MIT,
about 40 MB int8) after speech detection.

Download in the app's Settings.

