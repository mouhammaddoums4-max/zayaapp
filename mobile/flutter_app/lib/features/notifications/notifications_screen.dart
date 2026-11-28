import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../likes/likes_screen.dart';
import '../chat/chat_screen.dart';
import '../premium/premium_screens.dart';
import '../profile/profile_visitors_screen.dart';
import 'notifications_service.dart';

/// Centre de notifications ouvert depuis la cloche de l'en-tête de Découvrir : historique tenu par le serveur
/// (migration 0072), mis à jour en direct, marqué comme lu à l'ouverture. Jamais de fausse notification (CDC §22.17).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.service});
  final NotificationsService? service;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationsService _service =
      widget.service ?? NotificationsService.forRepository(Session.read(context).repo);
  late Future<List<NotificationItem>> _items = _load();
  StreamSubscription<String>? _live;

  @override
  void initState() {
    super.initState();
    // Une notification qui arrive pendant que l'écran est ouvert s'affiche aussitôt.
    if (widget.service == null) {
      _live = Session.read(context).signals.listen((kind) {
        if (mounted && const {'like', 'match', 'message', 'visit', 'premium'}.contains(kind)) _reload();
      });
    }
  }

  @override
  void dispose() {
    _live?.cancel();
    super.dispose();
  }

  Future<List<NotificationItem>> _load() async {
    final items = await _service.list();
    // Ouvrir l'écran vaut lecture ; l'affichage garde la mise en avant des nouveautés jusqu'à la prochaine visite.
    unawaited(_service.markAllRead().then((_) {
      if (mounted) unawaited(Session.read(context).refreshBadges());
    }, onError: (Object _) {}));
    return items;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _items = next);
    await next.then((_) {}, onError: (Object _) {});
  }

  Future<void> _open(NotificationItem n) async {
    if (n.kind == 'like') {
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
    if ((n.kind == 'message' || n.kind == 'match') && n.entityId != null) {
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
      appBar: AppBar(title: Text(s.notifTitle)),
      body: FutureBuilder<List<NotificationItem>>(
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
          final items = snap.data ?? const <NotificationItem>[];
          if (items.isEmpty) {
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(children: [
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
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, i) => _NotificationTile(item: items[i], onTap: () => _open(items[i])),
            ),
          );
        },
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.item, required this.onTap});
  final NotificationItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final (IconData icon, String text) = switch (item.kind) {
      'like' => (Icons.favorite_rounded, s.notifLike(item.count)),
      'match' => (
          Icons.diversity_1_rounded,
          item.sourceName == null ? s.notifMatch(item.count) : s.notifMatchFrom(item.sourceName!, item.count)
        ),
      'message' => (
          Icons.chat_bubble_rounded,
          item.sourceName == null ? s.notifMessage(item.count) : s.notifMessageFrom(item.sourceName!, item.count)
        ),
      'visit' => (Icons.visibility_rounded, s.notifVisit(item.count)),
      _ => (Icons.workspace_premium_rounded, s.notifPremium),
    };
    final unread = !item.read;
    return Material(
      color: unread ? ZColors.primarySoft : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: unread ? Colors.white : ZColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: ZColors.primary, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(text,
                    style: GoogleFonts.inter(
                        fontSize: 15, fontWeight: unread ? FontWeight.w700 : FontWeight.w500, color: ZColors.ink)),
                const SizedBox(height: 2),
                Text(formatRelative(item.at), style: Theme.of(context).textTheme.bodySmall),
              ]),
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
}
