import 'package:duet_media_example/common/safe_notifier.dart';

/// The one-line message under the preview. Every feature reports here.
final class StatusLine extends SafeNotifier<String> {
  factory StatusLine() = StatusLine._;

  StatusLine._() : super('Tap "Initialize" to start');

  /// Runs [action] and shows `errorLabel: error` when it fails.
  ///
  /// The returned future never fails, so a method built on this can be
  /// given directly to a button.
  Future<void> guard(String errorLabel, Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error) {
      value = '$errorLabel: $error';
    }
  }
}
