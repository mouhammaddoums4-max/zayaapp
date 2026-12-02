import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zaya/app.dart';
import 'package:zaya/core/l10n/strings_fr.dart';
import 'package:zaya/data/demo_repository.dart';
import 'package:zaya/data/models.dart';
import 'package:zaya/features/home/home_shell.dart';
import 'package:zaya/features/profile/privacy_center_screen.dart';
import 'package:zaya/features/safety/safety_sheets.dart';

import 'app_flow_test.dart' show draftAtHorizonStep, finishOnboarding, settle, tapText, usePhoneScreen;

/// Données du compte (0121) : e-mail facultatif, fichier de données, signalement de décès.
/// Les écrans sont ouverts directement (indépendants de la navigation par onglets).
void main() {
  const fr = ZStringsFr();

  // Ces tests portent sur les données, pas sur les animations : « animations réduites », comme le permet le téléphone.
  // Sans cela, les animations décoratives sans fin de l'accueil (bulles de cœurs) empêchent l'écran de se poser.
  setUp(() => TestWidgetsFlutterBinding.instance.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true));
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.clearAccessibilityFeaturesTestValue());

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await GoogleFonts.pendingFonts([
      GoogleFonts.inter(),
      GoogleFonts.inter(fontWeight: FontWeight.w500),
      GoogleFonts.inter(fontWeight: FontWeight.w600),
      GoogleFonts.inter(fontWeight: FontWeight.w700),
      GoogleFonts.sora(fontWeight: FontWeight.w600),
      GoogleFonts.sora(fontWeight: FontWeight.w700),
    ]);
  });

  test('règle e-mail identique au serveur : vide ou adresse plausible', () {
    expect(isPlausibleEmail('awa@exemple.com'), isTrue);
    expect(isPlausibleEmail(' awa.diallo@exemple.gn '), isTrue);
    for (final bad in ['', 'awa', 'a@b', 'awa@exemple', 'awa @exemple.com', 'awa@@exemple.com']) {
      expect(isPlausibleEmail(bad), isFalse, reason: bad);
    }
  });

  testWidgets('inscription : l’e-mail facultatif est enregistré, normalisé, puis modifiable dans la confidentialité',
      (tester) async {
    usePhoneScreen(tester);
    SharedPreferences.setMockInitialValues(draftAtHorizonStep());
    final repo = DemoRepository();
    await tester.pumpWidget(ZayaApp(repository: repo));
    await settle(tester);
    await finishOnboarding(tester, email: 'Awa.Diallo@Exemple.com');
    expect(await repo.myContactEmail(), 'awa.diallo@exemple.com');

    Navigator.of(tester.element(find.byType(HomeShell))).push(MaterialPageRoute<void>(builder: (_) => const PrivacyCenterScreen()));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('awa.diallo@exemple.com'), 200, scrollable: find.byType(Scrollable).first);
    await tapText(tester, 'awa.diallo@exemple.com');
    expect(find.text(fr.emailSettingsHint), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'faux');
    await settle(tester);
    expect(find.text(fr.emailInvalid), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'awa@exemple.gn');
    await settle(tester);
    await tapText(tester, fr.emailSave);
    expect(find.text(fr.emailSaved), findsOneWidget);
    expect(await repo.myContactEmail(), 'awa@exemple.gn');

    // Télécharger mes données : aperçu, copie et vrai fichier.
    await tester.scrollUntilVisible(find.text('Télécharger mes données'), 200, scrollable: find.byType(Scrollable).first);
    await tapText(tester, 'Télécharger mes données');
    expect(find.textContaining('"contact_email": "awa@exemple.gn"'), findsOneWidget);
    expect(find.text(fr.dataDownloadFile), findsOneWidget);
    expect(find.text(fr.dataCopy), findsOneWidget);
    await tapText(tester, fr.close);
  });

  testWidgets('signalement d’un membre : motif « décès » avec consigne ; absent pour une publication', (tester) async {
    usePhoneScreen(tester);
    SharedPreferences.setMockInitialValues(draftAtHorizonStep());
    await tester.pumpWidget(ZayaApp(repository: DemoRepository()));
    await settle(tester);
    await finishOnboarding(tester);
    final context = tester.element(find.byType(HomeShell));

    showReportSheet(context, userId: 'm1', name: 'Aminata', reportContext: 'profile');
    await settle(tester);
    expect(find.text(fr.reportReasonDeceased), findsOneWidget);
    expect(find.text(fr.reportDeceasedHint), findsNothing);
    await tester.ensureVisible(find.text(fr.reportReasonDeceased));
    await tapText(tester, fr.reportReasonDeceased);
    expect(find.text(fr.reportDeceasedHint), findsOneWidget);
    Navigator.of(context).pop();
    await settle(tester);
    expect(find.text(fr.reportReasonDeceased), findsNothing, reason: 'la fiche du membre est fermée');

    showContentReportSheet(context, title: 'Signaler la publication', subtitle: '', submit: (_, __) async {});
    await settle(tester);
    expect(find.text('Signaler la publication'), findsOneWidget);
    expect(find.text(fr.reportReasonDeceased), findsNothing, reason: 'pas de motif décès pour un contenu');
    Navigator.of(context).pop();
    await settle(tester);
  });
}
