import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../ads/feed_ads.dart';
import '../discovery/profile_widgets.dart';
import '../home/top_actions.dart';
import 'community_media.dart';
import 'community_widgets.dart';
import 'compose_post_screen.dart';
import 'post_detail_screen.dart';
import 'saved_posts_screen.dart';

/// Foyer, l'espace communauté de ZAYA (CDC V2.3 §2–3, V6.0 §26 ; demande du propriétaire du 02/12/2026) : les
/// membres partagent conseils, idées et projets de mariage, posent leurs questions, commentent et réagissent.
/// Toucher un auteur ouvre sa fiche (Passer, Compliment, Aimer). Pastilles de filtre (« Pour vous » et communautés
/// suivies), fil modéré avec cartes publicitaires, bouton « Publier ». Avec [asTab], c'est l'onglet Foyer de la barre.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, this.asTab = false});

  /// Onglet de la barre du bas : titre « Foyer », Messages et Notifications en haut.
  final bool asTab;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  static const _pageSize = 20;

  List<Community> _communities = const <Community>[];
  List<CommunityPost> _posts = const <CommunityPost>[];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _disabled = false;
  String? _error;
  int _generation = 0;

  /// Photos et vidéos des publications chargées (0135), par identifiant de publication.
  Map<String, List<PostMedia>> _media = const {};

  /// Cartes publicitaires du fil (campagnes directes, sinon Google), au rythme fixé par le serveur.
  FeedAds? _ads;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _ads = FeedAds.forRepository('community_feed', Session.read(context).repo)
        ..addListener(_onAds)
        ..load();
    });
  }

  void _onAds() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ads
      ?..removeListener(_onAds)
      ..dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = Session.read(context).repo;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final communitiesFuture = repo.communities();
      final postsFuture = repo.communityFeed();
      final communities = await communitiesFuture;
      final posts = await postsFuture;
      if (!mounted || generation != _generation) return;
      setState(() {
        _communities = communities;
        _posts = posts;
        _media = const {};
        _hasMore = posts.length >= _pageSize;
        _loading = false;
        _disabled = false;
      });
      unawaited(_loadMedia(posts));
    } catch (e) {
      if (!mounted || generation != _generation) return;
      final disabled = e.toString().contains('COMMUNITY_DISABLED');
      setState(() {
        _loading = false;
        _disabled = disabled;
        _error = disabled ? null : friendlyError(e);
      });
    }
  }

  /// Médias des publications affichées : chargés à part, sans retarder le texte ; un échec n'empêche rien.
  Future<void> _loadMedia(List<CommunityPost> posts) async {
    if (posts.isEmpty) return;
    try {
      final found = await CommunityMediaService.forRepository(
        Session.read(context).repo,
      ).mediaFor([for (final p in posts) p.id]);
      if (mounted && found.isNotEmpty) setState(() => _media = {..._media, ...found});
    } catch (_) {
      // Serveur sans 0135 ou réseau coupé : les publications restent lisibles, sans médias.
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _posts.isEmpty) return;
    final repo = Session.read(context).repo;
    setState(() => _loadingMore = true);
    try {
      final more = await repo.communityFeed(before: _posts.last.createdAt);
      if (!mounted) return;
      setState(() {
        _posts = [..._posts, ...more];
        _hasMore = more.length >= _pageSize;
      });
      unawaited(_loadMedia(more));
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _apply(CommunityPost target, PostChange change) =>
      setState(() => _posts = applyPostChange(_posts, target, change));

  Future<void> _compose() async {
    final published = await Navigator.of(context).push<bool>(
      zRoute<bool>(
        ComposePostScreen(
          communities: _communities,
          initialCommunityId: (_communities.isEmpty ? null : _communities.first.id),
        ),
      ),
    );
    if (published == true && mounted) {
      showZayaSnack(context, 'Publication en ligne.');
      await _load();
    }
  }

  Future<void> _open(CommunityPost post) async {
    final change = await Navigator.of(context).push<PostChange>(zRoute<PostChange>(PostDetailScreen(post: post)));
    if (!mounted) return;
    if (change != null) {
      _apply(post, change);
      return;
    }
    // Retour simple : la publication est relue (commentaires, réactions), ou retirée si elle n'est plus visible.
    try {
      final fresh = await Session.read(context).repo.communityPost(post.id);
      if (mounted) _apply(post, PostChange.updated(fresh));
    } catch (_) {
      if (mounted) _apply(post, PostChange.removed());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: widget.asTab ? const _FoyerTitle() : const Text('Communauté'),
        actions: [
          IconButton(
            icon: const Icon(Icons.bookmark_border_rounded),
            tooltip: 'Publications enregistrées',
            onPressed: () => Navigator.of(context).push(zRoute<void>(const SavedPostsScreen())),
          ),
          if (widget.asTab)
            const ZTopActions()
          else
            IconButton(
              icon: const Icon(Icons.info_outline),
              tooltip: 'Règles de la communauté',
              onPressed: () => showCommunityRules(context),
            ),
          const SizedBox(width: 4),
        ],
      ),
      // En onglet Foyer, le champ « Partagez votre moment… » ouvre déjà la rédaction : pas de bouton flottant
      // « Publier » redondant. Hors onglet (sans ce champ), on garde le bouton pour pouvoir publier.
      floatingActionButton: widget.asTab || _disabled || (_communities.isEmpty && !_loading)
          ? null
          : _PublishButton(onTap: _compose),
      body: _disabled
          ? const EmptyState(
              icon: Icons.groups_outlined,
              title: 'La communauté ouvrira bientôt',
              message: 'Cet espace d’échange ouvrira dès que l’équipe de modération sera en place.',
            )
          : RefreshIndicator(
              color: ZColors.primary,
              onRefresh: _load,
              child: CustomScrollView(
                slivers: [
                  if (widget.asTab) ...[
                    SliverToBoxAdapter(child: _QuickComposer(onTap: _compose)),
                  ],
                  ..._feed(),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
    );
  }

  List<Widget> _feed() {
    if (_loading && _posts.isEmpty) {
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(children: const [PostSkeleton(), SizedBox(height: 12), PostSkeleton()]),
        ),
      ];
    }
    if (_error != null && _posts.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.wifi_off,
            title: 'Connexion interrompue',
            message: _error!,
            action: FilledButton(onPressed: _load, child: const Text('Réessayer')),
          ),
        ),
      ];
    }
    if (_posts.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.forum_outlined,
            title: 'Aucune publication',
            message: 'Les publications récentes apparaîtront ici.',
            action: IconButton.filled(tooltip: 'Publier', onPressed: _compose, icon: const Icon(Icons.add_rounded)),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: _posts.length,
          itemBuilder: (context, i) {
            final post = _posts[i];
            final tile = Padding(
              key: ValueKey<String>(post.id),
              padding: const EdgeInsets.only(bottom: 12),
              child: FadeSlideIn(
                index: i,
                child: PostTile(
                  post: post,
                  media: _media[post.id] ?? const <PostMedia>[],
                  onChanged: (change) => _apply(post, change),
                  onOpen: () => _open(post),
                ),
              ),
            );
            final ads = _ads;
            final slot = ads?.slotAfter(i);
            if (ads == null || slot == null) return tile;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                tile,
                FeedAdSlot(ads: ads, slot: slot, padding: const EdgeInsets.only(bottom: 12)),
              ],
            );
          },
        ),
      ),
      if (_hasMore)
        SliverToBoxAdapter(
          child: Center(
            child: _loadingMore
                ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                : TextButton(onPressed: _loadMore, child: const Text('Voir plus de publications')),
          ),
        ),
    ];
  }
}

/// Pastille de filtre : la couleur pleine marque la sélection, avec une transition douce.
/// Titre de l'onglet, à la même taille que les autres en-têtes (thème : zScreenTitle).
class _FoyerTitle extends StatelessWidget {
  const _FoyerTitle();

  @override
  Widget build(BuildContext context) => const Text('Foyer');
}

/// Rangée circulaire : les membres visibles ne dépendent pas de la présence d'une publication.
class _QuickComposer extends StatelessWidget {
  const _QuickComposer({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final me = Session.of(context).me;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Material(
        color: ZColors.primarySoft,
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(30),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: ZColors.brandGradient),
                  child: RemoteAvatar(name: me?.displayName ?? '', photoPath: me?.mainPhotoPath, size: 38),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Partagez votre moment…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 15, color: ZColors.muted),
                  ),
                ),
                const _ComposerAction(icon: Icons.image_outlined),
                const SizedBox(width: 6),
                const _ComposerAction(icon: Icons.videocam_outlined),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Petit bouton rond (photo, vidéo) du compositeur rapide : l'appui ouvre la rédaction.
class _ComposerAction extends StatelessWidget {
  const _ComposerAction({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: const BoxDecoration(color: ZColors.surface, shape: BoxShape.circle),
    child: Icon(icon, color: ZColors.brand, size: 20),
  );
}

/// Bouton « Publier » flottant, pastille étiquetée au dégradé de la marque ; reste au-dessus de la barre des onglets.
class _PublishButton extends StatelessWidget {
  const _PublishButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Publier',
    child: PressScale(
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          gradient: ZColors.brandGradient,
          borderRadius: BorderRadius.circular(99),
          boxShadow: const [BoxShadow(color: Color(0x44F23B78), blurRadius: 18, offset: Offset(0, 7))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.edit_rounded, size: 20, color: Colors.white),
            const SizedBox(width: 8),
            Text(
              'Publier',
              style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.w700, color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );
}
