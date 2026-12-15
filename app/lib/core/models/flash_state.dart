import 'package:flutter/foundation.dart';

/// Lifecycle stages of an image flash operation.
enum FlashPhase {
  preparing,
  downloading,
  extracting,
  verifying,
  writing,
  syncing,
  cancelling,
  cancelled,
  completed,
  failed;

  /// Whether a flash operation is currently in progress.
  bool get isActive => switch (this) {
        FlashPhase.preparing ||
        FlashPhase.downloading ||
        FlashPhase.extracting ||
        FlashPhase.verifying ||
        FlashPhase.writing ||
        FlashPhase.syncing ||
        FlashPhase.cancelling =>
          true,
        FlashPhase.cancelled ||
        FlashPhase.completed ||
        FlashPhase.failed =>
          false,
      };
}

/// Progress update emitted during flashing.
@immutable
class FlashStatus {
  const FlashStatus({
    required this.phase,
    this.progress,
    this.stepIndex,
    this.totalSteps,
    required this.message,
  });

  final FlashPhase phase;
  final double? progress;
  final int? stepIndex;
  final int? totalSteps;
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlashStatus &&
          runtimeType == other.runtimeType &&
          phase == other.phase &&
          progress == other.progress &&
          stepIndex == other.stepIndex &&
          totalSteps == other.totalSteps &&
          message == other.message;

  @override
  int get hashCode =>
      Object.hash(phase, progress, stepIndex, totalSteps, message);
}
