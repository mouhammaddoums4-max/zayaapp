import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../events/event_screens.dart';
import '../likes/likes_screen.dart';
import 'profile_detail_screen.dart';
import 'profile_widgets.dart';

/// Explorer réunit les likes, les événements publiés et l'historique des profils consultés.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key, required this.onDiscover});

  final VoidCallback onDiscover;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Explorer'),
            bottom: TabBar(
              isScrollable: true,
              tabs: [
                Tab(text: context.s.exploreTabLikes),
                Tab(text: context.s.exploreTabEvents),
                Tab(text: context.s.exploreTabHistory),
              ],
            ),
          ),
          body: TabBarView(children: [
            _LikesTab(onDiscover: onDiscover),
            const EventsTab(),
            const _HistoryTab(),
          ]),
        ),
      );
}

class _LikesTab extends StatefulWidget {
  const _LikesTab({required this.onDiscover});
  final VoidCallback onDiscover;

  @override
  State<_LikesTab> createState() => _LikesTabState();
}

class _LikesTabState extends State<_LikesTab> {
  late final Future<int> _count = Session.read(context).repo.receivedInterestsCount();

  Future<void> _openReceivedLikes() async {
    final navigator = Navigator.of(context);
    final session = Session.read(context);
    await navigator.push<void>(zRoute<void>(LikesScreen(onDiscover: () {
      navigator.pop();
      widget.onDiscover();
    })));
    session.refreshBadges();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: FutureBuilder<int>(
            future: _count,
            builder: (context, snapshot) {
              if (!snapshot.hasData) return const Skeleton(height: 82, radius: 18);
              final count = snapshot.data!;
              return _LikesCard(count: count, onTap: _openReceivedLikes);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(context.s.exploreSentLikesTitle, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        Expanded(child: SentLikesTab(onDiscover: widget.onDiscover)),
      ]);
}

class _LikesCard extends StatelessWidget {
  const _LikesCard({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = switch (count) {
      0 => context.s.exploreReceivedLikesEmptyTitle,
      1 => context.s.exploreReceivedLikesOne,
      _ => context.s.exploreReceivedLikesMany(count),
    };
    return Semantics(
      button: true,
      label: title,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const Icon(Icons.favorite_border, color: ZColors.primary, size: 28),
              const SizedBox(width: 14),
              Expanded(child: Text(title, style: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w700))),
              const Icon(Icons.chevron_right_rounded, color: ZColors.muted),
            ]),
          ),
        ),
      ),
    );
  }
}

class _HistoryTab extends StatefulWidget {
  const _HistoryTab();

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  late Future<List<ExploreHistoryEntry>> _future = Session.read(context).repo.explorationHistory();

  Future<void> _reload() async {
    final next = Session.read(context).repo.explorationHistory();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<ExploreHistoryEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: 5,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, __) => const Skeleton(height: 68, radius: 16),
            );
          }
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.wifi_off,
              title: context.s.loadError,
              message: friendlyError(snapshot.error!),
              action: FilledButton(onPressed: _reload, child: Text(context.s.retry)),
            );
          }
          final entries = snapshot.data!;
          if (entries.isEmpty) {
            return RefreshIndicator(
              color: ZColors.primary,
              onRefresh: _reload,
              child: ListView(children: [
                SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.55,
                  child: EmptyState(
                    icon: Icons.history_rounded,
                    title: context.s.exploreHistoryEmptyTitle,
                    message: context.s.exploreHistoryEmptyBody,
                  ),
                ),
              ]),
            );
          }
          return RefreshIndicator(
            color: ZColors.primary,
            onRefresh: _reload,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: entries.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final profile = entry.profile;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  leading: RemoteAvatar(name: profile.displayName, photoPath: profile.photoPath, size: 48),
                  title: Text('${profile.displayName}, ${profile.age}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle:
                      Text(entry.action == 'like' ? context.s.exploreHistoryLiked : context.s.exploreHistoryPassed),
                  trailing: Text(formatRelative(entry.swipedAt), style: Theme.of(context).textTheme.bodySmall),
                  onTap: () => Navigator.of(context).push<void>(zRoute<void>(ProfileDetailScreen(
                    userId: profile.id,
                    name: profile.displayName,
                    preview: profile,
                    heroTag: 'explore-history-${profile.id}',
                  ))),
                );
              },
            ),
          );
        },
      );
}
