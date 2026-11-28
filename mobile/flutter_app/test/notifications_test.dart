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
  Future<int> unreadCount() async => items.where((i) => !i.read).fold<int>(0, (a, i) => a + i.count);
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
    final n = NotificationItem.fromJson({'id': 3, 'kind': 'message', 'count': 3, 'at': '2026-11-26T08:00:00Z', 'read': false});
    expect(n.count, 3);
    expect(n.read, isFalse);
  });

  testWidgets('historique : textes neutres, regroupement, marqué comme lu à l’ouverture', (tester) async {
    final now = DateTime.now();
    final service = _FakeNotifications([
      NotificationItem(id: 3, kind: 'message', count: 3, at: now.subtract(const Duration(minutes: 2))),
      NotificationItem(id: 2, kind: 'like', count: 1, at: now.subtract(const Duration(hours: 1))),
      NotificationItem(id: 1, kind: 'visit', count: 2, at: now.subtract(const Duration(days: 1)), read: true),
    ]);
    await tester.pumpWidget(MaterialApp(home: NotificationsScreen(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('3 nouveaux messages'), findsOneWidget);
    expect(find.text('Quelqu’un s’intéresse à votre profil'), findsOneWidget);
    expect(find.text('2 visites de votre profil'), findsOneWidget);
    expect(service.marked, 1, reason: 'ouvrir l’écran marque tout comme lu');
  });

  testWidgets('aucune notification : message clair, jamais de fausse notification', (tester) async {
    await tester.pumpWidget(MaterialApp(home: NotificationsScreen(service: _FakeNotifications(const []))));
    await tester.pumpAndSettle();
    expect(find.text('Aucune notification'), findsOneWidget);
  });
}
