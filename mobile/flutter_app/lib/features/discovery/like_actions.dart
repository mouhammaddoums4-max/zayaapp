import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../chat/chat_screen.dart';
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
      await showQuotaSheet(context, result.resetsAt);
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

/// Quota quotidien atteint : explication claire, sans pression commerciale ni fausse urgence.
/// Quota de swipes atteint : écran plein avec le compte à rebours jusqu'à la reprise et l'accès à Premium.
Future<void> showQuotaSheet(BuildContext context, DateTime? resetsAt) {
  final reprise = resetsAt ?? DateTime.now().add(const Duration(hours: 8));
  return Navigator.of(context).push<void>(zRoute<void>(SwipeLimitScreen(resetsAt: reprise)));
}
