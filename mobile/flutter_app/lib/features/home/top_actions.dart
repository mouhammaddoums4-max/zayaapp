import 'dart:math' as math;

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../chat/conversations_screen.dart';
import '../notifications/notifications_screen.dart';

/// Icônes du haut de chaque onglet (cahier des charges « Affinités », 02/12/2026) : Messages, puis Notifications.
/// Chaque icône a son propre compteur (messages non lus d'un côté, autres événements de l'autre, jamais mélangés).
/// À l'arrivée d'un nouvel élément, l'icône fait une petite pulsation avec un halo, puis s'arrête ; le compteur
/// reste affiché tant que l'élément n'est pas lu.
class ZTopActions extends StatelessWidget {
  const ZTopActions({super.key, this.color, this.shadows});

  /// Couleur des icônes (claire sur une photo, encre sinon).
  final Color? color;
  final List<Shadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    final fg = color ?? ZColors.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _BadgedIcon(
          icon: Icons.chat_bubble_outline_rounded,
          count: session.unreadBadge,
          tooltip: 'Messages',
          color: fg,
          shadows: shadows,
          onTap: () => Navigator.of(
            context,
          ).push(zRoute<void>(ConversationsScreen(onDiscover: () => Navigator.of(context).maybePop(), showBack: true))),
        ),
        _BadgedIcon(
          icon: Icons.notifications_none_rounded,
          count: session.unreadNotificationsBadge,
          tooltip: 'Notifications',
          color: fg,
          shadows: shadows,
          onTap: () => Navigator.of(context).push(zRoute<void>(const NotificationsScreen())),
        ),
      ],
    );
  }
}

class _BadgedIcon extends StatefulWidget {
  const _BadgedIcon({
    required this.icon,
    required this.count,
    required this.tooltip,
    required this.color,
    required this.onTap,
    this.shadows,
  });
  final IconData icon;
  final int count;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;
  final List<Shadow>? shadows;

  @override
  State<_BadgedIcon> createState() => _BadgedIconState();
}

class _BadgedIconState extends State<_BadgedIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didUpdateWidget(covariant _BadgedIcon old) {
    super.didUpdateWidget(old);
    // Nouvel élément : une seule pulsation avec halo, qui s'arrête d'elle-même.
    if (widget.count > old.count && !ZMotion.reduced(context)) _pulse.forward(from: 0);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    return IconButton(
      tooltip: count > 0 ? '${widget.tooltip}, $count non lus' : widget.tooltip,
      onPressed: widget.onTap,
      // Empreinte fixe : ni le halo de pulsation ni le compteur ne doivent déplacer l'icône voisine.
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      padding: EdgeInsets.zero,
      icon: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final t = _pulse.value;
          // Deux petits rebonds qui s'amortissent.
          final scale = 1 + 0.22 * math.sin(2 * math.pi * t).abs() * (1 - t);
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Halo en Positioned.fill : il déborde sans jamais agrandir le Stack (donc sans décaler les voisins).
              if (t > 0 && t < 1)
                Positioned.fill(
                  child: Center(
                    child: Container(
                      width: 34 + 18 * t,
                      height: 34 + 18 * t,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ZColors.brand.withValues(alpha: 0.22 * (1 - t)),
                      ),
                    ),
                  ),
                ),
              Transform.scale(scale: scale, child: child),
            ],
          );
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(widget.icon, color: widget.color, shadows: widget.shadows, size: 26),
            if (count > 0)
              Positioned(
                right: -8,
                top: -6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZColors.brand,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: ZColors.bg, width: 1.5),
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
