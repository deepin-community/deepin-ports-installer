import 'dart:async';

import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const double _errorDialogWidth = 500;

/// Opens an app-styled dialog displaying raw flash failure details with a
/// one-click copy action.
Future<void> showFlashErrorDialog(
  BuildContext context, {
  required FlashStatus status,
}) {
  return showAppDialog<void>(
    context: context,
    width: _errorDialogWidth,
    barrierLabel: context.l10n.closeErrorDialogLabel,
    contentBuilder: (_) => FlashErrorDialogContent(status: status),
  );
}

/// Content for the flash error details dialog.
class FlashErrorDialogContent extends StatefulWidget {
  const FlashErrorDialogContent({super.key, required this.status});

  final FlashStatus status;

  @override
  State<FlashErrorDialogContent> createState() =>
      _FlashErrorDialogContentState();
}

class _FlashErrorDialogContentState extends State<FlashErrorDialogContent> {
  final ScrollController _scrollController = ScrollController();
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _handleCopy() async {
    await Clipboard.setData(ClipboardData(text: widget.status.message));
    if (!mounted) return;
    _copiedResetTimer?.cancel();
    setState(() => _copied = true);
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.surface,
              border: Border.all(color: palette.border),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 72, maxHeight: 220),
              child: Scrollbar(
                controller: _scrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    widget.status.message,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      fontFamily: 'monospace',
                      color: palette.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: _handleCopy,
              icon: Icon(
                _copied ? Icons.check_rounded : Icons.copy_rounded,
                size: 15,
              ),
              label: Text(_copied ? l10n.copiedLabel : l10n.copyErrorLabel),
              style: OutlinedButton.styleFrom(
                foregroundColor: _copied
                    ? palette.success
                    : palette.textSecondary,
                side: BorderSide(
                  color: _copied ? palette.success : palette.borderStrong,
                ),
                shape: const RoundedRectangleBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
