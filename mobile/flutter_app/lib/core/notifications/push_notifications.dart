import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Enregistrement FCM Android. L'affichage des messages et de leurs bulles est assuré par le service Android natif.
class PushNotifications with WidgetsBindingObserver {
  PushNotifications._();
  static final instance = PushNotifications._();

  SupabaseClient? _db;
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<String>? _tokenSubscription;
  bool _ready = false;
  bool _starting = false;

  /// Une inscription demandée pendant qu'une autre est en cours (changement de compte, retour au premier plan)
  /// est rejouée à la fin : le téléphone ne reste jamais attaché au compte précédent.
  bool _resyncRequested = false;
  String? _registeredUserId;
  String? _registeredToken;

  static bool get _supportedMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<void> _ensureFirebase() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  }

  /// État système des notifications. `null` signifie que le contrôle n'est pas disponible sur cette plateforme.
  static Future<bool?> notificationPermissionAllowed() async {
    if (!_supportedMobile) return null;
    try {
      await _ensureFirebase();
      final status = await FirebaseMessaging.instance.getNotificationSettings();
      return status.authorizationStatus == AuthorizationStatus.authorized ||
          status.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return null;
    }
  }

  /// Demande l'autorisation après une action volontaire du membre et enregistre son jeton si elle est accordée.
  static Future<bool?> requestPermissionFromUser() async {
    if (!_supportedMobile) return null;
    try {
      await _ensureFirebase();
      final settings = await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (allowed) {
        final service = instance;
        service._ready = true;
        service._listenForTokenRefresh();
        await service._syncToken();
      }
      return allowed;
    } catch (error) {
      debugPrint('ZAYA push permission request failed (${error.runtimeType}).');
      return null;
    }
  }

  /// Démarre FCM uniquement pour l'application connectée, jamais en mode démo.
  Future<void> attach(SupabaseClient db) async {
    if (!_supportedMobile || _authSubscription != null) return;
    _db = db;
    WidgetsBinding.instance.addObserver(this);
    _authSubscription = db.auth.onAuthStateChange.listen((_) {
      if (db.auth.currentUser == null) {
        _registeredUserId = null;
        _registeredToken = null;
        return;
      }
      if (_ready) {
        unawaited(_syncToken());
      } else {
        unawaited(_enableForSignedInUser());
      }
    });
    if (db.auth.currentUser != null) await _enableForSignedInUser();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _db?.auth.currentUser != null) {
      // Re-tente l'inscription après une reprise réseau ou un retour depuis les réglages Android.
      unawaited(_syncToken());
    }
  }

  void _listenForTokenRefresh() {
    _tokenSubscription ??= FirebaseMessaging.instance.onTokenRefresh.listen(
      (token) => unawaited(_saveToken(token)),
      onError: (Object error) => debugPrint('ZAYA FCM token refresh failed (${error.runtimeType}).'),
    );
  }

  Future<void> _enableForSignedInUser() async {
    final db = _db;
    final userId = db?.auth.currentUser?.id;
    if (db == null || userId == null) return;
    if (_starting) {
      _resyncRequested = true;
      return;
    }
    if (_ready) return _syncToken();
    _starting = true;
    try {
      await _ensureFirebase();
      final permission = await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
      if (permission.authorizationStatus == AuthorizationStatus.authorized ||
          permission.authorizationStatus == AuthorizationStatus.provisional) {
        _ready = true;
        _listenForTokenRefresh();
        await _saveToken(await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 20)));
      } else {
        _ready = false;
      }
    } catch (error) {
      // Une panne de notifications ne doit jamais empêcher l'ouverture de l'application.
      debugPrint('ZAYA push initialization failed (${error.runtimeType}).');
    } finally {
      _finishRun();
    }
  }

  /// Répare aussi l'inscription au démarrage de session et à chaque retour au premier plan.
  Future<void> _syncToken() async {
    final db = _db;
    if (db == null || db.auth.currentUser == null) return;
    if (_starting) {
      _resyncRequested = true;
      return;
    }
    _starting = true;
    try {
      await _ensureFirebase();
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      _ready = allowed;
      if (!allowed) return;
      _listenForTokenRefresh();
      final token = await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 20));
      await _saveToken(token);
    } catch (error) {
      // L'échec réseau est réessayé à la prochaine reprise de l'application.
      debugPrint('ZAYA push token sync failed (${error.runtimeType}).');
    } finally {
      _finishRun();
    }
  }

  void _finishRun() {
    _starting = false;
    if (!_resyncRequested) return;
    _resyncRequested = false;
    if (_db?.auth.currentUser != null) unawaited(_syncToken());
  }

  Future<void> _saveToken(String? token) async {
    final db = _db;
    final userId = db?.auth.currentUser?.id;
    if (db == null || token == null || userId == null) return;
    if (_registeredUserId == userId && _registeredToken == token) return;
    try {
      await db
          .rpc('register_push_token', params: {'p_token': token, 'p_platform': Platform.isIOS ? 'ios' : 'android'})
          .timeout(const Duration(seconds: 15));
      _registeredUserId = userId;
      _registeredToken = token;
      // Compte changé pendant l'envoi : le jeton est aussitôt rattaché au compte maintenant connecté.
      final current = db.auth.currentUser?.id;
      if (current != null && current != userId) _resyncRequested = true;
    } catch (error) {
      // Les notifications restent facultatives si la migration serveur n'est pas encore appliquée.
      debugPrint('ZAYA push token registration failed (${error.runtimeType}).');
    }
  }

  /// Retire le jeton avant la déconnexion pour qu'un autre membre du téléphone ne reçoive pas ses alertes.
  Future<void> unregisterCurrentDevice(SupabaseClient db) async {
    if (!_ready) return;
    try {
      final token = await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 2));
      if (token != null) {
        await db.rpc('unregister_push_token', params: {'p_token': token}).timeout(const Duration(seconds: 2));
        _registeredUserId = null;
        _registeredToken = null;
      }
    } catch (_) {
      // La déconnexion continue même si Firebase est indisponible.
    }
  }
}
