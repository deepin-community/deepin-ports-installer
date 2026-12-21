import 'package:flutter_confetti/flutter_confetti.dart';
import 'package:material_ui/material_ui.dart';

/// Launches and tracks completion confetti overlays so they can be torn down
/// cleanly when the owning widget disposes.
class SuccessConfettiLauncher() {
  final List<OverlayEntry> _entries = [];
  final List<ConfettiController> _controllers = [];

  void launch(BuildContext context) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    const baseOptions = ConfettiOptions(
      particleCount: 45,
      spread: 55,
      startVelocity: 40,
      gravity: 0.9,
      y: 0.88,
      particleDuration: Duration(milliseconds: 2400),
    );

    final cannons = [
      baseOptions.copyWith(angle: 60, x: 0.08),
      baseOptions.copyWith(angle: 120, x: 0.92),
    ];

    for (final options in cannons) {
      late final ConfettiController controller;
      controller = Confetti.launch(
        context,
        options: options,
        insertInOverlay: (entry) {
          _entries.add(entry);
          overlay.insert(entry);
        },
        onFinished: (entry) {
          _entries.remove(entry);
          _controllers.remove(controller);
          if (entry.mounted) {
            entry.remove();
          }
        },
      );
      _controllers.add(controller);
    }
  }

  void dispose() {
    for (final controller in _controllers) {
      controller.kill();
    }
    _controllers.clear();
    for (final entry in _entries) {
      if (entry.mounted) {
        entry.remove();
      }
    }
    _entries.clear();
  }
}
