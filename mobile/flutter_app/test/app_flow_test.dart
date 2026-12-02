import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zaya/app.dart';
import 'package:zaya/core/l10n/strings_fr.dart';
import 'package:zaya/data/demo_repository.dart';
import 'package:zaya/features/community/post_detail_screen.dart';
import 'package:zaya/features/onboarding/signup_done_screen.dart';

/// Parcours complets à l'écran, en mode démo, sur un petit téléphone Android (360 × 640 dp).
/// Tout débordement d'affichage ou toute exception pendant une animation fait échouer le test.

const _draftKey = 'zaya_onboarding_draft';

void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(720, 1280);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 40),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 20),
);

/// Ouvre la messagerie par l'icône « Messages » du haut (navigation du 02/12/2026 : ce n'est plus un onglet).
Future<void> openMessages(WidgetTester tester) async {
  final icon = find
      .byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Messages'))
      .hitTestable();
  expect(icon, findsWidgets, reason: 'Icône Messages introuvable en haut de l’écran');
  await tester.tap(icon.first);
  await settle(tester);
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  expect(finder, findsWidgets, reason: 'Texte introuvable à l’écran : « $text »');
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first);
  await settle(tester);
}

/// Fait défiler la liste principale jusqu'à un texte qui n'est pas encore construit (listes paresseuses).
Future<void> scrollToText(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
  await settle(tester);
}

/// Brouillon d'inscription déjà rempli jusqu'à l'étape « Projet de mariage » (index 5) :
/// vérifie au passage la reprise après interruption.
Map<String, Object> draftAtHorizonStep({String gender = 'femme'}) => {
  _draftKey: jsonEncode({
    'adultConfirmed': true,
    'displayName': 'Awa',
    'birthDate': DateTime(1998, 5, 10).toIso8601String(),
    'gender': gender,
    'cityId': 4,
    'step': 5,
  }),
};

const _fr = ZStringsFr();

/// Accueil : le bouton unique ouvre le choix « S’inscrire » / « Se connecter ».
Future<void> openSignUp(WidgetTester tester) async {
  await tapText(tester, _fr.welcomeAccountAction);
  await tapText(tester, _fr.welcomeSignUp);
}

Future<void> openSignIn(WidgetTester tester) async {
  await tapText(tester, _fr.welcomeAccountAction);
  await tapText(tester, _fr.welcomeSignIn);
}

/// Termine l'inscription à partir de l'étape « Projet de mariage » et arrive sur l'application.
/// [verified] : `false` laisse le profil sans photos ni contrôle de présence (aperçu en lecture seule).
Future<void> finishOnboarding(WidgetTester tester, {String? email, bool verified = true}) async {
  await openSignUp(tester);
  expect(find.text('Étape 6 sur 17'), findsOneWidget, reason: 'Le brouillon doit reprendre à l’étape enregistrée');
  await tapText(tester, 'Bientôt');
  await tapText(tester, 'Continuer');
  expect(find.text('Votre situation matrimoniale'), findsOneWidget);
  await tapText(tester, 'Passer cette étape');
  // Nationalité (facultative), puis profession avec recherche dans le catalogue.
  expect(find.text('Votre nationalité'), findsOneWidget);
  await tapText(tester, 'Passer cette étape');
  expect(find.text('Quelle est votre profession ?'), findsOneWidget);
  await tester.enterText(find.byType(TextField).first, 'sant');
  await settle(tester);
  expect(find.text('Commerce'), findsNothing, reason: 'la recherche filtre le catalogue');
  await tapText(tester, 'Santé');
  expect(find.text('Continuer'), findsOneWidget);
  await tapText(tester, 'Continuer');
  // Niveau d'études et enfants (facultatifs, 0052) : liste lue depuis le serveur, puis nombre d'enfants.
  expect(find.text('Votre niveau d’études'), findsOneWidget);
  expect(find.text('Licence (Bac +3)'), findsOneWidget);
  await tapText(tester, 'Passer cette étape');
  expect(find.text('Avez-vous des enfants ?'), findsOneWidget);
  await tapText(tester, 'Passer cette étape');
  expect(find.text('Votre confession'), findsOneWidget);
  await tapText(tester, 'Passer cette étape');
  expect(find.text('Qui souhaitez-vous découvrir ?'), findsOneWidget);
  await tapText(tester, 'Continuer');
  expect(find.text('Quelques mots sur vous'), findsOneWidget);
  await tapText(tester, 'Passer cette étape');

  // Vérification du téléphone
  expect(find.text('Vérifiez votre numéro'), findsOneWidget);
  await tester.enterText(find.byType(TextField).first, '622112233');
  await tester.pump();
  await tapText(tester, 'Recevoir le code');
  // Compte à rebours avant de pouvoir redemander un code (CDC §9).
  expect(find.textContaining('Vous pourrez demander un nouveau code dans'), findsOneWidget);
  expect(find.text('Renvoyer le code'), findsNothing);
  await tester.enterText(find.byType(TextField).last, DemoRepository.demoOtp);
  await tester.pump();
  await tapText(tester, 'Vérifier');

  // E-mail facultatif (0121) : une adresse invalide bloque, sinon on peut passer l'étape.
  expect(find.text(_fr.emailStepTitle), findsOneWidget);
  if (email == null) {
    await tapText(tester, 'Passer cette étape');
  } else {
    await tester.enterText(find.byType(TextField).first, 'pas-un-email');
    await settle(tester);
    expect(find.text(_fr.emailInvalid), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, email);
    await settle(tester);
    await tapText(tester, 'Continuer');
  }

  // Règles et consentements : impossible d'entrer sans accepter
  expect(find.text('Les règles de ZAYA'), findsOneWidget);
  await tester.ensureVisible(find.byType(CheckboxListTile).first);
  await tester.tap(find.byType(CheckboxListTile).first);
  await settle(tester);
  await tapText(tester, 'Entrer sur ZAYA');

  // Étape obligatoire (0099) : 3 photos puis contrôle de présence par la caméra. La caméra n'existe pas pendant les
  // tests : on ajoute les photos et on simule le contrôle avec le dépôt de démonstration, puis on revient dans l'appli.
  expect(find.text(_fr.signupDoneTitle), findsOneWidget);
  expect(find.text(_fr.signupDoneAddPhotos), findsOneWidget);
  final context = tester.element(find.byType(SignupDoneScreen));
  final session = Session.read(context);
  if (!verified) {
    Navigator.of(context).pop();
    await settle(tester);
    return;
  }
  for (var i = 0; i < 3; i++) {
    await session.repo.addPhoto(Uint8List.fromList([i]));
  }
  expect(await session.repo.completePresenceCheck(), 'approved');
  await session.refresh();
  Navigator.of(context).pop();
  await settle(tester);
}

/// Retour à l'écran précédent par le bouton de la barre supérieure.
Future<void> goBack(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Retour').last);
  await settle(tester);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Les polices sont embarquées : aucun accès réseau ne doit être tenté. Elles sont chargées avant
    // les tests pour mesurer les écrans avec les vraies polices, comme sur un téléphone.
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

  testWidgets('Accueil puis premières étapes : majorité, prénom, retour arrière', (tester) async {
    usePhoneScreen(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(ZayaApp(repository: DemoRepository()));
    await settle(tester);

    expect(find.text(_fr.welcomeAccountAction), findsOneWidget);
    expect(find.text('Mode démo'), findsOneWidget);
    expect(find.textContaining('18 ans et plus'), findsOneWidget);

    await openSignUp(tester);
    expect(find.text('Étape 1 sur 17'), findsOneWidget);

    // Le bouton reste inactif tant que la majorité n'est pas confirmée.
    await tester.tap(find.text('Continuer'));
    await settle(tester);
    expect(find.text('Étape 1 sur 17'), findsOneWidget);

    await tapText(tester, 'J’ai 18 ans ou plus');
    await tapText(tester, 'Continuer');
    expect(find.text('Comment vous appelez-vous ?'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Awa');
    await tester.pump();
    await tapText(tester, 'Continuer');
    expect(find.text('Quelle est votre date de naissance ?'), findsOneWidget);

    // Sans date de naissance, on ne peut pas continuer.
    await tester.tap(find.text('Continuer'));
    await settle(tester);
    expect(find.text('Étape 3 sur 17'), findsOneWidget);

    // Retour arrière : l'étape précédente garde la saisie.
    await tester.tap(find.byTooltip('Retour'));
    await settle(tester);
    expect(find.text('Comment vous appelez-vous ?'), findsOneWidget);
    expect(find.text('Awa'), findsOneWidget);
  });

  testWidgets('Inscription reprise, like, match, messagerie sécurisée, confidentialité', (tester) async {
    usePhoneScreen(tester);
    SharedPreferences.setMockInitialValues(draftAtHorizonStep());
    await tester.pumpWidget(ZayaApp(repository: DemoRepository()));
    await settle(tester);
    await finishOnboarding(tester);

    // ── Découvrir : première carte, profil non encore vérifié signalé
    expect(find.textContaining('Ibrahima 30'), findsWidgets);
    expect(find.textContaining('n’est pas encore visible'), findsOneWidget);

    // Like simple : pas de match, carte suivante
    await tester.tap(find.bySemanticsLabel('Aimer'));
    await settle(tester);
    expect(find.text('C’est un match !'), findsNothing);
    expect(find.textContaining('Mamadou 33'), findsWidgets);

    // Like réciproque : écran de match
    await tester.tap(find.bySemanticsLabel('Aimer'));
    await settle(tester);
    expect(find.text('C’est un match !'), findsOneWidget);
    await tapText(tester, 'Continuer à découvrir');
    expect(find.text('C’est un match !'), findsNothing);

    // Passer un profil avec le bouton
    final cardBefore = find.textContaining('Alpha 28');
    expect(cardBefore, findsWidgets);
    await tester.tap(find.bySemanticsLabel('Passer'));
    await settle(tester);
    expect(find.textContaining('Alpha 28'), findsNothing);

    // ── Retour au profil précédent : le profil passé revient en tête, puis on le passe à nouveau
    await tester.tap(find.bySemanticsLabel('Revenir au profil précédent'));
    await settle(tester);
    expect(find.textContaining('Alpha 28'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Passer'));
    await settle(tester);
    expect(find.textContaining('Alpha 28'), findsNothing);

    // ── La flèche ouvre la lecture du profil en encadrés, sur le même écran ; la flèche du haut revient à la photo.
    // On peut aussi faire défiler la carte du doigt, puis aimer depuis la lecture.
    final nextCard = find.textContaining(RegExp(r'^\S+ \d\d$')).last;
    final nextName = tester.widget<Text>(nextCard).textSpan!.toPlainText();
    await tester.tap(find.bySemanticsLabel('Voir tout le profil').last);
    await settle(tester);
    expect(find.text('Vérifications'), findsWidgets);
    expect(find.text('L’essentiel'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Revenir à la photo').last);
    await settle(tester);
    await tester.dragFrom(const Offset(180, 300), const Offset(0, -420));
    await settle(tester);
    expect(find.bySemanticsLabel('Revenir à la photo'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Aimer'));
    await settle(tester);
    expect(find.text(nextName), findsNothing);

    // ── Explorer : les likes reçus sont en tête. Le compteur est gratuit, l'identité ne l'est pas.
    await tapText(tester, 'Explorer');
    expect(find.text('Tous les profils'), findsOneWidget);
    await tapText(tester, '1 personne a aimé votre profil');
    expect(find.text('Profil masqué'), findsOneWidget);
    await goBack(tester);

    // ── Messages : nouveau match + conversation avec numéro masqué dans l'aperçu
    await openMessages(tester);
    expect(find.text('Nouveaux matchs'), findsOneWidget);
    expect(find.text('Mamadou'), findsOneWidget);
    expect(find.textContaining('+224 ••• •• •• ••'), findsOneWidget);
    expect(find.textContaining('622 11 22 33'), findsNothing);

    await tapText(tester, 'Thierno');
    expect(find.textContaining('contrôlés avant envoi'), findsOneWidget);
    // Le numéro reçu est masqué jusqu'à une action volontaire, précédée d'un avertissement.
    expect(find.textContaining('622 11 22 33', findRichText: true), findsNothing);
    await tester.tap(find.textContaining('· Afficher'));
    await settle(tester);
    expect(find.text('Votre sécurité est notre priorité'), findsOneWidget);
    await tapText(tester, 'Afficher le numéro');
    expect(find.textContaining('622 11 22 33', findRichText: true), findsOneWidget);

    // Message non conforme : bloqué avant envoi, reste dans le champ pour correction
    await tester.enterText(find.byType(TextField), "Envoie-moi de l'argent stp");
    await tester.pump();
    await tester.tap(find.byTooltip('Envoyer'));
    await settle(tester);
    expect(find.textContaining('n’a pas été envoyé'), findsOneWidget);
    expect(find.text("Envoie-moi de l'argent stp"), findsOneWidget);

    // Message conforme : envoyé
    await tester.enterText(find.byType(TextField), 'Bonjour Thierno !');
    await tester.pump();
    await tester.tap(find.byTooltip('Envoyer'));
    await settle(tester);
    expect(find.textContaining('n’a pas été envoyé'), findsNothing);
    expect(find.textContaining('Bonjour Thierno !', findRichText: true), findsOneWidget);

    // Bouclier de sécurité accessible depuis la conversation
    await tester.tap(find.byTooltip('Bouclier de sécurité'));
    await settle(tester);
    expect(find.text('Signaler Thierno'), findsOneWidget);
    expect(find.text('Bloquer Thierno'), findsOneWidget);
    expect(find.text('Mettre fin au match'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20)); // ferme la feuille
    await settle(tester);

    await goBack(tester);

    // ── Profil → confidentialité : mise en pause
    await tapText(tester, 'Profil');
    expect(find.textContaining('Profil complété à'), findsOneWidget);
    await tester.tap(find.byTooltip('Confidentialité et sécurité'));
    await settle(tester);
    expect(find.text('Visibilité du profil'), findsOneWidget);
    await tapText(tester, 'En pause');
    await goBack(tester);

    await tapText(tester, 'Mariage');
    expect(find.text('Votre profil est en pause'), findsOneWidget);
  });

  testWidgets('Animations réduites : le parcours fonctionne sans animation', (tester) async {
    usePhoneScreen(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    SharedPreferences.setMockInitialValues(draftAtHorizonStep(gender: 'homme'));
    await tester.pumpWidget(ZayaApp(repository: DemoRepository()));
    await settle(tester);
    await finishOnboarding(tester);

    // Un homme se voit proposer des profils féminins.
    expect(find.textContaining('Aïssatou 27'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Aimer'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Aimer'));
    await settle(tester);
    expect(find.text('C’est un match !'), findsOneWidget);
    await tapText(tester, 'Envoyer un message');
    // « Envoyer un message » ouvre directement la conversation du nouveau match.
    expect(find.textContaining('Dites bonjour à Kadiatou'), findsOneWidget);
  });

  testWidgets('Communauté : lire, réagir, commenter et publier après vérification', (tester) async {
    usePhoneScreen(tester);
    SharedPreferences.setMockInitialValues(draftAtHorizonStep());
    final repo = DemoRepository();
    await tester.pumpWidget(ZayaApp(repository: repo));
    await settle(tester);
    // Profil pas encore vérifié : la lecture est permise, publier et commenter sont refusés (vérifié plus bas).
    await finishOnboarding(tester, verified: false);

    // 02/12/2026 : la communauté est l'onglet Foyer.
    await tapText(tester, 'Foyer');
    expect(find.textContaining('Bienvenue dans la communauté'), findsOneWidget);
    // Appui direct (le bouton est visible) : ensureVisible ferait défiler le fil vers le bas.
    await tester.tap(find.text('J’ai compris'));
    await settle(tester);
    expect(find.textContaining('Bienvenue dans la communauté'), findsNothing);

    // « Pour vous » montre toutes les communautés tant qu'aucune n'est suivie.
    expect(find.textContaining('Quels sujets avez-vous abordés'), findsOneWidget);
    expect(find.text('Choisissez vos communautés'), findsOneWidget);

    // Réagir puis retirer sa réaction : le compteur suit.
    await tester.tap(find.bySemanticsLabel('J’aime (2)').first);
    await settle(tester);
    expect(find.bySemanticsLabel('Retirer mon j’aime (3)'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Retirer mon j’aime (3)'));
    await settle(tester);
    expect(find.bySemanticsLabel('J’aime (2)'), findsWidgets);

    // Ouvrir la publication : commenter exige un profil vérifié, et le refus est expliqué.
    await tester.tap(find.textContaining('Quels sujets avez-vous abordés'));
    await settle(tester);
    expect(find.text('Publication'), findsOneWidget);
    expect(find.textContaining('Les finances, clairement'), findsOneWidget);
    expect(find.textContaining('Pour commenter, votre profil doit d’abord être vérifié'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Merci pour ces conseils !');
    await tester.tap(find.byTooltip('Publier le commentaire'));
    await settle(tester);
    expect(find.text('Pour publier ou commenter, votre profil doit d’abord être vérifié.'), findsOneWidget);

    // Profil vérifié (mode démo) : un commentaire contenant un numéro est refusé avant publication.
    final bytes = Uint8List(0);
    for (var i = 0; i < 3; i++) {
      await repo.addPhoto(bytes);
    }
    await repo.completePresenceCheck();
    await Session.read(tester.element(find.byType(PostDetailScreen))).refresh();
    await settle(tester);
    expect(find.textContaining('Pour commenter, votre profil'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Appelle-moi au 622 11 22 33');
    await tester.tap(find.byTooltip('Publier le commentaire'));
    await settle(tester);
    expect(find.textContaining('n’a pas été publié'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Merci pour ces conseils !');
    await tester.tap(find.byTooltip('Publier le commentaire'));
    await settle(tester);
    expect(find.textContaining('n’a pas été publié'), findsNothing);
    expect(find.text('Merci pour ces conseils !'), findsOneWidget);
    expect(find.text('Commentaires (3)'), findsOneWidget);
    await goBack(tester);

    // Publier : la publication apparaît, et « Pour vous » ne montre plus que la communauté suivie.
    await tester.tap(find.text('Publier'));
    await settle(tester);
    expect(find.text('Nouvelle publication'), findsOneWidget);
    await tapText(tester, 'Choisir une communauté');
    await tapText(tester, 'Préparation au mariage');
    await tapText(tester, 'Conseil');
    await tester.enterText(find.byType(TextField), 'Parlez de vos projets tôt : cela évite les malentendus.');
    await tester.pump();
    await tapText(tester, 'Publier');
    expect(find.text('Publication en ligne.'), findsOneWidget);
    expect(find.textContaining('Parlez de vos projets tôt'), findsOneWidget);
    expect(find.textContaining('Un conseil qui m’a servi'), findsNothing);
  });

  testWidgets('Matchs terminés, Réglages, langue, aide, assistance et documents légaux', (tester) async {
    usePhoneScreen(tester);
    SharedPreferences.setMockInitialValues(draftAtHorizonStep());
    await tester.pumpWidget(ZayaApp(repository: DemoRepository()));
    await settle(tester);
    await finishOnboarding(tester);

    // ── Messages → matchs terminés : explication, historique en lecture seule, signalement possible
    await openMessages(tester);
    await tester.tap(find.byTooltip('Matchs terminés'));
    await settle(tester);
    expect(find.textContaining('Quand un match prend fin'), findsOneWidget);
    expect(find.textContaining('par l’autre personne'), findsOneWidget);
    await tapText(tester, 'Lamine');
    expect(find.text('Ce match est terminé : vous ne pouvez plus envoyer de message.'), findsOneWidget);
    expect(find.textContaining('enchanté(e)'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'aucune saisie après la fin du match');
    await tester.tap(find.byTooltip('Bouclier de sécurité'));
    await settle(tester);
    expect(find.text('Signaler Lamine'), findsOneWidget);
    expect(find.text('Mettre fin au match'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);
    await goBack(tester);
    await goBack(tester);

    // ── Profil → Réglages : informations personnelles (date de naissance et genre figés)
    await tapText(tester, 'Profil');
    // Profil : raccourcis, offre en cours avec ce qui est réellement inclus, likes restants du jour.
    for (final chip in ['Abonnement', 'Inviter', 'Sécurité & conseils']) {
      expect(find.text(chip), findsOneWidget, reason: chip);
    }
    expect(find.text('Offre Gratuit'), findsOneWidget);
    expect(find.text('Découvrir Premium'), findsOneWidget);
    await scrollToText(tester, 'Swipes restants');
    expect(
      find.text('Plus de swipes avec Premium'),
      findsNothing,
      reason: 'offre seulement une fois la limite atteinte',
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await settle(tester);
    await tester.tap(find.byTooltip('Réglages'));
    await settle(tester);
    expect(find.text('Informations personnelles'), findsOneWidget);
    expect(find.text('Awa'), findsOneWidget);
    expect(find.text('10/05/1998'), findsOneWidget);
    expect(find.text('Femme'), findsOneWidget);
    expect(find.text('+224 622 11 22 33'), findsOneWidget);
    await tapText(tester, 'Date de naissance');
    expect(find.text('Information non modifiable'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);

    // ── Langue : seulement le français et l'anglais (décision du propriétaire du 01/12/2026)
    await tapText(tester, 'Langue');
    expect(find.text('Langue de l’application'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    for (final name in ['Pular', 'Maninkakan', 'Sosoxui']) {
      expect(find.text(name), findsNothing, reason: '$name ne doit pas être proposé');
    }
    expect(find.textContaining('Bientôt disponible'), findsNothing);
    await goBack(tester);

    // ── Aide : questions fréquentes, puis une demande à l'assistance, retrouvée dans « Mes demandes »
    await scrollToText(tester, 'Aide et assistance');
    await tapText(tester, 'Aide et assistance');
    expect(find.text('Questions fréquentes'), findsOneWidget);
    await tapText(tester, 'Mon numéro de téléphone est-il visible ?');
    expect(find.textContaining('ni dans vos conversations'), findsOneWidget);
    await scrollToText(tester, 'Écrire à l’assistance');
    await tapText(tester, 'Écrire à l’assistance');
    await tester.enterText(find.byType(TextField), 'Je voudrais changer mon numéro de téléphone.');
    await tester.pump();
    await tapText(tester, 'Envoyer');
    expect(find.textContaining('Demande envoyée'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    await scrollToText(tester, 'Mes demandes');
    await tapText(tester, 'Mes demandes');
    expect(find.text('Mon compte'), findsOneWidget);
    expect(find.text('Envoyée'), findsOneWidget);
    expect(find.text('Je voudrais changer mon numéro de téléphone.'), findsOneWidget);
    await goBack(tester);
    await goBack(tester);

    // ── Documents légaux : version provisoire signalée
    await scrollToText(tester, 'Documents légaux');
    await tapText(tester, 'Documents légaux');
    expect(find.text('Règles communautaires'), findsOneWidget);
    await tapText(tester, 'Conditions d’utilisation');
    expect(find.text('Version provisoire, en attente de validation juridique.'), findsOneWidget);
  });
}
