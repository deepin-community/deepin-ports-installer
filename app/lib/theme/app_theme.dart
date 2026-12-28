import 'package:material_ui/material_ui.dart';

/// Semantic color tokens ported from `origin/legacy:gui/src/app/index.css`.
@immutable
class const AppPalette({
  required final Color canvas,
  required final Color surface,
  required final Color surfaceHover,
  required final Color surfaceActive,
  required final Color surfaceStrong,
  required final Color border,
  required final Color borderStrong,
  required final Color borderHover,
  required final Color textStrong,
  required final Color text,
  required final Color textSecondary,
  required final Color textMuted,
  required final Color textSoft,
  required final Color textFaint,
  required final Color textInverse,
  required final Color primary,
  required final Color primarySoft,
  required final Color primaryBorder,
  required final Color primaryText,
  required final Color warning,
  required final Color success,
  required final Color danger,
  required final Color overlay,
  required final Color tooltipSurface,
  required final Color tooltipForeground,
}) extends ThemeExtension<AppPalette> {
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
    primarySoft: Color(0xFFEFF6FF),
    primaryBorder: Color(0xFF60A5FA),
    primaryText: Color(0xFF2563EB),
    warning: Color(0xFFF97316),
    success: Color(0xFF16A34A),
    danger: Color(0xFFDC2626),
    overlay: Color(0x66000000),
    tooltipSurface: Color(0xFF1F2937),
    tooltipForeground: Color(0xFFFFFFFF),
  );

  static const dark = AppPalette(
    canvas: Color(0xFF111827),
    surface: Color(0xFF1A2233),
    surfaceHover: Color(0xFF1F2937),
    surfaceActive: Color(0xFF293548),
    surfaceStrong: Color(0xFF374151),
    border: Color(0xFF263042),
    borderStrong: Color(0xFF374151),
    borderHover: Color(0xFF4B5563),
    textStrong: Color(0xFFF9FAFB),
    text: Color(0xFFF3F4F6),
    textSecondary: Color(0xFFE5E7EB),
    textMuted: Color(0xFFD1D5DB),
    textSoft: Color(0xFF9CA3AF),
    textFaint: Color(0xFF6B7280),
    textInverse: Color(0xFFFFFFFF),
    primary: Color(0xFF3B82F6),
    primarySoft: Color(0xFF172554),
    primaryBorder: Color(0xFF3B82F6),
    primaryText: Color(0xFF60A5FA),
    warning: Color(0xFFFB923C),
    success: Color(0xFF4ADE80),
    danger: Color(0xFFEF4444),
    overlay: Color(0x99000000),
    tooltipSurface: Color(0xFF374151),
    tooltipForeground: Color(0xFFF9FAFB),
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
    Color? primarySoft,
    Color? primaryBorder,
    Color? primaryText,
    Color? warning,
    Color? success,
    Color? danger,
    Color? overlay,
    Color? tooltipSurface,
    Color? tooltipForeground,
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
      primarySoft: primarySoft ?? this.primarySoft,
      primaryBorder: primaryBorder ?? this.primaryBorder,
      primaryText: primaryText ?? this.primaryText,
      warning: warning ?? this.warning,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      overlay: overlay ?? this.overlay,
      tooltipSurface: tooltipSurface ?? this.tooltipSurface,
      tooltipForeground: tooltipForeground ?? this.tooltipForeground,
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
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      primaryBorder: Color.lerp(primaryBorder, other.primaryBorder, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
      tooltipSurface: Color.lerp(tooltipSurface, other.tooltipSurface, t)!,
      tooltipForeground: Color.lerp(
        tooltipForeground,
        other.tooltipForeground,
        t,
      )!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}

ThemeData buildAppTheme({Brightness brightness = Brightness.light}) {
  final isDark = brightness == Brightness.dark;
  final palette = isDark ? AppPalette.dark : AppPalette.light;
  final colorScheme = isDark
      ? ColorScheme.dark(
          primary: palette.primary,
          onPrimary: palette.textInverse,
          primaryContainer: palette.primarySoft,
          onPrimaryContainer: palette.primaryText,
          secondary: palette.textMuted,
          onSecondary: palette.canvas,
          surface: palette.canvas,
          onSurface: palette.text,
          surfaceContainerHighest: palette.surface,
          outline: palette.borderStrong,
          outlineVariant: palette.border,
        )
      : ColorScheme.light(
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
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: palette.canvas,
    dividerColor: palette.border,
    extensions: [palette],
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
      backgroundColor: palette.tooltipSurface,
      contentTextStyle: TextStyle(
        color: palette.tooltipForeground,
        fontSize: 13,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: isDark ? BorderSide(color: palette.borderStrong) : BorderSide.none,
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.tooltipSurface,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: TextStyle(color: palette.tooltipForeground, fontSize: 12),
    ),
  );
}
