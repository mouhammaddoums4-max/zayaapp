import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/system_bars.dart';
import 'core/theme.dart';
import 'core/notifications/push_notifications.dart';
import 'data/demo_repository.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';

/// Configuration injectée à la compilation. Aucun secret : la clé « publishable » (anciennement « anon »)
/// est publique par conception et les données sont protégées par les règles RLS du serveur.
///
///   flutter run --dart-define-from-file=env.staging.json
///
/// Sans ces valeurs, l'application démarre en mode démo (données fictives, aucun serveur).
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
  defaultValue: String.fromEnvironment('SUPABASE_ANON_KEY'),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  // Le contenu passe sous la barre système ; une bande blanche globale garde les boutons de navigation lisibles.
  // Démarrage en plein écran complet (barre de navigation cachée) jusqu'à l'accueil ou au chargement, qui tiennent
  // le mode à leur tour ; les autres écrans repassent bord à bord (voir ZSystemBars).
  ZSystemBars.holdForStartup();
  // Mode sombre : suit le réglage du téléphone dès le premier écran (voir ZColor et ZayaApp).
  ZColor.dark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
  SystemChrome.setSystemUIOverlayStyle(zSystemUi);
  _registerFontLicenses();
  late final ZayaRepository repository;
  if (_supabaseUrl.isEmpty || _supabaseKey.isEmpty) {
    if (kReleaseMode) {
      runApp(const _BackendConfigurationRequired());
      return;
    }
    repository = DemoRepository();
  } else {
    await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseKey);
    repository = SupabaseRepository(Supabase.instance.client);
  }
  runApp(ZayaApp(repository: repository));
  if (!repository.isDemo) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(PushNotifications.instance.attach(Supabase.instance.client));
    });
  }
}

/// Une version finale mal compilée ne doit jamais basculer silencieusement sur des données fictives.
class _BackendConfigurationRequired extends StatelessWidget {
  const _BackendConfigurationRequired();

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'Configuration du serveur manquante. Cette version doit être compilée avec SUPABASE_URL et '
              'SUPABASE_PUBLISHABLE_KEY.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Les polices Inter et Sora sont embarquées (assets/google_fonts) sous licence SIL Open Font License.
void _registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Inter'], await rootBundle.loadString('assets/google_fonts/OFL-Inter.txt'));
    yield LicenseEntryWithLineBreaks(const ['Sora'], await rootBundle.loadString('assets/google_fonts/OFL-Sora.txt'));
  });
}
