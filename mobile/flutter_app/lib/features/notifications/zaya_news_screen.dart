import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../events/event_screens.dart';
import '../likes/likes_screen.dart';
import '../premium/premium_screens.dart';
import '../profile/profile_visitors_screen.dart';
import 'notifications_service.dart';

/// Fil officiel ZAYA dans la messagerie. Il réutilise les annonces publiées par l'équipe,
/// avec un état de lecture individuel géré par Supabase.
class ZayaNewsScreen extends StatefulWidget {
  const ZayaNewsScreen({super.key});

  @override
  State<ZayaNewsScreen> createState() => _ZayaNewsScreenState();
}

class _ZayaNewsScreenState extends State<ZayaNewsScreen> {
  late final NotificationsService _service = NotificationsService.forRepository(Session.read(context).repo);
  late Future<List<NotificationItem>> _future = _load();

  Future<List<NotificationItem>> _load() async {
    final items = (await _service.list(limit: 200)).where((item) => item.system).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final unread = items.where((item) => !item.read).toList();
    if (unread.isNotEmpty) {
      await Future.wait(unread.map(_service.markRead));
      if (mounted) unawaited(Session.read(context).refreshBadges());
      return (await _service.list(limit: 200)).where((item) => item.system).toList()
        ..sort((a, b) => b.at.compareTo(a.at));
    }
    return items;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    await next.then((_) {}, onError: (Object _) {});
  }

  Future<void> _openLink(String? value) async {
    if (value == null) return;
    final uri = Uri.tryParse(value);
    if (uri == null) return;
    if (uri.scheme == 'https') {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
      return;
    }
    if (uri.scheme != 'zaya' || !mounted) return;
    final destination = '${uri.host}${uri.path}'.replaceAll(RegExp(r'^/+|/+$'), '').toLowerCase();
    final navigator = Navigator.of(context);
    switch (destination) {
      case 'likes':
        await navigator.push(zRoute<void>(LikesScreen(onDiscover: navigator.pop)));
        break;
      case 'visitors':
        await navigator.push(zRoute<void>(const ProfileVisitorsScreen()));
        break;
      case 'premium':
        await navigator.push(zRoute<void>(const PremiumScreen()));
        break;
      case 'messages':
        navigator.pop();
        break;
      case 'events':
        await navigator.push(zRoute<void>(Scaffold(
          appBar: AppBar(title: Text(context.s.eventCategoryAll)),
          body: const EventsTab(),
        )));
        break;
      default:
        showZayaSnack(context, context.s.notifSystemLinkInvalid, error: true);
    }
  }

  String _dateLabel(DateTime value) {
    final date = value.toLocal();
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${date.day}/${date.month}/${date.year} · $hour:$minute';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(color: ZColors.brand, shape: BoxShape.circle),
            padding: const EdgeInsets.all(7),
            child: Image.asset('assets/brand/zaya_logo.png', fit: BoxFit.contain),
          ),
          const SizedBox(width: 10),
          Text(context.s.zayaNewsTitle),
          const SizedBox(width: 7),
          const Icon(Icons.verified_rounded, size: 18, color: ZColors.verified),
        ],
      ),
    ),
    body: RefreshIndicator(
      color: ZColors.brand,
      onRefresh: _reload,
      child: FutureBuilder<List<NotificationItem>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ListView(
              children: [
                const SizedBox(height: 180),
                Center(child: Text(context.s.loadError)),
              ],
            );
          }
          final items = snapshot.data ?? const <NotificationItem>[];
          if (items.isEmpty) {
            return ListView(
              children: [
                const SizedBox(height: 100),
                Icon(Icons.mark_chat_unread_outlined, size: 46, color: ZColors.subtle),
                const SizedBox(height: 12),
                Center(child: Text(context.s.zayaNewsEmpty)),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            itemCount: items.length + 1,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Text(
                    context.s.zayaNewsSubtitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              }
              final item = items[index - 1];
              return Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.88),
                  child: Material(
                    color: ZColors.fill,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(6),
                      topRight: Radius.circular(20),
                      bottomLeft: Radius.circular(20),
                      bottomRight: Radius.circular(20),
                    ),
                    child: InkWell(
                      onTap: item.targetUrl == null ? null : () => _openLink(item.targetUrl),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(6),
                        topRight: Radius.circular(20),
                        bottomLeft: Radius.circular(20),
                        bottomRight: Radius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title ?? context.s.zayaNewsTitle,
                              style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700, color: ZColors.ink),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              item.body ?? '',
                              style: GoogleFonts.inter(fontSize: 15, height: 1.42, color: ZColors.ink2),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _dateLabel(item.at),
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: ZColors.muted),
                                ),
                                if (item.targetUrl != null) ...[
                                  const SizedBox(width: 12),
                                  Text(
                                    context.s.zayaNewsOpenLink,
                                    style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ZColors.brandDark),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
