import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Plein écran du démarrage (demande du propriétaire du 01/12/2026) : sur l'accueil et l'écran de chargement, la
/// barre de navigation du téléphone (et la barre d'état) est complètement cachée. Elle ne revient pas au premier
/// toucher : seul un glissement depuis le bord l'affiche un instant, puis elle se recache (mode « immersif »).
///
/// Chaque écran plein écran « tient » le mode pendant qu'il est affiché ([hold] / [release]) ; le démarrage tient
/// aussi le mode jusqu'au premier écran Flutter, pour que la barre ne clignote pas entre le logo et l'accueil.
/// Quand plus personne ne le tient, les barres reviennent (bord à bord).
class ZSystemBars {
  ZSystemBars._();

  static int _holds = 0;
  static bool _startupHeld = false;
  static SystemUiMode? _applied;

  /// À appeler dans `main()`, avant le premier écran.
  static void holdForStartup() {
    if (_startupHeld) return;
    _startupHeld = true;
    hold();
  }

  /// Libère la prise du démarrage, après le premier écran (qui a pris la sienne s'il est plein écran).
  static void releaseStartup() {
    if (!_startupHeld) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_startupHeld) return;
      _startupHeld = false;
      release();
    });
  }

  /// Rend toutes les prises d'un coup : appelé dès qu'un écran ordinaire est choisi au démarrage, pendant que
  /// l'écran plein écran s'efface encore. Les barres reviennent avant que le nouvel écran soit visible : il
  /// s'affiche directement avec ses bonnes marges, sans se décaler (« l'écran tremble et revient »).
  static void releaseAll() {
    if (_holds == 0 && !_startupHeld) return;
    _holds = 0;
    _startupHeld = false;
    _apply();
  }

  /// Vrai tant que les barres du téléphone sont cachées (mode immersif appliqué).
  static bool get immersive => _applied == SystemUiMode.immersiveSticky;

  static void hold() {
    _holds++;
    _apply();
  }

  static void release() {
    if (_holds > 0) _holds--;
    _apply();
  }

  static void _apply() {
    final mode = _holds > 0 ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge;
    if (mode == _applied) return;
    _applied = mode;
    SystemChrome.setEnabledSystemUIMode(mode);
  }
}
