import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:zaya/features/discovery/profile_widgets.dart';

/// Configuration commune à tous les tests (chargée automatiquement par `flutter test`).
///
/// L'application suit la langue du téléphone et l'anglais est disponible : sans réglage, les tests s'afficheraient
/// dans la langue de la machine qui les lance. On simule donc un téléphone en français (Guinée), le parcours de
/// référence des tests. Un test qui veut vérifier l'anglais change lui-même la langue.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  void francais() {
    binding.platformDispatcher.localesTestValue = const [Locale('fr', 'GN')];
    binding.platformDispatcher.localeTestValue = const Locale('fr', 'GN');
  }

  francais();
  setUp(francais);
  // Animations décoratives sans fin (photo vivante) : un test attend que l'écran se pose.
  RandomPhotoDrift.enabled = false;
  // Pas de plugin de localisation pendant les tests : on simule un téléphone dont la localisation est activée
  // (décision C23 : Mariage ne charge rien sans elle). Sans réponse, la fin d'inscription attendrait indéfiniment.
  binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'),
      (call) async => switch (call.method) {
            'isLocationServiceEnabled' => true,
            'checkPermission' => 3, // LocationPermission.always
            _ => null,
          });
  for (final name in ['flutter.baseflow.com/geolocator_service_updates', 'flutter.baseflow.com/geolocator_updates']) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }
  await testMain();
}
