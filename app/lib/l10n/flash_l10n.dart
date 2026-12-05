import 'package:material_ui/material_ui.dart';

import '../core/models/device.dart';
import '../core/models/flash_state.dart';
import '../core/models/target.dart';
import 'app_localizations.dart';
import 'app_localizations_en.dart';

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

extension AppL10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this) ?? AppLocalizationsEn();
}

extension FlashViaKindL10n on FlashViaKind {
  String label(AppLocalizations l10n) {
    return switch (this) {
      FlashViaKind.ddWhole => l10n.flashMethodDdWholeLabel,
      FlashViaKind.isoWrite => l10n.flashMethodIsoWriteLabel,
      FlashViaKind.ddBootRoot => l10n.flashMethodDdBootRootLabel,
      FlashViaKind.ddEfiRoot => l10n.flashMethodDdEfiRootLabel,
      FlashViaKind.ddRoot => l10n.flashMethodDdRootLabel,
      FlashViaKind.ddTh1520 => l10n.flashMethodDdTh1520Label,
      FlashViaKind.ddA733 => l10n.flashMethodDdA733Label,
      FlashViaKind.fastboot => l10n.flashMethodFastbootLabel,
      FlashViaKind.fastbootTh1520 => l10n.flashMethodFastbootTh1520Label,
      FlashViaKind.fastbootSpacemit => l10n.flashMethodFastbootSpacemitLabel,
      FlashViaKind.rkLoader => l10n.flashMethodRkLoaderLabel,
      FlashViaKind.rkRoot => l10n.flashMethodRkRootLabel,
      FlashViaKind.rkSpi => l10n.flashMethodRkSpiLabel,
      FlashViaKind.rkIdbloaderUboot => l10n.flashMethodRkIdbloaderUbootLabel,
    };
  }

  String description(AppLocalizations l10n) {
    return switch (this) {
      FlashViaKind.ddWhole => l10n.flashMethodDdWholeDesc,
      FlashViaKind.isoWrite => l10n.flashMethodIsoWriteDesc,
      FlashViaKind.ddBootRoot => l10n.flashMethodDdBootRootDesc,
      FlashViaKind.ddEfiRoot => l10n.flashMethodDdEfiRootDesc,
      FlashViaKind.ddRoot => l10n.flashMethodDdRootDesc,
      FlashViaKind.ddTh1520 => l10n.flashMethodDdTh1520Desc,
      FlashViaKind.ddA733 => l10n.flashMethodDdA733Desc,
      FlashViaKind.fastboot => l10n.flashMethodFastbootDesc,
      FlashViaKind.fastbootTh1520 => l10n.flashMethodFastbootTh1520Desc,
      FlashViaKind.fastbootSpacemit => l10n.flashMethodFastbootSpacemitDesc,
      FlashViaKind.rkLoader => l10n.flashMethodRkLoaderDesc,
      FlashViaKind.rkRoot => l10n.flashMethodRkRootDesc,
      FlashViaKind.rkSpi => l10n.flashMethodRkSpiDesc,
      FlashViaKind.rkIdbloaderUboot => l10n.flashMethodRkIdbloaderUbootDesc,
    };
  }
}

extension ExtraFileRoleL10n on ExtraFileRole {
  String label(AppLocalizations l10n) {
    return switch (this) {
      ExtraFileRole.loader => l10n.extraRoleLoaderLabel,
      ExtraFileRole.bootinfo => l10n.extraRoleBootinfoLabel,
      ExtraFileRole.fsbl => l10n.extraRoleFsblLabel,
      ExtraFileRole.env => l10n.extraRoleEnvLabel,
      ExtraFileRole.opensbi => l10n.extraRoleOpensbiLabel,
      ExtraFileRole.boot0 => l10n.extraRoleBoot0Label,
      ExtraFileRole.idbloader => l10n.extraRoleIdbloaderLabel,
      ExtraFileRole.uboot => l10n.extraRoleUbootLabel,
    };
  }

  String hintFor(FlashViaKind via) {
    return switch (this) {
      ExtraFileRole.loader => 'rk35XX_spl_loader_*.bin',
      ExtraFileRole.bootinfo => 'bootinfo_spinor.bin',
      ExtraFileRole.fsbl => 'FSBL.bin',
      ExtraFileRole.env => 'env.bin',
      ExtraFileRole.opensbi => 'fw_dynamic.itb',
      ExtraFileRole.boot0 => 'boot0_sdcard.bin',
      ExtraFileRole.idbloader => 'idbloader.img',
      ExtraFileRole.uboot => switch (via) {
          FlashViaKind.fastbootTh1520 => 'u-boot-with-spl.bin',
          FlashViaKind.rkSpi => 'u-boot-rockchip-spi.bin',
          FlashViaKind.rkIdbloaderUboot ||
          FlashViaKind.fastbootSpacemit =>
            'u-boot.itb',
          _ => 'u-boot.bin',
        },
    };
  }
}

extension TargetKindL10n on TargetKind? {
  String noTargetsTitle(AppLocalizations l10n) {
    return switch (this) {
      TargetKind.block => l10n.noBlockTargetsTitle,
      TargetKind.fastboot => l10n.noFastbootTargetsTitle,
      TargetKind.rockusb => l10n.noRockusbTargetsTitle,
      null => l10n.noTargetsTitle,
    };
  }

  String noTargetsHint(AppLocalizations l10n) {
    return switch (this) {
      TargetKind.block => l10n.noBlockTargetsHint,
      TargetKind.fastboot => l10n.noFastbootTargetsHint,
      TargetKind.rockusb => l10n.noRockusbTargetsHint,
      null => l10n.noTargetsHint,
    };
  }
}

extension FlashPhaseL10n on FlashPhase {
  String label(AppLocalizations l10n) {
    return switch (this) {
      FlashPhase.idle => '',
      FlashPhase.preparing => l10n.flashPhasePreparing,
      FlashPhase.downloading => l10n.flashPhaseDownloading,
      FlashPhase.extracting => l10n.flashPhaseExtracting,
      FlashPhase.verifying => l10n.flashPhaseVerifying,
      FlashPhase.writing => l10n.flashPhaseWriting,
      FlashPhase.syncing => l10n.flashPhaseSyncing,
      FlashPhase.completed => l10n.flashPhaseCompleted,
      FlashPhase.failed => l10n.flashPhaseFailed,
    };
  }
}
