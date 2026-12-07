import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/repository.dart';

/// Une ligne de l'historique (migration 0072) : type, nombre regroupé, date, lue ou non. Aucun contenu privé.
/// Nom et photo de la personne seulement quand le serveur les autorise (0118 : match, message, compliment, appel,
/// visite pour un membre Premium).
class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.kind,
    required this.count,
    required this.at,
    this.read = false,
    this.sourceName,
    this.sourcePhotoPath,
    this.callType,
    this.callStatus,
    this.entityId,
    this.system = false,
    this.title,
    this.body,
    this.targetUrl,
    this.content = const [],
  });

  factory NotificationItem.fromJson(Map<String, dynamic> j) => NotificationItem(
        id: j['id'].toString(),
        kind: j['kind'] as String,
        count: (j['count'] as num?)?.toInt() ?? 1,
        at: DateTime.parse(j['at'] as String),
        read: j['read'] == true,
        sourceName: j['source_name'] as String?,
        sourcePhotoPath: j['source_photo_path'] as String?,
        callType: j['call_type'] as String?,
        callStatus: j['call_status'] as String?,
        entityId: j['entity_id'] as String?,
        system: j['system'] == true,
        title: j['title'] as String?,
        body: j['body'] as String?,
        targetUrl: j['target_url'] as String?,
        content: (j['content'] as List?)
                ?.whereType<Map>()
                .map((block) => Map<String, dynamic>.from(block))
                .toList(growable: false) ??
            const [],
      );

  final String id;
  final String
      kind; // like | match | message | visit | premium | verification | flower | call | promotion | advertisement | announcement | maintenance | event
  final int count;
  final DateTime at;
  final bool read;
  final String? sourceName;
  final String? sourcePhotoPath;
  final String? callType; // audio | video (appels, 0118)
  final String? callStatus; // ringing | accepted | declined | cancelled | missed | ended
  final String? entityId;
  final bool system;
  final String? title;
  final String? body;
  final String? targetUrl;
  final List<Map<String, dynamic>> content;
}

/// Réglages de livraison push. Ils ne masquent jamais les notifications de l'historique dans l'application.
class NotificationPreferences {
  const NotificationPreferences({required this.pushEnabled, required this.categories});

  factory NotificationPreferences.defaults() => NotificationPreferences(
        pushEnabled: true,
        categories: const {
          'message': true,
          'match': true,
          'like': true,
          'visit': true,
          'premium': true,
          'verification': true,
          'birthday': true,
          'flower': true,
          'call': true,
        },
      );

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    final defaults = NotificationPreferences.defaults();
    final raw = json['categories'];
    final categories = raw is Map
        ? {
            for (final entry in defaults.categories.entries) entry.key: (raw[entry.key] as bool?) ?? entry.value,
          }
        : defaults.categories;
    return NotificationPreferences(
      pushEnabled: json['push_enabled'] as bool? ?? defaults.pushEnabled,
      categories: categories,
    );
  }

  final bool pushEnabled;
  final Map<String, bool> categories;

  NotificationPreferences copyWith({bool? pushEnabled, Map<String, bool>? categories}) =>
      NotificationPreferences(pushEnabled: pushEnabled ?? this.pushEnabled, categories: categories ?? this.categories);
}

/// Historique tenu par le serveur ; l'application lit, puis marque comme lu à l'ouverture de l'écran.
abstract class NotificationsService {
  Future<List<NotificationItem>> list({int limit = 50});
  Future<void> markAllRead();
  Future<void> markRead(NotificationItem item);
  Future<int> unreadCount();
  Future<NotificationPreferences> preferences();
  Future<void> savePreferences(NotificationPreferences preferences);
  Future<bool> canManage();
  Future<void> publishSystemNotification({
    required String kind,
    required String title,
    required String body,
    String? targetUrl,
  });
  Future<void> archiveSystemNotification(String id);

  static NotificationsService forRepository(ZayaRepository repo) =>
      repo.isDemo ? const NoNotifications() : SupabaseNotifications(Supabase.instance.client);
}

/// Mode démo : jamais de fausse notification (CDC §22.17).
class NoNotifications implements NotificationsService {
  const NoNotifications();
  @override
  Future<List<NotificationItem>> list({int limit = 50}) async => const [];
  @override
  Future<void> markAllRead() async {}
  @override
  Future<void> markRead(NotificationItem item) async {}
  @override
  Future<int> unreadCount() async => 0;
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

class SupabaseNotifications implements NotificationsService {
  SupabaseNotifications(this._db);
  final SupabaseClient _db;

  @override
  Future<List<NotificationItem>> list({int limit = 50}) async {
    final rows = await _db.rpc('my_notifications', params: {'p_limit': limit}) as List;
    return [for (final r in rows) NotificationItem.fromJson(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<void> markAllRead() async => _db.rpc('mark_notifications_read');

  @override
  Future<void> markRead(NotificationItem item) async => _db.rpc('mark_notification_read', params: {
        'p_id': item.id,
        'p_system': item.system,
      });

  @override
  Future<int> unreadCount() async => ((await _db.rpc('unread_notifications_count')) as num?)?.toInt() ?? 0;

  @override
  Future<NotificationPreferences> preferences() async => NotificationPreferences.fromJson(
        Map<String, dynamic>.from(await _db.rpc('my_notification_preferences') as Map),
      );

  @override
  Future<void> savePreferences(NotificationPreferences preferences) async => _db.rpc(
        'save_my_notification_preferences',
        params: {'p_push_enabled': preferences.pushEnabled, 'p_categories': preferences.categories},
      );

  @override
  Future<bool> canManage() async => (await _db.rpc('can_manage_system_notifications')) as bool? ?? false;

  @override
  Future<void> publishSystemNotification({
    required String kind,
    required String title,
    required String body,
    String? targetUrl,
  }) async =>
      _db.rpc('admin_publish_system_notification', params: {
        'p_kind': kind,
        'p_title': title,
        'p_body': body,
        'p_target_url': targetUrl,
      });

  @override
  Future<void> archiveSystemNotification(String id) async =>
      _db.rpc('admin_archive_system_notification', params: {'p_notification': id});
}
