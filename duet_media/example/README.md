# duet_media_example

Demonstrates how to use the duet_media plugin: single/dual-camera preview,
recording, photos, on-device detection with auto-actions, and JPEG frame
streaming.

## Detection model

The TFLite object-detection model is **not** bundled. The first time you
toggle detection, the app downloads EfficientDet-Lite0 (≈4.4 MB) into the
app-support directory and reuses it from there on:

- Model: [EfficientDet-Lite0 (int8, with metadata)](https://www.kaggle.com/models/tensorflow/efficientdet)
- Source URL: `https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite`
- License: Apache-2.0, © The TensorFlow Authors

The download requires network access on first detection toggle; progress is
shown in the status line.
