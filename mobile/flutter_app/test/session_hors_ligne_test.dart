import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zaya/app.dart';
import 'package:zaya/data/demo_repository.dart';
import 'package:zaya/data/models.dart';

/// Réseau coupé « silencieux » : la requête du profil ne répond jamais (elle n'échoue pas), comme sur une
/// connexion mobile qui vient de tomber. Le profil en cache local reste lisible.
class _ReseauMuet extends DemoRepository {
  bool reseauCoupe = false;
  final _enAttente = <Completer<MyProfile?>>[];

  @override
  Future<MyProfile?> loadMyProfile() {
    if (!reseauCoupe) return super.loadMyProfile();
    final attente = Completer<MyProfile?>();
    _enAttente.add(attente);
    return attente.future;
  }

  /// Le réseau revient : les requêtes restées en suspens aboutissent.
  Future<void> retourDuReseau() async {
    reseauCoupe = false;
    final profil = await super.loadMyProfile();
    for (final attente in _enAttente) {
      attente.complete(profil);
    }
    _enAttente.clear();
  }
}

Future<_ReseauMuet> _membreInscrit() async {
  final repo = _ReseauMuet();
  await repo.verifyOtp('+224622112233', DemoRepository.demoOtp);
  await repo.saveOnboarding(OnboardingDraft()
    ..displayName = 'Awa'
    ..birthDate = DateTime(1998, 5, 10)
    ..gender = 'femme'
    ..cityId = 4
    ..horizon = 'soon'
    ..ageMin = 18
    ..ageMax = 60);
  return repo;
}

void main() {
  // Constat du propriétaire (09/12/2026) : « l'application se déconnecte lorsque la connexion internet se coupe ».
  testWidgets('démarrage sans réseau : la session reste ouverte avec le dernier profil connu', (tester) async {
    final repo = await _membreInscrit();
    expect(repo.isSignedIn, isTrue);
    repo.reseauCoupe = true;

    final session = Session(repo);
    final demarrage = session.start();
    await tester.pump(const Duration(seconds: 9)); // au-delà du délai de 8 s du démarrage
    await demarrage;

    expect(session.loading, isFalse);
    expect(session.me, isNotNull, reason: "sans profil, l'accueil afficherait l'écran de connexion");
    expect(session.me!.displayName, 'Awa');
    expect(session.offline, isTrue, reason: 'le bandeau « hors ligne » remplace la déconnexion');
    expect(repo.isSignedIn, isTrue, reason: 'la session locale ne doit jamais être fermée par une panne réseau');

    // Le réseau revient : le profil frais remplace le cache et l'état « hors ligne » disparaît.
    await repo.retourDuReseau();
    await tester.pump();
    await tester.pump();
    expect(session.offline, isFalse);
    expect(session.me, isNotNull);

    session.dispose();
  });

  testWidgets('démarrage avec réseau : aucun état hors ligne', (tester) async {
    final repo = await _membreInscrit();
    final session = Session(repo);
    await session.start();
    expect(session.me, isNotNull);
    expect(session.offline, isFalse);
    session.dispose();
  });
}
