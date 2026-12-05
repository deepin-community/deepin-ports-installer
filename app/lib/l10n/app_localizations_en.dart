// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get flashMethodDdWholeLabel => 'Whole-Disk Write';

  @override
  String get flashMethodIsoWriteLabel => 'ISO Image Write';

  @override
  String get flashMethodDdBootRootLabel => 'Disk Write (Boot + Root)';

  @override
  String get flashMethodDdEfiRootLabel => 'Disk Write (EFI + Root)';

  @override
  String get flashMethodDdRootLabel => 'Disk Write (Root)';

  @override
  String get flashMethodDdTh1520Label => 'Disk Write (Boot + Swap + Root)';

  @override
  String get flashMethodDdA733Label => 'Disk Write (A733)';

  @override
  String get flashMethodFastbootLabel => 'Fastboot';

  @override
  String get flashMethodFastbootTh1520Label => 'Fastboot';

  @override
  String get flashMethodFastbootSpacemitLabel => 'Fastboot (SpacemiT)';

  @override
  String get flashMethodRkLoaderLabel => 'RockUSB SPL Loader';

  @override
  String get flashMethodRkRootLabel => 'RockUSB Root Image';

  @override
  String get flashMethodRkSpiLabel => 'RockUSB SPI Bootloader';

  @override
  String get flashMethodRkIdbloaderUbootLabel => 'RockUSB IDBLoader & U-Boot';

  @override
  String get flashMethodDdWholeDesc => 'Write a single whole-disk image';

  @override
  String get flashMethodIsoWriteDesc =>
      'Write a bootable ISO image to removable media';

  @override
  String get flashMethodDdBootRootDesc =>
      'Partition media (boot + root) and write partition images';

  @override
  String get flashMethodDdEfiRootDesc =>
      'Partition media (EFI + root) and write partition images';

  @override
  String get flashMethodDdRootDesc =>
      'Create a single root partition and write the root image';

  @override
  String get flashMethodDdTh1520Desc =>
      'Partition media (boot + swap + root) and write images';

  @override
  String get flashMethodDdA733Desc =>
      'Partition media and write boot0, U-Boot, and root image';

  @override
  String get flashMethodFastbootDesc =>
      'Flash boot and root partitions via Fastboot';

  @override
  String get flashMethodFastbootTh1520Desc =>
      'Flash U-Boot, boot, and root via Fastboot';

  @override
  String get flashMethodFastbootSpacemitDesc =>
      'Flash factory bootloader, boot, and root via Fastboot';

  @override
  String get flashMethodRkLoaderDesc => 'Load MaskROM SPL loader over RockUSB';

  @override
  String get flashMethodRkRootDesc => 'Write root partition image over RockUSB';

  @override
  String get flashMethodRkSpiDesc => 'Write SPI bootloader over RockUSB';

  @override
  String get flashMethodRkIdbloaderUbootDesc =>
      'Write IDBLoader and U-Boot over RockUSB';

  @override
  String get extraRoleLoaderLabel => 'SPL Loader';

  @override
  String get extraRoleBootinfoLabel => 'Bootinfo';

  @override
  String get extraRoleFsblLabel => 'FSBL';

  @override
  String get extraRoleEnvLabel => 'U-Boot Env';

  @override
  String get extraRoleOpensbiLabel => 'OpenSBI';

  @override
  String get extraRoleBoot0Label => 'Boot0';

  @override
  String get extraRoleIdbloaderLabel => 'IDBLoader';

  @override
  String get extraRoleUbootLabel => 'U-Boot';

  @override
  String selectFilePlaceholder(String hint) {
    return 'Select $hint';
  }

  @override
  String selectExtraFileDialogTitle(String label, String hint) {
    return 'Select $label ($hint)';
  }

  @override
  String get selectLocalImagePlaceholder => 'Select local image...';

  @override
  String get selectLocalImageDialogTitle => 'Select local image file';

  @override
  String get latestBadge => 'Latest';

  @override
  String get loadingImageVersions => 'Loading image versions...';

  @override
  String get failedToLoadImages => 'Failed to load image versions.';

  @override
  String get noOnlineImagesAvailable =>
      'No online images available for this device.';

  @override
  String get retryLabel => 'Retry';

  @override
  String get noTargetsTitle => 'No target drives detected.';

  @override
  String get noTargetsHint => 'Connect a supported device, then click Refresh.';

  @override
  String get noBlockTargetsTitle => 'No removable storage devices detected.';

  @override
  String get noBlockTargetsHint =>
      'Insert an SD card or USB drive, then click Refresh.';

  @override
  String get noFastbootTargetsTitle => 'No Fastboot devices detected.';

  @override
  String get noFastbootTargetsHint =>
      'Boot the board into Fastboot mode, connect via USB, then click Refresh.';

  @override
  String get noRockusbTargetsTitle => 'No RockUSB devices detected.';

  @override
  String get noRockusbTargetsHint =>
      'Boot the board into MaskROM or Loader mode, connect via USB, then click Refresh.';

  @override
  String get flashPhasePreparing => 'Preparing';

  @override
  String get flashPhaseDownloading => 'Downloading';

  @override
  String get flashPhaseExtracting => 'Extracting';

  @override
  String get flashPhaseVerifying => 'Verifying';

  @override
  String get flashPhaseWriting => 'Writing';

  @override
  String get flashPhaseCompleted => 'Completed';

  @override
  String get flashPhaseFailed => 'Failed';

  @override
  String flashStepCounter(int current, int total) {
    return '$current/$total';
  }

  @override
  String get flashProgressIndeterminate => 'In progress';

  @override
  String get flashingButtonLabel => 'Flashing...';
}
