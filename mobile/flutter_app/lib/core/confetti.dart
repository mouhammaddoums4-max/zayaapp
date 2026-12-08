import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';

/// Pluie de confettis festive (anniversaires, moments de fête). Les morceaux tombent, pivotent et
/// s'éteignent doucement, puis l'animation s'arrête d'elle-même : jamais de boucle permanente.
/// Déterministe (positions semées) pour ne rien faire sauter d'une image à l'autre, et désactivée
/// quand le réglage système « réduire les animations » est actif.
///
/// À poser en dernier enfant d'un [Stack], avec [Positioned.fill], au-dessus du contenu.
class ZConfetti extends StatefulWidget {
  const ZConfetti({
    super.key,
    this.count = 46,
    this.duration = const Duration(milliseconds: 3200),
    this.colors = _festive,
  });

  final int count;
  final Duration duration;
  final List<Color> colors;

  static const _festive = <Color>[
    Color(0xFFFA3976),
    Color(0xFFF36D5D),
    Color(0xFFF0C468),
    Color(0xFF3CC891),
    Color(0xFF7C7CD6),
    Color(0xFF1D7FE0),
  ];

  @override
  State<ZConfetti> createState() => _ZConfettiState();
}

class _ZConfettiState extends State<ZConfetti> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: widget.duration);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!ZMotion.reduced(context) && !_t.isAnimating && _t.value == 0) _t.forward();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ZMotion.reduced(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _ConfettiPainter(progress: _t.value, count: widget.count, colors: widget.colors),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.progress, required this.count, required this.colors});
  final double progress;
  final int count;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final rnd = math.Random(i * 1000 + 7);
      final startX = rnd.nextDouble() * size.width;
      final drift = (rnd.nextDouble() - 0.5) * size.width * 0.35;
      final delay = rnd.nextDouble() * 0.25;
      final speed = 0.8 + rnd.nextDouble() * 0.4;
      // Chaque morceau démarre après son délai et tombe à sa vitesse propre.
      final local = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0) * speed;
      if (local <= 0) continue;
      final fall = local.clamp(0.0, 1.0);
      final x = startX + drift * Curves.easeInOut.transform(fall);
      final y = -20 + (size.height + 40) * Curves.easeIn.transform(fall);
      if (y > size.height + 20) continue;
      // Extinction sur le dernier tiers de la chute.
      final fade = fall > 0.7 ? (1 - fall) / 0.3 : 1.0;
      final color = colors[i % colors.length];
      paint.color = color.withValues(alpha: fade.clamp(0.0, 1.0));
      final w = 5.0 + (i % 3) * 2.0;
      final h = w * 1.7;
      final angle = (rnd.nextDouble() * math.pi * 2) + local * math.pi * (4 + rnd.nextDouble() * 4);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      // Un morceau sur trois est un losange, les autres des rubans rectangulaires.
      if (i % 3 == 0) {
        final path = Path()
          ..moveTo(0, -h / 2)
          ..lineTo(w / 2, 0)
          ..lineTo(0, h / 2)
          ..lineTo(-w / 2, 0)
          ..close();
        canvas.drawPath(path, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), const Radius.circular(1.5)),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.progress != progress;
}

/// Petit médaillon « gâteau » festif au dégradé de la marque, pour les cartes d'anniversaire.
class BirthdayBadge extends StatelessWidget {
  const BirthdayBadge({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(gradient: ZColors.brandGradient, shape: BoxShape.circle),
    child: Icon(Icons.cake_rounded, color: Colors.white, size: size * 0.5),
  );
}
