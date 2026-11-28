import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Enregistrement FCM Android. L'affichage des messages et de leurs bulles est assuré par le service Android natif.
class PushNotifications {
  PushNotifications._();
  static final instance = PushNotifications._();

  SupabaseClient? _db;
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<String>? _tokenSubscription;
  bool _ready = false;
  bool _starting = false;

  /// Démarre FCM uniquement pour l'application connectée, jamais en mode démo.
  Future<void> attach(SupabaseClient db) async {
    if (!Platform.isAndroid || _authSubscription != null) return;
    _db = db;
    _authSubscription = db.auth.onAuthStateChange.listen((_) {
      if (db.auth.currentUser == null) return;
      if (_ready) {
        unawaited(FirebaseMessaging.instance.getToken().then(_saveToken));
      } else {
        unawaited(_enableForSignedInUser());
      }
    });
    if (db.auth.currentUser != null) await _enableForSignedInUser();
  }

  Future<void> _enableForSignedInUser() async {
    final db = _db;
    final userId = db?.auth.currentUser?.id;
    if (db == null || userId == null || _ready || _starting) return;
    _starting = true;
    try {
      await Firebase.initializeApp();
      final permission = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (permission.authorizationStatus == AuthorizationStatus.authorized ||
          permission.authorizationStatus == AuthorizationStatus.provisional) {
        _ready = true;
        _tokenSubscription ??= FirebaseMessaging.instance.onTokenRefresh.listen(_saveToken);
        await _saveToken(await FirebaseMessaging.instance.getToken());
      }
    } catch (error) {
      // Une panne de notifications ne doit jamais empêcher l'ouverture de l'application.
      debugPrint('ZAYA push initialization failed (${error.runtimeType}).');
    } finally {
      _starting = false;
    }
  }

  Future<void> _saveToken(String? token) async {
    final db = _db;
    final userId = db?.auth.currentUser?.id;
    if (db == null || token == null || userId == null) return;
    try {
      await db.rpc('register_push_token', params: {'p_token': token, 'p_platform': 'android'});
    } catch (error) {
      // Les notifications restent facultatives si la migration serveur n'est pas encore appliquée.
      debugPrint('ZAYA push token registration failed (${error.runtimeType}).');
    }
  }

  /// Retire le jeton avant la déconnexion pour qu'un autre membre du téléphone ne reçoive pas ses alertes.
  Future<void> unregisterCurrentDevice(SupabaseClient db) async {
    if (!_ready) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await db.rpc('unregister_push_token', params: {'p_token': token});
    } catch (_) {
      // La déconnexion continue même si Firebase est indisponible.
    }
  }
}
