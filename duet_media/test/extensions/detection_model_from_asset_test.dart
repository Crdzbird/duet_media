import 'dart:io';

import 'package:duet_media/detection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Bundle extends CachingAssetBundle {
  List<int> model = [1, 2, 3];

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(model));
}

void main() {
  test('writes the model to a file, and an updated one over it', () async {
    final bundle = _Bundle();
    final path = await detectionModelFromAsset(
      'assets/a.tflite',
      bundle: bundle,
    );
    expect(path, endsWith('assets_a.tflite'));
    expect(File(path).readAsBytesSync(), [1, 2, 3]);

    bundle.model = [4, 5, 6];
    await detectionModelFromAsset('assets/a.tflite', bundle: bundle);
    expect(File(path).readAsBytesSync(), [4, 5, 6]);
  });
}
