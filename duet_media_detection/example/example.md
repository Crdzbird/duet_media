# Example

With `duet_media` and `duet_media_detection` in `pubspec.yaml`, and a model in the
assets of the app:

```dart
import 'package:duet_media/duet_media.dart';

final model = await detectionModelFromAsset('assets/model.tflite');

DuetCamera(
  analysis: DuetFrameAnalysisConfig(modelPath: model),
  onAnalysis: (result) => print(result.objectType.label),
)
```

[This app](https://github.com/Crdzbird/duet_media/tree/main/examples/detection) shows
more: battery profiles, automatic photos, and a model that is downloaded.
