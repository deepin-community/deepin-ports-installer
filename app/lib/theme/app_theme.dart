import 'package:material_ui/material_ui.dart';

/// Semantic color tokens ported from `origin/legacy:gui/src/app/index.css`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceHover,
    required this.surfaceActive,
    required this.surfaceStrong,
    required this.border,
    required this.borderStrong,
    required this.borderHover,
    required this.textStrong,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.textSoft,
    required this.textFaint,
    required this.textInverse,
    required this.primary,
    required this.primaryHover,
    required this.primaryActive,
    required this.primarySoft,
    required this.primaryBorder,
    required this.primaryText,
    required this.warning,
    required this.success,
    required this.danger,
    required this.overlay,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceHover;
  final Color surfaceActive;
  final Color surfaceStrong;
  final Color border;
  final Color borderStrong;
  final Color borderHover;
  final Color textStrong;
  final Color text;
  final Color textSecondary;
  final Color textMuted;
  final Color textSoft;
  final Color textFaint;
  final Color textInverse;
  final Color primary;
  final Color primaryHover;
  final Color primaryActive;
  final Color primarySoft;
  final Color primaryBorder;
  final Color primaryText;
  final Color warning;
  final Color success;
  final Color danger;
  final Color overlay;

  static const light = AppPalette(
    canvas: Color(0xFFFFFFFF),
    surface: Color(0xFFF9FAFB),
    surfaceHover: Color(0xFFF3F4F6),
    surfaceActive: Color(0xFFE5E7EB),
    surfaceStrong: Color(0xFFD1D5DB),
    border: Color(0xFFE5E7EB),
    borderStrong: Color(0xFFD1D5DB),
    borderHover: Color(0xFF9CA3AF),
    textStrong: Color(0xFF111827),
    text: Color(0xFF1F2937),
    textSecondary: Color(0xFF374151),
    textMuted: Color(0xFF4B5563),
    textSoft: Color(0xFF6B7280),
    textFaint: Color(0xFF9CA3AF),
    textInverse: Color(0xFFFFFFFF),
    primary: Color(0xFF3B82F6),
    primaryHover: Color(0xFF2563EB),
    primaryActive: Color(0xFF1D4ED8),
    primarySoft: Color(0xFFEFF6FF),
    primaryBorder: Color(0xFF60A5FA),
    primaryText: Color(0xFF2563EB),
    warning: Color(0xFFF97316),
    success: Color(0xFF16A34A),
    danger: Color(0xFFDC2626),
    overlay: Color(0x66000000),
  );

  @override
  AppPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceHover,
    Color? surfaceActive,
    Color? surfaceStrong,
    Color? border,
    Color? borderStrong,
    Color? borderHover,
    Color? textStrong,
    Color? text,
    Color? textSecondary,
    Color? textMuted,
    Color? textSoft,
    Color? textFaint,
    Color? textInverse,
    Color? primary,
    Color? primaryHover,
    Color? primaryActive,
    Color? primarySoft,
    Color? primaryBorder,
    Color? primaryText,
    Color? warning,
    Color? success,
    Color? danger,
    Color? overlay,
  }) {
    return AppPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceActive: surfaceActive ?? this.surfaceActive,
      surfaceStrong: surfaceStrong ?? this.surfaceStrong,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      borderHover: borderHover ?? this.borderHover,
      textStrong: textStrong ?? this.textStrong,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      textSoft: textSoft ?? this.textSoft,
      textFaint: textFaint ?? this.textFaint,
      textInverse: textInverse ?? this.textInverse,
      primary: primary ?? this.primary,
      primaryHover: primaryHover ?? this.primaryHover,
      primaryActive: primaryActive ?? this.primaryActive,
      primarySoft: primarySoft ?? this.primarySoft,
      primaryBorder: primaryBorder ?? this.primaryBorder,
      primaryText: primaryText ?? this.primaryText,
      warning: warning ?? this.warning,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      overlay: overlay ?? this.overlay,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceActive: Color.lerp(surfaceActive, other.surfaceActive, t)!,
      surfaceStrong: Color.lerp(surfaceStrong, other.surfaceStrong, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      borderHover: Color.lerp(borderHover, other.borderHover, t)!,
      textStrong: Color.lerp(textStrong, other.textStrong, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textSoft: Color.lerp(textSoft, other.textSoft, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      textInverse: Color.lerp(textInverse, other.textInverse, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryHover: Color.lerp(primaryHover, other.primaryHover, t)!,
      primaryActive: Color.lerp(primaryActive, other.primaryActive, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      primaryBorder: Color.lerp(primaryBorder, other.primaryBorder, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}

ThemeData buildAppTheme() {
  const palette = AppPalette.light;
  final colorScheme = ColorScheme.light(
    primary: palette.primary,
    onPrimary: palette.textInverse,
    primaryContainer: palette.primarySoft,
    onPrimaryContainer: palette.primaryText,
    secondary: palette.textMuted,
    onSecondary: palette.textInverse,
    surface: palette.canvas,
    onSurface: palette.text,
    surfaceContainerHighest: palette.surface,
    outline: palette.borderStrong,
    outlineVariant: palette.border,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: palette.canvas,
    dividerColor: palette.border,
    extensions: const [palette],
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.primary,
        foregroundColor: palette.textInverse,
        disabledBackgroundColor: palette.surfaceHover,
        disabledForegroundColor: palette.textFaint,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.textMuted,
        backgroundColor: palette.canvas,
        side: BorderSide(color: palette.borderStrong),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.textSoft,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: palette.textStrong,
      contentTextStyle: TextStyle(color: palette.textInverse, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
}
