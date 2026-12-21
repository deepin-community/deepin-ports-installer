import 'package:deepin_ports_installer/core/models/device.dart';

enum ImageLabelTone() {
  primary,
  success,
  warning,
  neutral,
}

ImageLabelTone imageLabelToneFromColor(String? color) {
  return switch (color?.toLowerCase()) {
    'success' => ImageLabelTone.success,
    'warning' => ImageLabelTone.warning,
    _ => ImageLabelTone.neutral,
  };
}

extension ImageDtoLabels on ImageDto {
  String get imageTypeLabel => typeLabel?.title ?? variant;

  ImageLabelTone get imageTypeTone => imageLabelToneFromColor(typeLabel?.color);
}
