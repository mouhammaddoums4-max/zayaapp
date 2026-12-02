import 'dart:async';

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../boost/boost_button.dart';
import '../premium/premium_screens.dart';
import '../profile/verification_screen.dart';
import 'like_actions.dart';
import 'profile_detail_screen.dart';
import 'profile_widgets.dart';

/// Activité privée du membre : visites, likes, profils compatibles à complimenter et nouvelles inscriptions.
/// Chaque rubrique se charge séparément pour que le contenu soit visible sans attendre toutes les requêtes.
class ForYouTab extends StatefulWidget {
  const ForYouTab({super.key, required this.onDiscover, this.reloadToken = 0});
  final VoidCallback onDiscover;
  final int reloadToken;

  @override
  State<ForYouTab> createState() => _ForYouTabState();
}

class _ForYouTabState extends State<ForYouTab> {
  late Future<_ActivitySectionData> _visited;
  late Future<_ActivitySectionData> _liked;
  late Future<_ActivitySectionData> _newMembers;
  late Future<_ActivitySectionData> _complimentCandidates;
  late Future<_ActivitySectionData> _eligibleCandidates;
  late Future<_ActivitySectionData> _onlineNow;
  StreamSubscription<String>? _signals;
  bool _sendingFlower = false;

  @override
  void initState() {
    super.initState();
    _loadSections();
    _signals = Session.read(context).signals.listen((kind) {
      if (kind == 'like' || kind == 'match' || kind == 'visit' || kind == 'premium') _reload();
    });
  }

  @override
  void dispose() {
    _signals?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ForYouTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken) unawaited(_reload());
  }

  void _loadSections() {
    final repo = Session.read(context).repo;
    _visited = _withPresence(
      _loadSection(
        () => repo.viewedProfiles(),
        fallback: () async => (await repo.explorationHistory()).map((entry) => entry.profile).toList(),
      ),
      repo.matchLastSeen,
    );
    _liked = _loadSection(() => repo.sentLikesActivity(), fallback: repo.sentInterests);
    _newMembers = _withPresence(_loadSection(() => repo.newMembers()), repo.matchLastSeen);
    _eligibleCandidates = _withPresence(_loadSection(() => repo.discoveryFeed()), repo.matchLastSeen);
    _onlineNow = _loadOnlineNow(repo);
    // Les propositions de compliment sont limitées aux profils que ce membre a déjà aimés.
    _complimentCandidates = _deriveSection(_liked, (profiles) => profiles.take(5).toList());
  }

  Future<_ActivitySectionData> _deriveSection(
    Future<_ActivitySectionData> source,
    List<DiscoveryProfile> Function(List<DiscoveryProfile>) select,
  ) async {
    final section = await source;
    return _ActivitySectionData(select(section.profiles), failed: section.failed);
  }

  Future<_ActivitySectionData> _loadOnlineNow(ZayaRepository repo) async {
    try {
      final ids = await repo.currentlyAvailableProfiles();
      final candidates = await _eligibleCandidates;
      return _ActivitySectionData(
        candidates.profiles.where((profile) => ids.contains(profile.id)).toList(),
        failed: candidates.failed,
      );
    } catch (_) {
      return const _ActivitySectionData(<DiscoveryProfile>[], failed: true);
    }
  }

  Future<_ActivitySectionData> _loadSection(
    Future<List<DiscoveryProfile>> Function() load, {
    Future<List<DiscoveryProfile>> Function()? fallback,
  }) async {
    try {
      return _ActivitySectionData(await load(), failed: false);
    } catch (_) {
      if (fallback != null) {
        try {
          return _ActivitySectionData(await fallback(), failed: false);
        } catch (_) {
          // Si les anciennes et nouvelles fonctions manquent, une autre rubrique reste affichée.
        }
      }
      return const _ActivitySectionData(<DiscoveryProfile>[], failed: true);
    }
  }

  Future<_ActivitySectionData> _withPresence(
    Future<_ActivitySectionData> future,
    Future<Map<String, DateTime>> Function(List<String>) loadPresence,
  ) async {
    final section = await future;
    if (section.profiles.isEmpty || section.failed) return section;
    try {
      final presence = await loadPresence(section.profiles.map((profile) => profile.id).toList());
      return _ActivitySectionData(
        section.profiles.map((profile) => profile.withLastActiveAt(presence[profile.id])).toList(),
        failed: false,
      );
    } catch (_) {
      // La rubrique reste consultable lorsque la présence n'est pas encore installée côté serveur.
      return section;
    }
  }

  Future<void> _reload() async {
    setState(_loadSections);
    await Future.wait<Object?>([_visited, _liked, _newMembers, _complimentCandidates, _onlineNow]);
  }

  void _showAllActivityProfiles(String title, List<DiscoveryProfile> profiles) {
    Navigator.of(context).push(
      zRoute<void>(
        _AllActivityProfilesScreen(
          title: title,
          profiles: profiles,
          onOpen: (profile) {
            Navigator.of(context).pop();
            _openProfile(profile);
          },
        ),
      ),
    );
  }

  Future<void> _openProfile(DiscoveryProfile profile, {String? heroTag}) async {
    await Navigator.of(context).push(
      zProfileRoute<void>(
        ProfileDetailScreen(
          userId: profile.id,
          name: profile.displayName,
          preview: profile,
          heroTag: heroTag ?? 'pour-toi-${profile.id}',
        ),
      ),
    );
    if (mounted) await _reload();
  }

  Future<void> _openPremium() async {
    await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
    if (mounted) await _reload();
  }

  Future<void> _sendFlower(DiscoveryProfile profile) async {
    if (_sendingFlower) return;
    if (!await requireVerifiedProfile(context)) return;
    final session = Session.read(context);
    if (!(session.me?.isPremium ?? false)) {
      await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
      return;
    }
    if (session.publicConfigCache['flowers_enabled'] != true) {
      showZayaSnack(context, 'La fleur arrive très bientôt : elle n’est pas encore activée sur le serveur.');
      return;
    }
    if (session.publicConfigCache['flower_compliments_enabled'] != true) {
      showZayaSnack(context, context.s.flowerComplimentUnavailable);
      return;
    }

    final note = await _composeFlowerCompliment();
    if (note == null || !mounted) return;
    setState(() => _sendingFlower = true);
    HapticFeedback.mediumImpact();

    LikeResult? result;
    try {
      result = await session.repo.sendFlower(profile.id, note);
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    } finally {
      if (mounted) setState(() => _sendingFlower = false);
    }
    if (!mounted || result == null) return;

    switch (result.status) {
      case LikeStatus.blocked:
        showZayaSnack(context, context.s.flowerComplimentFiltered, error: true);
        return;
      case LikeStatus.quotaReached:
        await showQuotaSheet(context, result.resetsAt);
        return;
      case LikeStatus.alreadyLiked:
        showZayaSnack(context, context.s.exploreComplimentAlreadySent(profile.displayName));
        await _reload();
        return;
      case LikeStatus.liked:
      case LikeStatus.matched:
        showZayaSnack(context, context.s.flowerComplimentSentTo(profile.displayName));
        await applyLikeResult(context, profile, result);
        if (mounted) await _reload();
    }
  }

  Future<String?> _composeFlowerCompliment() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            icon: const Icon(Icons.local_florist_rounded, color: ZColors.premium),
            title: Text(dialogContext.s.flowerComplimentTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(dialogContext.s.flowerComplimentHint),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 160,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(dialogContext.s.cancel)),
              FilledButton.icon(
                onPressed: controller.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(dialogContext).pop(controller.text.trim()),
                icon: const Icon(Icons.local_florist_rounded),
                label: Text(dialogContext.s.flowerComplimentAction),
              ),
            ],
          ),
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: ZColors.brand,
    onRefresh: _reload,
    child: ListView(
      key: const PageStorageKey<String>('explore-for-you-feed'),
      primary: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: EdgeInsets.fromLTRB(16, 14, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        _onlineNowBlock(),
        _recentProfilesBlock(),
        _activityRow(
          title: context.s.exploreNewMembersTitle,
          description: context.s.exploreNewMembersSubtitle,
          future: _newMembers,
          onSeeMore: () =>
              _newMembers.then((data) => _showAllActivityProfiles(context.s.exploreNewMembersTitle, data.profiles)),
        ),
        _visibilityCard(),
        _premiumTeaser(),
        _activityRow(
          title: context.s.exploreComplimentSuggestionsTitle,
          description: context.s.exploreComplimentBannerBody,
          future: _complimentCandidates,
          onCompliment: _sendFlower,
        ),
      ],
    ),
  );

  Widget _recentProfilesBlock() => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: FutureBuilder<_ActivitySectionData>(
      future: _visited,
      builder: (context, snapshot) {
        final profiles = snapshot.data?.profiles ?? const <DiscoveryProfile>[];
        // Pendant un rechargement, les anciennes données restent affichées : le bloc ne disparaît plus.
        if (profiles.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionHeading(
              context.s.exploreRecentProfilesTitle,
              count: profiles.length,
              onTap: profiles.isEmpty
                  ? null
                  : () => _showAllActivityProfiles(context.s.exploreRecentProfilesTitle, profiles),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 204,
              child: ListView.separated(
                key: const PageStorageKey<String>('for-you-recent-profiles'),
                scrollDirection: Axis.horizontal,
                itemCount: profiles.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) => _RecentProfileTile(
                  profile: profiles[index],
                  onTap: () => _openProfile(profiles[index], heroTag: 'pour-toi-recent-${profiles[index].id}'),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _visibilityCard() => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(context.s.premiumStandOutTitle),
        const SizedBox(height: 10),
        Material(
          color: const ZColor(0xFFFFEEF3),
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showBoostSheet(context),
            child: SizedBox(
              height: 154,
              child: Row(
                children: [
                  Container(
                    width: 94,
                    height: double.infinity,
                    color: const ZColor(0xFFF8C8D5),
                    padding: const EdgeInsets.all(7),
                    child: Image.asset('assets/for_you/couple_romantique.png', fit: BoxFit.contain),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            context.s.exploreVisibilityTitle,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ZColors.ink),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.s.exploreVisibilityBody,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          FilledButton(
                            onPressed: () => showBoostSheet(context),
                            style: FilledButton.styleFrom(
                              backgroundColor: ZColors.brand,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(horizontal: 15),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(context.s.exploreVisibilityAction),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _sectionHeading(String title, {int? count, VoidCallback? onTap}) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
      ),
      if (count != null) Text('$count', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ZColors.muted)),
      if (onTap != null)
        IconButton(
          onPressed: onTap,
          tooltip: context.s.exploreSeeMore,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.chevron_right_rounded, size: 27),
        ),
    ],
  );

  Widget _premiumTeaser() {
    if (Session.of(context).me?.isPremium ?? false) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        decoration: BoxDecoration(color: const ZColor(0xFFF5F2EB), borderRadius: BorderRadius.circular(24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.s.premiumPersonalizeTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: ZColors.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _openPremium,
                  style: FilledButton.styleFrom(
                    backgroundColor: ZColors.brand,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    minimumSize: const Size(0, 42),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    context.s.explorePremiumAction,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const SizedBox(height: 12),
            _PremiumFeatureCard(
              title: context.s.premiumRevealFiltersTitle,
              body: context.s.premiumRevealFiltersBody,
              icon: Icons.tune_rounded,
              illustrationColor: const ZColor(0xFFD7EEEA),
              onTap: _openPremium,
            ),
            const SizedBox(height: 10),
            _PremiumFeatureCard(
              title: context.s.premiumAdvancedFiltersTitle,
              body: context.s.premiumAdvancedFiltersBody,
              icon: Icons.filter_alt_rounded,
              illustrationColor: const ZColor(0xFFF8D4DF),
              onTap: _openPremium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _onlineNowBlock() {
    final premium = Session.of(context).me?.isPremium ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: FutureBuilder<_ActivitySectionData>(
        future: _onlineNow,
        builder: (context, snapshot) {
          final profiles = snapshot.data?.profiles ?? const <DiscoveryProfile>[];
          // Premier chargement : un emplacement de la taille du bloc, pour que rien ne se décale à l'arrivée des
          // profils. Rechargement : les anciennes données restent affichées.
          if (snapshot.data == null && snapshot.connectionState != ConnectionState.done) {
            return const _BlockPlaceholder();
          }
          if (profiles.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.s.exploreOnlineNowTitle,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ZColors.ink),
                        ),
                      ),
                      if (!premium) const Icon(Icons.lock_outline_rounded, size: 18, color: ZColors.muted),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(context.s.exploreOnlineNowSubtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 10),
              GridView.builder(
                key: const PageStorageKey<String>('explore-online-now-profiles'),
                shrinkWrap: true,
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 0.72,
                ),
                itemCount: profiles.length,
                itemBuilder: (context, index) => _OnlineAvailableTile(
                  profile: profiles[index],
                  locked: !premium,
                  onTap: () => _openProfile(profiles[index], heroTag: 'pour-toi-online-${profiles[index].id}'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _activityRow({
    required String title,
    required String description,
    required Future<_ActivitySectionData> future,
    ValueChanged<DiscoveryProfile>? onCompliment,
    ValueChanged<DiscoveryProfile>? onProfileTap,
    VoidCallback? onSeeMore,
    VoidCallback? onLocked,
    String? lockedBody,
    String? lockedAction,
    int? count,
    bool requiresPremium = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: FutureBuilder<_ActivitySectionData>(
      future: future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final profiles = data?.profiles ?? const <DiscoveryProfile>[];
        final firstLoad = data == null && snapshot.connectionState != ConnectionState.done;
        if (profiles.isEmpty && !firstLoad) return const SizedBox.shrink();
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ZColors.ink),
                    ),
                  ),
                  if ((count ?? profiles.length) > 0)
                    Text(
                      '${count ?? profiles.length}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ZColors.muted),
                    ),
                  if (onSeeMore != null)
                    IconButton(
                      onPressed: onSeeMore,
                      tooltip: context.s.exploreSeeMore,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_right_rounded, size: 28),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(description, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 10),
              if (firstLoad)
                SizedBox(
                  height: 202,
                  child: ListView.separated(
                    key: PageStorageKey<String>('for-you-loading-$title'),
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.zero,
                    itemCount: 3,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, __) => const Skeleton(width: 142, height: 202, radius: 18),
                  ),
                )
              else if (requiresPremium && !(Session.of(context).me?.isPremium ?? false))
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      const Icon(Icons.workspace_premium_outlined, size: 19, color: ZColors.premium),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          lockedBody ?? context.s.profileVisitorsPremiumBody,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (onLocked != null)
                        TextButton(onPressed: onLocked, child: Text(lockedAction ?? context.s.exploreSeeMore)),
                    ],
                  ),
                )
              else if (profiles.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      Icon(
                        data?.failed == true ? Icons.sync_problem_rounded : Icons.info_outline_rounded,
                        size: 19,
                        color: ZColors.muted,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(context.s.exploreActivityUnavailable, style: Theme.of(context).textTheme.bodySmall),
                      ),
                      if (data?.failed == true) TextButton(onPressed: _reload, child: Text(context.s.retry)),
                    ],
                  ),
                )
              else
                Builder(
                  builder: (context) {
                    Widget profileCard(int index) {
                      final profile = profiles[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ProfileTile(
                              profile: profile,
                              heroTag: 'pour-toi-$title-${profile.id}',
                              onTap: () {
                                final handler = onProfileTap;
                                if (handler != null) {
                                  handler(profile);
                                } else {
                                  _openProfile(profile, heroTag: 'pour-toi-$title-${profile.id}');
                                }
                              },
                            ),
                          ),
                          if (onCompliment != null) ...[
                            const SizedBox(height: 7),
                            OutlinedButton.icon(
                              onPressed: _sendingFlower ? null : () => onCompliment(profile),
                              icon: _sendingFlower
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.local_florist_rounded, size: 17),
                              label: Text(context.s.exploreComplimentAction),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: ZColors.brandDark,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ],
                        ],
                      );
                    }

                    if (onCompliment != null) {
                      return Column(
                        children: [
                          for (final profile in profiles)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: ZColors.fill,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _openProfile(profile),
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(11),
                                          child: SizedBox.square(
                                            dimension: 76,
                                            child: ProfilePhotoView(
                                              name: profile.displayName,
                                              photoPath: profile.photoPath,
                                              initialSize: 28,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 11),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${profile.displayName}, ${profile.age}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontWeight: FontWeight.w700),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                [
                                                      profile.city,
                                                      if (profile.lastActiveAt != null)
                                                        context.s.lastActiveLabel(profile.lastActiveAt!),
                                                    ]
                                                    .whereType<String>()
                                                    .where((value) => value.trim().isNotEmpty)
                                                    .join(' · '),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context).textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton.filledTonal(
                                          tooltip: context.s.exploreComplimentAction,
                                          onPressed: _sendingFlower ? null : () => onCompliment(profile),
                                          icon: _sendingFlower
                                              ? const SizedBox.square(
                                                  dimension: 17,
                                                  child: CircularProgressIndicator(strokeWidth: 2),
                                                )
                                              : const Icon(Icons.local_florist_rounded, size: 20),
                                          style: IconButton.styleFrom(foregroundColor: ZColors.brandDark),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    }

                    return SizedBox(
                      height: 202,
                      child: ListView.separated(
                        key: PageStorageKey<String>('for-you-profiles-$title'),
                        scrollDirection: Axis.horizontal,
                        itemCount: profiles.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, index) => SizedBox(width: 142, child: profileCard(index)),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget _complimentIllustrationBanner() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
    child: Container(
      height: 102,
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(color: const ZColor(0xFFFFEFF3), borderRadius: BorderRadius.circular(18)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.s.exploreComplimentBannerBody,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 14, height: 1.35, color: ZColors.ink2),
            ),
          ),
          const SizedBox(width: 8),
          Image.asset(
            'assets/for_you/couple_roses_compliment.png',
            width: 92,
            height: 84,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          ),
        ],
      ),
    ),
  );
}

class _AllActivityProfilesScreen extends StatelessWidget {
  const _AllActivityProfilesScreen({required this.title, required this.profiles, required this.onOpen});
  final String title;
  final List<DiscoveryProfile> profiles;
  final ValueChanged<DiscoveryProfile> onOpen;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: GridView.builder(
      padding: const EdgeInsets.all(14),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.72,
      ),
      itemCount: profiles.length,
      itemBuilder: (context, index) {
        final profile = profiles[index];
        return ProfileTile(profile: profile, heroTag: 'pour-toi-all-${profile.id}', onTap: () => onOpen(profile));
      },
    ),
  );
}

class _BoostInfoCard extends StatelessWidget {
  const _BoostInfoCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: const ZColor(0xFFF5F2EB), borderRadius: BorderRadius.circular(24)),
    child: Material(
      color: ZColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 112,
          child: Row(
            children: [
              Container(
                width: 82,
                height: double.infinity,
                color: const ZColor(0xFFFFDDE6),
                child: const Icon(Icons.local_fire_department_rounded, color: ZColors.brandDark, size: 34),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        context.s.exploreBoostTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: ZColors.ink),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.s.exploreBoostBody,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 12, height: 1.25, color: ZColors.ink2),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        context.s.exploreBoostAction,
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: ZColors.brandDark),
                      ),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(right: 10),
                child: Icon(Icons.chevron_right_rounded, color: ZColors.ink),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PremiumFeatureCard extends StatelessWidget {
  const _PremiumFeatureCard({
    required this.title,
    required this.body,
    required this.icon,
    required this.illustrationColor,
    required this.onTap,
  });

  final String title;
  final String body;
  final IconData icon;
  final Color illustrationColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 132,
    child: Material(
      color: ZColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 92,
              height: double.infinity,
              color: illustrationColor,
              child: Icon(icon, size: 38, color: ZColors.brandDark),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        height: 1.18,
                        fontWeight: FontWeight.w700,
                        color: ZColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      body,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 12, height: 1.25, color: ZColors.ink2),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ForYouDecorationCard extends StatelessWidget {
  const _ForYouDecorationCard();

  @override
  Widget build(BuildContext context) => Container(
    height: 158,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: const ZColor(0xFFF5F2EB), borderRadius: BorderRadius.circular(24)),
    child: Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  context.s.exploreForYouDecorTitle,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 17, height: 1.2, fontWeight: FontWeight.w700, color: ZColors.ink),
                ),
                const SizedBox(height: 7),
                Text(
                  context.s.exploreForYouDecorBody,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 12, height: 1.3, color: ZColors.ink2),
                ),
              ],
            ),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            width: 112,
            height: double.infinity,
            child: Image.asset(
              'assets/for_you/couple_romantique.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ],
    ),
  );
}

class _RecentProfileTile extends StatelessWidget {
  const _RecentProfileTile({required this.profile, required this.onTap});

  final DiscoveryProfile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 132,
    child: Material(
      color: ZColors.fill,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ProfilePhotoView(name: profile.displayName, photoPath: profile.photoPath, initialSize: 42),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.center,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xE6000000)],
                  stops: [0.35, 1],
                ),
              ),
            ),
            Positioned(
              left: 10,
              right: 8,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${profile.displayName}, ${profile.age}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                  if (profile.city?.isNotEmpty == true) ...[
                    const SizedBox(height: 3),
                    Text(
                      profile.city!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                  if (profile.lastActiveAt != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      context.s.lastActiveLabel(profile.lastActiveAt!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _OnlineAvailableTile extends StatelessWidget {
  const _OnlineAvailableTile({required this.profile, required this.locked, required this.onTap});

  final DiscoveryProfile profile;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: ZColors.fill,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ProfilePhotoView(name: profile.displayName, photoPath: profile.photoPath, initialSize: 42),
          if (locked) Container(color: Colors.black.withValues(alpha: 0.22)),
          Positioned(
            left: 9,
            top: 9,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: ZColors.surface, shape: BoxShape.circle),
              child: const OnlineDot(size: 11),
            ),
          ),
          if (locked)
            Center(
              child: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: ZColors.surface, shape: BoxShape.circle),
                child: const Icon(Icons.lock_rounded, color: ZColors.ink, size: 20),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(9, 18, 8, 8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black.withValues(alpha: 0.72)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${profile.displayName}, ${profile.age}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  if (profile.city?.isNotEmpty == true)
                    Text(
                      profile.city!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  Text(
                    context.s.exploreAvailableSlot,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ActivitySectionData {
  const _ActivitySectionData(this.profiles, {required this.failed});
  final List<DiscoveryProfile> profiles;
  final bool failed;
}

/// Emplacement de chargement d’un bloc (titre, sous-titre, rangée de profils) : même hauteur que le bloc final.
class _BlockPlaceholder extends StatelessWidget {
  const _BlockPlaceholder();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Skeleton(width: 210, height: 18, radius: 8),
      SizedBox(height: 8),
      Skeleton(width: 260, height: 12, radius: 6),
      SizedBox(height: 14),
      Row(
        children: [
          Expanded(child: Skeleton(height: 190, radius: 18)),
          SizedBox(width: 10),
          Expanded(child: Skeleton(height: 190, radius: 18)),
          SizedBox(width: 10),
          Expanded(child: Skeleton(height: 190, radius: 18)),
        ],
      ),
    ],
  );
}
