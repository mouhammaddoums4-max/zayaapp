import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';

/// Lien de la fiche Google Play, à défaut d'un lien d'invitation configuré (`app_config.invite_url`).
const playStoreUrl = 'https://play.google.com/store/apps/details?id=com.zaya.app.zaya';

/// Invite un proche à découvrir ZAYA (feuille de partage du téléphone). Aucun contact n'est lu par l'application.
Future<void> inviteToZaya(BuildContext context) async {
  final s = context.s;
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
  await SharePlus.instance.share(ShareParams(text: s.inviteMessage(url), subject: 'ZAYA'));
}

/// Raccourcis du profil, en puces défilantes. La première puce (l'abonnement) est pleine, les autres sont
/// des aplats sable (refonte plate du 01/12/2026).
class ProfileShortcuts extends StatelessWidget {
  const ProfileShortcuts({super.key, required this.items});
  final List<(IconData, String, VoidCallback)> items;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 42,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (context, i) {
        final (icon, label, onTap) = items[i];
        final strong = i == 0;
        final fg = strong ? ZColors.onInverse : ZColors.ink;
        return Semantics(
          button: true,
          child: PressScale(
            onTap: onTap,
            pressedScale: 0.95,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: strong ? ZColors.inverse : ZColors.sand,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 7),
                  Text(
                    label,
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: fg),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Offre en cours : ce qui est inclus, réellement ; une seule entrée Premium, sans compte à rebours (§22.4).
/// Gratuit : carte au contour pointillé et bouton foncé. Premium : aplat or.
class PlanCard extends StatelessWidget {
  const PlanCard({
    super.key,
    required this.premium,
    required this.freeSwipes,
    required this.windowHours,
    required this.onOpen,
  });
  final bool premium;
  final int? freeSwipes;
  final int windowHours;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final body = premium
        ? s.planPremiumBody
        : [if (freeSwipes != null) s.planFreeSwipes(freeSwipes!, windowHours), s.planFreeEssentials].join(' · ');
    final fg = premium ? Colors.white : ZColors.ink;
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(premium ? Icons.workspace_premium_rounded : Icons.check_circle_outline_rounded, color: fg, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  premium ? s.planPremiumTitle : s.planFreeTitle,
                  style: GoogleFonts.sora(fontSize: 17, fontWeight: FontWeight.w700, color: fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              height: 1.45,
              color: premium ? Colors.white.withValues(alpha: 0.95) : ZColors.muted,
            ),
          ),
          const SizedBox(height: 14),
          ZPill(
            label: premium ? s.planMySubscription : s.planDiscoverPremium,
            color: premium ? Colors.white : ZColors.inverse,
            foreground: premium ? ZColors.gold : ZColors.onInverse,
            icon: premium ? null : Icons.workspace_premium_outlined,
            onTap: onOpen,
          ),
        ],
      ),
    );
    if (premium) {
      return Container(
        decoration: BoxDecoration(gradient: ZColors.goldGradient, borderRadius: BorderRadius.circular(22)),
        child: content,
      );
    }
    return CustomPaint(
      painter: const _DashedBorderPainter(color: Color(0xFFBDB6AC), radius: 22),
      child: content,
    );
  }
}

/// Contour pointillé arrondi (carte de l'offre Gratuit).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(0.7));
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color || old.radius != radius;
}

/// Likes restants du jour (quota appliqué par le serveur), dans un anneau qui se remplit. Proposition Premium
/// seulement une fois la limite atteinte (pas de pression commerciale).
class LikesLeftCard extends StatefulWidget {
  const LikesLeftCard({super.key, required this.premium, required this.onMore});
  final bool premium;
  final VoidCallback onMore;

  @override
  State<LikesLeftCard> createState() => _LikesLeftCardState();
}

class _LikesLeftCardState extends State<LikesLeftCard> {
  LikeQuota? _quota;

  @override
  void initState() {
    super.initState();
    final session = Session.read(context);
    _quota = session.feed.quota;
    if (_quota == null) {
      session.repo.likeQuota().then((q) {
        if (mounted) setState(() => _quota = q);
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final quota = Session.of(context).feed.quota ?? _quota;
    if (quota == null) return const SizedBox.shrink();
    final reset = quota.resetsAt.toLocal();
    final time = '${reset.hour.toString().padLeft(2, '0')}:${reset.minute.toString().padLeft(2, '0')}';
    final exhausted = !quota.unlimited && quota.remaining <= 0;
    final ratio = quota.unlimited ? 1.0 : (quota.limit <= 0 ? 0.0 : (quota.remaining / quota.limit).clamp(0.0, 1.0));
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
      decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(22)),
      child: Row(
        children: [
          Semantics(
            label: quota.unlimited ? 'Swipes illimités' : '${quota.remaining} / ${quota.limit}',
            excludeSemantics: true,
            child: SizedBox(
              width: 64,
              height: 64,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: ratio),
                    duration: ZMotion.of(context, const Duration(milliseconds: 800)),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => SizedBox(
                      width: 64,
                      height: 64,
                      child: CircularProgressIndicator(
                        value: v,
                        strokeWidth: 5,
                        strokeCap: StrokeCap.round,
                        backgroundColor: ZColors.sand,
                        color: exhausted ? ZColors.subtle : ZColors.brand,
                      ),
                    ),
                  ),
                  Text(
                    quota.unlimited ? '∞' : '${quota.remaining}',
                    style: GoogleFonts.sora(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: exhausted ? ZColors.muted : ZColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.likesLeftTitle,
                  style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700, color: ZColors.ink),
                ),
                const SizedBox(height: 2),
                // La fin de période n'a de sens qu'une fois la période commencée (premier swipe).
                Text(
                  quota.unlimited
                      ? 'Illimités'
                      : quota.remaining < quota.limit
                      ? '${quota.remaining} / ${quota.limit} · ${s.likesRenewAt(time)}'
                      : '${quota.remaining} / ${quota.limit}',
                  style: GoogleFonts.inter(fontSize: 12.8, color: ZColors.muted, height: 1.35),
                ),
                if (exhausted && !widget.premium) ...[
                  const SizedBox(height: 10),
                  ZPill(label: s.likesMore, onTap: widget.onMore),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
