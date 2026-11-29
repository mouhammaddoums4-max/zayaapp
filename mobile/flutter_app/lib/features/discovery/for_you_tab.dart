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
import '../ads/feed_ads.dart';
import '../boost/boost_button.dart';
import '../likes/likes_screen.dart';
import '../premium/premium_screens.dart';
import '../profile/verification_screen.dart';
import '../profile/profile_visitors_screen.dart';
import 'like_actions.dart';
import 'profile_detail_screen.dart';
import 'profile_widgets.dart';

/// Activité privée du membre : visites, likes, profils compatibles à complimenter et nouvelles inscriptions.
/// Chaque rubrique se charge séparément pour que le contenu soit visible sans attendre toutes les requêtes.
class ForYouTab extends StatefulWidget {
  const ForYouTab({super.key, required this.onDiscover});
  final VoidCallback onDiscover;

  @override
  State<ForYouTab> createState() => _ForYouTabState();
}

class _ForYouTabState extends State<ForYouTab> {
  late Future<_ActivitySectionData> _visited;
  late Future<_ActivitySectionData> _liked;
  late Future<_ActivitySectionData> _complimentCandidates;
  late Future<_ActivitySectionData> _eligibleCandidates;
  late Future<_ActivitySectionData> _newMembers;
  late Future<_ActivitySectionData> _profileVisitors;
  late Future<_ActivitySectionData> _receivedLikes;
  late Future<_ActivitySectionData> _nearby;
  late Future<_ActivitySectionData> _readyToMarry;
  late Future<_ActivitySectionData> _verified;
  late Future<int> _receivedLikeCount;
  late Future<int> _profileCount;
  late final FeedAds _ads = FeedAds.forRepository('explore', Session.read(context).repo);
  StreamSubscription<String>? _signals;
  bool _sendingFlower = false;

  @override
  void initState() {
    super.initState();
    _loadSections();
    _ads.load();
    _signals = Session.read(context).signals.listen((kind) {
      if (kind == 'like' || kind == 'match' || kind == 'visit' || kind == 'premium') _reload();
    });
  }

  @override
  void dispose() {
    _signals?.cancel();
    _ads.dispose();
    super.dispose();
  }

  void _loadSections() {
    final repo = Session.read(context).repo;
    _receivedLikeCount = _loadReceivedLikeCount(repo);
    _visited = _withPresence(
      _loadSection(
        () => repo.viewedProfiles(),
        fallback: () async => (await repo.explorationHistory()).map((entry) => entry.profile).toList(),
      ),
      repo.matchLastSeen,
    );
    _liked = _withPresence(
      _loadSection(() => repo.sentLikesActivity(), fallback: repo.sentInterests),
      repo.matchLastSeen,
    );
    _eligibleCandidates = _withPresence(_loadSection(() => repo.discoveryFeed()), repo.matchLastSeen);
    _complimentCandidates = _deriveSection(_eligibleCandidates, (profiles) => profiles.take(5).toList());
    _newMembers = _withPresence(
      _loadSection(
        () => repo.newMembers(),
        fallback: () async => (await repo.discoveryFeed()).where((profile) => profile.isNewMember).toList(),
      ),
      repo.matchLastSeen,
    );
    final premium = Session.read(context).me?.isPremium ?? false;
    _profileVisitors = premium
        ? _loadSection(() async => (await repo.profileVisitors()).map((visitor) => visitor.profile).toList())
        : Future<_ActivitySectionData>.value(const _ActivitySectionData(<DiscoveryProfile>[], failed: false));
    _receivedLikes = premium
        ? _loadSection(repo.receivedInterests)
        : Future<_ActivitySectionData>.value(const _ActivitySectionData(<DiscoveryProfile>[], failed: false));
    _nearby = _withPresence(
      _loadSection(
        () => repo.nearbyProfiles(),
        fallback: () async {
          final city = _normalizedCity(Session.read(context).me?.city);
          if (city == null || city.isEmpty) return const <DiscoveryProfile>[];
          return (await repo.discoveryFeed()).where((profile) => _normalizedCity(profile.city) == city).toList();
        },
      ),
      repo.matchLastSeen,
    );
    _readyToMarry = _deriveSection(
      _eligibleCandidates,
      (profiles) => profiles.where((profile) => profile.horizon == 'soon').toList(),
    );
    _verified = _deriveSection(
      _eligibleCandidates,
      (profiles) => profiles.where((profile) => profile.isVerified).toList(),
    );
    // Ce décompte ne retarde pas les rubriques ; il sert uniquement à placer une annonce après 8 profils.
    _profileCount = Future.wait([
      _visited,
      _liked,
      _eligibleCandidates,
      _complimentCandidates,
      _newMembers,
      _profileVisitors,
      _receivedLikes,
      _nearby,
      _readyToMarry,
      _verified,
    ]).then(
      (sections) => sections.expand((section) => section.profiles).map((profile) => profile.id).toSet().length,
      onError: (_) => 0,
    );
  }

  Future<_ActivitySectionData> _deriveSection(
    Future<_ActivitySectionData> source,
    List<DiscoveryProfile> Function(List<DiscoveryProfile>) select,
  ) async {
    final section = await source;
    return _ActivitySectionData(select(section.profiles), failed: section.failed);
  }

  Future<int> _loadReceivedLikeCount(ZayaRepository repo) => repo.receivedInterestsCount();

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
    await _profileCount;
  }

  Future<void> _openProfile(DiscoveryProfile profile, {String? heroTag}) async {
    await Navigator.of(context).push(zProfileRoute<void>(ProfileDetailScreen(
      userId: profile.id,
      name: profile.displayName,
      preview: profile,
      heroTag: heroTag ?? 'pour-toi-${profile.id}',
    )));
    if (mounted) await _reload();
  }

  String? _normalizedCity(String? value) {
    if (value == null) return null;
    final normalized = value
        .trim()
        .toLowerCase()
        .replaceAll('à', 'a')
        .replaceAll('á', 'a')
        .replaceAll('â', 'a')
        .replaceAll('ä', 'a')
        .replaceAll('ç', 'c')
        .replaceAll('è', 'e')
        .replaceAll('é', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('ë', 'e')
        .replaceAll('î', 'i')
        .replaceAll('ï', 'i')
        .replaceAll('ô', 'o')
        .replaceAll('ù', 'u')
        .replaceAll('û', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('œ', 'oe');
    return normalized.replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  Future<void> _openAllProfiles(String title, Future<_ActivitySectionData> future) async {
    final section = await future;
    if (!mounted || section.profiles.isEmpty) return;
    await Navigator.of(context).push(zRoute<void>(_AllActivityProfilesScreen(
      title: title,
      profiles: section.profiles,
      onOpen: (profile) => _openProfile(profile, heroTag: 'pour-toi-all-${profile.id}'),
    )));
  }

  Future<void> _openProfileVisitors() async {
    await Navigator.of(context).push(zRoute<void>(const ProfileVisitorsScreen()));
    if (mounted) await _reload();
  }

  Future<void> _openReceivedLikes() async {
    final navigator = Navigator.of(context);
    await navigator.push(zRoute<void>(LikesScreen(onDiscover: () {
      navigator.pop();
      widget.onDiscover();
    })));
    if (mounted) await _reload();
  }

  Future<void> _openIncomingLike(DiscoveryProfile profile) async {
    await openProfileWithActions(context, profile,
        heroTag: 'pour-toi-${context.s.exploreReceivedLikesTitle}-${profile.id}');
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
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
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
            ]),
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
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(0, 12, 0, 24 + MediaQuery.paddingOf(context).bottom),
              sliver: SliverList.list(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(context.s.exploreForYouIntro, style: Theme.of(context).textTheme.bodyLarge),
                ),
                const SizedBox(height: 14),
                _receivedLikesBlock(),
                _activityRow(
                  title: context.s.profileVisitorsTitle,
                  empty: context.s.profileVisitorsEmptyBody,
                  future: _profileVisitors,
                  count: null,
                  requiresPremium: true,
                  lockedBody: context.s.profileVisitorsPremiumBody,
                  lockedAction: context.s.profileVisitorsPremiumButton,
                  onLocked: _openProfileVisitors,
                  onSeeMore: _openProfileVisitors,
                ),
                _BoostInfoCard(onTap: () => showBoostSheet(context)),
                const SizedBox(height: 20),
                _activityRow(
                  title: context.s.exploreNewMembersTitle,
                  empty: context.s.exploreNewMembersEmpty,
                  future: _newMembers,
                ),
                _activityRow(
                  title: context.s.exploreNearbyTitle,
                  empty: context.s.exploreNearbyEmpty,
                  future: _nearby,
                  onSeeMore: () => _openAllProfiles(context.s.exploreNearbyTitle, _nearby),
                ),
                _activityRow(
                  title: context.s.exploreReadyToMarryTitle,
                  empty: context.s.exploreReadyToMarryEmpty,
                  future: _readyToMarry,
                  onSeeMore: () => _openAllProfiles(context.s.exploreReadyToMarryTitle, _readyToMarry),
                ),
                _activityRow(
                  title: context.s.exploreVerifiedTitle,
                  empty: context.s.exploreVerifiedEmpty,
                  future: _verified,
                  onSeeMore: () => _openAllProfiles(context.s.exploreVerifiedTitle, _verified),
                ),
                _activityRow(
                  title: context.s.exploreVisitedTitle,
                  empty: context.s.exploreVisitedEmpty,
                  future: _visited,
                  onSeeMore: () => _openAllProfiles(context.s.exploreVisitedTitle, _visited),
                ),
                _activityRow(
                  title: context.s.exploreLikedTitle,
                  empty: context.s.exploreLikedEmpty,
                  future: _liked,
                  onSeeMore: () => _openAllProfiles(context.s.exploreLikedTitle, _liked),
                ),
                _activityRow(
                  title: context.s.exploreComplimentSuggestionsTitle,
                  empty: context.s.exploreComplimentSuggestionsEmpty,
                  future: _complimentCandidates,
                  onCompliment: _sendFlower,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed: widget.onDiscover,
                    icon: const Icon(Icons.explore_outlined),
                    label: Text(context.s.exploreDiscoverProfilesAction),
                  ),
                ),
                const SizedBox(height: 10),
                FutureBuilder<int>(
                  future: _profileCount,
                  builder: (context, snapshot) {
                    if ((snapshot.data ?? 0) < 8) return const SizedBox.shrink();
                    return ListenableBuilder(
                      listenable: _ads,
                      builder: (context, _) {
                        final slot = _ads.slotAfter(7);
                        return slot == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: FeedAdSlot(ads: _ads, slot: slot),
                              );
                      },
                    );
                  },
                ),
              ]),
            ),
          ],
        ),
      );

  Widget _activityRow({
    required String title,
    required String empty,
    required Future<_ActivitySectionData> future,
    ValueChanged<DiscoveryProfile>? onCompliment,
    ValueChanged<DiscoveryProfile>? onProfileTap,
    VoidCallback? onSeeMore,
    VoidCallback? onLocked,
    String? lockedBody,
    String? lockedAction,
    int? count,
    bool requiresPremium = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: FutureBuilder<_ActivitySectionData>(
          future: future,
          builder: (context, snapshot) {
            final data = snapshot.data;
            final profiles = data?.profiles ?? const <DiscoveryProfile>[];
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: Text(title,
                        style: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w700, color: ZColors.ink)),
                  ),
                  if ((count ?? profiles.length) > 0)
                    Text('${count ?? profiles.length}',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ZColors.muted)),
                  if (onSeeMore != null)
                    IconButton(
                      onPressed: onSeeMore,
                      tooltip: context.s.exploreSeeMore,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_right_rounded, size: 28),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
              if (snapshot.connectionState != ConnectionState.done)
                Container(
                  width: double.infinity,
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(14)),
                  child: const Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                )
              else if (requiresPremium && !(Session.of(context).me?.isPremium ?? false))
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    const Icon(Icons.workspace_premium_outlined, size: 19, color: ZColors.premium),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(lockedBody ?? context.s.profileVisitorsPremiumBody,
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                    if (onLocked != null)
                      TextButton(onPressed: onLocked, child: Text(lockedAction ?? context.s.exploreSeeMore)),
                  ]),
                )
              else if (profiles.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    Icon(data?.failed == true ? Icons.sync_problem_rounded : Icons.info_outline_rounded,
                        size: 19, color: ZColors.muted),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(data?.failed == true ? context.s.exploreActivityUnavailable : empty,
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                    if (data?.failed == true) TextButton(onPressed: _reload, child: Text(context.s.retry)),
                  ]),
                )
              else
                Builder(builder: (context) {
                  Widget profileCard(int index) {
                    final profile = profiles[index];
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                    ]);
                  }

                  if (onCompliment != null) {
                    return Column(children: [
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
                                child: Row(children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: SizedBox.square(
                                      dimension: 56,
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
                                        Text('${profile.displayName}, ${profile.age}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 3),
                                        Text(
                                          [
                                            profile.city,
                                            if (profile.lastActiveAt != null)
                                              context.s.lastActiveLabel(profile.lastActiveAt!)
                                          ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' · '),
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
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ]);
                  }

                  return SizedBox(
                    height: 202,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: profiles.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, index) => SizedBox(width: 142, child: profileCard(index)),
                    ),
                  );
                }),
            ]);
          },
        ),
      );

  Widget _receivedLikesBlock() => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: FutureBuilder<int>(
          future: _receivedLikeCount,
          builder: (context, countSnapshot) {
            final count = countSnapshot.data ?? 0;
            final premium = Session.of(context).me?.isPremium ?? false;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: Text(context.s.exploreReceivedLikesTitle,
                        style: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w700, color: ZColors.ink)),
                  ),
                  if (count > 0)
                    Text('$count', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ZColors.muted)),
                  IconButton(
                    onPressed: _openReceivedLikes,
                    tooltip: context.s.exploreSeeMore,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_right_rounded, size: 28),
                  ),
                ]),
              ),
              const SizedBox(height: 10),
              if (countSnapshot.hasError)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    const Icon(Icons.sync_problem_rounded, size: 19, color: ZColors.muted),
                    const SizedBox(width: 9),
                    Expanded(
                        child:
                            Text(context.s.exploreActivityUnavailable, style: Theme.of(context).textTheme.bodySmall)),
                    TextButton(onPressed: _reload, child: Text(context.s.retry)),
                  ]),
                )
              else if (countSnapshot.connectionState != ConnectionState.done)
                const SizedBox(height: 116, child: Center(child: CircularProgressIndicator()))
              else
                FutureBuilder<_ActivitySectionData>(
                  future: _receivedLikes,
                  builder: (context, snapshot) {
                    final profiles = snapshot.data?.profiles ?? const <DiscoveryProfile>[];
                    final loading = snapshot.connectionState != ConnectionState.done;
                    final showProfiles = premium && profiles.isNotEmpty;
                    final showSummary = !showProfiles && count > 0;
                    return SizedBox(
                      height: 116,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          if (loading)
                            for (var i = 0; i < 4; i++)
                              const Padding(
                                padding: EdgeInsets.only(right: 12),
                                child: Skeleton(width: 100, height: 100, radius: 18),
                              ),
                          if (!loading && showProfiles)
                            for (final profile in profiles)
                              Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: _ForYouReceivedLikeTile(
                                  profile: profile,
                                  onTap: () => _openIncomingLike(profile),
                                ),
                              ),
                          if (!loading && showSummary)
                            Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: _ReceivedLikesSummaryTile(count: count, onTap: _openReceivedLikes),
                            ),
                          if (!loading && !showProfiles && !showSummary)
                            for (var i = 0; i < 4; i++)
                              const Padding(
                                padding: EdgeInsets.only(right: 12),
                                child: _ForYouEmptyProfileTile(),
                              ),
                        ],
                      ),
                    );
                  },
                ),
              if (count == 0 && !countSnapshot.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(context.s.exploreReceivedLikesEmpty,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.muted)),
                ),
              if (countSnapshot.hasError)
                Text(context.s.exploreActivityUnavailable,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.muted)),
            ]);
          },
        ),
      );
}

const double _forYouLikeTileWidth = 88;
const double _forYouLikeTileHeight = 88;

class _ForYouReceivedLikeTile extends StatelessWidget {
  const _ForYouReceivedLikeTile({required this.profile, required this.onTap});
  final DiscoveryProfile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '${context.s.receivedLikeBadge} : ${profile.displayName}',
        excludeSemantics: true,
        child: PressScale(
          onTap: onTap,
          child: SizedBox(
            width: _forYouLikeTileWidth,
            child: Column(children: [
              SizedBox(
                width: _forYouLikeTileWidth,
                height: _forYouLikeTileHeight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Stack(fit: StackFit.expand, children: [
                    ProfilePhotoView(name: profile.displayName, photoPath: profile.photoPath, initialSize: 48),
                    const PhotoScrim(start: 0.48),
                    Positioned(
                      top: 7,
                      right: 7,
                      child: Container(
                        width: 25,
                        height: 25,
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: const Icon(Icons.favorite_rounded, size: 15, color: ZColors.brand),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Text(profile.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: ZColors.ink)),
            ]),
          ),
        ),
      );
}

class _ReceivedLikesSummaryTile extends StatelessWidget {
  const _ReceivedLikesSummaryTile({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _forYouLikeTileWidth,
        child: Column(children: [
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Container(
                width: _forYouLikeTileWidth,
                height: _forYouLikeTileHeight,
                decoration: const BoxDecoration(gradient: ZColors.brandGradient),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.favorite_rounded, color: Colors.white, size: 27),
                  const SizedBox(height: 9),
                  Text(count > 99 ? '99+' : '$count',
                      style: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.w700, color: Colors.white)),
                  Text(context.s.exploreReceivedLikesPremiumAction,
                      style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(context.s.exploreReceivedLikesCount(count),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: ZColors.ink)),
        ]),
      );
}

class _ForYouEmptyProfileTile extends StatelessWidget {
  const _ForYouEmptyProfileTile();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _forYouLikeTileWidth,
        child: Column(children: [
          Container(
            width: _forYouLikeTileWidth,
            height: _forYouLikeTileHeight,
            decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(18)),
            child: Icon(Icons.favorite_border_rounded, size: 26, color: ZColors.brand.withValues(alpha: 0.24)),
          ),
          const SizedBox(height: 8),
        ]),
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
            return ProfileTile(
              profile: profile,
              heroTag: 'pour-toi-all-${profile.id}',
              onTap: () => onOpen(profile),
            );
          },
        ),
      );
}

class _BoostInfoCard extends StatelessWidget {
  const _BoostInfoCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: ZColors.brandSoft,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.local_fire_department_rounded, color: ZColors.brand, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(context.s.exploreBoostTitle,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(context.s.exploreBoostBody, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 4),
                  Text(context.s.exploreBoostAction,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ZColors.brandDark)),
                ]),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, color: ZColors.ink),
            ]),
          ),
        ),
      );
}

class _ActivitySectionData {
  const _ActivitySectionData(this.profiles, {required this.failed});
  final List<DiscoveryProfile> profiles;
  final bool failed;
}
