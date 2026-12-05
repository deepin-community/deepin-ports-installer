import 'package:flutter/foundation.dart';

/// Lifecycle stages of an image flash operation.
enum FlashPhase {
  idle,
  preparing,
  downloading,
  extracting,
  verifying,
  writing,
  syncing,
  completed,
  failed;

  /// Whether a flash operation is currently in progress.
  bool get isActive => switch (this) {
        FlashPhase.preparing ||
        FlashPhase.downloading ||
        FlashPhase.extracting ||
        FlashPhase.verifying ||
        FlashPhase.writing ||
        FlashPhase.syncing =>
          true,
        FlashPhase.idle || FlashPhase.completed || FlashPhase.failed => false,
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
}
