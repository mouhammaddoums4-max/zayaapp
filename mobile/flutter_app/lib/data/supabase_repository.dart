import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/notifications/push_notifications.dart';
import 'models.dart';
import 'repository.dart';

/// Backend réel. L'application n'utilise que la clé `anon` : toutes les règles
/// (quota, match réciproque, blocage, filtre des messages, Premium) sont appliquées par le serveur.
class SupabaseRepository implements ZayaRepository, QuickDiscoveryRepository {
  SupabaseRepository(this._db);
  final SupabaseClient _db;
  final Map<String, RealtimeChannel> _typingChannels = <String, RealtimeChannel>{};

  @override
  bool get isDemo => false;
  @override
  bool get isSignedIn => _db.auth.currentUser != null;
  @override
  String? get userId => _db.auth.currentUser?.id;

  @override
  String? get phoneNumber {
    final phone = _db.auth.currentUser?.phone;
    return phone == null || phone.isEmpty ? null : phone;
  }

  /// La RLS ne renvoie que les clés publiques de `app_config`.
  @override
  Future<Map<String, Object?>> publicConfig() async {
    final rows = await _db.from('app_config').select('key, value');
    final config = {for (final r in rows) r['key'] as String: r['value']};
    try {
      final plans = await _db
          .from('premium_plans')
          .select('code, name_fr, name_en, duration_days, price_gnf, position')
          .eq('active', true)
          .order('position');
      config['premium_plans'] = plans;
    } catch (_) {
      config['premium_plans'] = const <Map<String, Object?>>[];
    }
    return config;
  }

  String get _uid {
    final id = userId;
    if (id == null) throw Exception('Vous devez être connecté.');
    return id;
  }

  /// Appel sans attente du résultat (statistiques, marqueurs) : un échec ne doit pas gêner l'utilisateur.
  void _fireAndForget(String function, [Map<String, dynamic>? params]) {
    _db.rpc(function, params: params).then((_) {}, onError: (_) {});
  }

  List<String> _strings(Object? value) => List<String>.from(value as List? ?? const <String>[]);

  // ── Authentification
  @override
  Future<void> requestOtp(String phone) => _db.auth.signInWithOtp(phone: phone);

  @override
  Future<void> verifyOtp(String phone, String code) async {
    await _db.auth.verifyOTP(phone: phone, token: code, type: OtpType.sms);
  }

  @override
  Future<void> beginPhoneChange(String newPhone) async {
    if (_db.auth.currentUser == null) throw Exception('NOT_AUTHENTICATED');
    await _db.auth.updateUser(UserAttributes(phone: newPhone));
  }

  @override
  Future<void> verifyPhoneChange(String newPhone, String code) async {
    await _db.auth.verifyOTP(phone: newPhone, token: code, type: OtpType.phoneChange);
  }

  @override
  Future<String> phoneStatus(String phone) async =>
      (await _db.rpc('pin_phone_status', params: {'p_phone': phone})) as String;

  @override
  Future<PinLoginResult> signInWithPin(String phone, String pin) async {
    final res = await _db.functions.invoke('pin-login', body: {'phone': phone, 'pin': pin});
    final r = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
    final status = (r['status'] as String?) ?? 'error';
    if (status == 'ok') {
      // Jetons fournis par la fonction « pin-login » : la session est installée comme après une connexion normale.
      await _db.auth.setSession(r['refresh_token'] as String);
      return PinLoginResult('ok', mustChange: r['must_change'] == true);
    }
    return PinLoginResult(
      status,
      remaining: (r['remaining'] as num?)?.toInt(),
      lockedUntil: r['until'] == null ? null : DateTime.tryParse(r['until'] as String),
    );
  }

  @override
  Future<({bool hasPin, bool mustChange})> myPinStatus() async {
    final r = Map<String, dynamic>.from(await _db.rpc('my_pin_status') as Map);
    return (hasPin: r['has_pin'] == true, mustChange: r['must_change'] == true);
  }

  @override
  Future<void> setPin(String pin) async => _db.rpc('set_my_pin', params: {'p_pin': pin});

  @override
  Future<void> changePin(String oldPin, String newPin) async =>
      _db.rpc('change_my_pin', params: {'p_old': oldPin, 'p_new': newPin});

  @override
  Future<void> resetPin(String newPin) async => _db.rpc('reset_my_pin', params: {'p_new': newPin});

  @override
  Future<void> signOut() async {
    await PushNotifications.instance.unregisterCurrentDevice(_db);
    await _clearCachedProfile();
    // Une déconnexion locale doit fonctionner même si le téléphone est hors ligne.
    await _db.auth.signOut(scope: SignOutScope.local);
  }

  @override
  Future<List<AuthDeviceSession>> authDeviceSessions() async {
    final rows = await _db.rpc('my_auth_device_sessions') as List;
    return [for (final row in rows) AuthDeviceSession.fromRow(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<void> updateMyDevicePresence({required String deviceLabel, required String? city}) async {
    await _db.rpc('update_my_device_presence', params: {'p_device_label': deviceLabel, 'p_city': city});
  }

  @override
  Future<void> signOutOtherDevices() async {
    await _db.auth.signOut(scope: SignOutScope.others);
  }

  // ── Mon profil
  @override
  Future<List<City>> cities() async {
    final rows = await _db.from('cities').select('id, name').eq('country_code', 'GN').order('name');
    return [for (final r in rows) City((r['id'] as num).toInt(), r['name'] as String)];
  }

  @override
  Future<List<Country>> countries() async {
    final rows = await _db.from('countries').select('code, name_fr, name_en').order('name_fr');
    return [for (final r in rows) Country(r['code'] as String, r['name_fr'] as String, r['name_en'] as String)];
  }

  /// Seules les professions actives sont lisibles (RLS `professions_read`).
  @override
  Future<List<Profession>> professions() async {
    final rows = await _db.from('professions').select('id, label_fr, label_en').order('label_fr');
    return [
      for (final r in rows)
        Profession((r['id'] as num).toInt(), r['label_fr'] as String, labelEn: r['label_en'] as String?),
    ];
  }

  @override
  Future<List<EducationLevel>> educationLevels() async {
    final rows = await _db.from('education_levels').select('key, label_fr, label_en').order('position');
    return [
      for (final r in rows)
        EducationLevel(r['key'] as String, r['label_fr'] as String, labelEn: r['label_en'] as String?),
    ];
  }

  @override
  Future<MyProfile?> loadMyProfile() async {
    final uid = userId;
    if (uid == null) return null;
    final row = await _db.from('profiles').select('*, cities(name)').eq('id', uid).maybeSingle();
    if (row == null || row['display_name'] == null) return null;
    // Ces lectures enrichissent le profil mais ne doivent pas empêcher l'accès
    // au compte si une migration annexe manque ou si une table secondaire est
    // momentanément indisponible sur l'environnement connecté.
    var premium = false;
    try {
      premium = await _db.rpc('is_premium', params: {'p_user': uid}) == true;
    } catch (_) {}
    List<dynamic> photos = const [];
    try {
      photos = await _db.from('profile_photos').select('storage_path').eq('user_id', uid).order('position');
    } catch (_) {}
    Map<String, dynamic>? deletion;
    try {
      final value = await _db
          .from('account_deletion_requests')
          .select('scheduled_for')
          .eq('user_id', uid)
          .maybeSingle();
      if (value != null) deletion = Map<String, dynamic>.from(value);
    } catch (_) {}
    String? contactEmail;
    try {
      contactEmail = await _loadContactEmail(uid);
    } catch (_) {}
    _fireAndForget('touch_last_active');

    final birth = row['birth_date'] == null ? null : DateTime.parse(row['birth_date'] as String);
    final city = row['cities'];
    final profile = MyProfile(
      id: uid,
      displayName: row['display_name'] as String,
      status: row['status'] as String,
      verificationStatus: row['verification_status'] as String,
      contactEmail: contactEmail,
      isPhoneVerified: row['is_phone_verified'] == true,
      isPremium: premium,
      presenceCheckedAt: row['presence_checked_at'] == null
          ? null
          : DateTime.tryParse(row['presence_checked_at'] as String),
      age: birth == null ? null : ageFrom(birth),
      city: city is Map ? city['name'] as String? : null,
      bio: row['bio'] as String?,
      horizon: row['marriage_horizon'] as String?,
      maritalStatus: row['marital_status'] as String?,
      languages: _strings(row['languages']),
      interests: _strings(row['interests']),
      incognito: row['incognito'] == true,
      discreetBrowsing: row['discreet_browsing'] == true,
      showOnline: row['show_online'] != false,
      photoCount: photos.length,
      mainPhotoPath: photos.isEmpty ? null : photos.first['storage_path'] as String?,
      deletionScheduledFor: deletion == null ? null : DateTime.parse(deletion['scheduled_for'] as String),
      birthDate: birth,
      gender: row['gender'] as String?,
      educationKey: row['education_key'] as String?,
      childrenCount: (row['children_count'] as num?)?.toInt(),
      marriageGetToKnowTiming: row['marriage_get_to_know_timing'] as String?,
      marriageFamilyInvolvement: row['marriage_family_involvement'] as String?,
      marriagePlanTiming: row['marriage_plan_timing'] as String?,
      marriageIntentionNote: row['marriage_intention_note'] as String?,
    );
    unawaited(_cacheMyProfile(uid, profile));
    return profile;
  }

  static const _profileCacheKey = 'zaya.cached_profile';

  Future<void> _cacheMyProfile(String uid, MyProfile profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_profileCacheKey, jsonEncode({'uid': uid, 'profile': profile.toJson()}));
    } catch (_) {
      // Un cache local indisponible n'empêche pas l'utilisation en ligne.
    }
  }

  @override
  Future<MyProfile?> cachedMyProfile() async {
    final uid = userId;
    if (uid == null) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_profileCacheKey);
      if (raw == null) return null;
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      // Le cache n'est servi qu'au titulaire de la session locale en cours.
      if (data['uid'] != uid) return null;
      return MyProfile.fromJson(Map<String, dynamic>.from(data['profile'] as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearCachedProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_profileCacheKey);
    } catch (_) {}
  }

  Future<String?> _loadContactEmail(String uid) async {
    try {
      final row = await _db.from('profile_contact_details').select('email').eq('user_id', uid).maybeSingle();
      return row?['email'] as String?;
    } on PostgrestException catch (error) {
      // Migration 0129 is optional until applied to the connected environment.
      if (error.code == '42P01' || error.code == 'PGRST205') return null;
      rethrow;
    }
  }

  @override
  Future<String> completeOnboarding() async {
    final result = Map<String, dynamic>.from(await _db.rpc('complete_onboarding') as Map);
    return result['status'] as String? ?? 'incomplete';
  }

  String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Future<void> saveOnboarding(OnboardingDraft d) async {
    final uid = _uid;
    await _db.rpc('assert_signup_profile_available');
    final birth = d.birthDate;
    if (birth == null || !isAdult(birth)) throw Exception('ZAYA est réservé aux personnes de 18 ans et plus.');
    if (!isValidOptionalContactEmail(d.contactEmail)) {
      throw Exception('Saisissez une adresse e-mail valide ou laissez le champ vide.');
    }
    final bio = d.bio.trim();
    await _db.from('profiles').upsert({
      'id': uid,
      'display_name': d.displayName.trim(),
      'birth_date': _date(birth),
      'gender': d.gender,
      'seeking_gender': d.gender == 'femme' ? 'homme' : 'femme',
      'country_code': 'GN',
      'city_id': d.cityId,
      'marital_status': d.maritalStatus,
      'nationality_code': d.nationalityCode,
      'profession_id': d.professionId,
      'profession_other': d.professionId == null && d.professionOther.trim().isNotEmpty
          ? d.professionOther.trim()
          : null,
      'marriage_horizon': d.horizon,
      // Facultatifs (0052) : le serveur recopie le libellé du niveau d'études pour l'affichage.
      'education_key': d.educationKey,
      'children_count': d.childrenCount,
      'bio': bio.isEmpty ? null : bio,
    });

    final contactEmail = d.contactEmail.trim().toLowerCase();
    await _db.rpc('set_my_contact_email', params: {'p_email': contactEmail.isEmpty ? null : contactEmail});

    final docs = await _db.from('legal_documents').select('kind, version').order('published_at');
    final versions = <String, String>{for (final r in docs) r['kind'] as String: r['version'] as String};
    final consents = <Map<String, dynamic>>[
      for (final kind in const ['tos', 'privacy', 'community'])
        {'user_id': uid, 'kind': kind, 'document_version': versions[kind], 'granted': true},
      {'user_id': uid, 'kind': 'marketing', 'granted': d.marketingConsent},
    ];
    // La confession n'est enregistrée qu'avec un consentement explicite et distinct.
    final confession = d.confession;
    if (confession != null && confession != 'undisclosed' && d.confessionConsent) {
      consents.add({'user_id': uid, 'kind': 'religion_data', 'document_version': versions['privacy'], 'granted': true});
      await _db.from('profile_sensitive').upsert({'user_id': uid, 'confession': confession});
    }
    await _db.from('consents').insert(consents);
    await _db.from('discovery_preferences').upsert({
      'user_id': uid,
      'age_min': d.ageMin,
      'age_max': d.ageMax,
      'confession_mode': d.confessionMode,
      'confessions': d.selectedConfessions,
    });

    if (await completeOnboarding() != 'active') {
      throw Exception('Inscription incomplète. Vérifiez les informations obligatoires puis réessayez.');
    }
  }

  @override
  Future<void> updateProfile({
    String? bio,
    String? horizon,
    String? maritalStatus,
    List<String>? languages,
    List<String>? interests,
    String? educationKey,
    int? childrenCount,
  }) async {
    final patch = <String, dynamic>{
      if (bio != null) 'bio': bio.trim().isEmpty ? null : bio.trim(),
      if (horizon != null) 'marriage_horizon': horizon,
      if (maritalStatus != null) 'marital_status': maritalStatus,
      if (languages != null) 'languages': languages,
      if (interests != null) 'interests': interests,
      // 0052 : le serveur recopie le libellé du niveau d'études pour l'affichage.
      if (educationKey != null) 'education_key': educationKey,
      if (childrenCount != null) 'children_count': childrenCount,
    };
    if (patch.isNotEmpty) await _db.from('profiles').update(patch).eq('id', _uid);
  }

  @override
  Future<void> updateMarriageIntent({
    required String? getToKnowTiming,
    required String? familyInvolvement,
    required String? planTiming,
    required String? note,
  }) async {
    try {
      final updated = await _db
          .from('profiles')
          .update({
            'marriage_get_to_know_timing': getToKnowTiming,
            'marriage_family_involvement': familyInvolvement,
            'marriage_plan_timing': planTiming,
            'marriage_intention_note': note?.trim().isEmpty == true ? null : note?.trim(),
          })
          .eq('id', _uid)
          .select('id');
      if (updated.isEmpty) throw Exception('PROFILE_UPDATE_NOT_APPLIED');
    } on PostgrestException catch (error) {
      if (error.code == '42703' || error.code == 'PGRST204') {
        throw Exception('MARRIAGE_INTENT_SCHEMA_MISSING');
      }
      rethrow;
    }
  }

  @override
  Future<void> setProfileStatus(String status) async {
    await _db.from('profiles').update({'status': status}).eq('id', _uid);
  }

  @override
  Future<void> updatePrivacy({bool? incognito, bool? discreetBrowsing, bool? showOnline}) async {
    final patch = <String, dynamic>{
      if (incognito != null) 'incognito': incognito,
      if (discreetBrowsing != null) 'discreet_browsing': discreetBrowsing,
      if (showOnline != null) 'show_online': showOnline,
    };
    if (patch.isNotEmpty) await _db.from('profiles').update(patch).eq('id', _uid);
  }

  @override
  Future<void> addPhoto(Uint8List bytes) async {
    final uid = _uid;
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _db.storage
        .from('profile-photos')
        .uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    final existing = await _db.from('profile_photos').select('id').eq('user_id', uid);
    final row = await _db
        .from('profile_photos')
        .insert({'user_id': uid, 'storage_path': path, 'position': existing.length})
        .select('id')
        .single();
    // Version floutée fabriquée par le serveur (fonction blur-photos), sans faire attendre le membre. Si l'appel
    // échoue, le rattrapage s'en charge ; d'ici là, les visiteurs concernés voient un emplacement neutre.
    unawaited(_db.functions.invoke('blur-photos', body: {'photo_id': row['id']}).then((_) {}, onError: (Object _) {}));
  }

  @override
  Future<bool> canModerateProfilePhotos() async => (await _db.rpc('can_moderate_profile_photos')) as bool? ?? false;

  @override
  Future<List<ProfilePhotoReview>> pendingProfilePhotos() async {
    final rows = await _db.rpc('admin_pending_profile_photos', params: {'p_limit': 100}) as List;
    return [for (final row in rows) ProfilePhotoReview.fromRow(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<void> moderateProfilePhoto(String photoId, {required bool approve, String? reason}) async {
    await _db.rpc(
      'admin_moderate_photo',
      params: {'p_photo': photoId, 'p_status': approve ? 'approved' : 'rejected', 'p_reason': reason},
    );
  }

  @override
  Future<List<MyPhoto>> myPhotos() async {
    final rows = await _db
        .from('profile_photos')
        .select('id, storage_path, position, moderation, visibility')
        .eq('user_id', _uid)
        .order('position');
    return [
      for (final r in rows)
        MyPhoto(
          id: r['id'] as String,
          path: r['storage_path'] as String,
          position: (r['position'] as num?)?.toInt() ?? 0,
          moderation: (r['moderation'] as String?) ?? 'pending',
          visibility: (r['visibility'] as String?) ?? 'public',
        ),
    ];
  }

  /// Réécrit les rangs dans l'ordre donné (RLS photos_update_own ; photos_guard protège le reste de la ligne).
  Future<void> _reorder(List<MyPhoto> ordered) async {
    for (var i = 0; i < ordered.length; i++) {
      if (ordered[i].position != i) {
        await _db.from('profile_photos').update({'position': i}).eq('id', ordered[i].id);
      }
    }
  }

  @override
  Future<void> deleteMyPhoto(String photoId) async {
    final photos = await myPhotos();
    final photo = photos.where((p) => p.id == photoId).firstOrNull;
    if (photo == null) return;
    await _db.from('profile_photos').delete().eq('id', photoId);
    // Fichier retiré du stockage si la règle de stockage le permet ; sinon le nettoyage serveur s'en charge.
    unawaited(_db.storage.from('profile-photos').remove([photo.path]).then((_) {}, onError: (Object _) {}));
    await _reorder([
      for (final p in photos)
        if (p.id != photoId) p,
    ]);
  }

  @override
  Future<void> setMainPhoto(String photoId) async {
    final photos = await myPhotos();
    final main = photos.where((p) => p.id == photoId).firstOrNull;
    if (main == null) return;
    await _reorder([
      main,
      for (final p in photos)
        if (p.id != photoId) p,
    ]);
  }

  @override
  Future<void> replaceMyPhoto(String photoId, Uint8List bytes) async {
    final uid = _uid;
    final photos = await myPhotos();
    final old = photos.where((p) => p.id == photoId).firstOrNull;
    if (old == null) return;
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _db.storage
        .from('profile-photos')
        .uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    // Même rang, nouveau fichier : repasse en vérification (nouvelle image, pas encore modérée).
    await _db.from('profile_photos').update({'storage_path': path, 'moderation': 'pending'}).eq('id', photoId);
    // L'ancien fichier est retiré du stockage une fois le nouveau en place.
    unawaited(_db.storage.from('profile-photos').remove([old.path]).then((_) {}, onError: (Object _) {}));
    unawaited(_db.functions.invoke('blur-photos', body: {'photo_id': photoId}).then((_) {}, onError: (Object _) {}));
  }

  @override
  Future<String> completePresenceCheck() async {
    final uid = _uid;
    // Consentement biométrique explicite au traitement local. Aucune image ou mesure de visage n'est téléversée.
    try {
      await _db.from('consents').insert({'user_id': uid, 'kind': 'biometric', 'granted': true});
    } on PostgrestException catch (error) {
      throw Exception(error.code == '42501' ? 'PRESENCE_CONSENT_FORBIDDEN' : 'PRESENCE_CONSENT_FAILED');
    } on SocketException {
      throw Exception('PRESENCE_NETWORK');
    } on TimeoutException {
      throw Exception('PRESENCE_TIMEOUT');
    } catch (_) {
      throw Exception('PRESENCE_CONSENT_FAILED');
    }
    late final Map<String, dynamic> res;
    try {
      res = Map<String, dynamic>.from(await _db.rpc('complete_presence_check') as Map);
    } on PostgrestException catch (error) {
      throw Exception(error.code == '42501' ? 'PRESENCE_CHECK_FORBIDDEN' : 'PRESENCE_CHECK_FAILED');
    } on SocketException {
      throw Exception('PRESENCE_NETWORK');
    } on TimeoutException {
      throw Exception('PRESENCE_TIMEOUT');
    } catch (_) {
      throw Exception('PRESENCE_CHECK_FAILED');
    }
    return res['status'] as String;
  }

  // URLs signées gardées en mémoire 50 minutes : une même photo n'est pas re-signée ni re-téléchargée
  // à chaque écran (économie de données).
  final Map<String, ({String url, DateTime expires})> _signedUrls = <String, ({String url, DateTime expires})>{};
  final Map<String, Future<String?>> _pendingPhotoUrls = <String, Future<String?>>{};

  @override
  String? cachedPhotoUrl(String? path, {bool blurred = false}) {
    if (path == null) return null;
    final cached = _signedUrls['${blurred ? 'profile-photos-blur' : 'profile-photos'}/$path'];
    return cached != null && cached.expires.isAfter(DateTime.now()) ? cached.url : null;
  }

  @override
  Future<String?> photoUrl(String? path, {bool blurred = false}) async {
    if (path == null) return null;
    final cached = cachedPhotoUrl(path, blurred: blurred);
    if (cached != null) return cached;
    final bucket = blurred ? 'profile-photos-blur' : 'profile-photos';
    final key = '$bucket/$path';
    final pending = _pendingPhotoUrls[key];
    if (pending != null) return pending;
    final request = _createSignedPhotoUrl(bucket, path, key);
    _pendingPhotoUrls[key] = request;
    try {
      return await request;
    } finally {
      if (identical(_pendingPhotoUrls[key], request)) _pendingPhotoUrls.remove(key);
    }
  }

  Future<String?> _createSignedPhotoUrl(String bucket, String path, String key) async {
    try {
      final url = await _db.storage.from(bucket).createSignedUrl(path, 3600);
      _signedUrls[key] = (url: url, expires: DateTime.now().add(const Duration(minutes: 50)));
      return url;
    } catch (_) {
      return null;
    }
  }

  // ── Préférences de découverte
  @override
  Future<DiscoveryPrefs> loadPreferences() async {
    final row = await _db.from('discovery_preferences').select().eq('user_id', _uid).maybeSingle();
    if (row == null) return DiscoveryPrefs();
    return DiscoveryPrefs(
      ageMin: (row['age_min'] as num).toInt(),
      ageMax: (row['age_max'] as num).toInt(),
      confessionMode: row['confession_mode'] as String,
      confessions: _strings(row['confessions']),
      cityIds: [for (final v in (row['city_ids'] as List? ?? const <dynamic>[])) (v as num).toInt()],
      languages: _strings(row['languages']),
      horizons: _strings(row['marriage_horizons']),
      maritalStatuses: _strings(row['marital_statuses']),
      educationKeys: _strings(row['education_keys']),
      childrenMax: (row['children_max'] as num?)?.toInt(),
    );
  }

  @override
  Future<void> savePreferences(DiscoveryPrefs prefs) async {
    await _db.from('discovery_preferences').upsert({
      'user_id': _uid,
      'age_min': prefs.ageMin,
      'age_max': prefs.ageMax,
      'confession_mode': prefs.confessionMode,
      'confessions': prefs.confessions,
      'city_ids': prefs.cityIds,
      // Filtres avancés : un compte Gratuit ne peut que les laisser tels quels ou les vider (refus PREMIUM_REQUIRED).
      'languages': prefs.languages,
      'marriage_horizons': prefs.horizons,
      'marital_statuses': prefs.maritalStatuses,
      'education_keys': prefs.educationKeys,
      'children_max': prefs.childrenMax,
    });
  }

  // ── Découverte, likes, matchs
  @override
  Future<List<DiscoveryProfile>> discoveryFeed() => discoveryFeedFiltered(null);

  @override
  Future<Set<String>> currentlyAvailableProfiles() async {
    final rows = await _db.rpc('my_online_discovery_profiles') as List;
    return {
      for (final row in rows)
        if (row is Map) '${row.values.first}' else '$row',
    };
  }

  @override
  Future<List<DiscoveryProfile>> discoveryFeedFiltered(String? filter) async {
    final rows = filter == null
        ? await _db.rpc('discovery_feed', params: {'p_limit': 50}) as List
        : await _db.rpc('discovery_feed_quick_filter', params: {'p_filter': filter, 'p_limit': 30}) as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @Deprecated('Destiny is retired; the server denies this RPC.')
  @override
  Future<List<DestinyRecommendation>> destinyRecommendations({
    Map<String, Object?> criteria = const {},
    int limit = 5,
  }) async {
    final rows =
        await _db.rpc('destiny_recommendations', params: {'p_criteria': criteria, 'p_limit': limit.clamp(1, 5)})
            as List;
    return [for (final row in rows) DestinyRecommendation.fromRow(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<List<DiscoveryProfile>> nearbyProfiles() async {
    final rows = await _db.rpc('discovery_feed_nearby', params: {'p_limit': 50}) as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<ProfileDetail> profileDetail(String userId, {bool recordView = true}) async {
    final json = Map<String, dynamic>.from(await _db.rpc('get_profile', params: {'p_id': userId}) as Map);
    if (recordView) {
      // Attendre l'écriture pour que « Profils visités » et « Visiteurs » soient à jour au retour de la fiche.
      try {
        await recordProfileView(userId);
      } catch (_) {
        // L'enregistrement d'une visite ne doit jamais empêcher l'ouverture d'un profil.
      }
    }
    return ProfileDetail.fromJson(json);
  }

  @override
  Future<void> recordProfileView(String userId) async {
    await _db.rpc('record_profile_view', params: {'p_target': userId});
  }

  @override
  Future<List<ProfileVisitor>> profileVisitors() async {
    final rows = await _db.rpc('my_profile_visitors', params: {'p_limit': 50}) as List;
    return [for (final row in rows) ProfileVisitor.fromRow(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<DiscoveryProfile?> rewindLastPass() async {
    final r = Map<String, dynamic>.from(await _db.rpc('rewind_last_pass') as Map);
    return r['status'] == 'rewound' ? DiscoveryProfile.fromRow(r) : null;
  }

  @override
  Future<LikeResult> like(String userId) async {
    final r = Map<String, dynamic>.from(await _db.rpc('send_like', params: {'p_target': userId}) as Map);
    switch (r['status']) {
      case 'matched':
        return LikeResult(LikeStatus.matched, matchId: r['match_id'] as String);
      case 'quota_reached':
        return LikeResult(LikeStatus.quotaReached, resetsAt: DateTime.parse(r['resets_at'] as String));
      case 'match_quota_reached':
        return LikeResult(LikeStatus.matchQuotaReached,
            activeMatches: (r['active'] as num?)?.toInt(), maxMatches: (r['max'] as num?)?.toInt());
      case 'already_liked':
        return const LikeResult(LikeStatus.alreadyLiked);
      default:
        return LikeResult(LikeStatus.liked, remaining: (r['remaining'] as num?)?.toInt());
    }
  }

  @override
  Future<void> pass(String userId) async {
    await _db.rpc('pass_profile', params: {'p_target': userId});
  }

  @override
  Future<void> ensureMyBirthdayWish() async {
    await _db.rpc('ensure_my_birthday_wish');
  }

  @override
  Future<bool> sendBirthdayWish(String userId) async {
    final r = Map<String, dynamic>.from(await _db.rpc('send_birthday_wish', params: {'p_target': userId}) as Map);
    return r['status'] != 'already_wished';
  }

  @override
  Future<LikeQuota> likeQuota() async {
    final r = Map<String, dynamic>.from(await _db.rpc('my_like_quota') as Map);
    final reset = r['resets_at'] as String?;
    return LikeQuota(
      limit: (r['limit'] as num?)?.toInt() ?? 0,
      // Les swipes supplémentaires (publicité récompensée validée par le serveur, 0016) s'ajoutent à la période.
      remaining: r['unlimited'] == true
          ? 0
          : ((r['remaining'] as num?)?.toInt() ?? 0) + ((r['extra'] as num?)?.toInt() ?? 0),
      resetsAt: reset == null
          ? DateTime.now().add(Duration(hours: (r['window_hours'] as num?)?.toInt() ?? 8))
          : DateTime.parse(reset),
      unlimited: r['unlimited'] == true,
    );
  }

  @override
  Future<int> receivedInterestsCount() async => ((await _db.rpc('received_interests_count')) as num).toInt();

  @override
  Future<int> unreadNotificationsCount() async => ((await _db.rpc('unread_notifications_count')) as num?)?.toInt() ?? 0;

  @override
  Future<List<DiscoveryProfile>> receivedInterests() async {
    final rows = await _db.rpc('received_interests') as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<DiscoveryProfile>> sentInterests() async {
    final rows = await _db.rpc('my_sent_interests') as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<DiscoveryProfile>> sentLikesActivity() async {
    final rows = await _db.rpc('my_sent_likes_activity', params: {'p_limit': 50}) as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<DiscoveryProfile>> viewedProfiles() async {
    final rows = await _db.rpc('my_viewed_profiles', params: {'p_limit': 50}) as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<DiscoveryProfile>> newMembers() async {
    final rows = await _db.rpc('my_new_members', params: {'p_limit': 30}) as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<DiscoveryProfile>> sentFlowers() async {
    final rows = await _db.rpc('my_sent_flowers', params: {'p_limit': 50}) as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<ExploreHistoryEntry>> explorationHistory() async {
    final rows = await _db.rpc('my_explore_history', params: {'p_limit': 100}) as List;
    return [for (final r in rows) ExploreHistoryEntry.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<List<MatchSummary>> matches() async {
    final rows = await _db.rpc('my_matches') as List;
    final result = <MatchSummary>[];
    for (final raw in rows) {
      final r = Map<String, dynamic>.from(raw as Map);
      result.add(
        MatchSummary(
          matchId: r['match_id'] as String,
          userId: r['user_id'] as String,
          displayName: (r['display_name'] as String?) ?? '',
          photoPath: r['photo_path'] as String?,
          isVerified: r['is_verified'] == true,
          lastMessage: r['last_message'] as String?,
          lastAt: r['last_at'] == null ? null : DateTime.parse(r['last_at'] as String),
          unread: (r['unread'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return result;
  }

  @override
  Future<bool> birthdaySharingEnabled() async => await _db.rpc('my_birthday_sharing') as bool? ?? false;

  @override
  Future<void> setBirthdaySharingEnabled(bool enabled) async =>
      _db.rpc('set_my_birthday_sharing', params: {'p_enabled': enabled});

  @override
  Future<List<BirthdayMatch>> birthdaysToday() async {
    final rows = await _db.rpc('my_birthday_matches') as List;
    return [for (final row in rows) BirthdayMatch.fromRow(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<void> unmatch(String matchId) async {
    await _db.rpc('unmatch', params: {'p_match': matchId});
  }

  @override
  Future<List<EndedMatch>> endedMatches() async {
    final rows = await _db.rpc('my_ended_matches') as List;
    return [for (final r in rows) EndedMatch.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  // ── Assistance et documents légaux
  @override
  Future<List<LegalDocument>> legalDocuments() async {
    final rows = await _db
        .from('legal_documents')
        .select('kind, version, lang, content, published_at')
        .order('published_at', ascending: false);
    return [for (final r in rows) LegalDocument.fromRow(r)];
  }

  @override
  Future<void> createSupportTicket({required String category, required String message, String? language}) async {
    await _db.rpc(
      'create_support_ticket',
      params: {'p_category': category, 'p_message': message, 'p_language': language},
    );
  }

  @override
  Future<List<SupportTicket>> mySupportTickets() async {
    final rows = await _db
        .from('support_tickets')
        .select('id, category, message, status, reply, created_at, replied_at')
        .order('created_at', ascending: false);
    return [for (final r in rows) SupportTicket.fromRow(r)];
  }

  // ── Messagerie
  @override
  Stream<String> watchSignals() {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return const Stream<String>.empty();
    RealtimeChannel? channel;
    late final StreamController<String> controller;
    controller = StreamController<String>.broadcast(
      // Abonnement Realtime filtré sur le membre ; la RLS de member_signals s'applique aussi côté serveur.
      onListen: () {
        _fireAndForget('mark_pending_messages_received');
        channel = _db
            .channel('signaux-$uid')
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'member_signals',
              filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
              callback: (payload) {
                final kind = payload.newRecord['kind'];
                final messageId = payload.newRecord['entity_id'];
                if (kind == 'message' && messageId is String) {
                  _fireAndForget('mark_message_received', {'p_message': messageId});
                }
                if (kind is String && !controller.isClosed) controller.add(kind);
              },
            )
            .subscribe();
      },
      onCancel: () {
        final c = channel;
        channel = null;
        if (c != null) _db.removeChannel(c);
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String matchId) {
    _fireAndForget('mark_conversation_read', {'p_match': matchId});
    return Stream<List<ChatMessage>>.multi((controller) {
      var messages = <ChatMessage>[];
      var calls = <ChatMessage>[];

      ChatMessage callMessage(Map<String, dynamic> row) {
        final answeredAt = row['answered_at'] as String?;
        final endedAt = row['ended_at'] as String?;
        final duration = answeredAt == null || endedAt == null
            ? null
            : DateTime.parse(endedAt).difference(DateTime.parse(answeredAt)).inSeconds.clamp(0, 86400);
        return ChatMessage(
          id: 'call:${row['id']}',
          senderId: row['caller_id'] as String,
          body: '',
          createdAt: DateTime.parse((endedAt ?? row['created_at']) as String),
          kind: 'call',
          callType: row['call_type'] as String?,
          callStatus: row['status'] as String?,
          callDurationSeconds: duration,
        );
      }

      void emit() {
        final combined = [...messages, ...calls]
          ..sort((a, b) {
            final time = a.createdAt.compareTo(b.createdAt);
            return time != 0 ? time : a.id.compareTo(b.id);
          });
        controller.add(combined);
      }

      final messageSubscription = _db
          .from('messages')
          .stream(primaryKey: ['id'])
          .eq('match_id', matchId)
          .order('created_at')
          .map(
            (rows) => [
              for (final r in rows)
                ChatMessage(
                  id: r['id'] as String,
                  senderId: r['sender_id'] as String,
                  body: (r['body'] as String?) ?? '',
                  createdAt: DateTime.parse(r['created_at'] as String),
                  edited: r['edited_at'] != null,
                  unsent: r['unsent_at'] != null,
                  kind: (r['message_kind'] as String?) ?? 'text',
                  mediaPath: r['media_path'] as String?,
                  mediaGroupId: r['media_group_id'] as String?,
                  mediaDurationSeconds: (r['media_duration_seconds'] as num?)?.toInt(),
                  mediaMimeType: r['media_mime_type'] as String?,
                  mediaFileName: r['media_file_name'] as String?,
                  locationLatitude: (r['location_latitude'] as num?)?.toDouble(),
                  locationLongitude: (r['location_longitude'] as num?)?.toDouble(),
                  stickerId: r['sticker_id'] as String?,
                  readAt: r['read_at'] == null ? null : DateTime.parse(r['read_at'] as String),
                  deliveredAt: r['delivered_at'] == null ? null : DateTime.parse(r['delivered_at'] as String),
                  replyToId: r['reply_to_id'] as String?,
                  scamCategory: r['scam_category'] as String?,
                ),
            ],
          )
          .listen((rows) {
            messages = rows;
            emit();
          }, onError: controller.addError);
      final callSubscription = _db
          .from('call_invites')
          .stream(primaryKey: ['id'])
          .eq('match_id', matchId)
          .order('created_at')
          .listen((rows) {
            calls = [
              for (final r in rows)
                if (const {'ended', 'declined', 'cancelled', 'missed'}.contains(r['status'])) callMessage(r),
            ];
            emit();
          }, onError: controller.addError);
      controller.onCancel = () async {
        await Future.wait([messageSubscription.cancel(), callSubscription.cancel()]);
      };
    });
  }

  @override
  Stream<bool> watchTyping(String matchId) {
    final uid = userId;
    if (uid == null) return const Stream<bool>.empty();
    late final StreamController<bool> controller;
    RealtimeChannel? channel;
    controller = StreamController<bool>.broadcast(
      onListen: () {
        channel = _db
            .channel('chat-typing:$matchId', opts: const RealtimeChannelConfig(private: true))
            .onBroadcast(
              event: 'typing',
              callback: (payload) {
                if (controller.isClosed || payload['user_id'] == uid) return;
                controller.add(payload['is_typing'] == true);
              },
            )
            .subscribe();
        _typingChannels[matchId] = channel!;
      },
      onCancel: () {
        final activeChannel = channel;
        channel = null;
        _typingChannels.remove(matchId);
        if (activeChannel != null) _db.removeChannel(activeChannel);
      },
    );
    return controller.stream;
  }

  @override
  Future<void> setTyping(String matchId, bool isTyping) async {
    final channel = _typingChannels[matchId];
    if (channel == null || userId == null) return;
    await channel.sendBroadcastMessage(event: 'typing', payload: {'user_id': _uid, 'is_typing': isTyping});
  }

  @override
  Stream<List<MessageReaction>> watchReactions(String matchId) {
    return _db
        .from('message_reactions')
        .stream(primaryKey: ['message_id', 'user_id'])
        .eq('match_id', matchId)
        .map(
          (rows) => [
            for (final r in rows)
              MessageReaction(
                messageId: r['message_id'] as String,
                userId: r['user_id'] as String,
                emoji: r['emoji'] as String,
              ),
          ],
        );
  }

  @override
  Future<void> reactToMessage(String messageId, String emoji) async {
    await _db.rpc('react_to_message', params: {'p_message': messageId, 'p_emoji': emoji});
  }

  @override
  Future<SendResult> sendMessage(String matchId, String body, {String? replyToId}) async {
    final r = Map<String, dynamic>.from(
      await _db.rpc(
            'send_message',
            params: {'p_match': matchId, 'p_body': body, if (replyToId != null) 'p_reply_to': replyToId},
          )
          as Map,
    );
    return switch (r['status']) {
      'blocked' => SendResult.blocked(r['category'] as String),
      'active_limit' => SendResult.activeLimit((r['limit'] as num).toInt()),
      _ => SendResult.sent(warning: r['warning'] as String?),
    };
  }

  static const _zayaFunctions = {
    'my_daily_match',
    'pulse_feed',
    'set_pulse_optin',
    'my_referral_code',
    'revoke_my_referral_code',
    'my_referral_summary',
    'redeem_referral',
    'register_device',
    'surprise_odds',
    'open_daily_surprise',
    'my_challenges',
    'claim_challenge',
    'marriage_questions_list',
    'answer_question',
    'delete_answer',
    'answers_of',
  };

  @override
  Future<Object?> zayaRpc(String function, [Map<String, Object?> params = const <String, Object?>{}]) async {
    if (!_zayaFunctions.contains(function)) throw ArgumentError('Fonction non autorisée : $function');
    return _db.rpc(function, params: params.isEmpty ? null : Map<String, dynamic>.of(params));
  }

  @override
  Future<LikeResult> sendFlower(String userId, String note) async {
    final r = Map<String, dynamic>.from(
      await _db.rpc('send_flower', params: {'p_target': userId, 'p_note': note}) as Map,
    );
    switch (r['status']) {
      case 'matched':
        return LikeResult(LikeStatus.matched, matchId: r['match_id'] as String);
      case 'quota_reached':
        return LikeResult(LikeStatus.quotaReached, resetsAt: DateTime.parse(r['resets_at'] as String));
      case 'already_liked':
      case 'already_sent':
        return const LikeResult(LikeStatus.alreadyLiked);
      case 'blocked':
        return LikeResult(LikeStatus.blocked, blockedCategory: r['category'] as String?);
      default:
        return LikeResult(LikeStatus.liked, remaining: (r['remaining'] as num?)?.toInt());
    }
  }

  @override
  Future<List<DiscoveryProfile>> receivedFlowers() async {
    final rows = await _db.rpc('received_flowers') as List;
    return [for (final r in rows) DiscoveryProfile.fromRow(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<int> hideConversations(List<String> matchIds) async {
    if (matchIds.isEmpty) return 0;
    final n = await _db.rpc('hide_conversations', params: {'p_matches': matchIds});
    return (n as num?)?.toInt() ?? 0;
  }

  @override
  Future<Set<String>> onlineMatches() async {
    final rows = await _db.rpc('my_online_matches') as List;
    // Fonction « setof uuid » : PostgREST renvoie des valeurs simples (ou des objets à une seule colonne).
    return {
      for (final r in rows)
        if (r is Map) '${r.values.first}' else '$r',
    };
  }

  @override
  Future<Map<String, DateTime>> matchLastSeen(List<String> userIds) async {
    if (userIds.isEmpty) return const <String, DateTime>{};
    final rows = await _db.rpc('my_match_last_seen', params: {'p_user_ids': userIds}) as List;
    return {
      for (final row in rows)
        if (row is Map && row['last_active_at'] is String)
          row['user_id'] as String: DateTime.parse(row['last_active_at'] as String),
    };
  }

  @override
  Future<void> touchActive() async {
    try {
      await _db.rpc('touch_last_active');
    } catch (_) {
      // Présence approximative : un échec ponctuel est sans conséquence.
    }
  }

  @override
  Future<SendResult> sendVoiceMessage(String matchId, String localFilePath, int durationSeconds) async {
    final file = File(localFilePath);
    final name = '${DateTime.now().microsecondsSinceEpoch}.m4a';
    final path = '$matchId/$_uid/$name';
    await _db.storage
        .from('chat-voice')
        .uploadBinary(
          path,
          await file.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'audio/mp4', upsert: false),
        );
    final result = Map<String, dynamic>.from(
      await _db.rpc(
            'send_voice_message',
            params: {'p_match': matchId, 'p_storage_path': path, 'p_duration_seconds': durationSeconds},
          )
          as Map,
    );
    if (result['status'] != 'sent') {
      await _db.storage.from('chat-voice').remove([path]);
    }
    return switch (result['status']) {
      'active_limit' => SendResult.activeLimit((result['limit'] as num).toInt()),
      _ => const SendResult.sent(),
    };
  }

  @override
  Future<SendResult> sendChatMedia(
    String matchId,
    String localFilePath,
    String fileName,
    String mimeType, {
    String? mediaGroupId,
  }) async {
    final file = File(localFilePath);
    final extension = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'bin';
    final safeExtension = RegExp(r'^[a-z0-9]{1,8}$').hasMatch(extension) ? extension : 'bin';
    final path = '$matchId/$_uid/${DateTime.now().microsecondsSinceEpoch}.$safeExtension';
    await _db.storage
        .from('chat-media')
        .upload(path, file, fileOptions: FileOptions(contentType: mimeType, upsert: false));
    try {
      final result = Map<String, dynamic>.from(
        await _db.rpc(
              'submit_chat_media',
              params: {
                'p_match': matchId,
                'p_storage_path': path,
                'p_file_name': fileName,
                'p_mime_type': mimeType,
                if (mediaGroupId != null) 'p_media_group_id': mediaGroupId,
              },
            )
            as Map,
      );
      if (result['status'] == 'active_limit') {
        await _db.storage.from('chat-media').remove([path]);
        return SendResult.activeLimit((result['limit'] as num).toInt());
      }
      return const SendResult.sent();
    } catch (_) {
      await _db.storage.from('chat-media').remove([path]);
      rethrow;
    }
  }

  @override
  Future<SendResult> sendAnimatedSticker(String matchId, String stickerId) async {
    final result = Map<String, dynamic>.from(
      await _db.rpc('send_animated_sticker', params: {'p_match': matchId, 'p_sticker_id': stickerId}) as Map,
    );
    return result['status'] == 'active_limit'
        ? SendResult.activeLimit((result['limit'] as num).toInt())
        : const SendResult.sent();
  }

  @override
  Future<String?> voiceMessageUrl(String storagePath) async {
    try {
      return await _db.storage.from('chat-voice').createSignedUrl(storagePath, 600);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> chatMediaUrl(String storagePath) async {
    try {
      return await _db.storage.from('chat-media').createSignedUrl(storagePath, 600);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<({int active, int limit})> conversationSlots() async {
    final r = Map<String, dynamic>.from(await _db.rpc('my_conversation_slots') as Map);
    return (active: (r['active'] as num).toInt(), limit: (r['limit'] as num).toInt());
  }

  @override
  Future<List<RematchRequest>> rematchRequests() async {
    final rows = await _db.rpc('my_rematch_requests') as List;
    return [
      for (final raw in rows)
        RematchRequest(
          matchId: (raw as Map)['match_id'] as String,
          userId: raw['user_id'] as String,
          displayName: (raw['display_name'] as String?) ?? '',
          photoPath: raw['photo_path'] as String?,
        ),
    ];
  }

  @override
  Future<String> rematchState(String matchId) async =>
      (await _db.rpc('rematch_state', params: {'p_match': matchId}) as String?) ?? 'none';

  @override
  Future<String> requestRematch(String matchId) async =>
      Map<String, dynamic>.from(await _db.rpc('request_rematch', params: {'p_match': matchId}) as Map)['status']
          as String;

  @override
  Future<String> respondRematch(String matchId, {required bool accept}) async =>
      Map<String, dynamic>.from(
            await _db.rpc('respond_rematch', params: {'p_match': matchId, 'p_accept': accept}) as Map,
          )['status']
          as String;

  @override
  Future<SendResult> editMessage(String messageId, String body) async {
    final r = Map<String, dynamic>.from(
      await _db.rpc('edit_message', params: {'p_message': messageId, 'p_body': body}) as Map,
    );
    return r['status'] == 'blocked' ? SendResult.blocked(r['category'] as String) : const SendResult.sent();
  }

  @override
  Future<void> unsendMessage(String messageId) async {
    await _db.rpc('unsend_message', params: {'p_message': messageId});
  }

  @override
  Future<void> hideMessage(String messageId) async {
    await _db.rpc('hide_message', params: {'p_message': messageId});
  }

  @override
  Future<LiveKitCallCredentials> liveKitCallToken(String matchId, {required String callId, required bool video}) async {
    final response = await _db.functions.invoke(
      'livekit-token',
      body: {'match_id': matchId, 'call_id': callId, 'call_type': video ? 'video' : 'audio'},
    );
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      throw Exception('CALL_SETUP_FAILED');
    }
    return LiveKitCallCredentials.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  // ── Sécurité
  @override
  Future<void> block(String userId) async {
    await _db.rpc('block_user', params: {'p_target': userId});
  }

  @override
  Future<void> unblock(String userId) async {
    await _db.rpc('unblock_user', params: {'p_target': userId});
  }

  @override
  Future<List<BlockedUser>> blockedUsers() async {
    final rows = await _db.rpc('my_blocked_users') as List;
    return [
      for (final r in rows)
        BlockedUser(userId: (r as Map)['user_id'] as String, displayName: (r['display_name'] as String?) ?? 'Membre'),
    ];
  }

  @override
  Future<void> report(
    String userId, {
    required String context,
    required String reason,
    String? details,
    String? matchId,
  }) async {
    await _db.rpc(
      'report_user',
      params: {'p_target': userId, 'p_context': context, 'p_reason': reason, 'p_details': details, 'p_match': matchId},
    );
  }

  // ── Données personnelles
  @override
  Future<DateTime> requestAccountDeletion() async {
    final r = Map<String, dynamic>.from(await _db.rpc('request_account_deletion') as Map);
    return DateTime.parse(r['scheduled_for'] as String);
  }

  @override
  Future<void> cancelAccountDeletion() async {
    await _db.rpc('cancel_account_deletion');
  }

  @override
  Future<String> exportMyData() async {
    final data = await _db.rpc('export_my_data');
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  // ── Premium & paiements
  @override
  Future<List<PremiumGrant>> premiumHistory() async {
    final rows = await _db.from('premium_grants').select().eq('user_id', _uid).order('starts_at', ascending: false);
    return [
      for (final r in rows)
        PremiumGrant(
          source: r['source'] as String,
          status: r['status'] as String,
          startsAt: DateTime.parse(r['starts_at'] as String),
          endsAt: DateTime.parse(r['ends_at'] as String),
        ),
    ];
  }

  @override
  Future<List<PaymentTx>> payments() async {
    final rows = await _db.from('transactions').select().eq('user_id', _uid).order('created_at', ascending: false);
    return [
      for (final r in rows)
        PaymentTx(
          reference: r['reference'] as String,
          service: r['service'] as String,
          amount: r['amount'] as num,
          currency: r['currency'] as String,
          method: r['method'] as String,
          status: r['status'] as String,
          createdAt: DateTime.parse(r['created_at'] as String),
        ),
    ];
  }

  // ── Communauté : uniquement des fonctions serveur (aucune lecture directe des publications)
  List<Map<String, dynamic>> _rows(Object? result) => [
    for (final r in (result as List? ?? const <dynamic>[])) Map<String, dynamic>.from(r as Map),
  ];

  PublishResult _publishResult(Object? result) {
    final r = Map<String, dynamic>.from(result as Map);
    return r['status'] == 'blocked'
        ? PublishResult.blocked(r['category'] as String)
        : PublishResult.published(r['id'] as String);
  }

  @override
  Future<List<Community>> communities() async =>
      _rows(await _db.rpc('list_communities')).map(Community.fromRow).toList();

  @override
  Future<List<FoyerMember>> foyerMembers() async =>
      _rows(await _db.rpc('foyer_members', params: {'p_limit': 20})).map(FoyerMember.fromRow).toList();

  @override
  Future<void> joinCommunity(String communityId) async {
    await _db.rpc('join_community', params: {'p_community': communityId});
  }

  @override
  Future<void> leaveCommunity(String communityId) async {
    await _db.rpc('leave_community', params: {'p_community': communityId});
  }

  @override
  Future<void> setCommunityNotifications(String communityId, String level) async {
    await _db.rpc('set_community_notifications', params: {'p_community': communityId, 'p_level': level});
  }

  @override
  Future<List<CommunityPost>> communityFeed({String? communityId, DateTime? before}) async {
    final result = await _db.rpc(
      'community_feed',
      params: {'p_community': communityId, 'p_before': before?.toUtc().toIso8601String(), 'p_limit': 20},
    );
    return _withPolls(_rows(result).map(CommunityPost.fromRow).toList());
  }

  @override
  Future<CommunityPost> communityPost(String postId) async {
    final rows = _rows(await _db.rpc('community_post', params: {'p_post': postId}));
    if (rows.isEmpty) throw Exception('POST_NOT_FOUND');
    return (await _withPolls([CommunityPost.fromRow(rows.first)])).first;
  }

  @override
  Future<List<CommunityPost>> savedPosts() async =>
      _withPolls(_rows(await _db.rpc('saved_community_posts')).map(CommunityPost.fromRow).toList());

  Future<List<CommunityPost>> _withPolls(List<CommunityPost> posts) async {
    if (posts.isEmpty) return posts;
    final result = await _db.rpc('community_polls', params: {'p_post_ids': posts.map((post) => post.id).toList()});
    final polls = <String, CommunityPoll>{};
    for (final item in result as List<dynamic>) {
      final poll = CommunityPoll.fromJson(Map<String, dynamic>.from(item as Map));
      polls[poll.postId] = poll;
    }
    return posts.map((post) => post.copyWith(poll: polls[post.id])).toList();
  }

  @override
  Future<PublishResult> createPost({required String communityId, required String kind, required String body, bool anonymous = false}) async =>
      _publishResult(
        await _db.rpc('create_community_post', params: {'p_community': communityId, 'p_kind': kind, 'p_body': body, 'p_anonymous': anonymous}),
      );

  @override
  Future<PublishResult> createPollPost({required String communityId, required String question, required List<String> options, bool anonymous = false}) async =>
      _publishResult(await _db.rpc('create_poll_post', params: {'p_community': communityId, 'p_question': question, 'p_options': options, 'p_anonymous': anonymous}));

  @override
  Future<CommunityPoll> voteCommunityPoll(String postId, String optionId) async {
    final result = await _db.rpc('vote_community_poll', params: {'p_post': postId, 'p_option': optionId}) as List<dynamic>;
    return CommunityPoll.fromJson(Map<String, dynamic>.from(result.first as Map));
  }

  @override
  Future<PublishResult> editPost(String postId, String body) async =>
      _publishResult(await _db.rpc('edit_post', params: {'p_post': postId, 'p_body': body}));

  @override
  Future<void> deletePost(String postId) async {
    await _db.rpc('delete_post', params: {'p_post': postId});
  }

  @override
  Future<void> setPostComments(String postId, bool enabled) async {
    await _db.rpc('set_post_comments', params: {'p_post': postId, 'p_enabled': enabled});
  }

  @override
  Future<int> reactToPost(String postId, bool on) async =>
      ((await _db.rpc('react_to_post', params: {'p_post': postId, 'p_on': on})) as num).toInt();

  @override
  Future<void> savePost(String postId, bool saved) async {
    await _db.rpc('save_post', params: {'p_post': postId, 'p_on': saved});
  }

  @override
  Future<void> hidePost(String postId) async {
    await _db.rpc('hide_post', params: {'p_post': postId});
  }

  @override
  Future<List<PostComment>> postComments(String postId) async =>
      _rows(await _db.rpc('post_comments', params: {'p_post': postId})).map(PostComment.fromRow).toList();

  @override
  Future<PublishResult> addComment(String postId, String body) async =>
      _publishResult(await _db.rpc('add_comment', params: {'p_post': postId, 'p_body': body}));

  @override
  Future<PublishResult> editComment(String commentId, String body) async =>
      _publishResult(await _db.rpc('edit_comment', params: {'p_comment': commentId, 'p_body': body}));

  @override
  Future<void> deleteComment(String commentId) async {
    await _db.rpc('delete_comment', params: {'p_comment': commentId});
  }

  @override
  Future<bool> canManageEvents() async => (await _db.rpc('can_manage_events')) as bool? ?? false;

  @override
  Future<List<ZayaEvent>> events() async {
    final rows = await _db.rpc('events_feed', params: {'p_limit': 100}) as List;
    return [for (final row in rows) ZayaEvent.fromRow(Map<String, dynamic>.from(row as Map))];
  }

  @override
  Future<void> saveEvent({
    String? eventId,
    required String title,
    required String category,
    required String description,
    required String city,
    required String countryCode,
    required DateTime startsAt,
    required int ticketPriceGnf,
    required int capacity,
    String? posterUrl,
    String? promoCode,
    int? promoPercent,
    int? promoLimit,
  }) async {
    await _db.rpc(
      'admin_save_event',
      params: {
        'p_id': eventId,
        'p_data': {
          'title': title,
          'category': category,
          'description': description,
          'city': city,
          'country_code': countryCode,
          'starts_at': startsAt.toUtc().toIso8601String(),
          'ticket_price_gnf': ticketPriceGnf,
          'capacity': capacity,
          'poster_url': posterUrl,
          'promo_code': promoCode,
          'promo_percent': promoPercent,
          'promo_limit': promoLimit,
        },
      },
    );
  }

  @override
  Future<String> uploadEventPoster(Uint8List bytes, {required String extension}) async {
    final normalized = extension.toLowerCase().replaceFirst('.', '');
    final contentType = switch (normalized) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final path = '$_uid/${DateTime.now().microsecondsSinceEpoch}.$normalized';
    await _db.storage
        .from('event-posters')
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: contentType, upsert: false));
    return _db.storage.from('event-posters').getPublicUrl(path);
  }

  @override
  Future<void> cancelEvent(String eventId) async => _db.rpc('admin_cancel_event', params: {'p_id': eventId});

  @override
  Future<EventQuote> eventQuote(String eventId, int quantity, {String? promoCode}) async {
    final result = Map<String, dynamic>.from(
      await _db.rpc('my_event_quote', params: {'p_event': eventId, 'p_quantity': quantity, 'p_promo_code': promoCode})
          as Map,
    );
    return EventQuote.fromRow(result);
  }

  @override
  Future<EventReservation> reserveFreeEvent(String eventId, int quantity, {String? promoCode}) async {
    final result = Map<String, dynamic>.from(
      await _db.rpc(
            'my_event_reserve_free',
            params: {'p_event': eventId, 'p_quantity': quantity, 'p_promo_code': promoCode},
          )
          as Map,
    );
    return EventReservation.fromRow(result);
  }

  @override
  Future<EventCheckout> startEventPayment(String eventId, int quantity, {String? promoCode}) async {
    final FunctionResponse response;
    try {
      response = await _db.functions.invoke(
        'djomy-event-payment',
        body: {'event_id': eventId, 'quantity': quantity, 'promo_code': promoCode},
      );
    } on FunctionsFetchException {
      throw const EventPaymentException('network');
    } on FunctionException catch (error) {
      throw EventPaymentException(_paymentErrorCode(error.details));
    }
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      throw const EventPaymentException('payment_provider_unavailable');
    }
    return EventCheckout.fromRow(Map<String, dynamic>.from(response.data as Map));
  }

  @override
  Future<PremiumCheckout> startPremiumPayment(String planCode) async {
    final FunctionResponse response;
    try {
      response = await _db.functions.invoke('djomy-premium-payment', body: {'plan_code': planCode});
    } on FunctionsFetchException {
      throw const EventPaymentException('network');
    } on FunctionException catch (error) {
      throw EventPaymentException(_paymentErrorCode(error.details));
    }
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      throw const EventPaymentException('payment_provider_unavailable');
    }
    return PremiumCheckout.fromRow(Map<String, dynamic>.from(response.data as Map));
  }

  @override
  Future<BoostCheckout> startBoostPayment() async {
    final FunctionResponse response;
    try {
      response = await _db.functions.invoke('djomy-premium-payment', body: {'product': 'boost'});
    } on FunctionsFetchException {
      throw const EventPaymentException('network');
    } on FunctionException catch (error) {
      throw EventPaymentException(_paymentErrorCode(error.details));
    }
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      throw const EventPaymentException('payment_provider_unavailable');
    }
    return BoostCheckout.fromRow(Map<String, dynamic>.from(response.data as Map));
  }

  /// Boutique fermée si la fonction serveur n'existe pas encore (migration 0124 absente) : l'écran affiche « bientôt ».
  @override
  Future<CreditStore> creditStore() async {
    try {
      final row = await _db.rpc('credit_store');
      if (row is Map) return CreditStore.fromRow(Map<String, dynamic>.from(row));
    } catch (_) {
      // Repli : boutique fermée.
    }
    return CreditStore.closed;
  }

  @override
  Future<CreditCheckout> startCreditPayment(String packCode) async {
    final FunctionResponse response;
    try {
      response = await _db.functions.invoke(
        'djomy-premium-payment',
        body: {'product': 'credits', 'pack_code': packCode},
      );
    } on FunctionsFetchException {
      throw const EventPaymentException('network');
    } on FunctionException catch (error) {
      throw EventPaymentException(_paymentErrorCode(error.details));
    }
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      throw const EventPaymentException('payment_provider_unavailable');
    }
    return CreditCheckout.fromRow(Map<String, dynamic>.from(response.data as Map));
  }

  @override
  Future<CreditSpend> spendCredits(String use) async {
    try {
      final row = await _db.rpc('spend_credits', params: {'p_use': use});
      return CreditSpend.fromRow(Map<String, dynamic>.from(row as Map));
    } on PostgrestException catch (error) {
      throw EventPaymentException(
        RegExp(r'[A-Z][A-Z0-9_]{3,}').stringMatch(error.message) ?? 'payment_provider_unavailable',
      );
    }
  }

  @override
  Future<DateTime?> activeBoostEndsAt() async {
    try {
      final row = await _db.rpc('my_boost_status');
      if (row is Map && row['active'] == true && row['ends_at'] is String) {
        return DateTime.tryParse(row['ends_at'] as String);
      }
    } catch (_) {
      // Serveur sans 0122 ou hors connexion : aucun Boost affiché.
    }
    return null;
  }

  /// Même principe que les billets : relecture serveur chez Djomy, sinon dernier statut connu en base.
  /// Sert aussi au Boost (références ZB-) et aux crédits (ZC-).
  @override
  Future<String> premiumPaymentStatus(String reference) async {
    try {
      final response = await _db.functions.invoke(
        'djomy-premium-payment',
        body: {'action': 'verify', 'reference': reference},
      );
      final data = response.data;
      if (data is Map && data['status'] is String) return data['status'] as String;
    } catch (_) {
      // Repli ci-dessous.
    }
    final result = Map<String, dynamic>.from(
      await _db.rpc('my_premium_payment_status', params: {'p_reference': reference}) as Map,
    );
    return result['status'] as String? ?? 'pending_payment';
  }

  static String _paymentErrorCode(Object? details) {
    var data = details;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        return 'payment_provider_unavailable';
      }
    }
    if (data is Map && data['error'] is String) return data['error'] as String;
    return 'payment_provider_unavailable';
  }

  /// Le serveur relit le statut chez Djomy (transaction liée à la commande) avant de répondre ;
  /// à défaut (réseau, vérification trop rapprochée), on lit le dernier statut connu en base.
  @override
  Future<String> eventPaymentStatus(String reference) async {
    try {
      final response = await _db.functions.invoke(
        'djomy-event-payment',
        body: {'action': 'verify', 'reference': reference},
      );
      final data = response.data;
      if (data is Map && data['status'] is String) return data['status'] as String;
    } catch (_) {
      // Repli ci-dessous.
    }
    final result = Map<String, dynamic>.from(
      await _db.rpc('my_event_payment_status', params: {'p_reference': reference}) as Map,
    );
    return result['status'] as String? ?? 'pending_payment';
  }

  @override
  Future<void> reportPost(String postId, {required String reason, String? details}) async {
    await _db.rpc('report_post', params: {'p_post': postId, 'p_reason': reason, 'p_details': details});
  }

  @override
  Future<void> reportComment(String commentId, {required String reason, String? details}) async {
    await _db.rpc('report_comment', params: {'p_comment': commentId, 'p_reason': reason, 'p_details': details});
  }
}
