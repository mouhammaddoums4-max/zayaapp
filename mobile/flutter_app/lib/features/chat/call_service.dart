import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models.dart';
import '../../data/repository.dart';

class CallAudioFocus {
  CallAudioFocus._();
  static const _channel = MethodChannel('com.zaya.app.zaya/calls');
  static final _interruptions = StreamController<bool>.broadcast();
  static final _pipModes = StreamController<bool>.broadcast();
  static bool _interrupted = false;
  static bool _inPip = false;

  static bool get interrupted => _interrupted;
  static bool get inPip => _inPip;
  static Stream<bool> get interruptions => _interruptions.stream;
  static Stream<bool> get pipModes => _pipModes.stream;

  static void reportInterruption(bool interrupted) {
    if (_interrupted == interrupted) return;
    _interrupted = interrupted;
    _interruptions.add(interrupted);
  }

  static void reportPipMode(bool inPip) {
    if (_inPip == inPip) return;
    _inPip = inPip;
    _pipModes.add(inPip);
  }

  static Future<void> setActive(bool active) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setCallAudioFocus', {'active': active});
    } on PlatformException catch (error) {
      debugPrint('ZAYA call audio focus update failed: ${error.code}');
    } on MissingPluginException {
      debugPrint('ZAYA call audio focus is unavailable on this Android build.');
    }
  }

  static Future<bool> enterPictureInPicture() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('enterPictureInPicture') ?? false;
    } on PlatformException catch (error) {
      debugPrint('ZAYA call PiP request failed: ${error.code}');
      return false;
    } on MissingPluginException {
      debugPrint('ZAYA call PiP is unavailable on this Android build.');
      return false;
    }
  }
}

/// Un appel audio ou vidéo entre deux matchs (migration 0118). Ce que chacun voit est décidé par le serveur.
class CallInvite {
  const CallInvite({
    required this.callId,
    required this.matchId,
    required this.video,
    required this.status,
    required this.incoming,
    required this.otherId,
    required this.otherName,
    this.otherPhotoPath,
    this.ringSeconds = 45,
    this.createdAt,
  });

  factory CallInvite.fromJson(Map<String, dynamic> j) => CallInvite(
    callId: j['call_id'] as String,
    matchId: j['match_id'] as String,
    video: j['call_type'] == 'video',
    status: j['status'] as String? ?? 'ringing',
    incoming: j['incoming'] == true,
    otherId: j['other_id'] as String? ?? '',
    otherName: j['other_name'] as String? ?? '',
    otherPhotoPath: j['other_photo_path'] as String?,
    ringSeconds: (j['ring_seconds'] as num?)?.toInt() ?? 45,
    createdAt: j['created_at'] == null ? null : DateTime.tryParse(j['created_at'] as String),
  );

  final String callId;
  final String matchId;
  final bool video;

  /// ringing | accepted | declined | cancelled | missed | ended
  final String status;
  final bool incoming;
  final String otherId;
  final String otherName;
  final String? otherPhotoPath;
  final int ringSeconds;
  final DateTime? createdAt;

  bool get ringing => status == 'ringing';

  /// Fin de la sonnerie, d'après l'heure du serveur ; à défaut, la durée réglée à partir de maintenant.
  DateTime ringEndsAt(DateTime now) => (createdAt?.toLocal() ?? now).add(Duration(seconds: ringSeconds));

  MatchSummary toMatch() =>
      MatchSummary(matchId: matchId, userId: otherId, displayName: otherName, photoPath: otherPhotoPath);
}

/// Résultat du lancement d'un appel : `null` quand le serveur n'a pas encore les invitations (ancienne version).
class StartedCall {
  const StartedCall({required this.callId, required this.ringSeconds});
  final String callId;
  final int ringSeconds;
}

abstract class CallService {
  Future<StartedCall?> start(String matchId, {required bool video});

  /// Détail d'un appel dont je suis participant ; sans identifiant : le dernier appel qui me sonne.
  Future<CallInvite?> details([String? callId]);
  Future<CallInvite> answer(String callId);

  /// Raccroche : annule, refuse ou termine selon l'état. Renvoie l'état final.
  Future<String?> end(String callId);
  Future<void> enableVideo(String callId);

  static CallService forRepository(ZayaRepository repo) =>
      repo.isDemo ? const NoCalls() : SupabaseCalls(Supabase.instance.client);
}

/// Mode démo : aucun appel réel.
class NoCalls implements CallService {
  const NoCalls();
  @override
  Future<StartedCall?> start(String matchId, {required bool video}) async => null;
  @override
  Future<CallInvite?> details([String? callId]) async => null;
  @override
  Future<CallInvite> answer(String callId) async => throw Exception('CALL_NOT_AVAILABLE');
  @override
  Future<String?> end(String callId) async => null;
  @override
  Future<void> enableVideo(String callId) async => throw Exception('CALL_NOT_AVAILABLE');
}

class SupabaseCalls implements CallService {
  SupabaseCalls(this._db);
  final SupabaseClient _db;

  static bool _missingFunction(Object error) =>
      error is PostgrestException && (error.code == 'PGRST202' || error.code == '42883');

  @override
  Future<StartedCall?> start(String matchId, {required bool video}) async {
    try {
      final result = Map<String, dynamic>.from(
        await _db.rpc('start_call', params: {'p_match': matchId, 'p_video': video}) as Map,
      );
      return StartedCall(
        callId: result['call_id'] as String,
        ringSeconds: (result['ring_seconds'] as num?)?.toInt() ?? 45,
      );
    } catch (error) {
      // Serveur sans la migration 0118 : l'appel se lance comme avant, sans faire sonner l'autre téléphone.
      if (_missingFunction(error)) return null;
      rethrow;
    }
  }

  @override
  Future<CallInvite?> details([String? callId]) async {
    try {
      final result = await _db.rpc('call_details', params: {'p_call': callId});
      if (result is! Map) return null;
      return CallInvite.fromJson(Map<String, dynamic>.from(result));
    } catch (error) {
      if (_missingFunction(error)) return null;
      rethrow;
    }
  }

  @override
  Future<CallInvite> answer(String callId) async =>
      CallInvite.fromJson(Map<String, dynamic>.from(await _db.rpc('answer_call', params: {'p_call': callId}) as Map));

  @override
  Future<String?> end(String callId) async {
    try {
      return await _db.rpc('end_call', params: {'p_call': callId}) as String?;
    } catch (error) {
      if (_missingFunction(error)) return null;
      rethrow;
    }
  }

  @override
  Future<void> enableVideo(String callId) async {
    await _db.rpc('enable_call_video', params: {'p_call': callId});
  }
}
