@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The three entrypoints are a promise about import surface, so the
/// promise is asserted rather than left to review: `duet_media.dart`
/// must stay exactly the union of the two focused libraries, or an app
/// that imports it loses a name it used to have.
void main() {
  Set<String> exportedNames(String path) {
    final source = File(path).readAsStringSync();
    return RegExp(r'^        ([A-Za-z]+)[,;]$', multiLine: true)
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toSet();
  }

  test('camera and detection libraries do not overlap', () {
    final camera = exportedNames('lib/camera.dart');
    final detection = exportedNames('lib/detection.dart');
    expect(camera, isNotEmpty);
    expect(detection, isNotEmpty);
    expect(
      camera.intersection(detection),
      isEmpty,
      reason: 'a name in both libraries is ambiguous when both are imported',
    );
  });

  test('duet_media.dart re-exports both halves and adds nothing', () {
    final umbrella = File('lib/duet_media.dart').readAsStringSync();
    expect(umbrella, contains("export 'camera.dart';"));
    expect(umbrella, contains("export 'detection.dart';"));
    // Any other export would make the umbrella more than the union, so
    // the two focused libraries would no longer describe the package.
    final exports = RegExp(r"^export '([^']+)';", multiLine: true)
        .allMatches(umbrella)
        .map((m) => m.group(1)!)
        .toSet();
    expect(exports, {'camera.dart', 'detection.dart'});
  });
}
