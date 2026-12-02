/// Lifecycle stages of an image flash operation.
enum FlashPhase {
  idle,
  preparing,
  writing,
  verifying,
  completed,
  failed,
}

/// Progress update emitted during flashing.
class FlashStatus {
  const FlashStatus({
    required this.phase,
    this.progress,
    required this.message,
  });

  final FlashPhase phase;
  final double? progress;
  final String message;
}
