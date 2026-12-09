import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../chat/chat_screen.dart';
import '../premium/premium_screens.dart';
import 'match_celebration.dart';
import 'profile_detail_screen.dart';
import 'swipe_limit_screen.dart';
import '../profile/verification_screen.dart';

export 'match_celebration.dart' show showMatchOverlay;

/// Envoie le like au serveur. Retourne `null` si l'envoi a échoué (l'erreur est déjà affichée).
Future<LikeResult?> sendLike(BuildContext context, DiscoveryProfile profile) async {
  if (!await requireVerifiedProfile(context) || !context.mounted) return null;
  final repo = Session.read(context).repo;
  try {
    return await repo.like(profile.id);
  } catch (e) {
    if (context.mounted) showZayaSnack(context, friendlyError(e), error: true);
    return null;
  }
}

/// Applique le résultat d'un like : mise à jour du fil, écran de quota ou écran de match.
/// La mise à jour du fil a lieu de façon synchrone, avant toute attente.
Future<void> applyLikeResult(BuildContext context, DiscoveryProfile profile, LikeResult result) async {
  final session = Session.read(context);
  switch (result.status) {
    case LikeStatus.blocked:
      return;
    case LikeStatus.quotaReached:
      session.feed.setRemaining(0);
      await showQuotaSheet(context, result.resetsAt);
    case LikeStatus.matchQuotaReached:
      await showMatchSlotsFullSheet(context, result.activeMatches, result.maxMatches);
    case LikeStatus.alreadyLiked:
      session.feed.remove(profile.id);
    case LikeStatus.liked:
      session.feed.remove(profile.id);
      final remaining = result.remaining;
      if (remaining != null) session.feed.setRemaining(remaining);
    case LikeStatus.matched:
      session.feed.remove(profile.id);
      session.refreshBadges();
      final matchId = result.matchId;
      final openChat = await showMatchOverlay(context, profile);
      if (openChat && matchId != null && context.mounted) {
        await Navigator.of(context).push(
          zRoute<void>(
            ChatScreen(
              match: MatchSummary(
                matchId: matchId,
                userId: profile.id,
                displayName: profile.displayName,
                photoPath: profile.photoPath,
                isVerified: profile.isVerified,
              ),
            ),
          ),
        );
      }
  }
}

/// Like complet (envoi + suites) pour les écrans sans animation de carte. Retourne le statut, ou null si échec.
Future<LikeStatus?> performLike(BuildContext context, DiscoveryProfile profile) async {
  final result = await sendLike(context, profile);
  if (result == null || !context.mounted) return result?.status;
  await applyLikeResult(context, profile, result);
  return result.status;
}

/// Ouvre la fiche d'un profil avec les boutons Passer / Aimer, puis applique le choix du membre.
Future<void> openProfileWithActions(BuildContext context, DiscoveryProfile profile, {required String heroTag}) async {
  final session = Session.read(context);
  final action = await Navigator.of(context).push<String>(
    zRoute<String>(
      ProfileDetailScreen(
        userId: profile.id,
        name: profile.displayName,
        preview: profile,
        heroTag: heroTag,
        showActions: true,
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'like':
      if (await requireVerifiedProfile(context) && context.mounted) await performLike(context, profile);
    case 'pass':
      if (!await requireVerifiedProfile(context) || !context.mounted) return;
      // Sans réseau, le profil pourra simplement être proposé à nouveau plus tard.
      session.repo.pass(profile.id).then((_) {}, onError: (_) {});
      session.feed.remove(profile.id);
    case 'blocked':
      session.feed.remove(profile.id);
  }
}

/// Ouvre la fiche d'un membre croisé ailleurs que dans le fil Mariage (auteur d'une publication du Foyer, d'un
/// commentaire…) avec Passer, Compliment et Aimer. Le profil complet est relu au moment d'agir : like, match et
/// compliment restent décidés par le serveur (visibilité, blocages, quotas, Premium).
Future<void> openMemberProfile(
  BuildContext context, {
  required String userId,
  required String name,
  String? heroTag,
}) async {
  final session = Session.read(context);
  if (userId == session.me?.id) return;
  final action = await Navigator.of(context).push<String>(
    zRoute<String>(
      ProfileDetailScreen(userId: userId, name: name, heroTag: heroTag, showActions: true, showCompliment: true),
    ),
  );
  if (action == null || action == 'blocked' || !context.mounted) return;
  DiscoveryProfile profile;
  try {
    profile = (await session.repo.profileDetail(userId, recordView: false)).base;
  } catch (e) {
    if (context.mounted) showZayaSnack(context, friendlyError(e), error: true);
    return;
  }
  if (!context.mounted) return;
  switch (action) {
    case 'like':
      await performLike(context, profile);
    case 'compliment':
      await sendFlowerCompliment(context, profile);
    case 'pass':
      session.repo.pass(profile.id).then((_) {}, onError: (_) {});
      session.feed.remove(profile.id);
  }
}

/// Compliment Fleur (0070/0073) envoyé hors de la carte Mariage. Premium, activation et limite du jour sont
/// vérifiés par le serveur ; sans Premium, l'offre s'ouvre ; le texte est filtré par le serveur.
Future<void> sendFlowerCompliment(BuildContext context, DiscoveryProfile profile) async {
  if (!await requireVerifiedProfile(context) || !context.mounted) return;
  final session = Session.read(context);
  if (!(session.me?.isPremium ?? false)) {
    await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
    return;
  }
  if (session.publicConfigCache['flowers_enabled'] != true ||
      session.publicConfigCache['flower_compliments_enabled'] != true) {
    showZayaSnack(context, context.s.flowerComplimentUnavailable);
    return;
  }
  final note = await composeFlowerCompliment(context);
  if (note == null || !context.mounted) return;
  HapticFeedback.mediumImpact();
  LikeResult result;
  try {
    result = await session.repo.sendFlower(profile.id, note);
  } catch (e) {
    if (context.mounted) showZayaSnack(context, friendlyError(e), error: true);
    return;
  }
  if (!context.mounted) return;
  if (result.status == LikeStatus.blocked) {
    showZayaSnack(context, context.s.flowerComplimentFiltered, error: true);
    return;
  }
  if (result.status == LikeStatus.liked || result.status == LikeStatus.alreadyLiked) {
    showZayaSnack(context, context.s.flowerComplimentSentTo(profile.displayName));
  }
  await applyLikeResult(context, profile, result);
}

/// Saisie du compliment (160 caractères). Toucher en dehors de la fenêtre l'annule : pas de bouton « Annuler ».
Future<String?> composeFlowerCompliment(BuildContext context) async {
  final controller = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.16),
      builder: (dialogContext) => Stack(children: [
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
            child: const ColoredBox(color: Colors.transparent),
          ),
        ),
        Center(
          child: StatefulBuilder(
            builder: (dialogContext, setDialogState) => Dialog(
              backgroundColor: Colors.white.withValues(alpha: 0.78),
              surfaceTintColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.volunteer_activism_rounded, color: ZColors.premium),
                  const SizedBox(height: 10),
                  Text(dialogContext.s.flowerComplimentTitle, style: Theme.of(dialogContext).textTheme.titleLarge),
                  const SizedBox(height: 18),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 160,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(border: InputBorder.none),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: controller.text.trim().isEmpty
                          ? null
                          : () => Navigator.of(dialogContext).pop(controller.text.trim()),
                      icon: const Icon(Icons.volunteer_activism_rounded),
                      label: Text(dialogContext.s.flowerComplimentAction),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  } finally {
    controller.dispose();
  }
}

/// Quota quotidien atteint : explication claire, sans pression commerciale ni fausse urgence.
/// Quota de swipes atteint : écran plein avec le compte à rebours jusqu'à la reprise et l'accès à Premium.
Future<void> showQuotaSheet(BuildContext context, DateTime? resetsAt) {
  final reprise = resetsAt ?? DateTime.now().add(const Duration(hours: 8));
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: ZColors.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: SwipeLimitScreen(resetsAt: reprise, modal: true)),
  );
}

/// Quota de matchs atteint (0151) : tous les emplacements sont occupés. On explique, on propose de gérer ses matchs
/// depuis Messages, et pour un compte gratuit on présente Premium (plus d'avantages, jamais caché aux autres).
Future<void> showMatchSlotsFullSheet(BuildContext context, int? active, int? max) {
  final s = context.s;
  final session = Session.read(context);
  final isPremium = session.me?.isPremium ?? false;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.favorite_rounded, color: ZColors.brand, size: 40),
          const SizedBox(height: 12),
          Text(s.matchSlotsFullTitle,
              textAlign: TextAlign.center, style: Theme.of(sheetContext).textTheme.titleLarge),
          const SizedBox(height: 10),
          Text(
            active != null && max != null ? s.matchSlotsFullBody(active, max) : s.matchSlotsFullBodyPlain,
            textAlign: TextAlign.center,
            style: Theme.of(sheetContext).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          if (!isPremium) ...[
            FilledButton.icon(
              onPressed: () {
                Navigator.of(sheetContext).pop();
                Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
              },
              icon: const Icon(Icons.workspace_premium_rounded),
              label: Text(s.matchSlotsFullPremium),
            ),
            const SizedBox(height: 8),
          ],
          TextButton(onPressed: () => Navigator.of(sheetContext).pop(), child: Text(s.matchSlotsManage)),
        ]),
      ),
    ),
  );
}
