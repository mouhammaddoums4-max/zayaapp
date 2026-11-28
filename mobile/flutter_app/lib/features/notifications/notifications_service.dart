import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/repository.dart';

/// Une ligne de l'historique (migration 0072) : type, nombre regroupé, date, lue ou non. Aucun nom ni contenu privé.
class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.kind,
    required this.count,
    required this.at,
    this.read = false,
    this.sourceName,
    this.entityId,
  });

  factory NotificationItem.fromJson(Map<String, dynamic> j) => NotificationItem(
        id: (j['id'] as num).toInt(),
        kind: j['kind'] as String,
        count: (j['count'] as num?)?.toInt() ?? 1,
        at: DateTime.parse(j['at'] as String),
        read: j['read'] == true,
        sourceName: j['source_name'] as String?,
        entityId: j['entity_id'] as String?,
      );

  final int id;
  final String kind; // like | match | message | visit | premium
  final int count;
  final DateTime at;
  final bool read;
  final String? sourceName;
  final String? entityId;
}

/// Historique tenu par le serveur ; l'application lit, puis marque comme lu à l'ouverture de l'écran.
abstract class NotificationsService {
  Future<List<NotificationItem>> list({int limit = 50});
  Future<void> markAllRead();
  Future<int> unreadCount();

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
  Future<int> unreadCount() async => 0;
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
  Future<int> unreadCount() async => ((await _db.rpc('unread_notifications_count')) as num?)?.toInt() ?? 0;
}
