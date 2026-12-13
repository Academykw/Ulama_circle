import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import 'local_db_provider.dart';

/// The user's appearance choice. Persisted in Hive (app_meta 'theme_mode').
/// Emerald is the default; Sapphire and Umber require active Premium access.
enum ThemeChoice {
  emerald,
  obsidian,
  sapphire,
  umber;

  bool get isPremium => this == sapphire || this == umber;
}

final themeChoiceProvider =
    NotifierProvider<ThemeChoiceNotifier, ThemeChoice>(ThemeChoiceNotifier.new);

/// The theme actually applied to the UI. Falls back to Emerald if a saved
/// Premium theme is no longer backed by an active membership, while preserving
/// the saved preference in case the user renews.
final effectiveThemeChoiceProvider = Provider<ThemeChoice>((ref) {
  final choice = ref.watch(themeChoiceProvider);
  if (!choice.isPremium) return choice;
  return ref.watch(hasPremiumProvider) ? choice : ThemeChoice.emerald;
});

class ThemeChoiceNotifier extends Notifier<ThemeChoice> {
  @override
  ThemeChoice build() => _from(ref.read(localDbServiceProvider).themeMode);

  void set(ThemeChoice choice) {
    state = choice;
    ref.read(localDbServiceProvider).setThemeMode(choice.name);
  }

  static ThemeChoice _from(String s) {
    // Old values (system/dark/light) collapse into the base set:
    // the neutral 'dark' becomes Obsidian, everything else Emerald.
    return switch (s) {
      'obsidian' || 'dark' => ThemeChoice.obsidian,
      'sapphire' => ThemeChoice.sapphire,
      'umber' => ThemeChoice.umber,
      _ => ThemeChoice.emerald,
    };
  }
}
