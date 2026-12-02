import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/profile_detail_screen.dart';
import '../discovery/profile_widgets.dart';
import '../events/event_screens.dart';
import '../profile/edit_profile_screen.dart';
import '../profile/marriage_intentions_screen.dart';
import '../profile/my_profile_screen.dart';
import '../profile/preferences_screen.dart';
import '../profile/profile_menu_widgets.dart';
import '../home/top_actions.dart';
import '../profile/verification_screen.dart';
import '../safety/safety_sheets.dart';
import 'invitation_screen.dart';
import 'pulse_screen.dart';
import 'questions_screen.dart';
import 'zaya2_api.dart';

/// Ouvre l'espace Foyer par-dessus l'écran courant (bannière du match du jour, notifications).
Future<void> openZayaHub(BuildContext context) async {
  await Navigator.of(context).push<void>(zRoute<void>(const ZayaHubScreen()));
}

/// Foyer (refonte du 01/12/2026, remplace l'onglet Zaya+) : tout ce qui aide à avancer vers le mariage.
/// 1. « Votre parcours » : les étapes qui rendent un profil sérieux (photos, vérification, projet de mariage,
///    présentation), calculées sur le profil réel ; masqué une fois tout fait.
/// 2. Le match du jour (si le serveur le propose).
/// 3. Les rubriques : projet de mariage, ce que je recherche, mieux se connaître, événements, inviter un proche,
///    conseils et sécurité, Pulse.
/// 4. « Chaque jour » : surprise et défis.
/// Tout ce qui vient de ZAYA 2.0 reste piloté par le serveur : une fonction coupée disparaît d'elle-même.
class ZayaHubScreen extends StatefulWidget {
  const ZayaHubScreen({super.key, this.asTab = false});

  /// Affiché comme onglet de la barre du bas : pas de bouton retour.
  final bool asTab;

  @override
  State<ZayaHubScreen> createState() => _ZayaHubScreenState();
}

class _ZayaHubScreenState extends State<ZayaHubScreen> {
  late final Zaya2Api _api = Zaya2Api.of(context);
  late Future<DailyMatch> _match;
  late Future<(String, List<ChallengeItem>)> _challenges;
  Future<List<SurpriseOdd>>? _odds;
  SurpriseResult? _surprise;
  bool _opening = false;
  bool _acting = false;
  Map<String, Object?> _config = const <String, Object?>{};
  bool _configInitialized = false;

  @override
  void initState() {
    super.initState();
    _match = _api.dailyMatch();
    _challenges = _api.challenges();
    _odds = _api.surpriseOdds();
    _api.registerDevice();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_configInitialized) return;
    _configInitialized = true;
    _config = Map<String, Object?>.of(Session.read(context).publicConfigCache);
    if (_config.isEmpty) {
      _api.repo.publicConfig().then((c) {
        if (mounted) setState(() => _config = c);
      }, onError: (_) {});
    }
  }

  /// Bloc affiché seulement si le serveur déclare la fonction active (interrupteur présent et vrai).
  bool _on(String feature) =>
      (_config['feature_${feature}_enabled'] ??
          Session.read(context).publicConfigCache['feature_${feature}_enabled']) ==
      true;

  Future<void> _reload() async {
    setState(() {
      _match = _api.dailyMatch();
      _challenges = _api.challenges();
    });
    await Future.wait<Object?>([_match, _challenges]);
  }

  Future<void> _openSurprise() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final r = await _api.openSurprise();
      if (r.opened) HapticFeedback.mediumImpact();
      if (mounted) setState(() => _surprise = r);
      if (r.amount > 0 && mounted) Session.read(context).feed.load();
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _likeOrPass(DiscoveryProfile p, {required bool like}) async {
    if (_acting) return;
    setState(() => _acting = true);
    final repo = _api.repo;
    try {
      if (like) {
        final r = await repo.like(p.id);
        if (!mounted) return;
        switch (r.status) {
          case LikeStatus.matched:
            showZayaSnack(
              context,
              tr(context, 'C’est un match avec ${p.displayName} !', 'It’s a match with ${p.displayName}!'),
            );
          case LikeStatus.quotaReached:
            showZayaSnack(
              context,
              tr(context, 'Plus de swipes pour le moment.', 'No swipes left for now.'),
              error: true,
            );
          case LikeStatus.liked:
          case LikeStatus.alreadyLiked:
            showZayaSnack(
              context,
              tr(context, 'Intérêt envoyé à ${p.displayName}.', 'Interest sent to ${p.displayName}.'),
            );
          case LikeStatus.blocked:
            break;
        }
      } else {
        await repo.pass(p.id);
      }
      if (mounted) {
        setState(() {
          _match = _api.dailyMatch();
        });
      }
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _claim(ChallengeItem c) async {
    try {
      final reward = await _api.claimChallenge(c.code);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      showZayaSnack(
        context,
        reward > 0
            ? tr(context, 'Défi validé : +$reward swipes', 'Challenge completed: +$reward swipes')
            : tr(context, 'Défi validé, bravo !', 'Challenge completed, well done!'),
      );
      setState(() {
        _challenges = _api.challenges();
      });
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    }
  }

  Future<void> _push(Widget screen) => Navigator.of(context).push(zRoute<void>(screen));

  Future<void> _openPreferences() async {
    final feed = Session.read(context).feed;
    final changed = await Navigator.of(context).push<bool>(zRoute<bool>(const PreferencesScreen()));
    if (changed == true) feed.load();
  }

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    final me = session.me;
    final daily = _on('surprise') || _on('challenge');
    var i = 0;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.asTab,
        toolbarHeight: 60,
        title: Text(
          'Foyer',
          style: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
        actions: [if (widget.asTab) const ZTopActions(), const SizedBox(width: 4)],
      ),
      body: RefreshIndicator(
        color: ZColors.brand,
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 0, 16, 28 + MediaQuery.paddingOf(context).bottom),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 16),
              child: Text(
                tr(
                  context,
                  'Avancer pas à pas, et sereinement, vers le mariage.',
                  'Move forward, step by step and calmly, towards marriage.',
                ),
                style: GoogleFonts.inter(fontSize: 14.5, color: ZColors.muted, height: 1.4),
              ),
            ),
            if (me != null)
              FadeSlideIn(
                index: i++,
                child: _JourneyPanel(me: me, onOpen: _push),
              ),
            if (_on('match_of_day')) ...[
              const SizedBox(height: 14),
              FadeSlideIn(
                index: i++,
                child: ZPanel(title: tr(context, 'Match du jour', 'Daily match'), child: _dailyMatch()),
              ),
            ],
            const SizedBox(height: 14),
            FadeSlideIn(
              index: i++,
              child: ZPanel(
                title: tr(context, 'Rubriques', 'Sections'),
                child: _RubricGrid(
                  tiles: [
                    _Rubric(
                      icon: Icons.diamond_outlined,
                      color: ZColors.blush,
                      title: tr(context, 'Projet de mariage', 'Marriage plans'),
                      subtitle: tr(context, 'Vos intentions, à votre rythme', 'Your intentions, at your pace'),
                      onTap: () => _push(const MarriageIntentionsScreen()),
                    ),
                    _Rubric(
                      icon: Icons.tune_rounded,
                      color: ZColors.sky,
                      title: tr(context, 'Ce que je recherche', 'What I’m looking for'),
                      subtitle: tr(context, 'Âge, ville, confession…', 'Age, city, faith…'),
                      onTap: _openPreferences,
                    ),
                    if (_on('questions'))
                      _Rubric(
                        icon: Icons.forum_outlined,
                        color: ZColors.mint,
                        title: tr(context, 'Mieux se connaître', 'Get to know each other'),
                        subtitle: tr(context, 'Des questions sur la vie à deux', 'Questions about life together'),
                        onTap: () => _push(const QuestionsScreen()),
                      ),
                    _Rubric(
                      icon: Icons.event_outlined,
                      color: ZColors.lilac,
                      title: tr(context, 'Événements', 'Events'),
                      subtitle: tr(context, 'Les rendez-vous publiés par ZAYA', 'Gatherings published by ZAYA'),
                      onTap: () => _push(
                        Scaffold(
                          appBar: AppBar(title: Text(context.s.eventCategoryAll)),
                          body: const EventsTab(),
                        ),
                      ),
                    ),
                    _Rubric(
                      icon: Icons.person_add_alt_1_rounded,
                      color: ZColors.peach,
                      title: tr(context, 'Inviter un proche', 'Invite someone'),
                      subtitle: tr(context, 'Partager ZAYA avec votre entourage', 'Share ZAYA with your circle'),
                      onTap: () => _on('invitation') ? _push(const InvitationScreen()) : inviteToZaya(context),
                    ),
                    _Rubric(
                      icon: Icons.health_and_safety_outlined,
                      color: ZColors.lemon,
                      title: tr(context, 'Conseils et sécurité', 'Tips and safety'),
                      subtitle: tr(context, 'Se rencontrer en confiance', 'Meet with confidence'),
                      onTap: () => _push(const SafetyTipsScreen()),
                    ),
                    if (_on('pulse'))
                      _Rubric(
                        icon: Icons.bolt_rounded,
                        color: ZColors.sandDeep,
                        title: 'Pulse',
                        subtitle: tr(context, 'Nouveaux membres et activité', 'New members and activity'),
                        onTap: () => _push(const PulseScreen()),
                      ),
                  ],
                ),
              ),
            ),
            if (daily) ...[
              const SizedBox(height: 14),
              FadeSlideIn(
                index: i++,
                child: ZPanel(
                  title: tr(context, 'Chaque jour', 'Every day'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_on('surprise')) _surpriseCard(),
                      if (_on('surprise') && _on('challenge')) const SizedBox(height: 10),
                      if (_on('challenge')) _challengesCard(),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dailyMatch() => FutureBuilder<DailyMatch>(
    future: _match,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Skeleton(height: 420, radius: 22);
      if (snap.hasError) return _WhiteNote(icon: Icons.wifi_off_rounded, text: friendlyError(snap.error!));
      final m = snap.data!;
      if (m.status == 'done') {
        return _WhiteNote(
          icon: Icons.check_circle_outline_rounded,
          text: tr(
            context,
            'Vous avez répondu à la suggestion du jour. Une nouvelle vous attend demain.',
            'You answered today’s suggestion. A new one awaits you tomorrow.',
          ),
        );
      }
      final p = m.profile;
      if (!m.ready || p == null) {
        return _WhiteNote(
          icon: Icons.hourglass_empty_rounded,
          text: tr(
            context,
            'Pas de suggestion aujourd’hui : aucun profil vérifié ne correspond encore à vos préférences.',
            'No suggestion today: no verified profile matches your preferences yet.',
          ),
        );
      }
      return _DailyMatchCard(
        profile: p,
        shared: m.sharedInterests,
        busy: _acting,
        onLike: () => _likeOrPass(p, like: true),
        onPass: () => _likeOrPass(p, like: false),
        onOpen: () => _push(ProfileDetailScreen(userId: p.id, name: p.displayName)),
      );
    },
  );

  Widget _surpriseCard() {
    final s = _surprise;
    final Widget body;
    if (s == null) {
      body = Column(
        key: const ValueKey('closed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _GiftBubble(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, 'Surprise du jour', 'Today’s surprise'),
                      style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: ZColors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(
                        context,
                        'Une surprise vous attend chaque jour. Le tirage est fait par le serveur.',
                        'A surprise awaits you every day. The draw is made by the server.',
                      ),
                      style: GoogleFonts.inter(fontSize: 12.8, color: ZColors.muted, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
          FutureBuilder<List<SurpriseOdd>>(
            future: _odds,
            builder: (context, snap) {
              final odds = snap.data ?? const <SurpriseOdd>[];
              if (odds.isEmpty) return const SizedBox(height: 12);
              return Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
                child: Text(
                  '${tr(context, 'Chances réelles', 'Real odds')} : ${odds.map((o) => '${tr(context, o.labelFr, o.labelEn)}${o.amount > 0 ? ' (${o.amount})' : ''} ${o.percent.toStringAsFixed(o.percent % 1 == 0 ? 0 : 1)} %').join(' · ')}',
                  style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted, height: 1.4),
                ),
              );
            },
          ),
          ZPill(
            label: tr(context, 'Ouvrir la surprise', 'Open the surprise'),
            icon: Icons.redeem_rounded,
            expand: true,
            onTap: _opening ? null : _openSurprise,
          ),
        ],
      );
    } else if (!s.opened) {
      body = Text(key: const ValueKey('none'), switch (s.status) {
        'not_eligible' => tr(
          context,
          'La surprise du jour est réservée aux profils vérifiés.',
          'The daily surprise is for verified profiles.',
        ),
        'disabled' => tr(
          context,
          'La surprise est momentanément indisponible.',
          'The surprise is unavailable for now.',
        ),
        _ => tr(context, 'Pas de surprise disponible aujourd’hui.', 'No surprise available today.'),
      }, style: GoogleFonts.inter(fontSize: 14, color: ZColors.ink2, height: 1.4));
    } else if (s.prize == 'swipes') {
      body = Row(
        key: const ValueKey('swipes'),
        children: [
          const _GiftBubble(open: true),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr(context, '+${s.amount} swipes offerts aujourd’hui.', '+${s.amount} free swipes today.'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ],
      );
    } else {
      body = Column(
        key: const ValueKey('question'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _GiftBubble(open: true),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr(
                    context,
                    'Votre surprise : une question pour mieux vous connaître.',
                    'Your surprise: a question to know yourself better.',
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ZPill(
            label: tr(context, 'Répondre', 'Answer'),
            color: ZColors.inverse,
            foreground: ZColors.onInverse,
            expand: true,
            onTap: () => _push(QuestionsScreen(focusQuestionId: s.questionId)),
          ),
        ],
      );
    }
    return _WhiteCard(
      child: AnimatedSwitcher(
        duration: ZMotion.of(context, ZMotion.slow),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1).animate(a), child: child),
        ),
        child: body,
      ),
    );
  }

  Widget _challengesCard() => FutureBuilder<(String, List<ChallengeItem>)>(
    future: _challenges,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Skeleton(height: 150, radius: 20);
      if (snap.hasError) return _WhiteNote(icon: Icons.wifi_off_rounded, text: friendlyError(snap.error!));
      final (status, items) = snap.data!;
      if (status != 'ready' || items.isEmpty) {
        return _WhiteNote(
          icon: Icons.flag_outlined,
          text: tr(context, 'Aucun défi pour le moment.', 'No challenge for now.'),
        );
      }
      return _WhiteCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'Défis du jour', 'Today’s challenges'),
              style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: ZColors.ink),
            ),
            const SizedBox(height: 12),
            for (final c in items) ...[
              _ChallengeRow(item: c, onClaim: () => _claim(c)),
              if (c != items.last) const SizedBox(height: 16),
            ],
          ],
        ),
      );
    },
  );
}

// ── Parcours ────────────────────────────────────────────────────────────────────────────────────────────────

class _Step {
  const _Step({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.open,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final Widget Function() open;
}

/// « Votre parcours » : étapes calculées sur le profil réel. Une fois toutes faites, une seule ligne de félicitations.
class _JourneyPanel extends StatelessWidget {
  const _JourneyPanel({required this.me, required this.onOpen});
  final MyProfile me;
  final Future<void> Function(Widget screen) onOpen;

  @override
  Widget build(BuildContext context) {
    final intentions =
        me.marriagePlanTiming != null ||
        me.marriageFamilyInvolvement != null ||
        me.marriageGetToKnowTiming != null ||
        (me.marriageIntentionNote ?? '').trim().isNotEmpty;
    final steps = <_Step>[
      _Step(
        icon: Icons.photo_camera_outlined,
        title: tr(context, 'Ajouter 3 photos', 'Add 3 photos'),
        subtitle: tr(
          context,
          'Récentes, où l’on vous reconnaît bien.',
          'Recent ones, where you are easy to recognise.',
        ),
        done: me.photoCount >= 3,
        open: () => const MyProfileScreen(),
      ),
      _Step(
        icon: Icons.verified_outlined,
        title: tr(context, 'Faire vérifier mon profil', 'Get my profile verified'),
        subtitle: tr(context, 'Le badge bleu rassure les autres membres.', 'The blue badge reassures other members.'),
        done: me.isVerified,
        open: () => const VerificationScreen(),
      ),
      _Step(
        icon: Icons.diamond_outlined,
        title: tr(context, 'Décrire mon projet de mariage', 'Describe my marriage plans'),
        subtitle: tr(
          context,
          'Délais, place des familles : soyez clair dès le départ.',
          'Timing, family involvement: be clear from the start.',
        ),
        done: intentions,
        open: () => const MarriageIntentionsScreen(),
      ),
      _Step(
        icon: Icons.edit_note_rounded,
        title: tr(context, 'Compléter ma présentation', 'Complete my introduction'),
        subtitle: tr(
          context,
          'Quelques mots, vos langues, vos centres d’intérêt.',
          'A few words, your languages, your interests.',
        ),
        done: (me.bio ?? '').trim().isNotEmpty && me.languages.isNotEmpty && me.interests.isNotEmpty,
        open: () => const EditProfileScreen(),
      ),
    ];
    final done = steps.where((s) => s.done).length;
    if (done == steps.length) {
      return ZPanel(
        color: ZColors.mint,
        child: Row(
          children: [
            const ZFlatIllustration(icon: Icons.check_rounded, size: 46),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(
                  context,
                  'Votre profil est prêt. Les membres sérieux savent qui vous êtes et ce que vous cherchez.',
                  'Your profile is ready. Serious members know who you are and what you are looking for.',
                ),
                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: ZColors.ink, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }
    return ZPanel(
      title: tr(context, 'Votre parcours', 'Your journey'),
      subtitle: tr(
        context,
        'Un profil complet et vérifié inspire confiance.',
        'A complete, verified profile inspires trust.',
      ),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(99)),
        child: Text(
          '$done / ${steps.length}',
          style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Row(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: SizedBox(
                        height: 6,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            const ColoredBox(color: ZColors.sandDeep),
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0, end: steps[i].done ? 1 : 0),
                              duration: ZMotion.of(context, Duration(milliseconds: 500 + 120 * i)),
                              curve: Curves.easeOutCubic,
                              builder: (context, v, _) => FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: v,
                                child: const ColoredBox(color: ZColors.teal),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
            child: Column(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 66),
                  _StepRow(step: steps[i], number: i + 1, onTap: () => onOpen(steps[i].open())),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.number, required this.onTap});
  final _Step step;
  final int number;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        children: [
          AnimatedContainer(
            duration: ZMotion.of(context, ZMotion.medium),
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: step.done ? ZColors.teal : ZColors.sand, shape: BoxShape.circle),
            child: Icon(
              step.done ? Icons.check_rounded : step.icon,
              size: 20,
              color: step.done ? Colors.white : ZColors.ink,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: step.done ? ZColors.muted : ZColors.ink,
                    decoration: step.done ? TextDecoration.lineThrough : null,
                    decorationColor: ZColors.subtle,
                  ),
                ),
                if (!step.done) ...[
                  const SizedBox(height: 2),
                  Text(step.subtitle, style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.35)),
                ],
              ],
            ),
          ),
          if (!step.done) const Icon(Icons.chevron_right_rounded, color: ZColors.subtle),
        ],
      ),
    ),
  );
}

// ── Rubriques ───────────────────────────────────────────────────────────────────────────────────────────────

class _Rubric {
  const _Rubric({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

/// Tuiles sur deux colonnes, aplats doux, sans bordure ni ombre.
class _RubricGrid extends StatelessWidget {
  const _RubricGrid({required this.tiles});
  final List<_Rubric> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final width = (box.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final t in tiles)
            SizedBox(
              width: width,
              child: PressScale(
                onTap: t.onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 138),
                  padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                  decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(color: t.color, borderRadius: BorderRadius.circular(14)),
                        child: Icon(t.icon, size: 22, color: ZColors.ink),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: ZColors.ink,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        t.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 12.3, color: ZColors.muted, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

// ── Cartes ──────────────────────────────────────────────────────────────────────────────────────────────────

class _WhiteCard extends StatelessWidget {
  const _WhiteCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
    child: child,
  );
}

class _WhiteNote extends StatelessWidget {
  const _WhiteNote({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => _WhiteCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: ZColors.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: GoogleFonts.inter(fontSize: 13.5, color: ZColors.ink2, height: 1.4)),
        ),
      ],
    ),
  );
}

class _GiftBubble extends StatelessWidget {
  const _GiftBubble({this.open = false});
  final bool open;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: BoxDecoration(color: open ? ZColors.mint : ZColors.blushSoft, shape: BoxShape.circle),
    child: Icon(
      open ? Icons.celebration_rounded : Icons.card_giftcard_rounded,
      color: open ? ZColors.ink : ZColors.brand,
      size: 26,
    ),
  );
}

/// Match du jour : grande photo, nom, ville, intérêts communs ; « Passer » et « J'aime » en boutons ronds.
class _DailyMatchCard extends StatelessWidget {
  const _DailyMatchCard({
    required this.profile,
    required this.shared,
    required this.busy,
    required this.onLike,
    required this.onPass,
    required this.onOpen,
  });
  final DiscoveryProfile profile;
  final int shared;
  final bool busy;
  final VoidCallback onLike;
  final VoidCallback onPass;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PressScale(
          onTap: onOpen,
          pressedScale: 0.985,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: SizedBox(
              height: 400,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProfilePhotoView(name: p.displayName, photoPath: p.photoPath),
                  const PhotoScrim(start: 0.42),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: ZColors.surface.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.auto_awesome_rounded, size: 14, color: ZColors.brand),
                          const SizedBox(width: 5),
                          Text(
                            tr(context, 'Choisi pour vous aujourd’hui', 'Picked for you today'),
                            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: ZColors.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 12,
                    bottom: 14,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${p.displayName}, ${p.age}',
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.sora(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const VerifiedBadge(size: 20),
                                ],
                              ),
                              if (p.city != null)
                                Text(
                                  p.city!,
                                  style: GoogleFonts.inter(fontSize: 14, color: Colors.white.withValues(alpha: 0.9)),
                                ),
                              if (shared > 0) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    tr(
                                      context,
                                      '$shared centre${shared > 1 ? 's' : ''} d’intérêt en commun',
                                      '$shared shared interest${shared > 1 ? 's' : ''}',
                                    ),
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        _RoundAction(
                          tooltip: tr(context, 'Passer', 'Pass'),
                          icon: Icons.close_rounded,
                          background: Colors.white,
                          foreground: const Color(0xFF111114),
                          size: 52,
                          onTap: busy ? null : onPass,
                        ),
                        const SizedBox(width: 10),
                        _RoundAction(
                          tooltip: tr(context, 'J’aime', 'Like'),
                          icon: Icons.favorite_rounded,
                          background: ZColors.brand,
                          foreground: Colors.white,
                          size: 60,
                          onTap: busy ? null : onLike,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            tr(
              context,
              'Suggestion basée sur vos préférences : ce n’est pas une garantie de compatibilité.',
              'Suggestion based on your preferences: it is not a guarantee of compatibility.',
            ),
            style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted, height: 1.35),
          ),
        ),
      ],
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.size,
    required this.onTap,
  });
  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      child: PressScale(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        pressedScale: 0.88,
        child: AnimatedOpacity(
          duration: ZMotion.of(context, ZMotion.fast),
          opacity: onTap == null ? 0.6 : 1,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: background, shape: BoxShape.circle),
            child: Icon(icon, color: foreground, size: size * 0.46),
          ),
        ),
      ),
    ),
  );
}

class _ChallengeRow extends StatelessWidget {
  const _ChallengeRow({required this.item, required this.onClaim});
  final ChallengeItem item;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final c = item;
    final ratio = c.target == 0 ? 0.0 : (c.progress / c.target).clamp(0.0, 1.0);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, c.titleFr, c.titleEn),
                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: ZColors.ink),
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: ratio),
                  duration: ZMotion.of(context, ZMotion.slow),
                  curve: ZMotion.emphasized,
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: 7,
                    backgroundColor: ZColors.sand,
                    color: ZColors.teal,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '${c.progress}/${c.target}${c.reward > 0 ? ' · +${c.reward} swipes' : ''}',
                style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (c.claimed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_rounded, color: ZColors.success, size: 20),
              const SizedBox(width: 4),
              Text(
                tr(context, 'Validé', 'Done'),
                style: GoogleFonts.inter(fontWeight: FontWeight.w600, color: ZColors.success),
              ),
            ],
          )
        else
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: c.completed ? onClaim : null,
            child: Text(tr(context, 'Valider', 'Claim')),
          ),
      ],
    );
  }
}
