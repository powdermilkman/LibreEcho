# YAMNet for sound events

`yamnet.onnx` is the model behind LibreEcho's optional sound events
(`libreecho-soundd`, LibreEcho-UI). It is Google's YAMNet AudioSet classifier
(521 classes, 16 kHz waveform in, 0.975 s windows), as published for MediaPipe,
converted to ONNX so it runs on the ONNX Runtime the build already pins.

- Upstream: `https://storage.googleapis.com/mediapipe-models/audio_classifier/yamnet/float32/1/yamnet.tflite`
  sha256 `4d8b4a53282dc83ef04e3e7dbc4fbc98082e34e44ed798e16c3a0cdd4c584faf`
- License: Apache-2.0 (YAMNet, tensorflow/models research/audioset/yamnet;
  MediaPipe model card "YAMNet").
- Conversion: `python -m tf2onnx.convert --tflite yamnet.tflite --output yamnet.onnx --opset 13`
  with tf2onnx 1.17.0 and tensorflow-cpu 2.22.0 on x86_64 Linux.
- Result: sha256 `344bfb3d31f88054db557d869d57dcd43a2dcd29ffd856234dee8a5c90191321`,
  5,077,494 bytes. Input `waveform_binary` float[15600], one output [1, 521].
- Checked: ONNX Runtime 1.22 and 1.32 load it; silence scores "Silence" 0.85, a
  synthetic 3.1 kHz T3 alarm scores "Beep, bleep" 0.85 and "Smoke detector,
  smoke alarm" 0.33.

The class names are AudioSet's `yamnet_class_map.csv` (tensorflow/models,
Apache-2.0). soundd uses indices only, so the map is not shipped.
