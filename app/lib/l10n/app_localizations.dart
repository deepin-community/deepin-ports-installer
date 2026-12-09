// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'deepin Ports Installer'**
  String get appTitle;

  /// No description provided for @minimizeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get minimizeTooltip;

  /// No description provided for @closeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get closeTooltip;

  /// No description provided for @menuTooltip.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menuTooltip;

  /// No description provided for @closeSettingsDialogLabel.
  ///
  /// In en, this message translates to:
  /// **'Close settings dialog'**
  String get closeSettingsDialogLabel;

  /// No description provided for @settingsTabLabel.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTabLabel;

  /// No description provided for @aboutTabLabel.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTabLabel;

  /// No description provided for @aboutDescription.
  ///
  /// In en, this message translates to:
  /// **'Flashing tool for installing deepin on RISC-V and ARM64 devices.'**
  String get aboutDescription;

  /// No description provided for @aboutSourceCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get aboutSourceCodeLabel;

  /// No description provided for @cacheDirectoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Cache directory'**
  String get cacheDirectoryLabel;

  /// No description provided for @cacheDirectoryDescription.
  ///
  /// In en, this message translates to:
  /// **'Stores downloaded and extracted images.'**
  String get cacheDirectoryDescription;

  /// No description provided for @resetCacheDirectoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Reset to default'**
  String get resetCacheDirectoryLabel;

  /// No description provided for @selectCacheDirectoryDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Select cache directory'**
  String get selectCacheDirectoryDialogTitle;

  /// No description provided for @cacheEmptyStatus.
  ///
  /// In en, this message translates to:
  /// **'No cached files.'**
  String get cacheEmptyStatus;

  /// No description provided for @cacheSizeSummary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 cached file using {size}.} other{{count} cached files using {size}.}}'**
  String cacheSizeSummary(String size, int count);

  /// No description provided for @clearCacheLabel.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get clearCacheLabel;

  /// No description provided for @clearingCacheLabel.
  ///
  /// In en, this message translates to:
  /// **'Clearing...'**
  String get clearingCacheLabel;

  /// No description provided for @closeClearCacheDialogLabel.
  ///
  /// In en, this message translates to:
  /// **'Close clear cache confirmation dialog'**
  String get closeClearCacheDialogLabel;

  /// No description provided for @clearCacheConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear cached image files?'**
  String get clearCacheConfirmTitle;

  /// No description provided for @clearCacheConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This will delete {size} of cached image downloads and extracted files. Any in-progress download resume data will also be removed.'**
  String clearCacheConfirmMessage(String size);

  /// No description provided for @cancelLabel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancelLabel;

  /// No description provided for @cacheDirUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Cache directory updated.'**
  String get cacheDirUpdatedMessage;

  /// No description provided for @cacheDirResetMessage.
  ///
  /// In en, this message translates to:
  /// **'Cache directory reset to default.'**
  String get cacheDirResetMessage;

  /// No description provided for @cacheClearedMessage.
  ///
  /// In en, this message translates to:
  /// **'Cleared {size} of cached files.'**
  String cacheClearedMessage(String size);

  /// No description provided for @cacheAlreadyEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Cache is already empty.'**
  String get cacheAlreadyEmptyMessage;

  /// No description provided for @failedToLoadCacheInfo.
  ///
  /// In en, this message translates to:
  /// **'Failed to load cache settings: {error}'**
  String failedToLoadCacheInfo(String error);

  /// No description provided for @cacheLockedWhileFlashing.
  ///
  /// In en, this message translates to:
  /// **'Cache settings cannot be changed while flashing is in progress.'**
  String get cacheLockedWhileFlashing;

  /// No description provided for @selectDeviceFirstMessage.
  ///
  /// In en, this message translates to:
  /// **'Please select a device first.'**
  String get selectDeviceFirstMessage;

  /// No description provided for @selectTargetFirstMessage.
  ///
  /// In en, this message translates to:
  /// **'Please select a target drive first.'**
  String get selectTargetFirstMessage;

  /// No description provided for @selectDeviceSemantics.
  ///
  /// In en, this message translates to:
  /// **'Select device type'**
  String get selectDeviceSemantics;

  /// No description provided for @selectDeviceButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Select device'**
  String get selectDeviceButtonLabel;

  /// No description provided for @selectTargetSemantics.
  ///
  /// In en, this message translates to:
  /// **'Select target device'**
  String get selectTargetSemantics;

  /// No description provided for @selectTargetButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Select target'**
  String get selectTargetButtonLabel;

  /// No description provided for @startFlashingSemantics.
  ///
  /// In en, this message translates to:
  /// **'Start flashing'**
  String get startFlashingSemantics;

  /// No description provided for @flashButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Flash!'**
  String get flashButtonLabel;

  /// No description provided for @closeDeviceDialogLabel.
  ///
  /// In en, this message translates to:
  /// **'Close device selection dialog'**
  String get closeDeviceDialogLabel;

  /// No description provided for @closeTargetDialogLabel.
  ///
  /// In en, this message translates to:
  /// **'Close target selection dialog'**
  String get closeTargetDialogLabel;

  /// No description provided for @closeCancelDialogLabel.
  ///
  /// In en, this message translates to:
  /// **'Close cancellation dialog'**
  String get closeCancelDialogLabel;

  /// No description provided for @closeErrorDialogLabel.
  ///
  /// In en, this message translates to:
  /// **'Close error details dialog'**
  String get closeErrorDialogLabel;

  /// No description provided for @copyErrorLabel.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copyErrorLabel;

  /// No description provided for @copiedLabel.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copiedLabel;

  /// No description provided for @archTabAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get archTabAll;

  /// No description provided for @archTabRiscv.
  ///
  /// In en, this message translates to:
  /// **'RISC-V'**
  String get archTabRiscv;

  /// No description provided for @archTabArm64.
  ///
  /// In en, this message translates to:
  /// **'ARM64'**
  String get archTabArm64;

  /// No description provided for @failedToLoadDevices.
  ///
  /// In en, this message translates to:
  /// **'Failed to load devices: {error}'**
  String failedToLoadDevices(String error);

  /// No description provided for @noMatchingDevices.
  ///
  /// In en, this message translates to:
  /// **'No matching devices.'**
  String get noMatchingDevices;

  /// No description provided for @searchDevicesHint.
  ///
  /// In en, this message translates to:
  /// **'Search devices, e.g. visionfive-2, radxa-rock-5'**
  String get searchDevicesHint;

  /// No description provided for @imageSourceOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get imageSourceOnline;

  /// No description provided for @imageSourceLocal.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get imageSourceLocal;

  /// No description provided for @selectDeviceToContinue.
  ///
  /// In en, this message translates to:
  /// **'Select a device to continue'**
  String get selectDeviceToContinue;

  /// No description provided for @flashMethodSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Flash method'**
  String get flashMethodSectionTitle;

  /// No description provided for @align4kLabel.
  ///
  /// In en, this message translates to:
  /// **'4K sector alignment'**
  String get align4kLabel;

  /// No description provided for @align4kHelp.
  ///
  /// In en, this message translates to:
  /// **'Use 4096-byte sectors (4Kn), typically required by UFS modules.'**
  String get align4kHelp;

  /// No description provided for @verifyFilesLabel.
  ///
  /// In en, this message translates to:
  /// **'Verify file checksums'**
  String get verifyFilesLabel;

  /// No description provided for @verifyFilesHelp.
  ///
  /// In en, this message translates to:
  /// **'Verify SHA-256 checksums before flashing.'**
  String get verifyFilesHelp;

  /// No description provided for @requiredFilesSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Required files'**
  String get requiredFilesSectionTitle;

  /// No description provided for @failedToScanTargets.
  ///
  /// In en, this message translates to:
  /// **'Failed to scan targets: {error}'**
  String failedToScanTargets(String error);

  /// No description provided for @refreshLabel.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refreshLabel;

  /// No description provided for @confirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirmLabel;

  /// No description provided for @flashMethodDdWholeLabel.
  ///
  /// In en, this message translates to:
  /// **'Whole-Disk Write'**
  String get flashMethodDdWholeLabel;

  /// No description provided for @flashMethodIsoWriteLabel.
  ///
  /// In en, this message translates to:
  /// **'ISO Image Write'**
  String get flashMethodIsoWriteLabel;

  /// No description provided for @flashMethodDdBootRootLabel.
  ///
  /// In en, this message translates to:
  /// **'Disk Write (Boot + Root)'**
  String get flashMethodDdBootRootLabel;

  /// No description provided for @flashMethodDdEfiRootLabel.
  ///
  /// In en, this message translates to:
  /// **'Disk Write (EFI + Root)'**
  String get flashMethodDdEfiRootLabel;

  /// No description provided for @flashMethodDdRootLabel.
  ///
  /// In en, this message translates to:
  /// **'Disk Write (Root)'**
  String get flashMethodDdRootLabel;

  /// No description provided for @flashMethodDdTh1520Label.
  ///
  /// In en, this message translates to:
  /// **'Disk Write (Boot + Swap + Root)'**
  String get flashMethodDdTh1520Label;

  /// No description provided for @flashMethodDdA733Label.
  ///
  /// In en, this message translates to:
  /// **'Disk Write (A733)'**
  String get flashMethodDdA733Label;

  /// No description provided for @flashMethodFastbootLabel.
  ///
  /// In en, this message translates to:
  /// **'Fastboot'**
  String get flashMethodFastbootLabel;

  /// No description provided for @flashMethodFastbootTh1520Label.
  ///
  /// In en, this message translates to:
  /// **'Fastboot'**
  String get flashMethodFastbootTh1520Label;

  /// No description provided for @flashMethodFastbootSpacemitLabel.
  ///
  /// In en, this message translates to:
  /// **'Fastboot (SpacemiT)'**
  String get flashMethodFastbootSpacemitLabel;

  /// No description provided for @flashMethodRkLoaderLabel.
  ///
  /// In en, this message translates to:
  /// **'RockUSB SPL Loader'**
  String get flashMethodRkLoaderLabel;

  /// No description provided for @flashMethodRkRootLabel.
  ///
  /// In en, this message translates to:
  /// **'RockUSB Root Image'**
  String get flashMethodRkRootLabel;

  /// No description provided for @flashMethodRkSpiLabel.
  ///
  /// In en, this message translates to:
  /// **'RockUSB SPI Bootloader'**
  String get flashMethodRkSpiLabel;

  /// No description provided for @flashMethodRkIdbloaderUbootLabel.
  ///
  /// In en, this message translates to:
  /// **'RockUSB IDBLoader & U-Boot'**
  String get flashMethodRkIdbloaderUbootLabel;

  /// No description provided for @flashMethodDdWholeDesc.
  ///
  /// In en, this message translates to:
  /// **'Write a single whole-disk image'**
  String get flashMethodDdWholeDesc;

  /// No description provided for @flashMethodIsoWriteDesc.
  ///
  /// In en, this message translates to:
  /// **'Write a bootable ISO image to removable media'**
  String get flashMethodIsoWriteDesc;

  /// No description provided for @flashMethodDdBootRootDesc.
  ///
  /// In en, this message translates to:
  /// **'Partition media (boot + root) and write partition images'**
  String get flashMethodDdBootRootDesc;

  /// No description provided for @flashMethodDdEfiRootDesc.
  ///
  /// In en, this message translates to:
  /// **'Partition media (EFI + root) and write partition images'**
  String get flashMethodDdEfiRootDesc;

  /// No description provided for @flashMethodDdRootDesc.
  ///
  /// In en, this message translates to:
  /// **'Create a single root partition and write the root image'**
  String get flashMethodDdRootDesc;

  /// No description provided for @flashMethodDdTh1520Desc.
  ///
  /// In en, this message translates to:
  /// **'Partition media (boot + swap + root) and write images'**
  String get flashMethodDdTh1520Desc;

  /// No description provided for @flashMethodDdA733Desc.
  ///
  /// In en, this message translates to:
  /// **'Partition media and write boot0, U-Boot, and root image'**
  String get flashMethodDdA733Desc;

  /// No description provided for @flashMethodFastbootDesc.
  ///
  /// In en, this message translates to:
  /// **'Flash boot and root partitions via Fastboot'**
  String get flashMethodFastbootDesc;

  /// No description provided for @flashMethodFastbootTh1520Desc.
  ///
  /// In en, this message translates to:
  /// **'Flash U-Boot, boot, and root via Fastboot'**
  String get flashMethodFastbootTh1520Desc;

  /// No description provided for @flashMethodFastbootSpacemitDesc.
  ///
  /// In en, this message translates to:
  /// **'Flash factory bootloader, boot, and root via Fastboot'**
  String get flashMethodFastbootSpacemitDesc;

  /// No description provided for @flashMethodRkLoaderDesc.
  ///
  /// In en, this message translates to:
  /// **'Load MaskROM SPL loader over RockUSB'**
  String get flashMethodRkLoaderDesc;

  /// No description provided for @flashMethodRkRootDesc.
  ///
  /// In en, this message translates to:
  /// **'Write root partition image over RockUSB'**
  String get flashMethodRkRootDesc;

  /// No description provided for @flashMethodRkSpiDesc.
  ///
  /// In en, this message translates to:
  /// **'Write SPI bootloader over RockUSB'**
  String get flashMethodRkSpiDesc;

  /// No description provided for @flashMethodRkIdbloaderUbootDesc.
  ///
  /// In en, this message translates to:
  /// **'Write IDBLoader and U-Boot over RockUSB'**
  String get flashMethodRkIdbloaderUbootDesc;

  /// No description provided for @extraRoleLoaderLabel.
  ///
  /// In en, this message translates to:
  /// **'SPL Loader'**
  String get extraRoleLoaderLabel;

  /// No description provided for @extraRoleBootinfoLabel.
  ///
  /// In en, this message translates to:
  /// **'Bootinfo'**
  String get extraRoleBootinfoLabel;

  /// No description provided for @extraRoleFsblLabel.
  ///
  /// In en, this message translates to:
  /// **'FSBL'**
  String get extraRoleFsblLabel;

  /// No description provided for @extraRoleEnvLabel.
  ///
  /// In en, this message translates to:
  /// **'U-Boot Env'**
  String get extraRoleEnvLabel;

  /// No description provided for @extraRoleOpensbiLabel.
  ///
  /// In en, this message translates to:
  /// **'OpenSBI'**
  String get extraRoleOpensbiLabel;

  /// No description provided for @extraRoleBoot0Label.
  ///
  /// In en, this message translates to:
  /// **'Boot0'**
  String get extraRoleBoot0Label;

  /// No description provided for @extraRoleIdbloaderLabel.
  ///
  /// In en, this message translates to:
  /// **'IDBLoader'**
  String get extraRoleIdbloaderLabel;

  /// No description provided for @extraRoleUbootLabel.
  ///
  /// In en, this message translates to:
  /// **'U-Boot'**
  String get extraRoleUbootLabel;

  /// No description provided for @selectFilePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Select {hint}'**
  String selectFilePlaceholder(String hint);

  /// No description provided for @selectExtraFileDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Select {label} ({hint})'**
  String selectExtraFileDialogTitle(String label, String hint);

  /// No description provided for @selectLocalImagePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Select local image...'**
  String get selectLocalImagePlaceholder;

  /// No description provided for @selectLocalImageDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Select local image file'**
  String get selectLocalImageDialogTitle;

  /// No description provided for @latestBadge.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get latestBadge;

  /// No description provided for @loadingImageVersions.
  ///
  /// In en, this message translates to:
  /// **'Loading image versions...'**
  String get loadingImageVersions;

  /// No description provided for @failedToLoadImages.
  ///
  /// In en, this message translates to:
  /// **'Failed to load image versions.'**
  String get failedToLoadImages;

  /// No description provided for @noOnlineImagesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No online images available for this device.'**
  String get noOnlineImagesAvailable;

  /// No description provided for @retryLabel.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryLabel;

  /// No description provided for @noTargetsTitle.
  ///
  /// In en, this message translates to:
  /// **'No target drives detected.'**
  String get noTargetsTitle;

  /// No description provided for @noTargetsHint.
  ///
  /// In en, this message translates to:
  /// **'Connect a supported device, then click Refresh.'**
  String get noTargetsHint;

  /// No description provided for @noBlockTargetsTitle.
  ///
  /// In en, this message translates to:
  /// **'No removable storage devices detected.'**
  String get noBlockTargetsTitle;

  /// No description provided for @noBlockTargetsHint.
  ///
  /// In en, this message translates to:
  /// **'Insert an SD card or USB drive, then click Refresh.'**
  String get noBlockTargetsHint;

  /// No description provided for @noFastbootTargetsTitle.
  ///
  /// In en, this message translates to:
  /// **'No Fastboot devices detected.'**
  String get noFastbootTargetsTitle;

  /// No description provided for @noFastbootTargetsHint.
  ///
  /// In en, this message translates to:
  /// **'Boot the board into Fastboot mode, connect via USB, then click Refresh.'**
  String get noFastbootTargetsHint;

  /// No description provided for @noRockusbTargetsTitle.
  ///
  /// In en, this message translates to:
  /// **'No RockUSB devices detected.'**
  String get noRockusbTargetsTitle;

  /// No description provided for @noRockusbTargetsHint.
  ///
  /// In en, this message translates to:
  /// **'Boot the board into MaskROM or Loader mode, connect via USB, then click Refresh.'**
  String get noRockusbTargetsHint;

  /// No description provided for @flashPhasePreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing'**
  String get flashPhasePreparing;

  /// No description provided for @flashPhaseDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get flashPhaseDownloading;

  /// No description provided for @flashPhaseExtracting.
  ///
  /// In en, this message translates to:
  /// **'Extracting'**
  String get flashPhaseExtracting;

  /// No description provided for @flashPhaseVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying'**
  String get flashPhaseVerifying;

  /// No description provided for @flashPhaseWriting.
  ///
  /// In en, this message translates to:
  /// **'Writing'**
  String get flashPhaseWriting;

  /// No description provided for @flashPhaseSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing'**
  String get flashPhaseSyncing;

  /// No description provided for @flashPhaseCancelling.
  ///
  /// In en, this message translates to:
  /// **'Cancelling'**
  String get flashPhaseCancelling;

  /// No description provided for @flashPhaseCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get flashPhaseCancelled;

  /// No description provided for @flashPhaseCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get flashPhaseCompleted;

  /// No description provided for @flashPhaseFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get flashPhaseFailed;

  /// No description provided for @flashStepCounter.
  ///
  /// In en, this message translates to:
  /// **'{current}/{total}'**
  String flashStepCounter(int current, int total);

  /// No description provided for @flashProgressIndeterminate.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get flashProgressIndeterminate;

  /// No description provided for @flashingButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Flashing...'**
  String get flashingButtonLabel;

  /// No description provided for @cancelFlashButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancelFlashButtonLabel;

  /// No description provided for @cancellingButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Cancelling...'**
  String get cancellingButtonLabel;

  /// No description provided for @flashCancelledMessage.
  ///
  /// In en, this message translates to:
  /// **'Flashing cancelled.'**
  String get flashCancelledMessage;

  /// No description provided for @cancelConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel flashing?'**
  String get cancelConfirmTitle;

  /// No description provided for @cancelConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'An installation task is in progress. Cancelling now will safely stop the operation and clean up temporary files.'**
  String get cancelConfirmMessage;

  /// No description provided for @cancelConfirmWritingMessage.
  ///
  /// In en, this message translates to:
  /// **'Writing to the target device is in progress. Cancelling now will safely stop the write, which may leave the target device incomplete.'**
  String get cancelConfirmWritingMessage;

  /// No description provided for @cancelConfirmStopFlashing.
  ///
  /// In en, this message translates to:
  /// **'Stop flashing'**
  String get cancelConfirmStopFlashing;

  /// No description provided for @exitConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel flashing and exit?'**
  String get exitConfirmTitle;

  /// No description provided for @exitConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'An installation task is in progress. Exiting now will safely stop the operation and clean up temporary files.'**
  String get exitConfirmMessage;

  /// No description provided for @exitConfirmWritingMessage.
  ///
  /// In en, this message translates to:
  /// **'Writing to the target device is in progress. Exiting now will safely stop the write, which may leave the target device incomplete.'**
  String get exitConfirmWritingMessage;

  /// No description provided for @exitConfirmKeepFlashing.
  ///
  /// In en, this message translates to:
  /// **'Keep flashing'**
  String get exitConfirmKeepFlashing;

  /// No description provided for @exitConfirmStopAndExit.
  ///
  /// In en, this message translates to:
  /// **'Stop and exit'**
  String get exitConfirmStopAndExit;

  /// No description provided for @flashCompletedMessage.
  ///
  /// In en, this message translates to:
  /// **'Flashed {source} to {target}.'**
  String flashCompletedMessage(String source, String target);

  /// No description provided for @socJh7110Label.
  ///
  /// In en, this message translates to:
  /// **'StarFive JH7110'**
  String get socJh7110Label;

  /// No description provided for @socEic7700Label.
  ///
  /// In en, this message translates to:
  /// **'ESWIN EIC7700'**
  String get socEic7700Label;

  /// No description provided for @socSg2042Label.
  ///
  /// In en, this message translates to:
  /// **'Sophgo SG2042'**
  String get socSg2042Label;

  /// No description provided for @socSg2044Label.
  ///
  /// In en, this message translates to:
  /// **'Sophgo SG2044'**
  String get socSg2044Label;

  /// No description provided for @socTh1520Label.
  ///
  /// In en, this message translates to:
  /// **'T-Head TH1520'**
  String get socTh1520Label;

  /// No description provided for @socK1Label.
  ///
  /// In en, this message translates to:
  /// **'SpacemiT K1'**
  String get socK1Label;

  /// No description provided for @socK3Label.
  ///
  /// In en, this message translates to:
  /// **'SpacemiT K3'**
  String get socK3Label;

  /// No description provided for @socGenericLabel.
  ///
  /// In en, this message translates to:
  /// **'Generic RISC-V'**
  String get socGenericLabel;

  /// No description provided for @socPhytiumpiLabel.
  ///
  /// In en, this message translates to:
  /// **'Phytium'**
  String get socPhytiumpiLabel;

  /// No description provided for @socQcomLabel.
  ///
  /// In en, this message translates to:
  /// **'Qualcomm'**
  String get socQcomLabel;

  /// No description provided for @socRockchipLabel.
  ///
  /// In en, this message translates to:
  /// **'Rockchip'**
  String get socRockchipLabel;

  /// No description provided for @socA733Label.
  ///
  /// In en, this message translates to:
  /// **'Allwinner A733'**
  String get socA733Label;

  /// No description provided for @modelVisionfive2Label.
  ///
  /// In en, this message translates to:
  /// **'VisionFive 2'**
  String get modelVisionfive2Label;

  /// No description provided for @modelMilkvMarsLabel.
  ///
  /// In en, this message translates to:
  /// **'Milk-V Mars'**
  String get modelMilkvMarsLabel;

  /// No description provided for @modelDcRomaLabel.
  ///
  /// In en, this message translates to:
  /// **'DC-ROMA'**
  String get modelDcRomaLabel;

  /// No description provided for @modelEic7700EvbLabel.
  ///
  /// In en, this message translates to:
  /// **'EIC7700 EVB'**
  String get modelEic7700EvbLabel;

  /// No description provided for @modelHifivePremierP550Label.
  ///
  /// In en, this message translates to:
  /// **'HiFive Premier P550'**
  String get modelHifivePremierP550Label;

  /// No description provided for @modelMilkvMegrezLabel.
  ///
  /// In en, this message translates to:
  /// **'Milk-V Megrez'**
  String get modelMilkvMegrezLabel;

  /// No description provided for @modelStarPro64Label.
  ///
  /// In en, this message translates to:
  /// **'StarPro64'**
  String get modelStarPro64Label;

  /// No description provided for @modelEic7700SbcLabel.
  ///
  /// In en, this message translates to:
  /// **'EIC7700 SBC'**
  String get modelEic7700SbcLabel;

  /// No description provided for @modelSg2042EvbLabel.
  ///
  /// In en, this message translates to:
  /// **'SG2042 EVB'**
  String get modelSg2042EvbLabel;

  /// No description provided for @modelMilkvPioneerLabel.
  ///
  /// In en, this message translates to:
  /// **'Milk-V Pioneer'**
  String get modelMilkvPioneerLabel;

  /// No description provided for @modelSg2044EvbLabel.
  ///
  /// In en, this message translates to:
  /// **'SG2044 EVB'**
  String get modelSg2044EvbLabel;

  /// No description provided for @modelTHeadLightALabel.
  ///
  /// In en, this message translates to:
  /// **'T-Head Light-A'**
  String get modelTHeadLightALabel;

  /// No description provided for @modelLicheepi4aLabel.
  ///
  /// In en, this message translates to:
  /// **'LicheePi 4A'**
  String get modelLicheepi4aLabel;

  /// No description provided for @modelMilkvMelesLabel.
  ///
  /// In en, this message translates to:
  /// **'Milk-V Meles'**
  String get modelMilkvMelesLabel;

  /// No description provided for @modelMuseBoxLabel.
  ///
  /// In en, this message translates to:
  /// **'MUSE Box'**
  String get modelMuseBoxLabel;

  /// No description provided for @modelMuseBookLabel.
  ///
  /// In en, this message translates to:
  /// **'MUSE Book'**
  String get modelMuseBookLabel;

  /// No description provided for @modelMusePiLabel.
  ///
  /// In en, this message translates to:
  /// **'MUSE Pi'**
  String get modelMusePiLabel;

  /// No description provided for @modelMusePiProLabel.
  ///
  /// In en, this message translates to:
  /// **'MUSE Pi Pro'**
  String get modelMusePiProLabel;

  /// No description provided for @modelDcRoma2Label.
  ///
  /// In en, this message translates to:
  /// **'DC-ROMA II'**
  String get modelDcRoma2Label;

  /// No description provided for @modelLicheepi3aLabel.
  ///
  /// In en, this message translates to:
  /// **'LicheePi 3A'**
  String get modelLicheepi3aLabel;

  /// No description provided for @modelOrangepiRv2Label.
  ///
  /// In en, this message translates to:
  /// **'Orange Pi RV2'**
  String get modelOrangepiRv2Label;

  /// No description provided for @modelK3PicoItxLabel.
  ///
  /// In en, this message translates to:
  /// **'K3 Pico-ITX'**
  String get modelK3PicoItxLabel;

  /// No description provided for @modelQemuRvLabel.
  ///
  /// In en, this message translates to:
  /// **'QEMU RISC-V'**
  String get modelQemuRvLabel;

  /// No description provided for @modelMilkvTitanLabel.
  ///
  /// In en, this message translates to:
  /// **'Milk-V Titan'**
  String get modelMilkvTitanLabel;

  /// No description provided for @modelUltrariscDp1000Label.
  ///
  /// In en, this message translates to:
  /// **'UltraRISC DP1000'**
  String get modelUltrariscDp1000Label;

  /// No description provided for @modelSophgoSg2044Label.
  ///
  /// In en, this message translates to:
  /// **'Sophgo SG2044'**
  String get modelSophgoSg2044Label;

  /// No description provided for @modelPhytiumPiLabel.
  ///
  /// In en, this message translates to:
  /// **'Phytium Pi'**
  String get modelPhytiumPiLabel;

  /// No description provided for @modelRadxaDragonQ6aLabel.
  ///
  /// In en, this message translates to:
  /// **'Radxa Dragon Q6A'**
  String get modelRadxaDragonQ6aLabel;

  /// No description provided for @modelRadxaDragonQ8bLabel.
  ///
  /// In en, this message translates to:
  /// **'Radxa Dragon Q8B'**
  String get modelRadxaDragonQ8bLabel;

  /// No description provided for @modelRadxaRock5Label.
  ///
  /// In en, this message translates to:
  /// **'Radxa ROCK 5'**
  String get modelRadxaRock5Label;

  /// No description provided for @modelRadxaRock4dLabel.
  ///
  /// In en, this message translates to:
  /// **'Radxa ROCK 4D'**
  String get modelRadxaRock4dLabel;

  /// No description provided for @modelDshanpiA1Label.
  ///
  /// In en, this message translates to:
  /// **'DShanPi A1'**
  String get modelDshanpiA1Label;

  /// No description provided for @modelOtherRockchipDevicesLabel.
  ///
  /// In en, this message translates to:
  /// **'Other Rockchip Devices'**
  String get modelOtherRockchipDevicesLabel;

  /// No description provided for @modelRadxaCubieA7aLabel.
  ///
  /// In en, this message translates to:
  /// **'Radxa Cubie A7A'**
  String get modelRadxaCubieA7aLabel;

  /// No description provided for @modelRadxaCubieA7zLabel.
  ///
  /// In en, this message translates to:
  /// **'Radxa Cubie A7Z'**
  String get modelRadxaCubieA7zLabel;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
