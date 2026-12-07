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

  String? _safeBroadcastUrl(Object? raw, {bool media = false}) {
    if (raw is! String) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.hasAuthority == false) return null;
    if (media) return uri.scheme == 'https' ? raw : null;
    return uri.scheme == 'https' || uri.scheme == 'zaya' ? raw : null;
  }

  Widget _broadcastText(Map<String, dynamic> block) {
    final rawSegments = block['segments'];
    final segments = rawSegments is List ? rawSegments.whereType<Map>().toList() : const [];
    final heading = block['format'] == 'heading' || block['format'] == 'subheading';
    final spans = <TextSpan>[];
    for (final raw in segments) {
      final segment = Map<String, dynamic>.from(raw);
      final text = segment['text'];
      if (text is! String || text.isEmpty) continue;
      spans.add(TextSpan(
        text: text,
        style: TextStyle(
          fontWeight: segment['bold'] == true ? FontWeight.w700 : FontWeight.normal,
          fontStyle: segment['italic'] == true ? FontStyle.italic : FontStyle.normal,
          decoration: segment['underline'] == true ? TextDecoration.underline : TextDecoration.none,
        ),
      ));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text.rich(
        TextSpan(children: spans),
        style: GoogleFonts.inter(
          fontSize: block['format'] == 'heading' ? 19 : block['format'] == 'subheading' ? 16 : 15,
          height: 1.42,
          fontWeight: heading ? FontWeight.w700 : FontWeight.normal,
          color: heading ? ZColors.brandDark : ZColors.ink2,
        ),
      ),
    );
  }

  Widget _broadcastBlock(Map<String, dynamic> block) {
    final type = block['type'];
    if (type == 'text') return _broadcastText(block);
    if (type == 'image') {
      final url = _safeBroadcastUrl(block['url'], media: true);
      if (url == null) return const SizedBox.shrink();
      final link = _safeBroadcastUrl(block['link_url']);
      final image = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            height: 150,
            color: ZColors.fill,
            alignment: Alignment.center,
            child: Icon(Icons.broken_image_outlined, color: ZColors.muted, size: 30),
          ),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (link == null) image else InkWell(onTap: () => _openLink(link), child: image),
          if (block['caption'] is String && (block['caption'] as String).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(block['caption'] as String, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      );
    }
    if (type == 'video') {
      final url = _safeBroadcastUrl(block['url'], media: true);
      if (url == null) return const SizedBox.shrink();
      return OutlinedButton.icon(
        onPressed: () => _openLink(url),
        icon: const Icon(Icons.play_circle_outline_rounded),
        label: Text(block['caption'] is String && (block['caption'] as String).isNotEmpty
            ? block['caption'] as String
            : context.s.zayaNewsOpenLink),
      );
    }
    if (type == 'button') {
      final url = _safeBroadcastUrl(block['url']);
      final label = block['label'];
      if (url == null || label is! String || label.isEmpty) return const SizedBox.shrink();
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => _openLink(url),
          icon: const Icon(Icons.arrow_forward_rounded),
          label: Text(label),
        ),
      );
    }
    return const SizedBox.shrink();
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
              final hasRichText = item.content.any((block) => block['type'] == 'text');
              final hasActionButton = item.content.any((block) => block['type'] == 'button');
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
                            if (!hasRichText && (item.body?.isNotEmpty ?? false))
                              Text(
                                item.body!,
                                style: GoogleFonts.inter(fontSize: 15, height: 1.42, color: ZColors.ink2),
                              ),
                            for (final block in item.content) _broadcastBlock(block),
                            if (item.targetUrl != null && !hasActionButton)
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: () => _openLink(item.targetUrl),
                                  icon: const Icon(Icons.arrow_forward_rounded),
                                  label: Text(context.s.zayaNewsOpenLink),
                                ),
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
