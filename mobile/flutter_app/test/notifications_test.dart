import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zaya/features/notifications/notifications_screen.dart';
import 'package:zaya/features/notifications/notifications_service.dart';

/// Historique simulé : lignes imposées par le test, lecture notée.
class _FakeNotifications implements NotificationsService {
  _FakeNotifications(this.items);
  final List<NotificationItem> items;
  int marked = 0;

  @override
  Future<List<NotificationItem>> list({int limit = 50}) async => items;
  @override
  Future<void> markAllRead() async => marked++;
  @override
  Future<void> markRead(NotificationItem item) async {}
  @override
  Future<int> unreadCount() async => items.where((i) => !i.read).fold<int>(0, (a, i) => a + i.count);
  @override
  Future<NotificationPreferences> preferences() async => NotificationPreferences.defaults();
  @override
  Future<void> savePreferences(NotificationPreferences preferences) async {}
  @override
  Future<bool> canManage() async => false;
  @override
  Future<void> publishSystemNotification({
    required String kind,
    required String title,
    required String body,
    String? targetUrl,
  }) async => throw Exception('FORBIDDEN');
  @override
  Future<void> archiveSystemNotification(String id) async => throw Exception('FORBIDDEN');
}

void main() {
  test('préférences push couvrent les notifications de compliments et d’appels', () {
    final defaults = NotificationPreferences.defaults();
    expect(defaults.categories['flower'], isTrue);
    expect(defaults.categories['call'], isTrue);
    final restored = NotificationPreferences.fromJson({
      'push_enabled': true,
      'categories': {'flower': false, 'call': false},
    });
    expect(restored.categories['flower'], isFalse);
    expect(restored.categories['call'], isFalse);
  });

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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

  test('lecture de my_notifications', () {
    final n = NotificationItem.fromJson({
      'id': 3,
      'kind': 'message',
      'count': 3,
      'at': '2026-11-26T08:00:00Z',
      'read': false,
    });
    expect(n.count, 3);
    expect(n.read, isFalse);
    expect(n.id, '3');
    final system = NotificationItem.fromJson({
      'id': '9787716d-904f-4b65-a675-a8e0e31da238',
      'kind': 'promotion',
      'count': 1,
      'at': '2026-11-26T08:00:00Z',
      'read': false,
      'system': true,
      'title': 'Offre de bienvenue',
      'body': 'Une offre ZAYA est disponible.',
      'target_url': 'https://zaya.example/promo',
    });
    expect(system.system, isTrue);
    expect(system.title, 'Offre de bienvenue');
  });

  testWidgets('historique réparti entre activité, événements et système', (tester) async {
    final now = DateTime.now();
    final service = _FakeNotifications([
      NotificationItem(id: '3', kind: 'message', count: 3, at: now.subtract(const Duration(minutes: 2))),
      NotificationItem(id: '2', kind: 'like', count: 1, at: now.subtract(const Duration(hours: 1))),
      NotificationItem(id: '1', kind: 'visit', count: 2, at: now.subtract(const Duration(days: 1)), read: true),
      NotificationItem(
        id: 'promo-1',
        kind: 'promotion',
        count: 1,
        at: now.subtract(const Duration(days: 2)),
        system: true,
        title: 'Promotion ZAYA',
        body: 'Offre de bienvenue.',
      ),
      NotificationItem(
        id: 'event-1',
        kind: 'event',
        count: 1,
        at: now.subtract(const Duration(days: 3)),
        system: true,
        title: 'Soirée ZAYA',
        body: 'Une rencontre vous attend.',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(home: NotificationsScreen(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('3 nouveaux messages.'), findsOneWidget);
    expect(find.text('Quelqu’un a aimé votre profil.'), findsOneWidget);
    expect(find.text('2 nouvelles visites.'), findsOneWidget);
    expect(find.text('Promotion ZAYA'), findsOneWidget);
    expect(find.text('Soirée ZAYA'), findsOneWidget);
    expect(find.text('Tout marquer comme lu'), findsOneWidget);
    expect(service.marked, 0);

    await tester.tap(find.textContaining('Système'));
    await tester.pumpAndSettle();
    expect(find.text('Promotion ZAYA'), findsOneWidget);
    expect(find.text('Soirée ZAYA'), findsNothing);
    expect(find.text('3 nouveaux messages.'), findsNothing);

    await tester.tap(find.textContaining('Événements'));
    await tester.pumpAndSettle();
    expect(find.text('Soirée ZAYA'), findsOneWidget);
    expect(find.text('Promotion ZAYA'), findsNothing);

    await tester.tap(find.textContaining('Activité'));
    await tester.pumpAndSettle();
    expect(find.text('3 nouveaux messages.'), findsOneWidget);
    expect(find.text('Promotion ZAYA'), findsNothing);
  });

  test('lecture de la photo et de l’état d’appel (0118)', () {
    final call = NotificationItem.fromJson({
      'id': 12,
      'kind': 'call',
      'count': 1,
      'at': '2026-12-01T08:00:00Z',
      'read': false,
      'source_name': 'Awa',
      'source_photo_path': 'u1/p0.jpg',
      'call_type': 'video',
      'call_status': 'missed',
    });
    expect(call.sourcePhotoPath, 'u1/p0.jpg');
    expect(call.callType, 'video');
    expect(call.callStatus, 'missed');
  });

  testWidgets('photo ronde de la personne avec badge du type ; pictogramme seul quand la personne est anonyme', (
    tester,
  ) async {
    final now = DateTime.now();
    final service = _FakeNotifications([
      NotificationItem(
        id: '5',
        kind: 'match',
        count: 1,
        at: now.subtract(const Duration(minutes: 1)),
        sourceName: 'Awa',
        sourcePhotoPath: 'awa/p0.jpg',
      ),
      NotificationItem(
        id: '4',
        kind: 'call',
        count: 1,
        at: now.subtract(const Duration(minutes: 3)),
        sourceName: 'Bakary',
        sourcePhotoPath: 'bakary/p0.jpg',
        callType: 'video',
        callStatus: 'missed',
      ),
      NotificationItem(id: '3', kind: 'like', count: 1, at: now.subtract(const Duration(hours: 1))),
    ]);
    final photos = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsScreen(
          service: service,
          photoBuilder: (item, size) {
            photos.add(item.sourcePhotoPath!);
            return SizedBox(key: ValueKey('photo-${item.id}'), width: size, height: size);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nouveau match avec Awa.'), findsOneWidget);
    expect(find.text('Appel manqué de Bakary'), findsOneWidget);
    expect(photos, containsAll(<String>['awa/p0.jpg', 'bakary/p0.jpg']));
    expect(find.byKey(const ValueKey('photo-5')), findsOneWidget);
    // Badge du type posé sur la photo, et pictogramme seul pour le like anonyme.
    final avatars = find.byType(NotificationAvatar);
    expect(find.descendant(of: avatars.at(0), matching: find.byIcon(Icons.diversity_1_rounded)), findsOneWidget);
    expect(find.descendant(of: avatars.at(1), matching: find.byIcon(Icons.videocam_rounded)), findsOneWidget);
    expect(find.descendant(of: avatars.at(2), matching: find.byIcon(Icons.favorite_rounded)), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-3')), findsNothing);
  });

  testWidgets('aucune notification : message clair, jamais de fausse notification', (tester) async {
    await tester.pumpWidget(MaterialApp(home: NotificationsScreen(service: _FakeNotifications(const []))));
    await tester.pumpAndSettle();
    expect(find.text('Aucune notification'), findsOneWidget);
  });
}
