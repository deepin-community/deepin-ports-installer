import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/app_localizations_en.dart';
import 'package:material_ui/material_ui.dart';

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

extension AppL10nContext on BuildContext {
  AppLocalizations get l10n =>
      AppLocalizations.of(this) ?? AppLocalizationsEn();
}

extension FileCheckDtoL10n on FileCheckDto {
  String? errorMessage(AppLocalizations l10n) {
    return switch (this) {
      FileCheckDto.valid => null,
      FileCheckDto.unsupportedFormat => l10n.unsupportedFileFormat,
      FileCheckDto.unreadable => l10n.unreadableFile,
      FileCheckDto.empty => l10n.emptyFile,
      FileCheckDto.invalidContent => l10n.invalidFileContent,
    };
  }
}

extension FlashViaDtoL10n on FlashViaDto {
  String label(AppLocalizations l10n) {
    return switch (this) {
      FlashViaDto.ddWhole => l10n.flashMethodDdWholeLabel,
      FlashViaDto.isoWrite => l10n.flashMethodIsoWriteLabel,
      FlashViaDto.ddBootRoot => l10n.flashMethodDdBootRootLabel,
      FlashViaDto.ddEfiRoot => l10n.flashMethodDdEfiRootLabel,
      FlashViaDto.ddRoot => l10n.flashMethodDdRootLabel,
      FlashViaDto.ddTh1520 => l10n.flashMethodDdTh1520Label,
      FlashViaDto.ddA733 => l10n.flashMethodDdA733Label,
      FlashViaDto.fastboot => l10n.flashMethodFastbootLabel,
      FlashViaDto.fastbootTh1520 => l10n.flashMethodFastbootTh1520Label,
      FlashViaDto.fastbootSpacemit => l10n.flashMethodFastbootSpacemitLabel,
      FlashViaDto.rkLoader => l10n.flashMethodRkLoaderLabel,
      FlashViaDto.rkRoot => l10n.flashMethodRkRootLabel,
      FlashViaDto.rkSpi => l10n.flashMethodRkSpiLabel,
      FlashViaDto.rkIdbloaderUboot => l10n.flashMethodRkIdbloaderUbootLabel,
    };
  }

  String description(AppLocalizations l10n) {
    return switch (this) {
      FlashViaDto.ddWhole => l10n.flashMethodDdWholeDesc,
      FlashViaDto.isoWrite => l10n.flashMethodIsoWriteDesc,
      FlashViaDto.ddBootRoot => l10n.flashMethodDdBootRootDesc,
      FlashViaDto.ddEfiRoot => l10n.flashMethodDdEfiRootDesc,
      FlashViaDto.ddRoot => l10n.flashMethodDdRootDesc,
      FlashViaDto.ddTh1520 => l10n.flashMethodDdTh1520Desc,
      FlashViaDto.ddA733 => l10n.flashMethodDdA733Desc,
      FlashViaDto.fastboot => l10n.flashMethodFastbootDesc,
      FlashViaDto.fastbootTh1520 => l10n.flashMethodFastbootTh1520Desc,
      FlashViaDto.fastbootSpacemit => l10n.flashMethodFastbootSpacemitDesc,
      FlashViaDto.rkLoader => l10n.flashMethodRkLoaderDesc,
      FlashViaDto.rkRoot => l10n.flashMethodRkRootDesc,
      FlashViaDto.rkSpi => l10n.flashMethodRkSpiDesc,
      FlashViaDto.rkIdbloaderUboot => l10n.flashMethodRkIdbloaderUbootDesc,
    };
  }
}

extension ArtifactRoleDtoL10n on ArtifactRoleDto {
  String label(AppLocalizations l10n) {
    return switch (this) {
      ArtifactRoleDto.loader => l10n.extraRoleLoaderLabel,
      ArtifactRoleDto.bootinfo => l10n.extraRoleBootinfoLabel,
      ArtifactRoleDto.fsbl => l10n.extraRoleFsblLabel,
      ArtifactRoleDto.env => l10n.extraRoleEnvLabel,
      ArtifactRoleDto.opensbi => l10n.extraRoleOpensbiLabel,
      ArtifactRoleDto.boot0 => l10n.extraRoleBoot0Label,
      ArtifactRoleDto.idbloader => l10n.extraRoleIdbloaderLabel,
      ArtifactRoleDto.uboot => l10n.extraRoleUbootLabel,
      ArtifactRoleDto.disk => l10n.artifactRoleDiskLabel,
      ArtifactRoleDto.iso => l10n.artifactRoleIsoLabel,
      ArtifactRoleDto.boot => l10n.artifactRoleBootLabel,
      ArtifactRoleDto.efi => l10n.artifactRoleEfiLabel,
      ArtifactRoleDto.root => l10n.artifactRoleRootLabel,
    };
  }
}

extension TargetKindDtoL10n on TargetKindDto? {
  String noTargetsTitle(AppLocalizations l10n) {
    return switch (this) {
      TargetKindDto.block => l10n.noBlockTargetsTitle,
      TargetKindDto.fastboot => l10n.noFastbootTargetsTitle,
      TargetKindDto.rockusb => l10n.noRockusbTargetsTitle,
      null => l10n.noTargetsTitle,
    };
  }

  String noTargetsHint(AppLocalizations l10n) {
    return switch (this) {
      TargetKindDto.block => l10n.noBlockTargetsHint,
      TargetKindDto.fastboot => l10n.noFastbootTargetsHint,
      TargetKindDto.rockusb => l10n.noRockusbTargetsHint,
      null => l10n.noTargetsHint,
    };
  }
}

extension FlashPhaseL10n on FlashPhase {
  String label(AppLocalizations l10n) {
    return switch (this) {
      FlashPhase.preparing => l10n.flashPhasePreparing,
      FlashPhase.downloading => l10n.flashPhaseDownloading,
      FlashPhase.extracting => l10n.flashPhaseExtracting,
      FlashPhase.verifying => l10n.flashPhaseVerifying,
      FlashPhase.writing => l10n.flashPhaseWriting,
      FlashPhase.syncing => l10n.flashPhaseSyncing,
      FlashPhase.cancelling => l10n.flashPhaseCancelling,
      FlashPhase.cancelled => l10n.flashPhaseCancelled,
      FlashPhase.completed => l10n.flashPhaseCompleted,
      FlashPhase.failed => l10n.flashPhaseFailed,
    };
  }
}
