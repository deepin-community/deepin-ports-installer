import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:result_dart/result_dart.dart';

typedef _PreviewTick = ({
  FlashPhase phase,
  double? progress,
  int stepIndex,
  String message,
});

/// Emits a simulated multi-step [FlashStatus] stream wrapped in [AppResult] so
/// the UI progress bar and hover bubble can be exercised end-to-end in mock
/// widget tests.
Stream<AppResult<FlashStatus>> previewFlashStream({
  required ImageSource source,
  required TargetDeviceDto target,
  Duration tickInterval = const Duration(milliseconds: 220),
}) async* {
  final targetId = target.id;
  final sourceLabel = source.displayLabel;
  final isExtraOnly =
      source is CatalogDeviceSource &&
      !(source.device.selectedFlashMethod?.needsImage ?? true);
  final isLocalImage =
      source is LocalFileSource ||
      (source is CatalogDeviceSource &&
          source.device.localImagePath != null &&
          source.device.localImagePath!.isNotEmpty);
  final selectedMethod = source is CatalogDeviceSource
      ? source.device.selectedFlashMethod
      : null;
  final sectorSuffix =
      source is CatalogDeviceSource &&
          (selectedMethod?.supportsSectorSize ?? false)
      ? ', ${source.device.sectorSize}B sectors'
      : '';
  final isOnlineImage = !isExtraOnly && !isLocalImage;
  final verifyFiles =
      source is! CatalogDeviceSource || source.device.verifyFiles;
  final skipVerifySuffix = isOnlineImage && !verifyFiles
      ? ', verification skipped'
      : '';

  final List<_PreviewTick> ticks;
  final int totalSteps;
  final needsSync = target.kind == TargetKindDto.block;

  if (isExtraOnly) {
    totalSteps = needsSync ? 3 : 2;
    ticks = [
      (
        phase: FlashPhase.preparing,
        progress: 0.05,
        stepIndex: 1,
        message: 'Checking extra files for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.preparing,
        progress: 0.15,
        stepIndex: 1,
        message: 'Building flash plan for $targetId (preview)...',
      ),
      (
        phase: FlashPhase.writing,
        progress: 0.45,
        stepIndex: 2,
        message: 'Writing bootloader payload to $targetId (preview)...',
      ),
      (
        phase: FlashPhase.writing,
        progress: 1.0,
        stepIndex: 2,
        message: 'Writing bootloader payload to $targetId (preview)...',
      ),
      if (needsSync)
        (
          phase: FlashPhase.syncing,
          progress: null,
          stepIndex: 3,
          message: 'Syncing $targetId (preview)...',
        ),
    ];
  } else if (isLocalImage) {
    totalSteps = needsSync ? 5 : 4;
    ticks = [
      (
        phase: FlashPhase.preparing,
        progress: 0.04,
        stepIndex: 1,
        message: 'Checking local image for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.preparing,
        progress: 0.10,
        stepIndex: 1,
        message: 'Preparing flash plan for $targetId (preview)...',
      ),
      (
        phase: FlashPhase.extracting,
        progress: 0.22,
        stepIndex: 2,
        message: 'Extracting local image for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.extracting,
        progress: 0.40,
        stepIndex: 2,
        message: 'Extracting local image for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.verifying,
        progress: 0.50,
        stepIndex: 3,
        message: 'Verifying unpacked artifacts for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.verifying,
        progress: 0.60,
        stepIndex: 3,
        message: 'Checksums verified for $sourceLabel (preview).',
      ),
      (
        phase: FlashPhase.writing,
        progress: 0.78,
        stepIndex: 4,
        message: 'Writing $sourceLabel to $targetId (preview)...',
      ),
      (
        phase: FlashPhase.writing,
        progress: 1.0,
        stepIndex: 4,
        message: 'Writing $sourceLabel to $targetId (preview)...',
      ),
      if (needsSync)
        (
          phase: FlashPhase.syncing,
          progress: null,
          stepIndex: 5,
          message: 'Syncing $targetId (preview)...',
        ),
    ];
  } else {
    final selectedOnline = source is CatalogDeviceSource
        ? source.device.onlineImage
        : null;
    final versionLabel = selectedOnline != null
        ? '${selectedOnline.variant} (${selectedOnline.formattedDate})'
        : 'latest online image';
    totalSteps = (verifyFiles ? 5 : 4) + (needsSync ? 1 : 0);
    final writeStepIndex = verifyFiles ? 5 : 4;
    final syncStepIndex = writeStepIndex + 1;
    ticks = [
      (
        phase: FlashPhase.preparing,
        progress: 0.03,
        stepIndex: 1,
        message: 'Resolving $versionLabel for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.preparing,
        progress: 0.06,
        stepIndex: 1,
        message: 'Preparing flash plan for $targetId (preview)...',
      ),
      (
        phase: FlashPhase.downloading,
        progress: 0.14,
        stepIndex: 2,
        message: 'Downloading $versionLabel for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.downloading,
        progress: 0.26,
        stepIndex: 2,
        message: 'Downloading $versionLabel for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.downloading,
        progress: 0.38,
        stepIndex: 2,
        message: 'Downloading $versionLabel for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.extracting,
        progress: 0.46,
        stepIndex: 3,
        message: 'Extracting archive for $sourceLabel (preview)...',
      ),
      (
        phase: FlashPhase.extracting,
        progress: 0.58,
        stepIndex: 3,
        message: 'Extracting archive for $sourceLabel (preview)...',
      ),
      if (verifyFiles) ...[
        (
          phase: FlashPhase.verifying,
          progress: 0.65,
          stepIndex: 4,
          message: 'Verifying checksums for $sourceLabel (preview)...',
        ),
        (
          phase: FlashPhase.verifying,
          progress: 0.72,
          stepIndex: 4,
          message: 'Checksums verified for $sourceLabel (preview).',
        ),
      ],
      (
        phase: FlashPhase.writing,
        progress: 0.85,
        stepIndex: writeStepIndex,
        message: 'Writing $sourceLabel to $targetId (preview)...',
      ),
      (
        phase: FlashPhase.writing,
        progress: 1.0,
        stepIndex: writeStepIndex,
        message: 'Writing $sourceLabel to $targetId (preview)...',
      ),
      if (needsSync)
        (
          phase: FlashPhase.syncing,
          progress: null,
          stepIndex: syncStepIndex,
          message: 'Syncing $targetId (preview)...',
        ),
    ];
  }

  for (final tick in ticks) {
    yield Success(
      FlashStatus(
        phase: tick.phase,
        progress: tick.progress,
        stepIndex: tick.stepIndex,
        totalSteps: totalSteps,
        message: tick.message,
      ),
    );
    if (tickInterval > Duration.zero) {
      await Future<void>.delayed(tickInterval);
    }
  }

  yield Success(
    FlashStatus(
      phase: FlashPhase.completed,
      progress: 1.0,
      stepIndex: totalSteps,
      totalSteps: totalSteps,
      message:
          'Preview flash completed ($sourceLabel -> $targetId$sectorSuffix$skipVerifySuffix). Real flashing is not connected yet.',
    ),
  );
}
