import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/onboarding_provider.dart';
import '../screens/onboarding/language_picker_screen.dart';
import '../screens/onboarding/onboarding_screen.dart';
import '../screens/splash/splash_screen.dart';
import 'auth_gate.dart';

/// Whether the one-time launch splash has already been shown this session. Held
/// in a provider (above the theme-keyed MaterialApp) so it SURVIVES the full
/// app rebuild that a theme switch triggers — otherwise the splash would replay
/// every time the user changes theme.
final splashShownProvider =
    NotifierProvider<SplashShownNotifier, bool>(SplashShownNotifier.new);

class SplashShownNotifier extends Notifier<bool> {
  SplashShownNotifier([this._initial = false]);
  final bool _initial;

  @override
  bool build() => _initial;
  void markShown() => state = true;
}

/// The app's entry router. Sequences the full launch flow:
///
///   splash (brief hold) -> onboarding (first launch only) -> auth check -> home
///
/// The hold only exists so the branded splash isn't a single-frame flicker when
/// auth resolves instantly from cache. Keep it SHORT: by the time this runs the
/// user has already sat through the native launch window (process start +
/// Firebase/Hive/audio init), so every millisecond here is added on top of a
/// wait they've already had. It used to be 2400ms, which read as the app being
/// slow to open.
class RootRouter extends ConsumerStatefulWidget {
  const RootRouter({super.key});

  @override
  ConsumerState<RootRouter> createState() => _RootRouterState();
}

class _RootRouterState extends ConsumerState<RootRouter> {
  /// Long enough that the emblem registers as intentional branding rather than
  /// a flicker, short enough not to feel like a wait.
  static const _splashHold = Duration(milliseconds: 600);

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Only run the splash hold the first time; a theme-switch rebuild recreates
    // this state but the provider flag is already set, so we skip it.
    if (!ref.read(splashShownProvider)) {
      _timer = Timer(
        _splashHold,
        () =>
            mounted ? ref.read(splashShownProvider.notifier).markShown() : null,
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(splashShownProvider)) return const SplashScreen();

    final onboardingSeen = ref.watch(onboardingSeenProvider);
    if (!onboardingSeen) return const OnboardingScreen();
    // First launch: let the user pick their content language(s) once.
    final languagesChosen = ref.watch(languagesChosenProvider);
    if (!languagesChosen) return const LanguagePickerScreen();
    return const AuthGate();
  }
}
