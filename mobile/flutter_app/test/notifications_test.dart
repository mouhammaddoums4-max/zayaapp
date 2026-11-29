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
  }) async =>
      throw Exception('FORBIDDEN');
  @override
  Future<void> archiveSystemNotification(String id) async => throw Exception('FORBIDDEN');
}

void main() {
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
    final n = NotificationItem.fromJson(
        {'id': 3, 'kind': 'message', 'count': 3, 'at': '2026-11-26T08:00:00Z', 'read': false});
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

  testWidgets('historique : notifications lues, non lues et annonces système sont distinguées', (tester) async {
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
    ]);
    await tester.pumpWidget(MaterialApp(home: NotificationsScreen(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('3 nouveaux messages'), findsOneWidget);
    expect(find.text('Quelqu’un s’intéresse à votre profil'), findsOneWidget);
    expect(find.text('2 visites de votre profil'), findsOneWidget);
    expect(service.marked, 0, reason: 'les statuts restent visibles jusqu’à une action de lecture');
    expect(find.text('Non lue'), findsNWidgets(3));
    expect(find.text('Lue'), findsOneWidget);
    expect(find.text('Promotion ZAYA'), findsOneWidget);
    expect(find.text('Offre de bienvenue.'), findsOneWidget);
  });

  testWidgets('aucune notification : message clair, jamais de fausse notification', (tester) async {
    await tester.pumpWidget(MaterialApp(home: NotificationsScreen(service: _FakeNotifications(const []))));
    await tester.pumpAndSettle();
    expect(find.text('Aucune notification'), findsOneWidget);
  });
}
