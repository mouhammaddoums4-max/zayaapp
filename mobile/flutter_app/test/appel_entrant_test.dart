import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zaya/features/chat/call_service.dart';
import 'package:zaya/features/chat/incoming_call_screen.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    await GoogleFonts.pendingFonts([
      GoogleFonts.inter(fontWeight: FontWeight.w500),
      GoogleFonts.inter(fontWeight: FontWeight.w600),
      GoogleFonts.sora(fontWeight: FontWeight.w700),
    ]);
  });

  final now = DateTime(2026, 12, 1, 10);
  CallInvite invite({bool video = true}) => CallInvite(
        callId: 'c1',
        matchId: 'm1',
        video: video,
        status: 'ringing',
        incoming: true,
        otherId: 'u1',
        otherName: 'Awa',
        ringSeconds: 45,
        createdAt: now,
      );

  test('lecture de call_details', () {
    final parsed = CallInvite.fromJson({
      'call_id': 'c1',
      'match_id': 'm1',
      'call_type': 'audio',
      'status': 'ringing',
      'incoming': true,
      'other_id': 'u1',
      'other_name': 'Awa',
      'other_photo_path': 'u1/p0.jpg',
      'ring_seconds': 30,
      'created_at': '2026-12-01T10:00:00Z',
    });
    expect(parsed.video, isFalse);
    expect(parsed.ringing, isTrue);
    expect(parsed.toMatch().displayName, 'Awa');
    expect(parsed.toMatch().photoPath, 'u1/p0.jpg');
    expect(parsed.ringEndsAt(DateTime.now()), DateTime.utc(2026, 12, 1, 10, 0, 30).toLocal());
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('appel vidéo entrant : nom, type d’appel, Répondre et Refuser', (tester) async {
    var accepted = 0;
    var declined = 0;
    await open(
      tester,
      IncomingCallScreen(
        invite: invite(),
        now: () => now,
        onAccept: () async => accepted++,
        onDecline: () async => declined++,
      ),
    );
    expect(find.text('Awa'), findsOneWidget);
    expect(find.text('Appel vidéo entrant'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.videocam_rounded).last);
    await tester.pump();
    await tester.pump();
    expect(accepted, 1);
    await tester.tap(find.text('Refuser'));
    await tester.pump();
    expect(declined, 1);
  });

  testWidgets('l’écran se ferme quand l’appelant raccroche', (tester) async {
    final updates = StreamController<CallInvite?>.broadcast();
    addTearDown(updates.close);
    await open(
      tester,
      IncomingCallScreen(
        invite: invite(video: false),
        now: () => now,
        updates: updates.stream,
        onAccept: () async {},
        onDecline: () async {},
      ),
    );
    expect(find.text('Appel audio entrant'), findsOneWidget);
    updates.add(const CallInvite(
      callId: 'c1',
      matchId: 'm1',
      video: false,
      status: 'cancelled',
      incoming: true,
      otherId: 'u1',
      otherName: 'Awa',
    ));
    await tester.pumpAndSettle();
    expect(find.byType(IncomingCallScreen), findsNothing);
  });

  testWidgets('sans réponse, l’écran se ferme à la fin de la sonnerie', (tester) async {
    await open(
      tester,
      IncomingCallScreen(
        invite: invite(),
        now: () => now.add(const Duration(seconds: 40)),
        onAccept: () async {},
        onDecline: () async {},
      ),
    );
    expect(find.byType(IncomingCallScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byType(IncomingCallScreen), findsNothing);
  });
}
