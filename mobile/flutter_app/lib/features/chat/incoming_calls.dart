import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/widgets.dart';
import 'call_service.dart';
import 'chat_screen.dart';
import 'incoming_call_screen.dart';
import 'livekit_call_screen.dart';

/// Appels entrants : ouvre l'écran de réponse quand un appel arrive (application ouverte, alerte touchée ou
/// bouton « Répondre » / « Refuser » de l'alerte Android), puis l'écran d'appel une fois décroché.
class IncomingCalls {
  IncomingCalls._();
  static final instance = IncomingCalls._();

  static const _channel = MethodChannel('com.zaya.app.zaya/calls');

  Session? _session;
  GlobalKey<NavigatorState>? _navigator;
  StreamSubscription<String>? _signals;
  final StreamController<CallInvite?> _updates = StreamController<CallInvite?>.broadcast();
  Route<void>? _incomingRoute;
  String? _incomingCallId;
  bool _nativeDrained = false;

  /// Changements d'état des appels (signal « call_update ») : l'écran d'appel en cours s'y abonne.
  Stream<CallInvite?> get updates => _updates.stream;

  static bool get _android => !kIsWeb && Platform.isAndroid;

  CallService get _service => CallService.forRepository(_session!.repo);

  void attach(Session session, GlobalKey<NavigatorState> navigator) {
    if (_session != null) return;
    _session = session;
    _navigator = navigator;
    _signals = session.signals.listen(_onSignal);
    if (_android) _channel.setMethodCallHandler(_onNativeCall);
    session.addListener(_onSessionChanged);
    _onSessionChanged();
  }

  /// Détache la session (fermeture de l'application, tests).
  void detach() {
    _signals?.cancel();
    _signals = null;
    _session?.removeListener(_onSessionChanged);
    _session = null;
    _navigator = null;
    _incomingRoute = null;
    _incomingCallId = null;
    _nativeDrained = false;
    if (_android) _channel.setMethodCallHandler(null);
  }

  bool get _ready {
    final session = _session;
    return session != null &&
        !session.loading &&
        session.me != null &&
        session.me!.status != 'draft' &&
        !session.repo.isDemo;
  }

  /// Après la connexion : appel touché depuis l'alerte pendant que l'application était fermée, refus en attente.
  void _onSessionChanged() {
    if (!_ready) {
      _nativeDrained = false;
      return;
    }
    if (_nativeDrained || !_android) return;
    _nativeDrained = true;
    unawaited(_drainNative());
  }

  Future<void> _drainNative() async {
    try {
      final declines = await _channel.invokeListMethod<String>('takePendingDeclines') ?? const <String>[];
      for (final callId in declines) {
        await _decline(callId, notify: false);
      }
      final pending = await _channel.invokeMapMethod<String, dynamic>('getPendingCall');
      if (pending != null) await _openPayload(pending);
    } catch (_) {
      // Version Android sans ce canal : les appels restent joignables depuis l'application ouverte.
    }
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    final args = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : const <String, dynamic>{};
    switch (call.method) {
      case 'openCall':
        if (_ready) await _openPayload(args);
      case 'declineCall':
        final callId = args['call_id'];
        if (callId is String && _ready) await _decline(callId);
      case 'audioInterruption':
        final interrupted = args['interrupted'];
        if (interrupted is bool) CallAudioFocus.reportInterruption(interrupted);
      case 'pipModeChanged':
        final inPip = args['in_pip'];
        if (inPip is bool) CallAudioFocus.reportPipMode(inPip);
    }
    return null;
  }

  Future<void> _openPayload(Map<String, dynamic> payload) async {
    final callId = payload['call_id'];
    if (callId is! String) return;
    if (payload['action'] == 'accept') {
      await _accept(callId);
    } else {
      await _showIncoming(callId: callId, fromNotification: true);
    }
  }

  Future<void> _onSignal(String kind) async {
    if (!_ready) return;
    if (kind == 'call') {
      await _showIncoming();
    } else if (kind == 'call_update') {
      final callId = _incomingCallId;
      CallInvite? invite;
      try {
        if (callId != null) invite = await _service.details(callId);
      } catch (_) {
        invite = null;
      }
      if (!_updates.isClosed) _updates.add(invite);
    }
  }

  /// Écran de réponse pour un appel qui sonne encore (le dernier reçu si aucun identifiant n'est donné).
  Future<void> _showIncoming({String? callId, bool fromNotification = false}) async {
    final navigator = _navigator?.currentState;
    if (navigator == null) return;
    CallInvite? invite;
    try {
      invite = await _service.details(callId);
    } catch (_) {
      invite = null;
    }
    if (invite == null || !invite.incoming || !invite.ringing) {
      if (fromNotification && callId != null) {
        await _cancelNotification(callId);
        final context = _navigator?.currentContext;
        if (context != null && context.mounted) showZayaSnack(context, context.s.callUnavailable);
      }
      return;
    }
    if (_incomingCallId == invite.callId) return;
    final previous = _incomingRoute;
    if (previous != null && previous.isActive) navigator.removeRoute(previous);
    final current = invite;
    final route = zRoute<void>(
      IncomingCallScreen(
        invite: current,
        updates: updates,
        onAccept: () => _accept(current.callId),
        onDecline: () => _decline(current.callId),
      ),
    );
    _incomingRoute = route;
    _incomingCallId = current.callId;
    ZMotion.markScreenChange();
    await navigator.push(route);
    if (identical(_incomingRoute, route)) {
      _incomingRoute = null;
      _incomingCallId = null;
    }
  }

  void _closeIncoming(String callId) {
    final route = _incomingRoute;
    if (route != null && route.isActive && _incomingCallId == callId) {
      _navigator?.currentState?.removeRoute(route);
    }
    if (_incomingCallId == callId) {
      _incomingRoute = null;
      _incomingCallId = null;
    }
  }

  Future<void> _accept(String callId) async {
    await _cancelNotification(callId);
    final navigator = _navigator?.currentState;
    try {
      final invite = await _service.answer(callId);
      _closeIncoming(callId);
      if (navigator == null || !navigator.mounted) return;
      await navigator.push(
        liveCallRoute(LiveKitCallScreen(match: invite.toMatch(), video: invite.video, callId: invite.callId)),
      );
    } catch (_) {
      _closeIncoming(callId);
      final context = _navigator?.currentContext;
      if (context != null && context.mounted) showZayaSnack(context, context.s.callUnavailable, error: true);
    }
  }

  Future<void> _decline(String callId, {bool notify = true}) async {
    await _cancelNotification(callId);
    _closeIncoming(callId);
    try {
      await _service.end(callId);
    } catch (_) {
      // Sans réseau, l'appel devient « manqué » côté serveur à la fin de la sonnerie.
    }
  }

  Future<void> _cancelNotification(String callId) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('cancelCallNotification', {'call_id': callId});
    } catch (_) {
      // Aucune alerte à retirer.
    }
  }

  /// Ligne d'appel du centre de notifications : l'appel s'il sonne encore, sinon la conversation pour rappeler.
  Future<void> openFromHistory(BuildContext context, String callId) async {
    CallInvite? invite;
    try {
      invite = await CallService.forRepository(Session.read(context).repo).details(callId);
    } catch (_) {
      invite = null;
    }
    if (!context.mounted) return;
    if (invite == null) {
      showZayaSnack(context, context.s.callUnavailable);
      return;
    }
    if (invite.incoming && invite.ringing && _session != null) {
      await _showIncoming(callId: callId);
      return;
    }
    final match = invite.toMatch();
    final session = Session.read(context);
    final known = (session.matchesCache ?? const []).where((m) => m.matchId == match.matchId).firstOrNull;
    await Navigator.of(context).push(zRoute<void>(ChatScreen(match: known ?? match)));
  }
}
