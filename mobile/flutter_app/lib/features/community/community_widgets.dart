import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/like_actions.dart';
import '../profile/profile_menu_widgets.dart' show playStoreUrl;
import '../safety/safety_sheets.dart';
import 'community_media.dart';
import 'post_media_view.dart';
import 'compose_post_screen.dart';

IconData communityIcon(String key) => switch (key) {
  'favorite' => Icons.favorite_border,
  'forum' => Icons.forum_outlined,
  'lightbulb' => Icons.lightbulb_outline,
  'family' => Icons.family_restroom,
  'school' => Icons.school_outlined,
  'event' => Icons.event_outlined,
  'help' => Icons.help_outline,
  'translate' => Icons.translate,
  _ => Icons.groups_outlined,
};

IconData postKindIcon(String kind) => switch (kind) {
  'advice' => Icons.lightbulb_outline,
  'experience' => Icons.auto_stories_outlined,
  _ => Icons.help_outline,
};

/// Modification d'une publication, renvoyée à la liste qui l'affiche pour qu'elle se mette à jour.
class PostChange {
  const PostChange._({this.post, this.removed = false, this.blockedAuthorId});

  /// La publication a changé (réaction, enregistrement, texte, commentaires).
  factory PostChange.updated(CommunityPost post) => PostChange._(post: post);

  /// La publication disparaît de la liste (supprimée, masquée, signalée).
  factory PostChange.removed() => const PostChange._(removed: true);

  /// L'auteur a été bloqué : toutes ses publications disparaissent.
  factory PostChange.authorBlocked(String authorId) => PostChange._(removed: true, blockedAuthorId: authorId);

  final CommunityPost? post;
  final bool removed;
  final String? blockedAuthorId;
}

List<CommunityPost> applyPostChange(List<CommunityPost> posts, CommunityPost target, PostChange change) {
  final blocked = change.blockedAuthorId;
  if (blocked != null) return posts.where((p) => p.authorId != blocked).toList();
  if (change.removed) return posts.where((p) => p.id != target.id).toList();
  final updated = change.post!;
  return [for (final p in posts) p.id == target.id ? updated : p];
}

/// Règles de la communauté (CDC V2.3 §2.4 et §2.6).
Future<void> showCommunityRules(BuildContext context) {
  const rules = <(IconData, String, String)>[
    (Icons.favorite_border, 'Bienveillance', 'Pas d’insultes, de menaces, de harcèlement ni de discours haineux.'),
    (Icons.no_adult_content, 'Aucun contenu sexuel', 'Ni nudité, ni contenu explicite, ni sollicitation.'),
    (Icons.payments_outlined, 'Jamais d’argent', 'Pas d’arnaque, de demande d’argent ni de publicité non autorisée.'),
    (Icons.lock_outline, 'Vie privée', 'Pas de coordonnées, ni de photos ou de conversations d’autres personnes.'),
    (
      Icons.people_outline,
      'Rencontres respectueuses',
      'Vous pouvez dire ce que vous cherchez. Les échanges privés commencent après un match, jamais en public.',
    ),
  ];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Règles de la communauté', style: Theme.of(sheetContext).textTheme.titleLarge),
            const SizedBox(height: 14),
            for (final rule in rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: ZColors.primarySoft, borderRadius: BorderRadius.circular(12)),
                      child: Icon(rule.$1, color: ZColors.primaryDark, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(rule.$2, style: Theme.of(sheetContext).textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(rule.$3, style: Theme.of(sheetContext).textTheme.bodyMedium),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const InfoBanner(
              icon: Icons.visibility_outlined,
              text:
                  'Les autres membres voient votre nom de profil et votre badge, jamais votre photo dans le fil. '
                  'Toucher un nom ouvre la fiche, selon les règles de visibilité du profil. '
                  'Les publications signalées sont examinées par l’équipe de modération.',
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(sheetContext).pop(), child: const Text('J’ai compris')),
          ],
        ),
      ),
    ),
  );
}

/// Pastille de type de publication (question, conseil, expérience).
class PostKindChip extends StatelessWidget {
  const PostKindChip({super.key, required this.kind});
  final String kind;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (kind) {
      'advice' => (const ZColor(0xFFFFF4D6), ZColors.warning),
      'experience' => (const ZColor(0xFFE3F5EE), ZColors.success),
      _ => (ZColors.primarySoft, ZColors.primaryDark),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(postKindIcon(kind), size: 14, color: foreground),
          const SizedBox(width: 5),
          Text(
            postKindLabels[kind] ?? kind,
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: foreground),
          ),
        ],
      ),
    );
  }
}

/// Bouton « J'aime » : le cœur rebondit et le compteur défile à chaque changement.
class ReactionButton extends StatelessWidget {
  const ReactionButton({super.key, required this.reacted, required this.count, required this.onTap});
  final bool reacted;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = ZMotion.of(context, ZMotion.medium);
    return Semantics(
      button: true,
      label: '${reacted ? 'Retirer mon j’aime' : 'J’aime'} ($count)',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: duration,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: Tween<double>(begin: 0.5, end: 1).chain(CurveTween(curve: ZMotion.spring)).animate(animation),
                  child: child,
                ),
                child: Icon(
                  reacted ? Icons.favorite : Icons.favorite_border,
                  key: ValueKey<bool>(reacted),
                  color: reacted ? ZColors.primary : ZColors.muted,
                  size: 22,
                ),
              ),
              const SizedBox(width: 6),
              AnimatedSwitcher(
                duration: duration,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                ),
                child: Text(
                  '$count',
                  key: ValueKey<int>(count),
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: reacted ? ZColors.primaryDark : ZColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Carte d'une publication, avec ses actions (réagir, commenter, enregistrer, options).
/// Les changements remontent par [onChanged] : la liste parente reste la seule source de vérité.
class PostTile extends StatelessWidget {
  const PostTile({
    super.key,
    required this.post,
    required this.onChanged,
    this.onOpen,
    this.expanded = false,
    this.media = const <PostMedia>[],
  });

  final CommunityPost post;
  final ValueChanged<PostChange> onChanged;
  final VoidCallback? onOpen;

  /// Photos et vidéos de la publication (0135), sous le texte.
  final List<PostMedia> media;

  /// Texte complet (écran de détail) au lieu d'un aperçu de 6 lignes.
  final bool expanded;

  Future<void> _react(BuildContext context) async {
    final repo = Session.read(context).repo;
    final next = post.copyWith(
      reacted: !post.reacted,
      reactionCount: math.max(0, post.reactionCount + (post.reacted ? -1 : 1)),
    );
    HapticFeedback.lightImpact();
    onChanged(PostChange.updated(next));
    try {
      final count = await repo.reactToPost(post.id, next.reacted);
      onChanged(PostChange.updated(next.copyWith(reactionCount: count)));
    } catch (e) {
      onChanged(PostChange.updated(post));
      if (context.mounted) showZayaSnack(context, friendlyError(e), error: true);
    }
  }

  Future<void> _save(BuildContext context) async {
    final repo = Session.read(context).repo;
    final next = post.copyWith(saved: !post.saved);
    onChanged(PostChange.updated(next));
    try {
      await repo.savePost(post.id, next.saved);
      if (context.mounted) {
        showZayaSnack(context, next.saved ? 'Publication enregistrée.' : 'Publication retirée de vos enregistrements.');
      }
    } catch (e) {
      onChanged(PostChange.updated(post));
      if (context.mounted) showZayaSnack(context, friendlyError(e), error: true);
    }
  }

  Future<void> _menu(BuildContext context) async {
    final change = await showPostMenu(context, post);
    if (change != null) onChanged(change);
  }

  @override
  Widget build(BuildContext context) {
    final meta = '${formatRelative(post.createdAt)}${post.edited ? ' · modifié' : ''}';
    final commentLabel = post.commentCount == 0 ? 'Commenter' : '${post.commentCount}';
    return Container(
      decoration: BoxDecoration(
        color: ZColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ZColors.line),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 4))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AuthorTap(
                      userId: post.authorId,
                      name: post.authorName,
                      mine: post.isMine || post.isAnonymous,
                      heroTag: 'foyer-${post.id}',
                      child: Row(
                        children: [
                          ProfileAvatar(name: post.authorName, size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        post.authorName,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: ZColors.ink,
                                        ),
                                      ),
                                    ),
                                    if (post.authorVerified) ...[
                                      const SizedBox(width: 4),
                                      const VerifiedBadge(size: 16),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  meta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_horiz, color: ZColors.muted),
                    tooltip: 'Options de la publication',
                    onPressed: () => _menu(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  post.body,
                  maxLines: expanded ? null : 6,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 15, color: ZColors.ink, height: 1.45),
                ),
              ),
              if (post.poll != null) ...[
                const SizedBox(height: 12),
                _CommunityPollCard(poll: post.poll!, onChanged: (updated) => onChanged(PostChange.updated(post.copyWith(poll: updated)))),
              ],
              if (media.isNotEmpty) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PostMediaGrid(media: media),
                ),
              ],
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Divider(height: 1, thickness: 1, color: ZColors.line.withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 2),
              Transform.translate(
                offset: const Offset(-10, 0),
                child: Row(
                  children: [
                    ReactionButton(reacted: post.reacted, count: post.reactionCount, onTap: () => _react(context)),
                    Semantics(
                      button: true,
                      label: post.commentCount == 0 ? 'Commenter' : '${post.commentCount} commentaires',
                      excludeSemantics: true,
                      onTap: onOpen,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: onOpen,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.chat_bubble_outline, size: 20, color: ZColors.muted),
                              const SizedBox(width: 6),
                              Text(
                                commentLabel,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: ZColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!post.commentsEnabled)
                      const Tooltip(
                        message: 'Commentaires désactivés par l’auteur',
                        child: Icon(Icons.speaker_notes_off_outlined, size: 18, color: ZColors.muted),
                      ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.ios_share_rounded, color: ZColors.muted),
                      tooltip: 'Partager',
                      onPressed: () => sharePost(context, post),
                    ),
                    IconButton(
                      icon: AnimatedSwitcher(
                        duration: ZMotion.of(context, ZMotion.fast),
                        child: Icon(
                          post.saved ? Icons.bookmark : Icons.bookmark_border,
                          key: ValueKey<bool>(post.saved),
                          color: post.saved ? ZColors.primary : ZColors.muted,
                        ),
                      ),
                      tooltip: post.saved ? 'Retirer des enregistrements' : 'Enregistrer',
                      onPressed: () => _save(context),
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

/// Durée restante d'un sondage, en langage simple (« Se termine dans 3 j », « Dernière heure »…).
String pollTimeLeft(DateTime endsAt) {
  final left = endsAt.difference(DateTime.now());
  if (left.isNegative) return 'Sondage terminé';
  if (left.inDays >= 1) return 'Se termine dans ${left.inDays} j';
  if (left.inHours >= 1) return 'Se termine dans ${left.inHours} h';
  if (left.inMinutes >= 1) return 'Dernière heure';
  return 'Se termine bientôt';
}

/// Carte de sondage du Foyer. Avant de voter : des choix sélectionnables. Après le vote ou à la clôture :
/// des barres animées avec le pourcentage de chaque choix, le vôtre marqué d'une coche, le choix en tête
/// mis en avant. Un seul vote par membre, modifiable jusqu'à la clôture (règle vérifiée côté serveur).
class _CommunityPollCard extends StatefulWidget {
  const _CommunityPollCard({required this.poll, required this.onChanged});
  final CommunityPoll poll;
  final ValueChanged<CommunityPoll> onChanged;
  @override
  State<_CommunityPollCard> createState() => _CommunityPollCardState();
}

class _CommunityPollCardState extends State<_CommunityPollCard> {
  /// Option en cours d'envoi (le temps de la réponse du serveur) : un seul vote part à la fois.
  String? _pending;

  /// Vote au toucher d'une option (plus de bouton « Voter ») : le vote part aussitôt, le serveur reste l'arbitre.
  /// Toucher une autre option change le vote tant que le sondage est ouvert ; retoucher mon choix ne fait rien.
  Future<void> _vote(String optionId) async {
    if (_pending != null || widget.poll.closed || optionId == widget.poll.myOptionId) return;
    setState(() => _pending = optionId);
    HapticFeedback.lightImpact();
    try {
      final poll = await Session.read(context).repo.voteCommunityPoll(widget.poll.postId, optionId);
      widget.onChanged(poll);
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll;
    final voted = poll.myOptionId != null;
    // Résultats visibles une fois qu'on a voté ou à la clôture ; avant cela, des choix à toucher.
    final results = voted || poll.closed;
    final total = poll.options.fold<int>(0, (sum, option) => sum + option.votes);
    final leading = poll.options.fold<int>(0, (m, o) => math.max(m, o.votes));
    final String hint;
    if (poll.closed) {
      hint = 'Sondage terminé';
    } else if (!voted) {
      hint = 'Touchez pour voter';
    } else {
      hint = 'Touchez une autre option pour changer';
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: ZColors.fill.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ZColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, size: 18, color: poll.closed ? ZColors.muted : ZColors.brand),
              const SizedBox(width: 6),
              Text(
                'Sondage',
                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: ZColors.ink),
              ),
              const Spacer(),
              Text(pollTimeLeft(poll.endsAt), style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted)),
            ],
          ),
          const SizedBox(height: 10),
          for (final option in poll.options)
            _PollOption(
              label: option.label,
              votes: option.votes,
              fraction: total == 0 ? 0 : option.votes / total,
              showResults: results,
              selectable: !poll.closed,
              mine: poll.myOptionId == option.id,
              pending: _pending == option.id,
              leading: results && total > 0 && option.votes == leading,
              onTap: (poll.closed || _pending != null || option.id == poll.myOptionId)
                  ? null
                  : () => _vote(option.id),
            ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                '$total vote${total == 1 ? '' : 's'}',
                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: ZColors.muted),
              ),
              const SizedBox(width: 6),
              Text('·', style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: poll.closed ? ZColors.muted : ZColors.brand,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Une ligne de sondage : soit un choix sélectionnable, soit une barre de résultat animée.
class _PollOption extends StatelessWidget {
  const _PollOption({
    required this.label,
    required this.votes,
    required this.fraction,
    required this.showResults,
    required this.selectable,
    required this.mine,
    required this.pending,
    required this.leading,
    required this.onTap,
  });

  final String label;
  final int votes;
  final double fraction;
  final bool showResults;
  final bool selectable;
  final bool mine;
  final bool pending;
  final bool leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final percent = (fraction * 100).round();
    final highlight = mine || pending;
    final barColor = mine ? ZColors.brand.withValues(alpha: 0.18) : ZColors.ink.withValues(alpha: 0.08);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: ZColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: highlight ? ZColors.brand : ZColors.line, width: highlight ? 1.4 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (showResults)
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: fraction.clamp(0.0, 1.0)),
                    duration: ZMotion.of(context, ZMotion.slow),
                    curve: ZMotion.emphasized,
                    builder: (context, value, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: value,
                      child: ColoredBox(color: barColor),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                child: Row(
                  children: [
                    if (!showResults)
                      Icon(
                        pending ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        size: 18,
                        color: pending ? ZColors.brand : ZColors.muted,
                      ),
                    if (!showResults) const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: leading ? FontWeight.w700 : FontWeight.w500,
                          color: ZColors.ink,
                        ),
                      ),
                    ),
                    if (mine) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.check_circle_rounded, size: 16, color: ZColors.brand),
                    ],
                    if (showResults) ...[
                      const SizedBox(width: 8),
                      Text(
                        '$percent %',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: leading ? ZColors.ink : ZColors.muted,
                        ),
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
}

/// Options d'une publication. Retourne le changement à appliquer, ou null si rien n'a changé.
Future<PostChange?> showPostMenu(BuildContext context, CommunityPost post) async {
  final repo = Session.read(context).repo;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (post.isMine) ...[
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Modifier'),
              onTap: () => Navigator.of(sheetContext).pop('edit'),
            ),
            ListTile(
              leading: Icon(post.commentsEnabled ? Icons.speaker_notes_off_outlined : Icons.chat_bubble_outline),
              title: Text(post.commentsEnabled ? 'Désactiver les commentaires' : 'Activer les commentaires'),
              onTap: () => Navigator.of(sheetContext).pop('comments'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: ZColors.danger),
              title: const Text('Supprimer', style: TextStyle(color: ZColors.danger)),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
          ] else ...[
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('Masquer cette publication'),
              subtitle: const Text('Elle disparaît de votre fil uniquement.'),
              onTap: () => Navigator.of(sheetContext).pop('hide'),
            ),
            ListTile(
              leading: const Icon(Icons.flag_outlined, color: ZColors.danger),
              title: const Text('Signaler la publication'),
              onTap: () => Navigator.of(sheetContext).pop('report'),
            ),
            if (!post.isAnonymous)
              ListTile(
                leading: const Icon(Icons.block, color: ZColors.danger),
                title: Text('Bloquer ${post.authorName}'),
                onTap: () => Navigator.of(sheetContext).pop('block'),
              ),
          ],
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return null;

  try {
    switch (action) {
      case 'edit':
        final saved = await Navigator.of(context).push<bool>(zRoute<bool>(ComposePostScreen(editing: post)));
        if (saved != true) return null;
        return PostChange.updated(await repo.communityPost(post.id));
      case 'comments':
        await repo.setPostComments(post.id, !post.commentsEnabled);
        if (context.mounted) {
          showZayaSnack(context, post.commentsEnabled ? 'Commentaires désactivés.' : 'Commentaires activés.');
        }
        return PostChange.updated(post.copyWith(commentsEnabled: !post.commentsEnabled));
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Supprimer la publication ?'),
            content: const Text('Elle disparaîtra pour tous les membres, avec ses commentaires.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Annuler')),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: ZColors.danger),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Supprimer'),
              ),
            ],
          ),
        );
        if (ok != true) return null;
        await repo.deletePost(post.id);
        if (context.mounted) showZayaSnack(context, 'Publication supprimée.');
        return PostChange.removed();
      case 'hide':
        await repo.hidePost(post.id);
        if (context.mounted) showZayaSnack(context, 'Publication masquée.');
        return PostChange.removed();
      case 'report':
        final sent = await showContentReportSheet(
          context,
          title: 'Signaler cette publication',
          subtitle: 'Votre signalement est confidentiel. La publication disparaît aussitôt de votre fil.',
          submit: (reason, details) => repo.reportPost(post.id, reason: reason, details: details),
        );
        return sent ? PostChange.removed() : null;
      case 'block':
        final blocked = await confirmBlock(context, userId: post.authorId, name: post.authorName);
        return blocked ? PostChange.authorBlocked(post.authorId) : null;
    }
  } catch (e) {
    if (context.mounted) showZayaSnack(context, friendlyError(e), error: true);
  }
  return null;
}

/// Squelette d'une carte de publication pendant le chargement.
/// Partage d'une publication hors de l'application (demande du propriétaire, 02/12/2026) : son type, le texte
/// (coupé à 280 caractères) et le lien de ZAYA. Le nom de l'auteur n'est jamais repris : hors de l'application, la
/// vie privée des membres reste protégée (C15).
Future<void> sharePost(BuildContext context, CommunityPost post) async {
  var url = playStoreUrl;
  try {
    final config = await Session.read(context).repo.publicConfig();
    for (final key in ['invite_url', 'app_update_url']) {
      final value = (config[key] ?? '').toString().trim();
      if (value.isNotEmpty) {
        url = value;
        break;
      }
    }
  } catch (_) {
    // Lien par défaut.
  }
  final body = post.body.trim();
  final excerpt = body.length > 280 ? '${body.substring(0, 277).trimRight()}…' : body;
  final kind = switch (post.kind) {
    'advice' => 'un conseil',
    'experience' => 'une expérience',
    _ => 'une question',
  };
  await SharePlus.instance.share(
    ShareParams(
      text: 'Depuis le Foyer de ZAYA, $kind :\n\n« $excerpt »\n\nRejoignez la communauté ZAYA : $url',
      subject: 'ZAYA · Foyer',
    ),
  );
}

/// Toucher un auteur (photo ou nom) ouvre sa fiche avec Passer, Compliment et Aimer : le Foyer est aussi un lieu
/// de rencontre. Ma propre publication n'ouvre rien.
class AuthorTap extends StatelessWidget {
  const AuthorTap({
    super.key,
    required this.userId,
    required this.name,
    required this.child,
    this.mine = false,
    this.heroTag,
  });
  final String userId;
  final String name;
  final bool mine;
  final String? heroTag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (mine) return child;
    return Semantics(
      button: true,
      label: 'Voir le profil de $name',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openMemberProfile(context, userId: userId, name: name, heroTag: heroTag),
        child: child,
      ),
    );
  }
}

class PostSkeleton extends StatelessWidget {
  const PostSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ZColors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: ZColors.line),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Skeleton(width: 40, height: 40, radius: 20),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Skeleton(width: 120, height: 13, radius: 6),
                  SizedBox(height: 6),
                  Skeleton(width: 180, height: 11, radius: 6),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: 14),
        Skeleton(height: 12, radius: 6),
        SizedBox(height: 8),
        Skeleton(height: 12, radius: 6),
        SizedBox(height: 8),
        Skeleton(width: 200, height: 12, radius: 6),
      ],
    ),
  );
}
