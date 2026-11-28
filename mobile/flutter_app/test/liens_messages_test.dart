import 'package:flutter_test/flutter_test.dart';
import 'package:zaya/core/content_rules.dart';
import 'package:zaya/data/demo_repository.dart';
import 'package:zaya/data/models.dart';

/// Mêmes exemples que les tests serveur de `contains_link` (supabase/tests/securite_tests.mjs, migration 0051).
void main() {
  test('liens détectés : protocole, www, domaines, raccourcisseurs, chemins, écritures détournées', () {
    for (final t in [
      'Regarde https://exemple.org/page', 'http://192.168.1.10:8080', 'Va sur www.monsite.gn',
      'Clique sur WWW . arnaque . com', 'mon-site.com', 'Profil sur facebook.com/awa.diallo',
      'bit.ly/3xYz', 'Écris-moi sur wa.me/224620000000', 'zaya.app', 'boutique.shop', 'intent://scan',
      'monsite.gn/inscription', 'site . com', 'arnaque point com', 'cadeau.online',
    ]) {
      expect(containsLink(t), isTrue, reason: t);
    }
  });

  test('mode démo : un message ou une modification contenant un lien est bloqué, avec un libellé clair', () async {
    final repo = DemoRepository();
    await repo.verifyOtp('+224622556677', DemoRepository.demoOtp);
    await repo.saveOnboarding(OnboardingDraft()
      ..displayName = 'Aminata'
      ..birthDate = DateTime(1997, 3, 3)
      ..gender = 'femme'
      ..cityId = 4
      ..horizon = 'soon');
    final match = (await repo.matches()).first;
    final r = await repo.sendMessage(match.matchId, 'Regarde www.exemple.com');
    expect(r.blockedCategory, 'link');
    expect(blockedCategoryLabels['link'], contains('liens'));
    expect((await repo.sendMessage(match.matchId, 'Bonjour, comment vas-tu ?')).blockedCategory, isNull);
  });

  test('phrases ordinaires acceptées : fins de phrase, e-mails, abréviations, nombres', () {
    for (final t in [
      'Bonjour, comment vas-tu ?', 'C’est bon. Top !', 'Merci. Info du jour : il pleut.', 'ok.Ma sœur arrive',
      'Bien.Me voilà', 'M.Diallo et Dr.Bah', 'Mon e-mail : awa.diallo@gmail.com', 'Il coûte 2.500.000 GNF',
      'Rendez-vous à 14h.30', 'etc. Comment allez-vous ?', 'Je suis à Conakry. Comment ça va ?',
    ]) {
      expect(containsLink(t), isFalse, reason: t);
    }
  });
}
