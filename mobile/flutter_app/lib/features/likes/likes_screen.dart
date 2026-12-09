import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/like_actions.dart';
import '../discovery/profile_detail_screen.dart';
import '../discovery/profile_widgets.dart';
import '../premium/premium_screens.dart';

class _LikesData {
  const _LikesData({required this.count, required this.premium, required this.profiles, required this.flowers});
  final int count;
  final bool premium;
  final List<DiscoveryProfile> profiles;
  final List<DiscoveryProfile> flowers;
}

const _gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: 2,
  mainAxisSpacing: 12,
  crossAxisSpacing: 12,
  childAspectRatio: 0.72,
);

/// Onglet Likes : les personnes qui ont aimé mon profil.
/// Gratuit : le nombre uniquement (aucune identité n'est transmise à l'application).
/// Premium : la liste, sous réserve des réglages de confidentialité de chacun.
class LikesScreen extends StatefulWidget {
  const LikesScreen({super.key, required this.onDiscover});
  final VoidCallback onDiscover;

  @override
  State<LikesScreen> createState() => _LikesScreenState();
}

class _LikesScreenState extends State<LikesScreen> {
  late Future<_LikesData> _future = _load();
  // Dernières données chargées : gardées affichées pendant un rechargement (retour d'un profil) pour ne pas
  // refaire clignoter la liste vers le squelette.
  _LikesData? _last;

  Future<_LikesData> _load() async {
    final session = Session.read(context);
    final count = await session.repo.receivedInterestsCount();
    final premium = session.me?.isPremium ?? false;
    var flowers = const <DiscoveryProfile>[];
    try {
      flowers = await session.repo.receivedFlowers();
    } catch (_) {
      // Les likes habituels restent visibles si la migration des fleurs n'est pas encore disponible.
    }
    var profiles = const <DiscoveryProfile>[];
    if (premium && count > 0) profiles = await session.repo.receivedInterests();
    final flowerIds = flowers.map((profile) => profile.id).toSet();
    profiles = profiles.where((profile) => !flowerIds.contains(profile.id)).toList();
    final data = _LikesData(count: count, premium: premium, profiles: profiles, flowers: flowers);
    _last = data;
    return data;
  }

  void _reload() => setState(() {
        _future = _load();
      });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Likes'),
          bottom: const TabBar(tabs: [Tab(text: 'Reçus'), Tab(text: 'Envoyés')]),
        ),
        body: TabBarView(children: [_received(context), SentLikesTab(onDiscover: widget.onDiscover)]),
      ),
    );
  }

  /// Likes reçus : le nombre pour tous, l'identité pour Premium.
  Widget _received(BuildContext context) {
    return FutureBuilder<_LikesData>(
      future: _future,
      builder: (context, snapshot) {
        // On garde la dernière liste affichée pendant un rechargement : le squelette n'apparaît qu'au tout premier
        // chargement, et l'erreur seulement s'il n'y a rien à montrer.
        final data = snapshot.data ?? _last;
        if (data == null) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.wifi_off,
              title: 'Connexion interrompue',
              message: 'Impossible de charger vos likes.',
              action: FilledButton(onPressed: _reload, child: const Text('Réessayer')),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: _gridDelegate,
            itemCount: 4,
            itemBuilder: (_, __) => const Skeleton(radius: 20),
          );
        }
        if (data.count == 0 && data.flowers.isEmpty) {
          return EmptyState(
            icon: Icons.favorite_border,
            title: 'Pas encore de like',
            message: 'Lorsqu’une personne aimera votre profil, vous le saurez ici. '
                'Un profil complet et vérifié est plus souvent consulté.',
            action: OutlinedButton(onPressed: widget.onDiscover, child: const Text('Découvrir des profils')),
          );
        }
        return RefreshIndicator(
          color: ZColors.primary,
          onRefresh: () async => _reload(),
          child: data.premium ? _premiumList(context, data) : _freeView(context, data),
        );
      },
    );
  }

  String _headline(int count) =>
      count == 1 ? '1 personne a aimé votre profil' : '$count personnes ont aimé votre profil';

  Widget _premiumList(BuildContext context, _LikesData data) {
    return CustomScrollView(slivers: [
      if (data.count > 0)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(_headline(data.count), style: Theme.of(context).textTheme.titleLarge),
          ),
        ),
      if (data.flowers.isNotEmpty) SliverToBoxAdapter(child: _flowerSection(context, data.flowers)),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        sliver: data.profiles.isEmpty
            ? const SliverToBoxAdapter(child: SizedBox.shrink())
            : SliverGrid.builder(
                gridDelegate: _gridDelegate,
                itemCount: data.profiles.length,
                itemBuilder: (context, i) {
                  final p = data.profiles[i];
                  return FadeSlideIn(
                    index: i,
                    child: ProfileTile(
                      profile: p,
                      heroTag: 'likes-${p.id}',
                      onTap: () async {
                        await openProfileWithActions(context, p, heroTag: 'likes-${p.id}');
                        if (mounted) _reload();
                      },
                    ),
                  );
                },
              ),
      ),
    ]);
  }

  Widget _freeView(BuildContext context, _LikesData data) {
    final hiddenLikes = data.count > data.flowers.length ? data.count - data.flowers.length : 0;
    final shown = hiddenLikes > 6 ? 6 : hiddenLikes;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      if (data.flowers.isNotEmpty) _flowerSection(context, data.flowers),
      if (data.count > 0)
        FadeSlideIn(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: ZColors.brandGradient, borderRadius: BorderRadius.circular(20)),
            child: Row(children: [
              const Icon(Icons.favorite, color: Colors.white, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_headline(data.count),
                      style: GoogleFonts.sora(
                          fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white, height: 1.25)),
                  const SizedBox(height: 4),
                  Text('Si vous aimez l’une d’elles dans Découvrir, le match est immédiat.',
                      style:
                          GoogleFonts.inter(fontSize: 13, color: Colors.white.withValues(alpha: 0.95), height: 1.35)),
                ]),
              ),
            ]),
          ),
        ),
      const SizedBox(height: 16),
      if (shown > 0)
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: _gridDelegate,
          itemCount: shown,
          itemBuilder: (context, i) => FadeSlideIn(index: i + 1, child: const _HiddenLikeTile()),
        ),
      if (hiddenLikes > 0) ...[
        const SizedBox(height: 18),
        Text(
          'L’identité des personnes qui vous ont aimé fait partie de ZAYA Premium. '
          'Les matchs réciproques, eux, restent toujours gratuits et visibles.',
          style: Theme.of(context).textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        GradientButton(label: 'Parcourir les profils', icon: Icons.style, onPressed: widget.onDiscover),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).push(zRoute<void>(const PremiumScreen())),
          child: const Text('En savoir plus sur ZAYA Premium'),
        ),
      ],
    ]);
  }

  Widget _flowerSection(BuildContext context, List<DiscoveryProfile> flowers) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(context.s.flowerComplimentReceivedTitle, style: Theme.of(context).textTheme.titleMedium),
          ),
          for (final p in flowers)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () async {
                  await openProfileWithActions(context, p, heroTag: 'flower-${p.id}');
                  if (mounted) _reload();
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    RemoteAvatar(name: p.displayName, photoPath: p.photoPath, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(
                            child: Text(p.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall),
                          ),
                          const Icon(Icons.volunteer_activism_rounded, color: ZColors.premium, size: 20),
                        ]),
                        const SizedBox(height: 4),
                        Text(p.flowerNote ?? context.s.flowerReceivedFallback,
                            maxLines: 4, overflow: TextOverflow.ellipsis),
                      ]),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

/// Likes envoyés : les profils que j'ai aimés et qui n'ont pas encore répondu (gratuit pour tous, migration 0024).
/// Un match les retire de cette liste : la conversation se trouve alors dans Messages.
class SentLikesTab extends StatefulWidget {
  const SentLikesTab({super.key, required this.onDiscover});
  final VoidCallback onDiscover;

  @override
  State<SentLikesTab> createState() => _SentLikesState();
}

class _SentLikesState extends State<SentLikesTab> {
  late Future<List<DiscoveryProfile>> _future = _load();
  // Dernière liste chargée, gardée affichée pendant un rechargement (retour d'un profil) : pas de clignotement.
  List<DiscoveryProfile>? _last;

  Future<List<DiscoveryProfile>> _load() async {
    final profiles = await Session.read(context).repo.sentInterests();
    _last = profiles;
    return profiles;
  }

  void _reload() => setState(() {
        _future = _load();
      });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<DiscoveryProfile>>(
      future: _future,
      builder: (context, snapshot) {
        final profiles = snapshot.data ?? _last;
        if (profiles == null) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.wifi_off,
              title: 'Connexion interrompue',
              message: 'Impossible de charger vos likes envoyés.',
              action: FilledButton(onPressed: _reload, child: const Text('Réessayer')),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: _gridDelegate,
            itemCount: 4,
            itemBuilder: (_, __) => const Skeleton(radius: 20),
          );
        }
        if (profiles.isEmpty) {
          return EmptyState(
            art: ZArt.likes,
            icon: Icons.favorite_border,
            title: 'Aucun like en attente',
            message: 'Les profils que vous aimez apparaissent ici jusqu’à leur réponse.',
            action: OutlinedButton(onPressed: widget.onDiscover, child: const Text('Découvrir des profils')),
          );
        }
        return RefreshIndicator(
          color: ZColors.primary,
          onRefresh: () async => _reload(),
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Text(
                    profiles.length == 1 ? 'Vous avez aimé 1 profil' : 'Vous avez aimé ${profiles.length} profils',
                    style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
              sliver: SliverGrid.builder(
                gridDelegate: _gridDelegate,
                itemCount: profiles.length,
                itemBuilder: (context, i) {
                  final p = profiles[i];
                  return FadeSlideIn(
                    index: i,
                    child: ProfileTile(
                      profile: p,
                      heroTag: 'likes-envoyes-${p.id}',
                      onTap: () async {
                        await Navigator.of(context).push(zRoute<void>(ProfileDetailScreen(
                            userId: p.id, name: p.displayName, preview: p, heroTag: 'likes-envoyes-${p.id}')));
                        if (mounted) _reload();
                      },
                    ),
                  );
                },
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Vignette masquée : l'application ne reçoit ni photo ni nom pour un compte Gratuit.
class _HiddenLikeTile extends StatelessWidget {
  const _HiddenLikeTile();

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Profil masqué',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [ZColor(0xFFFFD3E0), ZColor(0xFFF8A9C4)],
              ),
            ),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(color: ZColors.surface.withValues(alpha: 0.7), shape: BoxShape.circle),
                  child: const Icon(Icons.lock_outline, color: ZColors.primaryDark, size: 26),
                ),
                const SizedBox(height: 10),
                Text('Profil masqué',
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: ZColors.primaryDark)),
              ]),
            ),
          ),
        ),
      );
}
