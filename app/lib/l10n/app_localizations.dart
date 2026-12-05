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
