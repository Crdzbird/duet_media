import 'package:equatable/equatable.dart';

part 'state/duet_error.dart';
part 'state/duet_initialized.dart';
part 'state/duet_paused.dart';
part 'state/duet_previewing.dart';
part 'state/duet_recording.dart';
part 'state/duet_uninitialized.dart';

/// The lifecycle state of the duet media session.
sealed class DuetRecordingState extends Equatable {
  const DuetRecordingState();

  @override
  List<Object?> get props => const [];
}
