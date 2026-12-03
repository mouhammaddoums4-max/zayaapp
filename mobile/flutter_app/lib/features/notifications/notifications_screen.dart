import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/notifications/push_notifications.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../likes/likes_screen.dart';
import '../chat/chat_screen.dart';
import '../chat/conversations_screen.dart';
import '../chat/incoming_calls.dart';
import '../discovery/profile_widgets.dart';
import '../events/event_screens.dart';
import '../premium/premium_screens.dart';
import '../profile/profile_visitors_screen.dart';
import '../profile/verification_screen.dart';
import 'notification_settings_screen.dart';
import 'notifications_service.dart';

/// Centre des notifications liées à l'activité du membre. Les annonces de l'équipe sont dans ZAYA Broadcast.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.service, this.photoBuilder});
  final NotificationsService? service;

  /// Photo ronde de la personne ; par défaut la photo du serveur (remplaçable pour les tests et aperçus).
  final NotificationPhotoBuilder? photoBuilder;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> with WidgetsBindingObserver {
  late final NotificationsService _service =
      widget.service ?? NotificationsService.forRepository(Session.read(context).repo);
  late Future<_NotificationPageData> _items = _load();
  StreamSubscription<String>? _live;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Une notification qui arrive pendant que l'écran est ouvert s'affiche aussitôt.
    if (widget.service == null) {
      _live = Session.read(context).signals.listen((kind) {
        if (mounted &&
            const {
                  'like',
                  'flower',
                  'match',
                  'message',
                  'visit',
                  'premium',
                  'verification',
                  'call',
                  'call_update',
                  'birthday',
                }
                .contains(kind)) {
          _reload();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _live?.cancel();
    super.dispose();
  }

  Future<_NotificationPageData> _load() async {
    final shouldReadPermission = widget.service == null && !Session.read(context).repo.isDemo;
    final items = (await _service.list()).where((item) => !item.system).toList();
    var canManage = false;
    try {
      canManage = await _service.canManage();
    } catch (_) {
      // Une ancienne version du serveur ne doit pas empêcher la lecture de l'historique.
    }
    bool? permissionAllowed;
    if (shouldReadPermission) {
      permissionAllowed = await PushNotifications.notificationPermissionAllowed();
    }
    return _NotificationPageData(items, canManage, permissionAllowed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _enableNotifications() async {
    final enabled = await PushNotifications.requestPermissionFromUser();
    if (enabled != true && mounted) await Geolocator.openAppSettings();
    if (mounted) await _reload();
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _items = next);
    await next.then((_) {}, onError: (Object _) {});
  }

  Future<void> _markAllRead() async {
    try {
      await _service.markAllRead();
      await _reload();
      if (widget.service == null && mounted) await Session.read(context).refreshBadges();
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    }
  }

  Future<void> _publishSystemNotification() async {
    final draft = await showDialog<_SystemNotificationDraft>(
      context: context,
      builder: (_) => const _SystemNotificationDialog(),
    );
    if (draft == null || !mounted) return;
    try {
      await _service.publishSystemNotification(
        kind: draft.kind,
        title: draft.title,
        body: draft.body,
        targetUrl: draft.targetUrl,
      );
      if (!mounted) return;
      showZayaSnack(context, context.s.notifAdminPublishDone);
      await _reload();
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    }
  }

  Future<void> _archiveSystemNotification(NotificationItem item) async {
    try {
      await _service.archiveSystemNotification(item.id);
      if (!mounted) return;
      showZayaSnack(context, context.s.notifAdminArchived);
      await _reload();
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    }
  }

  Future<void> _open(NotificationItem n) async {
    try {
      await _service.markRead(n);
      await _reload();
      if (widget.service == null && mounted) await Session.read(context).refreshBadges();
    } catch (_) {
      // L'ouverture de la destination reste possible même si l'accusé de lecture échoue.
    }
    if (!mounted) return;
    if (n.system) {
      final rawUrl = n.targetUrl;
      final uri = rawUrl == null ? null : Uri.tryParse(rawUrl);
      if (uri?.scheme == 'zaya') {
        final destination = '${uri!.host}${uri.path}'.replaceAll(RegExp(r'^/+|/+$'), '').toLowerCase();
        switch (destination) {
          case 'likes':
            final navigator = Navigator.of(context);
            await navigator.push(zRoute<void>(LikesScreen(onDiscover: () => navigator.pop())));
            return;
          case 'visitors':
            await Navigator.of(context).push(zRoute<void>(const ProfileVisitorsScreen()));
            return;
          case 'premium':
            await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
            return;
          case 'messages':
            await Navigator.of(context)
                .push(zRoute<void>(ConversationsScreen(onDiscover: () => Navigator.of(context).pop())));
            return;
          case 'events':
            await Navigator.of(context).push(zRoute<void>(Scaffold(
              appBar: AppBar(title: Text(context.s.eventCategoryAll)),
              body: const EventsTab(),
            )));
            return;
          default:
            showZayaSnack(context, context.s.notifSystemLinkInvalid, error: true);
            return;
        }
      }
      if (uri != null) {
        try {
          await launchUrl(uri, mode: LaunchMode.platformDefault);
        } catch (_) {
          if (mounted) showZayaSnack(context, context.s.notifSystemLinkInvalid, error: true);
        }
      }
      return;
    }
    if (n.kind == 'like' || n.kind == 'flower') {
      final navigator = Navigator.of(context);
      await navigator.push(MaterialPageRoute<void>(builder: (_) => LikesScreen(onDiscover: navigator.pop)));
      return;
    }
    if (n.kind == 'visit') {
      await Navigator.of(context).push(zRoute<void>(const ProfileVisitorsScreen()));
      return;
    }
    if (n.kind == 'premium') {
      await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
      return;
    }
    if (n.kind == 'verification') {
      await Navigator.of(context).push(zRoute<void>(const VerificationScreen()));
      return;
    }
    if (n.kind == 'call' && n.entityId != null) {
      // Appel qui sonne encore : écran de réponse ; sinon la conversation, pour rappeler.
      await IncomingCalls.instance.openFromHistory(context, n.entityId!);
      return;
    }
    if ((n.kind == 'message' || n.kind == 'match' || n.kind == 'birthday') && n.entityId != null) {
      try {
        final session = Session.read(context);
        final matches = session.matchesCache ?? await session.repo.matches();
        final match = matches.where((m) => m.matchId == n.entityId).firstOrNull;
        if (match != null && mounted) {
          await Navigator.of(context).push(zRoute<void>(ChatScreen(match: match)));
        }
      } catch (_) {
        if (mounted) showZayaSnack(context, context.s.loadError, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.notifTitle),
        actions: [
          IconButton(
            tooltip: s.notifSettingsTitle,
            onPressed: () => Navigator.of(context).push(zRoute<void>(NotificationSettingsScreen(service: _service))),
            icon: const Icon(Icons.tune_rounded),
          ),
          FutureBuilder<_NotificationPageData>(
            future: _items,
            builder: (context, snapshot) => snapshot.data?.canManage == true
                ? IconButton(
                    tooltip: s.notifAdminPublish,
                    onPressed: _publishSystemNotification,
                    icon: const Icon(Icons.add_alert_outlined),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      body: FutureBuilder<_NotificationPageData>(
        future: _items,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return EmptyState(
              icon: Icons.wifi_off,
              title: s.loadError,
              message: '',
              action: OutlinedButton(onPressed: _reload, child: Text(s.retry)),
            );
          }
          final page = snap.data;
          final items = page?.items ?? const <NotificationItem>[];
          final hasUnread = items.any((item) => !item.read);
          final showPermissionInfo = page?.permissionAllowed == false;
          if (items.isEmpty) {
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
                if (showPermissionInfo) ...[
                  _NotificationPermissionInfo(onEnable: _enableNotifications),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.6,
                  child: EmptyState(
                      icon: Icons.notifications_none_rounded, title: s.notifEmptyTitle, message: s.notifEmptyBody),
                ),
              ]),
            );
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 24 + MediaQuery.paddingOf(context).bottom),
              itemCount: items.length + (hasUnread ? 1 : 0) + (showPermissionInfo ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, i) {
                if (showPermissionInfo && i == 0) {
                  return _NotificationPermissionInfo(onEnable: _enableNotifications);
                }
                final listIndex = i - (showPermissionInfo ? 1 : 0);
                if (hasUnread && listIndex == 0) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _markAllRead,
                      icon: const Icon(Icons.done_all_rounded),
                      label: Text(s.notifMarkAllRead),
                    ),
                  );
                }
                final item = items[listIndex - (hasUnread ? 1 : 0)];
                return _NotificationTile(
                  item: item,
                  photoBuilder: widget.photoBuilder,
                  onTap: () => _open(item),
                  onArchive: page?.canManage == true && item.system ? () => _archiveSystemNotification(item) : null,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _NotificationPageData {
  const _NotificationPageData(this.items, this.canManage, this.permissionAllowed);
  final List<NotificationItem> items;
  final bool canManage;
  final bool? permissionAllowed;
}

class _NotificationPermissionInfo extends StatelessWidget {
  const _NotificationPermissionInfo({required this.onEnable});
  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [ZColor(0xFFFFF0F3), ZColor(0xFFFFF8F0)]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: ZColors.brand.withValues(alpha: 0.14)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.notifications_active_outlined, color: ZColors.brand, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.s.notifPermissionTitle,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(context.s.notifPermissionBody, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onEnable,
                icon: const Icon(Icons.notifications_outlined, size: 18),
                label: Text(context.s.notifPermissionAction),
                style: TextButton.styleFrom(foregroundColor: ZColors.brandDark, padding: EdgeInsets.zero),
              ),
            ]),
          ),
        ]),
      );
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.item, required this.onTap, this.onArchive, this.photoBuilder});
  final NotificationItem item;
  final NotificationPhotoBuilder? photoBuilder;
  final VoidCallback onTap;
  final VoidCallback? onArchive;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final (IconData memberIcon, String memberText) = switch (item.kind) {
      'flower' => (
          Icons.volunteer_activism_rounded,
          item.sourceName == null
              ? s.flowerComplimentReceivedTitle
              : '${s.flowerComplimentReceivedTitle} : ${item.sourceName}',
        ),
      'like' => (Icons.favorite_rounded, s.notifLike(item.count)),
      'match' => (
          Icons.diversity_1_rounded,
          item.sourceName == null ? s.notifMatch(item.count) : s.notifMatchFrom(item.sourceName!, item.count)
        ),
      'message' => (
          Icons.chat_bubble_rounded,
          item.sourceName == null ? s.notifMessage(item.count) : s.notifMessageFrom(item.sourceName!, item.count)
        ),
      'visit' => (
          Icons.visibility_rounded,
          item.sourceName == null ? s.notifVisit(item.count) : s.notifVisitFrom(item.sourceName!)
        ),
      'call' => (
          item.callType == 'video' ? Icons.videocam_rounded : Icons.call_rounded,
          s.notifCall(item.sourceName, video: item.callType == 'video', missed: _missedCall(item))
        ),
      'birthday' => (Icons.cake_rounded, s.notifBirthday(item.count)),
      'verification' => (Icons.verified_rounded, s.notifVerifiedProfile),
      _ => (Icons.workspace_premium_rounded, s.notifPremium),
    };
    final unread = !item.read;
    final text = item.system ? item.title ?? _systemKindLabel(s, item.kind) : memberText;
    final icon = item.system ? _systemKindIcon(item.kind) : memberIcon;
    return Material(
      color: unread ? ZColors.primarySoft : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            NotificationAvatar(item: item, icon: icon, photoBuilder: photoBuilder),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(text,
                    style: GoogleFonts.inter(
                        fontSize: 15, fontWeight: unread ? FontWeight.w700 : FontWeight.w500, color: ZColors.ink)),
                if (item.system && (item.body?.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 3),
                  Text(item.body!, style: Theme.of(context).textTheme.bodyMedium),
                ],
                const SizedBox(height: 5),
                Row(children: [
                  Text(formatRelative(item.at), style: Theme.of(context).textTheme.bodySmall),
                  const Spacer(),
                  Text(
                    unread ? s.notifUnread : s.notifRead,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: unread ? ZColors.primaryDark : ZColors.muted,
                          fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                        ),
                  ),
                ]),
              ]),
            ),
            if (onArchive != null)
              PopupMenuButton<String>(
                tooltip: s.notifAdminArchive,
                onSelected: (_) => onArchive!(),
                itemBuilder: (_) => [PopupMenuItem(value: 'archive', child: Text(s.notifAdminArchive))],
              ),
            if (unread)
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: ZColors.primary, shape: BoxShape.circle),
              ),
          ]),
        ),
      ),
    );
  }

  static bool _missedCall(NotificationItem item) =>
      const {'missed', 'cancelled'}.contains(item.callStatus);

  String _systemKindLabel(ZStrings s, String kind) => switch (kind) {
        'promotion' => s.notifKindPromotion,
        'advertisement' => s.notifKindAdvertisement,
        'announcement' => s.notifKindAnnouncement,
        'maintenance' => s.notifKindMaintenance,
        'event' => s.notifKindEvent,
        _ => s.notifTitle,
      };

  IconData _systemKindIcon(String kind) => switch (kind) {
        'promotion' => Icons.local_offer_rounded,
        'advertisement' => Icons.campaign_rounded,
        'announcement' => Icons.info_outline_rounded,
        'maintenance' => Icons.build_circle_outlined,
        'event' => Icons.event_available_rounded,
        _ => Icons.notifications_rounded,
      };
}

typedef NotificationPhotoBuilder = Widget Function(NotificationItem item, double size);

/// Rond de la notification : photo de la personne avec un petit badge du type, ou pictogramme du type seul.
class NotificationAvatar extends StatelessWidget {
  const NotificationAvatar({super.key, required this.item, required this.icon, this.size = 50, this.photoBuilder});
  final NotificationItem item;
  final IconData icon;
  final double size;
  final NotificationPhotoBuilder? photoBuilder;

  (Color, Color) get _colors {
    if (item.system) return (ZColors.ink, ZColors.fill);
    return switch (item.kind) {
      'like' || 'flower' || 'match' || 'birthday' => (ZColors.brand, ZColors.brandSoft),
      'verification' => (ZColors.verified, ZColors.verified.withValues(alpha: 0.12)),
      'premium' => (ZColors.premium, ZColors.premium.withValues(alpha: 0.14)),
      'call' => const {'missed', 'cancelled', 'declined'}.contains(item.callStatus)
          ? (ZColors.danger, ZColors.dangerSoft)
          : (ZColors.success, ZColors.success.withValues(alpha: 0.12)),
      _ => (ZColors.ink, ZColors.fill),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (color, soft) = _colors;
    final name = item.sourceName;
    if (!item.system && (item.sourcePhotoPath != null || name != null)) {
      final badge = size * 0.42;
      return SizedBox(
        width: size,
        height: size,
        child: Stack(clipBehavior: Clip.none, children: [
          photoBuilder?.call(item, size) ??
              RemoteAvatar(name: name ?? '', photoPath: item.sourcePhotoPath, size: size),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: badge,
              height: badge,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Icon(icon, color: Colors.white, size: badge * 0.55),
            ),
          ),
        ]),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
      child: Icon(icon, color: color, size: size * 0.46),
    );
  }
}

class _SystemNotificationDraft {
  const _SystemNotificationDraft({required this.kind, required this.title, required this.body, this.targetUrl});
  final String kind;
  final String title;
  final String body;
  final String? targetUrl;
}

class _SystemNotificationDialog extends StatefulWidget {
  const _SystemNotificationDialog();

  @override
  State<_SystemNotificationDialog> createState() => _SystemNotificationDialogState();
}

class _SystemNotificationDialogState extends State<_SystemNotificationDialog> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _url = TextEditingController();
  String _kind = 'announcement';
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _url.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _title.text.trim();
    final body = _body.text.trim();
    final url = _url.text.trim();
    if (title.length < 3 || body.isEmpty) {
      setState(() => _error = context.s.requiredField);
      return;
    }
    if (url.isNotEmpty && !(url.startsWith('https://') || url.startsWith('zaya://'))) {
      setState(() => _error = context.s.notifSystemLinkInvalid);
      return;
    }
    Navigator.of(context).pop(_SystemNotificationDraft(
      kind: _kind,
      title: title,
      body: body,
      targetUrl: url.isEmpty ? null : url,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(context.s.notifAdminPublish),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: InputDecoration(labelText: context.s.notifTitle),
              items: [
                DropdownMenuItem(value: 'announcement', child: Text(context.s.notifKindAnnouncement)),
                DropdownMenuItem(value: 'promotion', child: Text(context.s.notifKindPromotion)),
                DropdownMenuItem(value: 'advertisement', child: Text(context.s.notifKindAdvertisement)),
                DropdownMenuItem(value: 'event', child: Text(context.s.notifKindEvent)),
                DropdownMenuItem(value: 'maintenance', child: Text(context.s.notifKindMaintenance)),
              ],
              onChanged: (value) => setState(() => _kind = value ?? 'announcement'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _title,
              maxLength: 100,
              decoration: InputDecoration(labelText: context.s.notifSystemTitleField),
              onChanged: (_) => setState(() => _error = null),
            ),
            TextField(
              controller: _body,
              minLines: 3,
              maxLines: 6,
              maxLength: 1200,
              decoration: InputDecoration(labelText: context.s.notifSystemBodyField),
              onChanged: (_) => setState(() => _error = null),
            ),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(labelText: context.s.notifSystemLinkField),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(_error!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.danger)),
              ),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.s.cancel)),
          FilledButton(onPressed: _submit, child: Text(context.s.notifPublishSystemAction)),
        ],
      );
}
