import 'dart:math' as math;

import 'package:flutter/material.dart';

const defaultStudioAccent = Color(0xff3479d1);

class StudioSchemePreset {
  const StudioSchemePreset({
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.englishTitle,
    required this.englishSubtitle,
  });

  final Color accent;
  final String title;
  final String subtitle;
  final String englishTitle;
  final String englishSubtitle;
}

const studioSchemePresets = <StudioSchemePreset>[
  StudioSchemePreset(
    accent: Color(0xff3479d1),
    title: 'Студийный синий',
    englishTitle: 'Studio blue',
    englishSubtitle: 'Cobalt on white',
    subtitle: 'Чистый кобальт на нейтральном белом полотне',
  ),
  StudioSchemePreset(
    accent: Color(0xffd68128),
    title: 'Янтарь и графит',
    englishTitle: 'Amber and graphite',
    englishSubtitle: 'Warm copper accents',
    subtitle: 'Тёплый медный акцент для долгой практики',
  ),
  StudioSchemePreset(
    accent: Color(0xffd13c85),
    title: 'Винный кармин',
    englishTitle: 'Carmine red',
    englishSubtitle: 'Ruby note highlights',
    subtitle: 'Контрастный рубиновый маркер активных нот',
  ),
  StudioSchemePreset(
    accent: Color(0xff5b6b82),
    title: 'Тушь и бумага',
    englishTitle: 'Ink and paper',
    englishSubtitle: 'Monochrome notation',
    subtitle: 'Спокойная академическая монохромная партитура',
  ),
];

const tabularFigures = <FontFeature>[FontFeature.tabularFigures()];

double contrastRatio(Color foreground, Color background) {
  final front = foreground.computeLuminance();
  final back = background.computeLuminance();
  return (front > back ? front + .05 : back + .05) /
      (front > back ? back + .05 : front + .05);
}

/// Use on solid accent fills, including user-selected accent colors.
Color readableForeground(Color background) =>
    contrastRatio(Colors.white, background) >=
        contrastRatio(Colors.black, background)
    ? Colors.white
    : Colors.black;

/// Keeps an accent's hue while making small text readable on its surface.
Color readableTextColor(Color preferred, Color background) {
  if (contrastRatio(preferred, background) >= 4.5) return preferred;
  final target = readableForeground(background);
  for (var step = 1; step <= 20; step++) {
    final candidate = Color.lerp(preferred, target, step / 20)!;
    if (contrastRatio(candidate, background) >= 4.5) return candidate;
  }
  return target;
}

Color _buttonFillForAccent(Color accent, bool dark) {
  if (accent.toARGB32() == 0xff5b6b82) {
    return dark ? const Color(0xffe4e8f0) : const Color(0xff1b2028);
  }
  if (dark) {
    return Color.lerp(accent, Colors.white, 0.16)!;
  }
  var candidate = accent;
  for (var step = 1; step <= 16; step++) {
    if (contrastRatio(Colors.white, candidate) >= 4.5) return candidate;
    candidate = Color.lerp(accent, Colors.black, step * 0.04)!;
  }
  return candidate;
}

class StudioColors {
  StudioColors(BuildContext context)
    : dark = Theme.of(context).brightness == Brightness.dark,
      _themePrimary = Theme.of(context).colorScheme.primary;

  final bool dark;
  final Color _themePrimary;

  /// Pure, crisp cool-neutral studio surfaces — zero muddy yellow/brown cast.
  Color get background =>
      dark ? const Color(0xff0f1115) : const Color(0xfff5f6f8);
  Color get paper => dark ? const Color(0xff161920) : const Color(0xffffffff);
  Color get surfaceSubtle =>
      dark ? const Color(0xff202530) : const Color(0xffedeff3);
  Color get fretboardSurface =>
      dark ? const Color(0xff191d25) : const Color(0xfff7f8fa);
  Color get ink => dark ? const Color(0xfff1f3f8) : const Color(0xff111318);
  Color get muted => dark ? const Color(0xff949db0) : const Color(0xff575f6d);
  Color get line => dark ? const Color(0xff232834) : const Color(0xffe6e9ef);

  /// High-legibility musical staff, barline, and fretboard grid color (>= 3:1 contrast).
  Color get staffLine =>
      dark ? const Color(0xff5f6b86) : const Color(0xff848ea1);

  /// Clean low-opacity selection tint over pure paper.
  Color get tint => Color.alphaBlend(
    _themePrimary.withValues(alpha: dark ? 0.17 : 0.09),
    paper,
  );

  /// Reserved strictly for genuine positive status (in-tune string, matched note).
  Color get success => dark ? const Color(0xff4ade80) : const Color(0xff15803d);

  Color get green => success;

  Color accentTextOn(Color accent, Color surface) =>
      readableTextColor(accent, surface);

  /// Readable accent foreground guaranteed >= 4.5:1 across paper, tint, and subtle surfaces.
  Color accentText(Color accent) {
    final surfaces = [paper, tint, surfaceSubtle, fretboardSurface];
    double minContrast(Color fg) =>
        surfaces.map((s) => contrastRatio(fg, s)).reduce(math.min);
    if (minContrast(accent) >= 4.5) return accent;
    final target = readableForeground(tint);
    for (var step = 1; step <= 24; step++) {
      final candidate = Color.lerp(accent, target, step / 24)!;
      if (minContrast(candidate) >= 4.5) return candidate;
    }
    return target;
  }
}

ThemeData studioTheme(
  Brightness brightness, [
  Color accent = defaultStudioAccent,
]) {
  final dark = brightness == Brightness.dark;
  final paper = dark ? const Color(0xff161920) : const Color(0xffffffff);
  final background = dark ? const Color(0xff0f1115) : const Color(0xfff5f6f8);
  final subtle = dark ? const Color(0xff202530) : const Color(0xffedeff3);
  final ink = dark ? const Color(0xfff1f3f8) : const Color(0xff111318);
  final line = dark ? const Color(0xff232834) : const Color(0xffe6e9ef);
  final buttonFill = _buttonFillForAccent(accent, dark);
  final buttonFg = readableForeground(buttonFill);
  final baseScheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    surface: paper,
  );
  final scheme = baseScheme.copyWith(
    primary: dark ? Color.lerp(accent, Colors.white, 0.18)! : buttonFill,
    onPrimary: buttonFg,
    secondary: accent,
    surface: paper,
    onSurface: ink,
    surfaceContainerHighest: subtle,
    outline: line,
    outlineVariant: line,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: background,
    fontFamily: '.AppleSystemUIFont',
    textTheme: TextTheme(
      bodyMedium: TextStyle(fontSize: 14, height: 1.35, color: ink),
      bodySmall: TextStyle(fontSize: 12, height: 1.4, color: ink),
    ),
    dividerColor: line,
    dialogTheme: DialogThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
      elevation: dark ? 12 : 8,
      shadowColor: Colors.black.withValues(alpha: dark ? 0.45 : 0.14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: paper,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: dark ? 0.45 : 0.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: line.withValues(alpha: 0.7)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: buttonFill,
        foregroundColor: buttonFg,
        elevation: 0,
        minimumSize: const Size(48, 38),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        textStyle: const TextStyle(
          fontFamily: '.AppleSystemUIFont',
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: subtle,
        side: BorderSide.none,
        elevation: 0,
        minimumSize: const Size(42, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        textStyle: const TextStyle(
          fontFamily: '.AppleSystemUIFont',
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.white;
        return dark ? const Color(0xff949db0) : Colors.white;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return scheme.primary;
        return dark ? const Color(0xff2c3342) : const Color(0xffd5dae2);
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      thumbColor: scheme.primary,
      inactiveTrackColor: subtle,
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 450),
    ),
  );
}
