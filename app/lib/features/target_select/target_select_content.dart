import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/async_state_switcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Target drive selection view, decoupled from the dialog shell so it can be
/// embedded inside [AppDialog] or hosted independently.
class TargetSelectContent extends ConsumerWidget {
  const TargetSelectContent({super.key, required this.onConfirm});

  final ValueChanged<TargetDeviceDto> onConfirm;

  List<TargetDeviceDto> _filterTargets(
    List<TargetDeviceDto> allTargets,
    TargetKindDto? requiredKind,
  ) {
    if (requiredKind == null) return allTargets;
    return allTargets
        .where((target) => target.kind == requiredKind)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final l10n = context.l10n;
    final effectiveKind = ref.watch(
      selectionProvider.select((s) => s.requiredTargetKind),
    );
    final selectedTargetId = ref.watch(
      selectionProvider.select((s) => s.selectedTarget?.id),
    );
    final asyncTargets = ref.watch(targetsProvider);

    return MinLoadingAsyncBuilder<List<TargetDeviceDto>>(
      value: asyncTargets,
      minDuration: const Duration(milliseconds: 280),
      builder: (context, effectiveTargets) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AsyncValueSwitcher<List<TargetDeviceDto>>(
                  value: effectiveTargets,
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
                      final isUsbKind = effectiveKind?.isUsb ?? false;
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
                        final isSelected = selectedTargetId == target.id;
                        return _TargetOptionTile(
                          target: target,
                          isSelected: isSelected,
                          onTap: () => onConfirm(target),
                        );
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: effectiveTargets.isLoading
                      ? null
                      : () => ref.invalidate(targetsProvider),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(l10n.refreshLabel),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: const RoundedRectangleBorder(),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TargetOptionTile extends StatelessWidget {
  const _TargetOptionTile({
    required this.target,
    required this.isSelected,
    required this.onTap,
  });

  final TargetDeviceDto target;
  final bool isSelected;
  final VoidCallback onTap;

  IconData _targetIcon() {
    if (target.busType == 'MMC') {
      return Icons.sd_storage_outlined;
    }
    if (target.kind.isUsb || target.busType == 'USB') {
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
                    Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 12, color: palette.textSoft),
                        children: [
                          TextSpan(text: target.subtitle),
                          if (target.isMounted) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: target.formattedMountpoints,
                              style: TextStyle(color: palette.warning),
                            ),
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
