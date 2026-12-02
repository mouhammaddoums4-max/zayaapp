import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../chat/chat_screen.dart';
import '../discovery/like_actions.dart';
import '../discovery/profile_widgets.dart';
import '../home/top_actions.dart';
import '../zaya2/questions_screen.dart';
import '../zaya2/zaya2_api.dart';
import '../zaya2/zaya_panels.dart';

/// « Nos affinités » (cahier des charges Affinités du 02/12/2026) : découvrir des personnes qui partagent vos
/// valeurs, au-delà des photos.
/// 1. Question du jour : une question sur le mariage, la famille, la vie de couple ; on y répond.
/// 2. Profils compatibles : carrousel circulaire en 3D qu'on fait tourner au doigt ; le profil au centre est mis en
///    valeur, un appui ouvre sa fiche (J'aime / Passer). Compatibilité calculée sans IA, sur des éléments publics
///    (centres d'intérêt, langues, horizon de mariage) : c'est une suggestion, jamais un match.
/// 3. Nos connexions : les matchs confirmés (likes réciproques), pour ouvrir la conversation.
class AffinitiesScreen extends StatefulWidget {
  const AffinitiesScreen({super.key});

  @override
  State<AffinitiesScreen> createState() => _AffinitiesScreenState();
}

class _AffinitiesScreenState extends State<AffinitiesScreen> {
  late final Zaya2Api _api = Zaya2Api.of(context);
  late Future<(String, List<MarriageQuestion>)> _questions = _api.questions();
  late Future<List<MatchSummary>> _matches = Session.read(context).repo.matches();
  late Future<List<DiscoveryProfile>> _candidates = _loadCandidates();

  /// Profils candidats : ceux déjà chargés pour Mariage, sinon une demande directe au serveur (Nos affinités ne doit
  /// pas attendre la localisation demandée par Mariage).
  Future<List<DiscoveryProfile>> _loadCandidates() async {
    final session = Session.read(context);
    if (session.feed.profiles.isNotEmpty) return session.feed.profiles;
    try {
      return await session.repo.discoveryFeed();
    } catch (_) {
      return const <DiscoveryProfile>[];
    }
  }

  Future<void> _reload() async {
    final session = Session.read(context);
    setState(() {
      _questions = _api.questions();
      _matches = session.repo.matches();
      _candidates = _loadCandidates();
    });
    await Future.wait<Object?>([_questions, _matches, _candidates]);
  }

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    final me = session.me;
    return Scaffold(
      appBar: AppBar(title: Text('Nos affinités'), actions: const [ZTopActions(), SizedBox(width: 4)]),
      body: RefreshIndicator(
        color: ZColors.brand,
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          children: [
            _QuestionOfDay(future: _questions, onAnswered: () => setState(() => _questions = _api.questions())),
            // Rubriques venues de l'ancien Foyer : questions sur la vie à deux et Pulse.
            const AffinityRubrics(padding: EdgeInsets.only(top: 12)),
            const SizedBox(height: 22),
            _SectionTitle(
              title: 'Profils compatibles',
              subtitle: 'Faites tourner au doigt, touchez la photo au centre pour ouvrir la fiche.',
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<DiscoveryProfile>>(
              future: _candidates,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done && snap.data == null) {
                  return const Skeleton(height: 330, radius: 26);
                }
                final scored = me == null
                    ? const <_Scored>[]
                    : _Scored.rank(me, snap.data ?? const <DiscoveryProfile>[]);
                if (scored.isEmpty) {
                  return const _Empty(
                    art: ZArt.rechercheVide,
                    text: 'Aucun profil compatible pour le moment. Répondez aux questions et complétez votre profil.',
                  );
                }
                return _CompatCarousel(items: scored);
              },
            ),
            const SizedBox(height: 22),
            _SectionTitle(
              title: 'Nos connexions',
              subtitle: 'Vos matchs confirmés : vous vous êtes aimés mutuellement.',
            ),
            const SizedBox(height: 10),
            _Connections(future: _matches),
            const SizedBox(height: 18),
            Text(
              'Une affinité est une suggestion : un match n’existe que lorsque deux personnes se sont aimées '
              'mutuellement.',
              style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.sora(fontSize: 19, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
        const SizedBox(height: 2),
        Text(subtitle, style: GoogleFonts.inter(fontSize: 13, color: ZColors.muted, height: 1.35)),
      ],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.art, required this.text});
  final ZArt art;
  final String text;

  @override
  Widget build(BuildContext context) => ZPanel(
    child: Column(
      children: [
        ZIllustration(art, height: 140),
        const SizedBox(height: 8),
        Text(
          text,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(fontSize: 13.5, color: ZColors.muted, height: 1.4),
        ),
      ],
    ),
  );
}

// ── Question du jour ────────────────────────────────────────────────────────────────────────────────────────

/// Une question par jour, choisie de façon stable dans la liste du serveur (de préférence une sans réponse).
class _QuestionOfDay extends StatelessWidget {
  const _QuestionOfDay({required this.future, required this.onAnswered});
  final Future<(String, List<MarriageQuestion>)> future;
  final VoidCallback onAnswered;

  static MarriageQuestion? pick(List<MarriageQuestion> all) {
    if (all.isEmpty) return null;
    final unanswered = all.where((q) => (q.answer ?? '').trim().isEmpty).toList();
    final pool = unanswered.isEmpty ? all : unanswered;
    final day = DateTime.now().difference(DateTime(2026)).inDays;
    return pool[day % pool.length];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(String, List<MarriageQuestion>)>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done && snap.data == null) {
        return const Skeleton(height: 190, radius: 26);
      }
      final question = snap.hasError || snap.data == null ? null : pick(snap.data!.$2);
      if (question == null) return const SizedBox.shrink();
      final answered = (question.answer ?? '').trim().isNotEmpty;
      final english = Localizations.localeOf(context).languageCode == 'en';
      return ZShine(
        radius: 26,
        passes: 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF3F2C8C), Color(0xFF7A3FB8), Color(0xFFD9487F)],
            ),
          ),
          child: Stack(
            children: [
              const Positioned.fill(child: ZHeartBubbles(count: 8)),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wb_sunny_rounded, size: 14, color: Colors.white),
                        const SizedBox(width: 5),
                        Text(
                          'Question du jour',
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    english ? question.textEn : question.textFr,
                    style: GoogleFonts.sora(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.3,
                    ),
                  ),
                  if (answered) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Votre réponse : ${question.answer!.trim()}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 14, color: Colors.white.withValues(alpha: 0.92), height: 1.4),
                    ),
                  ],
                  const SizedBox(height: 14),
                  ZPill(
                    label: answered ? 'Modifier ma réponse' : 'Répondre',
                    color: Colors.white,
                    foreground: const Color(0xFF3F2C8C),
                    icon: answered ? Icons.edit_outlined : Icons.edit_note_rounded,
                    onTap: () async {
                      await Navigator.of(context).push(zRoute<void>(QuestionsScreen(focusQuestionId: question.id)));
                      onAnswered();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

// ── Profils compatibles ─────────────────────────────────────────────────────────────────────────────────────

/// Profil et sa compatibilité (0 à 1), calculée de façon déterministe sur des éléments publics.
class _Scored {
  const _Scored(this.profile, this.score, this.shared);
  final DiscoveryProfile profile;
  final double score;
  final int shared;

  static List<_Scored> rank(MyProfile me, List<DiscoveryProfile> profiles) {
    final myInterests = me.interests.map((e) => e.toLowerCase()).toSet();
    final myLanguages = me.languages.map((e) => e.toLowerCase()).toSet();
    final scored = <_Scored>[
      for (final p in profiles)
        () {
          final interests = p.interests.where((i) => myInterests.contains(i.toLowerCase())).length;
          final languages = p.languages.where((l) => myLanguages.contains(l.toLowerCase())).length;
          final horizon = me.horizon != null && me.horizon == p.horizon ? 1 : 0;
          final raw = interests * 2 + languages + horizon * 3;
          return _Scored(p, (raw / 9).clamp(0.0, 1.0), interests + languages + horizon);
        }(),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return scored.take(15).toList();
  }

  String? get label => score >= 0.75
      ? 'Vos valeurs se rejoignent'
      : score >= 0.45
      ? 'Belle affinité'
      : null;
}

/// Carrousel circulaire en 3D : les cartes sont posées sur une roue, la carte du centre est plus grande et mise en
/// valeur, les voisines sont réduites et inclinées. Défilement au doigt avec inertie et arrêt net sur une carte.
class _CompatCarousel extends StatefulWidget {
  const _CompatCarousel({required this.items});
  final List<_Scored> items;

  @override
  State<_CompatCarousel> createState() => _CompatCarouselState();
}

class _CompatCarouselState extends State<_CompatCarousel> {
  static const _loops = 1000;
  late final PageController _pager = PageController(
    viewportFraction: 0.5,
    initialPage: widget.items.length * _loops ~/ 2,
  );

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    final reduced = ZMotion.reduced(context);
    // Le carrousel déborde jusqu'aux bords de l'écran (la liste a 16 px de marge) et s'y efface en fondu progressif :
    // les cartes voisines ne sont plus coupées net (demande du propriétaire, 02/12/2026).
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth + 32;
        return SizedBox(
          height: 340,
          child: OverflowBox(
            minWidth: width,
            maxWidth: width,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                stops: [0, 0.2, 0.8, 1],
              ).createShader(rect),
              child: _wheel(n, reduced),
            ),
          ),
        );
      },
    );
  }

  Widget _wheel(int n, bool reduced) => PageView.builder(
    clipBehavior: Clip.none,
    controller: _pager,
    itemCount: n * _loops,
    onPageChanged: (_) => HapticFeedback.selectionClick(),
    itemBuilder: (context, index) {
      final item = widget.items[index % n];
      return AnimatedBuilder(
        animation: _pager,
        builder: (context, child) {
          final page = _pager.hasClients && _pager.position.haveDimensions
              ? _pager.page ?? _pager.initialPage.toDouble()
              : _pager.initialPage.toDouble();
          final offset = (index - page).clamp(-2.0, 2.0);
          final distance = offset.abs();
          // Roue : rotation autour de l'axe vertical, recul en profondeur et réduction des cartes voisines.
          final matrix = Matrix4.identity()
            ..setEntry(3, 2, 0.0014)
            ..rotateY(reduced ? 0 : -offset * 0.75)
            ..scaleByDouble(1 - 0.22 * distance.clamp(0.0, 1.0), 1 - 0.22 * distance.clamp(0.0, 1.0), 1, 1);
          return Opacity(
            opacity: (1 - 0.45 * distance).clamp(0.25, 1.0),
            child: Transform(alignment: Alignment.center, transform: matrix, child: child),
          );
        },
        child: _CompatCard(
          item: item,
          onTap: () {
            final current = (_pager.page ?? _pager.initialPage.toDouble()).round();
            if (current != index) {
              _pager.animateToPage(index, duration: ZMotion.medium, curve: Curves.easeOutCubic);
              return;
            }
            openProfileWithActions(context, item.profile, heroTag: 'affinite-${item.profile.id}-$index');
          },
        ),
      );
    },
  );
}

class _CompatCard extends StatelessWidget {
  const _CompatCard({required this.item, required this.onTap});
  final _Scored item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = item.profile;
    final glow = item.label != null;
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            // Aura discrète autour des profils fortement compatibles.
            boxShadow: glow
                ? [BoxShadow(color: ZColors.brand.withValues(alpha: 0.35), blurRadius: 22, spreadRadius: 1)]
                : const [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ProfilePhotoView(name: p.displayName, photoPath: p.photoPath),
                const PhotoScrim(start: 0.45),
                if (glow) const Positioned.fill(child: ZSparkles(count: 8, duration: Duration(seconds: 4))),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.label != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: ZColors.brand, borderRadius: BorderRadius.circular(99)),
                          child: Text(
                            item.label!,
                            style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '${p.displayName}, ${p.age}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                          ),
                          if (p.isVerified) ...[const SizedBox(width: 4), const VerifiedBadge(size: 16)],
                        ],
                      ),
                      if (item.shared > 0)
                        Text(
                          '${item.shared} point${item.shared > 1 ? 's' : ''} en commun',
                          style: GoogleFonts.inter(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.9)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Nos connexions ──────────────────────────────────────────────────────────────────────────────────────────

class _Connections extends StatelessWidget {
  const _Connections({required this.future});
  final Future<List<MatchSummary>> future;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MatchSummary>>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done && snap.data == null) {
        return const Skeleton(height: 104, radius: 20);
      }
      final matches = snap.data ?? const <MatchSummary>[];
      if (matches.isEmpty) {
        return const _Empty(art: ZArt.match, text: 'Vos matchs confirmés apparaîtront ici.');
      }
      return SizedBox(
        height: 112,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: matches.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (context, i) {
            final m = matches[i];
            return PressScale(
              onTap: () => Navigator.of(context).push(zRoute<void>(ChatScreen(match: m))),
              child: SizedBox(
                width: 78,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: ZColors.brandGradient),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: ZColors.bg),
                        child: RemoteAvatar(name: m.displayName, photoPath: m.photoPath, size: 64),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      m.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: ZColors.ink),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    },
  );
}
