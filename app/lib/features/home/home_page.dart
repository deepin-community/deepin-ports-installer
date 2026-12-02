import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/state/installer_providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_header_bar.dart';
import '../device_identify/device_identify_dialog.dart';
import '../target_select/target_select_dialog.dart';
import 'widgets/dashed_pill_button.dart';

/// Main three-step flashing wizard replicating `origin/legacy` Home.tsx.
class HomePage extends ConsumerWidget {
  // Non-const: holds an optional `ffi.Finalizable` Window override.
  // ignore: prefer_const_constructors_in_immutables
  HomePage({super.key, this.window});

  final Window? window;

  Future<void> _openDeviceDialog(BuildContext context, WidgetRef ref) async {
    final selected = await showDeviceIdentifyDialog(context);
    if (selected != null) {
      ref.read(installerStateProvider.notifier).selectDevice(selected);
    }
  }

  Future<void> _openTargetDialog(BuildContext context, WidgetRef ref) async {
    final selected = await showTargetSelectDialog(context);
    if (selected != null) {
      ref.read(installerStateProvider.notifier).selectTarget(selected);
    }
  }

  void _handleLocalFileTap(BuildContext context) {
    _showMessage(
      context,
      'Local image file selection will be enabled after core integration.',
    );
  }

  Future<void> _handleFlashTap(BuildContext context, WidgetRef ref) async {
    final state = ref.read(installerStateProvider);
    if (state.selectedSource == null) {
      _showMessage(context, 'Please select a device or local image first.');
      return;
    }
    if (state.selectedTarget == null) {
      _showMessage(context, 'Please select a target drive first.');
      return;
    }
    final status =
        await ref.read(installerStateProvider.notifier).startFlashPreview();
    if (context.mounted && status != null) {
      _showMessage(context, status.message);
    }
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(installerStateProvider);
    final source = state.selectedSource;
    final target = state.selectedTarget;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: palette.border),
        ),
        child: Column(
          children: [
            AppHeaderBar(window: window),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final columnWidth = constraints.maxWidth / 3;
                        const connectorGapFromCenter = 46.0;
                        final lineWidth =
                            (columnWidth - connectorGapFromCenter * 2)
                                .clamp(0.0, double.infinity);

                        return Stack(
                          children: [
                            if (lineWidth > 0) ...[
                              Positioned(
                                top: 39,
                                left:
                                    columnWidth * 0.5 + connectorGapFromCenter,
                                width: lineWidth,
                                height: 2,
                                child: ColoredBox(color: palette.border),
                              ),
                              Positioned(
                                top: 39,
                                left:
                                    columnWidth * 1.5 + connectorGapFromCenter,
                                width: lineWidth,
                                height: 2,
                                child: ColoredBox(color: palette.border),
                              ),
                            ],
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _WizardStep(
                                    icon: Icons.add_circle,
                                    iconColor: source != null
                                        ? palette.primary
                                        : palette.textMuted,
                                    semanticsLabel: 'Select device type',
                                    child: SizedBox(
                                      width: 172,
                                      child: Column(
                                        children: [
                                          SizedBox(
                                            width: double.infinity,
                                            height: 40,
                                            child: OutlinedButton.icon(
                                              onPressed: () =>
                                                  _openDeviceDialog(
                                                context,
                                                ref,
                                              ),
                                              icon: Icon(
                                                Icons.link_rounded,
                                                size: 16,
                                                color: source != null
                                                    ? palette.primaryText
                                                    : palette.textFaint,
                                              ),
                                              label: Text(
                                                source?.displayLabel ??
                                                    'Select device',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor: source != null
                                                    ? palette.primarySoft
                                                    : palette.canvas,
                                                foregroundColor: source != null
                                                    ? palette.primaryText
                                                    : palette.textMuted,
                                                side: BorderSide(
                                                  color: source != null
                                                      ? palette.primaryBorder
                                                      : palette.borderStrong,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          SizedBox(
                                            width: double.infinity,
                                            height: 38,
                                            child: TextButton.icon(
                                              onPressed: () =>
                                                  _handleLocalFileTap(context),
                                              icon: Icon(
                                                Icons.description_outlined,
                                                size: 16,
                                                color: palette.textFaint,
                                              ),
                                              label: const Text(
                                                'Select local file',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: _WizardStep(
                                    icon: Icons.storage_rounded,
                                    iconColor: target != null
                                        ? palette.textMuted
                                        : palette.textFaint,
                                    semanticsLabel: 'Select target device',
                                    child: DashedPillButton(
                                      label: target?.name ?? 'Select target',
                                      isSelected: target != null,
                                      onPressed: () =>
                                          _openTargetDialog(context, ref),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: _WizardStep(
                                    icon: Icons.bolt_rounded,
                                    iconColor: palette.warning,
                                    semanticsLabel: 'Start flashing',
                                    child: SizedBox(
                                      width: 172,
                                      height: 40,
                                      child: FilledButton.icon(
                                        onPressed: () =>
                                            _handleFlashTap(context, ref),
                                        icon: const Icon(
                                          Icons.bolt_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Flash!'),
                                        style: FilledButton.styleFrom(
                                          shape: const StadiumBorder(),
                                          elevation: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WizardStep extends StatelessWidget {
  const _WizardStep({
    required this.icon,
    required this.iconColor,
    required this.semanticsLabel,
    required this.child,
  });

  final IconData icon;
  final Color iconColor;
  final String semanticsLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: semanticsLabel,
            image: true,
            child: SizedBox(
              width: 80,
              height: 80,
              child: Center(
                child: Icon(icon, size: 40, color: iconColor),
              ),
            ),
          ),
          const SizedBox(height: 32),
          child,
        ],
      ),
    );
  }
}
