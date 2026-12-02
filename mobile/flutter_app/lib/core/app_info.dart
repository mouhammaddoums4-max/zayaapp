/// Version technique, identique à `version:` de pubspec.yaml (vérifié par test/l10n_settings_test.dart).
/// À changer EN MÊME TEMPS que pubspec.yaml : evaluateUpdate() compare cette valeur à `min_app_version`, et un
/// écart ferait croire à un téléphone à jour qu'il doit obligatoirement se mettre à jour.
const String appVersion = '0.1.37';
const int appBuildNumber = 41;

/// Libellé public demandé pour l'écran Mise à jour.
const String appDisplayVersion = 'Z.1.0.0';
String get appVersionLabel => appDisplayVersion;

/// Compare deux versions « 1.2.3 » : négatif si [a] < [b], 0 si égales, positif sinon.
/// Les parties absentes ou illisibles valent 0 (« 1.2 » == « 1.2.0 »).
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
    for (final p in v.trim().split('.')) int.tryParse(p.split(RegExp(r'[^0-9]')).first) ?? 0,
  ];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}
