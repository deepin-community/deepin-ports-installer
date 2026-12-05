import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../../core/error/app_error.dart';
import '../../core/models/target.dart';
import '../../core/state/installer_providers.dart';
import '../../l10n/flash_l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/async_state_switcher.dart';

/// Target drive selection view, decoupled from the dialog shell so it can be
/// embedded inside [AppDialog] or hosted independently.
class TargetSelectContent extends ConsumerStatefulWidget {
  const TargetSelectContent({
    super.key,
    required this.onCancel,
    required this.onConfirm,
    this.targets,
    this.initialSelection,
    this.requiredKind,
  });

  final VoidCallback onCancel;
  final ValueChanged<TargetDevice> onConfirm;
  final List<TargetDevice>? targets;
  final TargetDevice? initialSelection;
  final TargetKind? requiredKind;

  @override
  ConsumerState<TargetSelectContent> createState() =>
      _TargetSelectContentState();
}

class _TargetSelectContentState extends ConsumerState<TargetSelectContent> {
  TargetDevice? _selected;

  @override
  void initState() {
    super.initState();
    _selected =
        widget.initialSelection ?? ref.read(installerStateProvider).selectedTarget;
  }

  List<TargetDevice> _filterTargets(
    List<TargetDevice> allTargets,
    TargetKind? requiredKind,
  ) {
    if (requiredKind == null) return allTargets;
    return allTargets
        .where((target) => target.kind == requiredKind)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final effectiveKind = widget.requiredKind ??
        ref.watch(installerStateProvider).requiredTargetKind;
    final asyncTargets = widget.targets != null
        ? AsyncData<AppResult<List<TargetDevice>>>(Success(widget.targets!))
        : ref.watch(targetsProvider);
    final targets = asyncTargets.maybeWhen(
      skipLoadingOnRefresh: false,
      data: (result) => result.fold(
        (value) => _filterTargets(value, effectiveKind),
        (_) => const <TargetDevice>[],
      ),
      orElse: () => const <TargetDevice>[],
    );
    final canConfirm = _selected != null && targets.contains(_selected);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AsyncValueSwitcher<List<TargetDevice>>(
              value: asyncTargets,
              loading: (_) => const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (_, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.failedToScanTargets(error.message),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSoft,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => ref.invalidate(targetsProvider),
                        child: Text(l10n.retryLabel),
                      ),
                    ],
                  ),
                ),
              ),
              data: (_, value) {
                final filtered = _filterTargets(value, effectiveKind);
                if (filtered.isEmpty) {
                  final isUsbKind = effectiveKind == TargetKind.fastboot ||
                      effectiveKind == TargetKind.rockusb;
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isUsbKind
                                ? Icons.usb_rounded
                                : Icons.storage_outlined,
                            size: 28,
                            color: palette.textFaint,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            effectiveKind.noTargetsTitle(l10n),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: palette.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            effectiveKind.noTargetsHint(l10n),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final target = filtered[index];
                    final isSelected = _selected == target;
                    return _TargetOptionTile(
                      target: target,
                      isSelected: isSelected,
                      onTap: () => setState(() => _selected = target),
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.targets == null)
                TextButton.icon(
                  onPressed: asyncTargets.isLoading
                      ? null
                      : () => ref.invalidate(targetsProvider),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(l10n.refreshLabel),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: const RoundedRectangleBorder(),
                  ),
                ),
              const Spacer(),
              TextButton(
                onPressed: widget.onCancel,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: const RoundedRectangleBorder(),
                ),
                child: Text(l10n.cancelLabel),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: canConfirm ? () => widget.onConfirm(_selected!) : null,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: const RoundedRectangleBorder(),
                ),
                child: Text(l10n.confirmLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TargetOptionTile extends StatelessWidget {
  const _TargetOptionTile({
    required this.target,
    required this.isSelected,
    required this.onTap,
  });

  final TargetDevice target;
  final bool isSelected;
  final VoidCallback onTap;

  IconData _targetIcon() {
    if (target.busType == 'MMC') {
      return Icons.sd_storage_outlined;
    }
    if (target.kind != TargetKind.block || target.busType == 'USB') {
      return Icons.usb_rounded;
    }
    return Icons.storage_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Material(
      color: isSelected ? palette.primarySoft : palette.surface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(
              color: isSelected ? palette.primaryBorder : palette.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                _targetIcon(),
                size: 20,
                color: isSelected ? palette.primaryText : palette.textMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      target.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: isSelected
                            ? palette.primaryText
                            : palette.textStrong,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      target.subtitle,
                      style: TextStyle(fontSize: 12, color: palette.textSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
