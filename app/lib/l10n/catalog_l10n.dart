import '../core/models/device.dart';
import 'app_localizations.dart';

extension DeviceCatalogL10n on AppLocalizations {
  /// Returns the localized display label for a `devices.toml` SoC/platform
  /// group slug, falling back to [soc] if unrecognized.
  String devicePlatformLabel(String soc) {
    return switch (soc.toLowerCase()) {
      'jh7110' => socJh7110Label,
      'eic7700' => socEic7700Label,
      'sg2042' => socSg2042Label,
      'sg2044' => socSg2044Label,
      'th1520' => socTh1520Label,
      'k1' => socK1Label,
      'k3' => socK3Label,
      'generic' => socGenericLabel,
      'phytiumpi' => socPhytiumpiLabel,
      'qcom' => socQcomLabel,
      'rockchip' => socRockchipLabel,
      'a733' => socA733Label,
      _ => soc,
    };
  }

  /// Returns the localized display label for a `devices.toml` board model slug,
  /// falling back to [model] if unrecognized.
  String deviceModelLabel(String model) {
    return switch (model.toLowerCase()) {
      'visionfive-2' => modelVisionfive2Label,
      'milkv-mars' => modelMilkvMarsLabel,
      'dc-roma' => modelDcRomaLabel,
      'eic7700-evb' => modelEic7700EvbLabel,
      'hifive-premier-p550' => modelHifivePremierP550Label,
      'milkv-megrez' => modelMilkvMegrezLabel,
      'star-pro-64' => modelStarPro64Label,
      'eic7700-sbc' => modelEic7700SbcLabel,
      'sg2042-evb' => modelSg2042EvbLabel,
      'milkv-pioneer' => modelMilkvPioneerLabel,
      'sg2044-evb' => modelSg2044EvbLabel,
      't-head-light-a' => modelTHeadLightALabel,
      'licheepi-4a' => modelLicheepi4aLabel,
      'milkv-meles' => modelMilkvMelesLabel,
      'muse-box' => modelMuseBoxLabel,
      'muse-book' => modelMuseBookLabel,
      'muse-pi' => modelMusePiLabel,
      'muse-pi-pro' => modelMusePiProLabel,
      'dc-roma-2' => modelDcRoma2Label,
      'licheepi-3a' => modelLicheepi3aLabel,
      'orangepi-rv2' => modelOrangepiRv2Label,
      'k3-pico-itx' => modelK3PicoItxLabel,
      'qemu-rv' => modelQemuRvLabel,
      'milkv-titan' => modelMilkvTitanLabel,
      'ultrarisc-dp1000' => modelUltrariscDp1000Label,
      'sophgo-sg2044' => modelSophgoSg2044Label,
      'phytium-pi' => modelPhytiumPiLabel,
      'radxa-dragon-q6a' => modelRadxaDragonQ6aLabel,
      'radxa-dragon-q8b' => modelRadxaDragonQ8bLabel,
      'radxa-rock-5' => modelRadxaRock5Label,
      'radxa-rock-4d' => modelRadxaRock4dLabel,
      'dshanpi-a1' => modelDshanpiA1Label,
      'other-rockchip-devices' => modelOtherRockchipDevicesLabel,
      'radxa-cubie-a7a' => modelRadxaCubieA7aLabel,
      'radxa-cubie-a7z' => modelRadxaCubieA7zLabel,
      _ => model,
    };
  }
}

extension ImageSourceL10n on ImageSource {
  /// Returns the localized display label for the selected image source.
  String localizedLabel(AppLocalizations l10n) {
    return switch (this) {
      CatalogDeviceSource(:final device) => l10n.deviceModelLabel(device.model),
      LocalFileSource() => displayLabel,
    };
  }
}
