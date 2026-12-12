import 'package:flutter/widgets.dart';

import '../models/tab_score.dart';
import 'service_messages.dart';

/// A null locale lets Flutter follow changes to the macOS language list.
/// English comes first so it is the fallback for unsupported languages.
enum AppLanguage {
  system(null),
  english(Locale('en')),
  russian(Locale('ru'));

  const AppLanguage(this.locale);
  final Locale? locale;

  static const supportedLocales = [Locale('en'), Locale('ru')];
}

extension AppStrings on BuildContext {
  bool get isEnglish => Localizations.localeOf(this).languageCode == 'en';

  String tr(String ru, String en) => isEnglish ? en : ru;

  /// Translate app-generated messages at display time, including messages
  /// received before the user switched languages. Never pass user data here.
  String message(String text) => isEnglish ? englishMessage(text) : text;

  String scoreTitle(TabScore score) {
    if (!isEnglish) return score.title;
    final original = demoScores.where((s) => s.id == score.id).firstOrNull;
    if (original == null || original.title != score.title) return score.title;
    return switch (score.id) {
      'open-strings' => 'Getting to know the strings',
      'minor-pentatonic' => 'Minor pentatonic scale',
      'evening-arpeggio' => 'Evening arpeggio',
      _ => score.title,
    };
  }

  String scoreArtist(TabScore score) {
    if (!isEnglish) return score.artist;
    return switch (score.id) {
      'open-strings' => 'Open strings · First steps',
      'minor-pentatonic' => 'A minor · Fifth position',
      'evening-arpeggio' => 'E minor · Steady eighth notes',
      _ => score.hasGeneratedArtist ? message(score.artist) : score.artist,
    };
  }

  String scoreSource(TabScore score) =>
      isEnglish && demoScores.any((s) => s.id == score.id)
      ? 'GuitarMelody exercise'
      : score.source;
}
