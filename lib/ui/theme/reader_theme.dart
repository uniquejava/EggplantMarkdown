import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../domain/models.dart';

/// Semantic color tokens for EggplantMarkdown.
/// Dark Purple (default) unifies around VS Code Dark Purple (#1D1D26).
/// Light Paper Ink provides a crisp high-contrast daytime alternative.
@immutable
class ReaderColors extends ThemeExtension<ReaderColors> {
  const ReaderColors({
    required this.readerBg,
    required this.canvasBg,
    required this.sidebarBg,
    required this.toolbarBg,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.hoverBg,
    required this.selectedBg,
    required this.border,
    required this.borderSoft,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentBg,
    required this.accentSoft,
    required this.accentBorder,
    required this.link,
    required this.success,
    required this.warning,
    required this.danger,
    required this.searchMatch,
    required this.searchMatchActive,
    required this.backdrop,
  });

  final Color readerBg;
  final Color canvasBg;
  final Color sidebarBg;
  final Color toolbarBg;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color hoverBg;
  final Color selectedBg;
  final Color border;
  final Color borderSoft;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color accentBg;
  final Color accentSoft;
  final Color accentBorder;
  final Color link;
  final Color success;
  final Color warning;
  final Color danger;
  final Color searchMatch;
  final Color searchMatchActive;
  final Color backdrop;

  static const windowCloseHover = Color(0xFFC42B1C);
  static const windowClosePressed = Color(0xFFC50F1F);
  static const windowCloseForeground = Colors.white;

  static const ReaderColors dark = ReaderColors(
    readerBg: Color(0xFF1D1D26),
    canvasBg: Color(0xFF16161E),
    sidebarBg: Color(0xFF181822),
    toolbarBg: Color(0xEB1A1A24),
    surfaceElevated: Color(0xFF22222E),
    surfaceSubtle: Color(0xFF262634),
    hoverBg: Color(0xFF2A2A39),
    selectedBg: Color(0xFF2B2542),
    border: Color(0xFF2E2E3E),
    borderSoft: Color(0xFF252533),
    textPrimary: Color(0xFFE4E4EC),
    textSecondary: Color(0xFF9D9DB0),
    textMuted: Color(0xFF6E6E82),
    accent: Color(0xFFA58BF5),
    accentBg: Color(0xFF6E50C9),
    accentSoft: Color(0xFF2B2542),
    accentBorder: Color(0xFF4D3E7A),
    link: Color(0xFF4CA3FF),
    success: Color(0xFF73C991),
    warning: Color(0xFFE5B567),
    danger: Color(0xFFF47074),
    searchMatch: Color(0xFF5C4D22),
    searchMatchActive: Color(0xFF9A6B1E),
    backdrop: Color(0x8F08080E),
  );

  static const ReaderColors light = ReaderColors(
    readerBg: Color(0xFFFFFFFF),
    canvasBg: Color(0xFFF6F6F8),
    sidebarBg: Color(0xFFF2F2F5),
    toolbarBg: Color(0xF0FAFAFC),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFEFEFF4),
    hoverBg: Color(0xFFEAEAEF),
    selectedBg: Color(0xFFF2EEFA),
    border: Color(0xFFE4E4EA),
    borderSoft: Color(0xFFEFEFF3),
    textPrimary: Color(0xFF1C1C1E),
    textSecondary: Color(0xFF66666E),
    textMuted: Color(0xFF94949E),
    accent: Color(0xFF5E43A8),
    accentBg: Color(0xFF5E43A8),
    accentSoft: Color(0xFFF2EEFA),
    accentBorder: Color(0xFFD8CCF4),
    link: Color(0xFF2F6FED),
    success: Color(0xFF1F8A4C),
    warning: Color(0xFFB86E00),
    danger: Color(0xFFD9383A),
    searchMatch: Color(0xFFFFF0B3),
    searchMatchActive: Color(0xFFFFD166),
    backdrop: Color(0x5714141C),
  );

  @override
  ReaderColors copyWith({
    Color? readerBg,
    Color? canvasBg,
    Color? sidebarBg,
    Color? toolbarBg,
    Color? surfaceElevated,
    Color? surfaceSubtle,
    Color? hoverBg,
    Color? selectedBg,
    Color? border,
    Color? borderSoft,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? accentBg,
    Color? accentSoft,
    Color? accentBorder,
    Color? link,
    Color? success,
    Color? warning,
    Color? danger,
    Color? searchMatch,
    Color? searchMatchActive,
    Color? backdrop,
  }) {
    return ReaderColors(
      readerBg: readerBg ?? this.readerBg,
      canvasBg: canvasBg ?? this.canvasBg,
      sidebarBg: sidebarBg ?? this.sidebarBg,
      toolbarBg: toolbarBg ?? this.toolbarBg,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      hoverBg: hoverBg ?? this.hoverBg,
      selectedBg: selectedBg ?? this.selectedBg,
      border: border ?? this.border,
      borderSoft: borderSoft ?? this.borderSoft,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      accentBg: accentBg ?? this.accentBg,
      accentSoft: accentSoft ?? this.accentSoft,
      accentBorder: accentBorder ?? this.accentBorder,
      link: link ?? this.link,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      searchMatch: searchMatch ?? this.searchMatch,
      searchMatchActive: searchMatchActive ?? this.searchMatchActive,
      backdrop: backdrop ?? this.backdrop,
    );
  }

  @override
  ReaderColors lerp(ThemeExtension<ReaderColors>? other, double t) {
    if (other is! ReaderColors) return this;
    return ReaderColors(
      readerBg: Color.lerp(readerBg, other.readerBg, t)!,
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t)!,
      sidebarBg: Color.lerp(sidebarBg, other.sidebarBg, t)!,
      toolbarBg: Color.lerp(toolbarBg, other.toolbarBg, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      hoverBg: Color.lerp(hoverBg, other.hoverBg, t)!,
      selectedBg: Color.lerp(selectedBg, other.selectedBg, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderSoft: Color.lerp(borderSoft, other.borderSoft, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentBg: Color.lerp(accentBg, other.accentBg, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentBorder: Color.lerp(accentBorder, other.accentBorder, t)!,
      link: Color.lerp(link, other.link, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      searchMatch: Color.lerp(searchMatch, other.searchMatch, t)!,
      searchMatchActive: Color.lerp(searchMatchActive, other.searchMatchActive, t)!,
      backdrop: Color.lerp(backdrop, other.backdrop, t)!,
    );
  }
}

abstract final class ReaderRadii {
  static const double control = 8;
  static const double card = 12;
  static const double sheet = 16;
  static const double pill = 999;
}

abstract final class ReaderMetrics {
  static bool get windows => defaultTargetPlatform == TargetPlatform.windows;

  static const windowsTitleHeight = 44.0;
  static const captionIconSize = 10.0;
  static const captionGap = 10.0;
  static const captionDividerInset = 13.0;
  static const compactToolWidth = 28.0;
  static const desktopToolSize = 32.0;
  static const touchToolSize = 48.0;
  static const desktopIconSize = 16.0;
  static const touchIconSize = 19.0;
  static const tooltipFontSize = 12.0;
  static double captionButtonWidth(double width) => width < 600 ? 36 : 46;
  static double captionWidth(double width) => 3 * captionButtonWidth(width);

  static double get workspaceBadgeWidth => windows ? 168 : 128;

  static ({double directory, double outline}) sidebars(double width) {
    if (!windows) return (directory: 260, outline: width >= 1440 ? 276 : 256);
    // Grow both panels gradually so widening the window never steals text space.
    final growth = ((width - 1400) / 400).clamp(0.0, 1.0);
    return (directory: 260 + 60 * growth, outline: 256 + 48 * growth);
  }

  static double gutter(Size window, double availableWidth) {
    if (windows) {
      // Grow the margins gradually as more space becomes available.
      return (16 + (availableWidth - 600) / 8).clamp(16.0, 48.0);
    }
    if (window.width < 600) return 16;
    if (window.shortestSide < 600) return 20;
    return window.width < 1024 ? 32 : 48;
  }
}

extension ReaderLayoutPreferences on ReaderPreferences {
  int defaultFontSize(double width) {
    if (ReaderMetrics.windows) return 17;
    return width < 600 ? 15 : 14;
  }

  int effectiveFontSize(double width) => fontSize ?? defaultFontSize(width);

  double? maxPageWidth(
    double width, {
    required double gutter,
    required bool isSource,
  }) {
    if (!comfortWidth || width < 600 || isSource) return null;
    if (!ReaderMetrics.windows) return 840;
    // Keep about 60 full-width characters per line as the reader zooms.
    // The shell includes both gutters and CSS caps it at the available width.
    return 60 * effectiveFontSize(width) + 2 * gutter;
  }
}

abstract final class ReaderTypography {
  static String get uiFamily =>
      ReaderMetrics.windows ? 'Segoe UI Variable Text' : 'PingFang SC';

  static double uiSize(double size) => ReaderMetrics.windows ? size + 1.5 : size;

  static List<String> get uiFontFallback => ReaderMetrics.windows
      ? const ['Segoe UI', 'Microsoft YaHei UI', 'Microsoft YaHei', 'sans-serif']
      : const [
          'PingFang SC',
          '.SF Pro Text',
          'Hiragino Sans GB',
          'Noto Sans CJK SC',
          'sans-serif',
        ];

  static const List<String> monoFontFallback = [
    'Maple Mono NF',
    'JetBrains Mono',
    'SF Mono',
    'Menlo',
    'Consolas',
    'monospace',
  ];

  static TextStyle mono(Color color, {double size = 12, FontWeight weight = FontWeight.w400}) {
    return TextStyle(
      fontFamily: ReaderMetrics.windows ? 'Consolas' : 'Maple Mono NF',
      fontFamilyFallback:
          ReaderMetrics.windows ? uiFontFallback : monoFontFallback,
      fontSize: uiSize(size),
      fontWeight: weight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}

abstract final class ReaderTheme {
  static ShadThemeData darkShadTheme() => _buildShadTheme(
        c: ReaderColors.dark,
        brightness: Brightness.dark,
        focusedBorder: const Color(0xFF5D4C8F),
        colorScheme: ShadSlateColorScheme.dark(
          background: ReaderColors.dark.canvasBg,
          foreground: ReaderColors.dark.textPrimary,
          card: ReaderColors.dark.surfaceElevated,
          cardForeground: ReaderColors.dark.textPrimary,
          popover: ReaderColors.dark.surfaceElevated,
          popoverForeground: ReaderColors.dark.textPrimary,
          primary: ReaderColors.dark.accentBg,
          primaryForeground: Colors.white,
          secondary: ReaderColors.dark.surfaceSubtle,
          secondaryForeground: ReaderColors.dark.textPrimary,
          muted: ReaderColors.dark.surfaceSubtle,
          mutedForeground: ReaderColors.dark.textSecondary,
          accent: ReaderColors.dark.hoverBg,
          accentForeground: ReaderColors.dark.textPrimary,
          destructive: ReaderColors.dark.danger,
          destructiveForeground: Colors.white,
          border: ReaderColors.dark.border,
          input: ReaderColors.dark.border,
          ring: ReaderColors.dark.accent,
          selection: ReaderColors.dark.selectedBg,
        ),
      );

  static ShadThemeData lightShadTheme() => _buildShadTheme(
        c: ReaderColors.light,
        brightness: Brightness.light,
        focusedBorder: const Color(0xFFB5A3E0),
        colorScheme: ShadSlateColorScheme.light(
          background: ReaderColors.light.canvasBg,
          foreground: ReaderColors.light.textPrimary,
          card: ReaderColors.light.surfaceElevated,
          cardForeground: ReaderColors.light.textPrimary,
          popover: ReaderColors.light.surfaceElevated,
          popoverForeground: ReaderColors.light.textPrimary,
          primary: ReaderColors.light.accentBg,
          primaryForeground: Colors.white,
          secondary: ReaderColors.light.surfaceSubtle,
          secondaryForeground: ReaderColors.light.textPrimary,
          muted: ReaderColors.light.surfaceSubtle,
          mutedForeground: ReaderColors.light.textSecondary,
          accent: ReaderColors.light.hoverBg,
          accentForeground: ReaderColors.light.textPrimary,
          destructive: ReaderColors.light.danger,
          destructiveForeground: Colors.white,
          border: ReaderColors.light.border,
          input: ReaderColors.light.border,
          ring: ReaderColors.light.accent,
          selection: ReaderColors.light.selectedBg,
        ),
      );

  static ShadDecoration _inputDecoration({
    required Color backgroundColor,
    required Color borderColor,
    required Color focusedBorderColor,
    required Color errorBorderColor,
  }) {
    final radius = BorderRadius.circular(ReaderRadii.control);
    return ShadDecoration(
      canMerge: false,
      disableSecondaryBorder: true,
      color: backgroundColor,
      border: ShadBorder.all(
        color: borderColor,
        width: 1,
        padding: EdgeInsets.zero,
        radius: radius,
      ),
      focusedBorder: ShadBorder.all(
        color: focusedBorderColor,
        width: 1,
        padding: EdgeInsets.zero,
        radius: radius,
      ),
      errorBorder: ShadBorder.all(
        color: errorBorderColor,
        width: 1,
        padding: EdgeInsets.zero,
        radius: radius,
      ),
      secondaryBorder: ShadBorder.none,
      secondaryFocusedBorder: ShadBorder.none,
      secondaryErrorBorder: ShadBorder.none,
    );
  }

  static ShadThemeData _buildShadTheme({
    required ReaderColors c,
    required Brightness brightness,
    required Color focusedBorder,
    required ShadColorScheme colorScheme,
  }) {
    return ShadThemeData(
      brightness: brightness,
      disableSecondaryBorder: true,
      radius: BorderRadius.circular(ReaderRadii.control),
      colorScheme: colorScheme,
      decoration: ShadDecoration.none,
      popoverTheme: const ShadPopoverTheme(
        effects: [],
        reverseDuration: Duration.zero,
      ),
      inputTheme: ShadInputTheme(
        alignment: AlignmentDirectional.centerStart,
        placeholderAlignment: AlignmentDirectional.centerStart,
        crossAxisAlignment: CrossAxisAlignment.center,
        style: TextStyle(
          fontSize: ReaderTypography.uiSize(13),
          height: 1.3,
          color: c.textPrimary,
          fontFamilyFallback: ReaderTypography.uiFontFallback,
        ),
        placeholderStyle: TextStyle(
          fontSize: ReaderTypography.uiSize(13),
          height: 1.3,
          color: c.textMuted,
          fontFamilyFallback: ReaderTypography.uiFontFallback,
        ),
        decoration: _inputDecoration(
          backgroundColor: c.surfaceSubtle,
          borderColor: c.borderSoft,
          focusedBorderColor: focusedBorder,
          errorBorderColor: c.danger,
        ),
      ),
      textTheme: ShadTextTheme(
        family: ReaderTypography.uiFamily,
        p: TextStyle(
          fontSize: ReaderTypography.uiSize(14),
          color: c.textPrimary,
          fontFamilyFallback: ReaderTypography.uiFontFallback,
        ),
        small: TextStyle(
          fontSize: ReaderTypography.uiSize(12.5),
          color: c.textSecondary,
          fontFamilyFallback: ReaderTypography.uiFontFallback,
        ),
        muted: TextStyle(
          fontSize: ReaderTypography.uiSize(12),
          color: c.textMuted,
          fontFamilyFallback: ReaderTypography.uiFontFallback,
        ),
      ),
    );
  }

  static ThemeData darkMaterialTheme() => _buildMaterialTheme(
        colors: ReaderColors.dark,
        brightness: Brightness.dark,
        scrollbarThumb: const Color(0xFF424256),
      );

  static ThemeData lightMaterialTheme() => _buildMaterialTheme(
        colors: ReaderColors.light,
        brightness: Brightness.light,
        scrollbarThumb: const Color(0xFFD4D4DE),
      );

  static ThemeData _buildMaterialTheme({
    required ReaderColors colors,
    required Brightness brightness,
    required Color scrollbarThumb,
  }) {
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: colors.canvasBg,
      dividerColor: colors.borderSoft,
      fontFamily: ReaderTypography.uiFamily,
      fontFamilyFallback: ReaderTypography.uiFontFallback,
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(5),
        radius: const Radius.circular(99),
        thumbColor: WidgetStatePropertyAll(scrollbarThumb),
      ),
      extensions: [colors],
    );
  }
}

extension ReaderThemeContextX on BuildContext {
  ReaderColors get readerColors =>
      Theme.of(this).extension<ReaderColors>() ?? ReaderColors.dark;
}
