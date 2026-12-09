// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'deepin Ports Installer';

  @override
  String get minimizeTooltip => 'Minimize';

  @override
  String get closeTooltip => 'Close';

  @override
  String get menuTooltip => 'Menu';

  @override
  String get closeSettingsDialogLabel => 'Close settings dialog';

  @override
  String get settingsTabLabel => 'Settings';

  @override
  String get aboutTabLabel => 'About';

  @override
  String get aboutDescription =>
      'Flashing tool for installing deepin on RISC-V and ARM64 devices.';

  @override
  String get aboutSourceCodeLabel => 'Source code';

  @override
  String get cacheDirectoryLabel => 'Cache directory';

  @override
  String get cacheDirectoryDescription =>
      'Stores downloaded and extracted images.';

  @override
  String get resetCacheDirectoryLabel => 'Reset to default';

  @override
  String get selectCacheDirectoryDialogTitle => 'Select cache directory';

  @override
  String get cacheEmptyStatus => 'No cached files.';

  @override
  String cacheSizeSummary(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cached files using $size.',
      one: '1 cached file using $size.',
    );
    return '$_temp0';
  }

  @override
  String get clearCacheLabel => 'Clear cache';

  @override
  String get clearingCacheLabel => 'Clearing...';

  @override
  String get closeClearCacheDialogLabel =>
      'Close clear cache confirmation dialog';

  @override
  String get clearCacheConfirmTitle => 'Clear cached image files?';

  @override
  String clearCacheConfirmMessage(String size) {
    return 'This will delete $size of cached image downloads and extracted files. Any in-progress download resume data will also be removed.';
  }

  @override
  String get cancelLabel => 'Cancel';

  @override
  String get cacheDirUpdatedMessage => 'Cache directory updated.';

  @override
  String get cacheDirResetMessage => 'Cache directory reset to default.';

  @override
  String cacheClearedMessage(String size) {
    return 'Cleared $size of cached files.';
  }

  @override
  String get cacheAlreadyEmptyMessage => 'Cache is already empty.';

  @override
  String failedToLoadCacheInfo(String error) {
    return 'Failed to load cache settings: $error';
  }

  @override
  String get cacheLockedWhileFlashing =>
      'Cache settings cannot be changed while flashing is in progress.';

  @override
  String get selectDeviceFirstMessage => 'Please select a device first.';

  @override
  String get selectTargetFirstMessage => 'Please select a target drive first.';

  @override
  String get selectDeviceSemantics => 'Select device type';

  @override
  String get selectDeviceButtonLabel => 'Select device';

  @override
  String get selectTargetSemantics => 'Select target device';

  @override
  String get selectTargetButtonLabel => 'Select target';

  @override
  String get startFlashingSemantics => 'Start flashing';

  @override
  String get flashButtonLabel => 'Flash!';

  @override
  String get closeDeviceDialogLabel => 'Close device selection dialog';

  @override
  String get closeTargetDialogLabel => 'Close target selection dialog';

  @override
  String get closeCancelDialogLabel => 'Close cancellation dialog';

  @override
  String get closeErrorDialogLabel => 'Close error details dialog';

  @override
  String get copyErrorLabel => 'Copy';

  @override
  String get copiedLabel => 'Copied';

  @override
  String get archTabAll => 'All';

  @override
  String get archTabRiscv => 'RISC-V';

  @override
  String get archTabArm64 => 'ARM64';

  @override
  String failedToLoadDevices(String error) {
    return 'Failed to load devices: $error';
  }

  @override
  String get noMatchingDevices => 'No matching devices.';

  @override
  String get searchDevicesHint =>
      'Search devices, e.g. visionfive-2, radxa-rock-5';

  @override
  String get imageSourceOnline => 'Online';

  @override
  String get imageSourceLocal => 'Local';

  @override
  String get selectDeviceToContinue => 'Select a device to continue';

  @override
  String get flashMethodSectionTitle => 'Flash method';

  @override
  String get align4kLabel => '4K sector alignment';

  @override
  String get align4kHelp =>
      'Use 4096-byte sectors (4Kn), typically required by UFS modules.';

  @override
  String get verifyFilesLabel => 'Verify file checksums';

  @override
  String get verifyFilesHelp => 'Verify SHA-256 checksums before flashing.';

  @override
  String get requiredFilesSectionTitle => 'Required files';

  @override
  String failedToScanTargets(String error) {
    return 'Failed to scan targets: $error';
  }

  @override
  String get refreshLabel => 'Refresh';

  @override
  String get confirmLabel => 'Confirm';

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
  String get flashPhaseSyncing => 'Syncing';

  @override
  String get flashPhaseCancelling => 'Cancelling';

  @override
  String get flashPhaseCancelled => 'Cancelled';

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

  @override
  String get cancelFlashButtonLabel => 'Cancel';

  @override
  String get cancellingButtonLabel => 'Cancelling...';

  @override
  String get flashCancelledMessage => 'Flashing cancelled.';

  @override
  String get cancelConfirmTitle => 'Cancel flashing?';

  @override
  String get cancelConfirmMessage =>
      'An installation task is in progress. Cancelling now will safely stop the operation and clean up temporary files.';

  @override
  String get cancelConfirmWritingMessage =>
      'Writing to the target device is in progress. Cancelling now will safely stop the write, which may leave the target device incomplete.';

  @override
  String get cancelConfirmStopFlashing => 'Stop flashing';

  @override
  String get exitConfirmTitle => 'Cancel flashing and exit?';

  @override
  String get exitConfirmMessage =>
      'An installation task is in progress. Exiting now will safely stop the operation and clean up temporary files.';

  @override
  String get exitConfirmWritingMessage =>
      'Writing to the target device is in progress. Exiting now will safely stop the write, which may leave the target device incomplete.';

  @override
  String get exitConfirmKeepFlashing => 'Keep flashing';

  @override
  String get exitConfirmStopAndExit => 'Stop and exit';

  @override
  String flashCompletedMessage(String source, String target) {
    return 'Flashed $source to $target.';
  }

  @override
  String get socJh7110Label => 'StarFive JH7110';

  @override
  String get socEic7700Label => 'ESWIN EIC7700';

  @override
  String get socSg2042Label => 'Sophgo SG2042';

  @override
  String get socSg2044Label => 'Sophgo SG2044';

  @override
  String get socTh1520Label => 'T-Head TH1520';

  @override
  String get socK1Label => 'SpacemiT K1';

  @override
  String get socK3Label => 'SpacemiT K3';

  @override
  String get socGenericLabel => 'Generic RISC-V';

  @override
  String get socPhytiumpiLabel => 'Phytium';

  @override
  String get socQcomLabel => 'Qualcomm';

  @override
  String get socRockchipLabel => 'Rockchip';

  @override
  String get socA733Label => 'Allwinner A733';

  @override
  String get modelVisionfive2Label => 'VisionFive 2';

  @override
  String get modelMilkvMarsLabel => 'Milk-V Mars';

  @override
  String get modelDcRomaLabel => 'DC-ROMA';

  @override
  String get modelEic7700EvbLabel => 'EIC7700 EVB';

  @override
  String get modelHifivePremierP550Label => 'HiFive Premier P550';

  @override
  String get modelMilkvMegrezLabel => 'Milk-V Megrez';

  @override
  String get modelStarPro64Label => 'StarPro64';

  @override
  String get modelEic7700SbcLabel => 'EIC7700 SBC';

  @override
  String get modelSg2042EvbLabel => 'SG2042 EVB';

  @override
  String get modelMilkvPioneerLabel => 'Milk-V Pioneer';

  @override
  String get modelSg2044EvbLabel => 'SG2044 EVB';

  @override
  String get modelTHeadLightALabel => 'T-Head Light-A';

  @override
  String get modelLicheepi4aLabel => 'LicheePi 4A';

  @override
  String get modelMilkvMelesLabel => 'Milk-V Meles';

  @override
  String get modelMuseBoxLabel => 'MUSE Box';

  @override
  String get modelMuseBookLabel => 'MUSE Book';

  @override
  String get modelMusePiLabel => 'MUSE Pi';

  @override
  String get modelMusePiProLabel => 'MUSE Pi Pro';

  @override
  String get modelDcRoma2Label => 'DC-ROMA II';

  @override
  String get modelLicheepi3aLabel => 'LicheePi 3A';

  @override
  String get modelOrangepiRv2Label => 'Orange Pi RV2';

  @override
  String get modelK3PicoItxLabel => 'K3 Pico-ITX';

  @override
  String get modelQemuRvLabel => 'QEMU RISC-V';

  @override
  String get modelMilkvTitanLabel => 'Milk-V Titan';

  @override
  String get modelUltrariscDp1000Label => 'UltraRISC DP1000';

  @override
  String get modelSophgoSg2044Label => 'Sophgo SG2044';

  @override
  String get modelPhytiumPiLabel => 'Phytium Pi';

  @override
  String get modelRadxaDragonQ6aLabel => 'Radxa Dragon Q6A';

  @override
  String get modelRadxaDragonQ8bLabel => 'Radxa Dragon Q8B';

  @override
  String get modelRadxaRock5Label => 'Radxa ROCK 5';

  @override
  String get modelRadxaRock4dLabel => 'Radxa ROCK 4D';

  @override
  String get modelDshanpiA1Label => 'DShanPi A1';

  @override
  String get modelOtherRockchipDevicesLabel => 'Other Rockchip Devices';

  @override
  String get modelRadxaCubieA7aLabel => 'Radxa Cubie A7A';

  @override
  String get modelRadxaCubieA7zLabel => 'Radxa Cubie A7Z';
}
