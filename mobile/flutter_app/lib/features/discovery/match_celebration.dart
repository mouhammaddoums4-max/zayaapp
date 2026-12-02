import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import 'profile_widgets.dart';

/// Écran de match. Retourne `true` si le membre choisit d'ouvrir la conversation.
Future<bool> showMatchOverlay(BuildContext context, DiscoveryProfile profile) async {
  final result = await Navigator.of(context).push<bool>(
    PageRouteBuilder<bool>(
      opaque: false,
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: ZMotion.medium,
      pageBuilder: (_, __, ___) => MatchCelebration(profile: profile),
      transitionsBuilder: (context, animation, _, child) => ZMotion.reduced(context)
          ? child
          : FadeTransition(
              opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
              child: child,
            ),
    ),
  );
  return result ?? false;
}

/// Célébration du match (refonte du 01/12/2026), en une seule animation de 2,2 s jamais bloquante :
/// 1. les deux photos arrivent des bords en tournoyant et se percutent au centre (vibration au choc) ;
/// 2. une onde de choc s'élargit, un cœur éclot entre les deux photos ;
/// 3. une gerbe de confettis et de cœurs aux couleurs ZAYA retombe en s'éteignant ;
/// 4. le titre, le texte puis les boutons apparaissent.
/// Fermeture possible à tout moment ; tout s'affiche directement si le téléphone réduit les animations.
class MatchCelebration extends StatefulWidget {
  const MatchCelebration({super.key, required this.profile});
  final DiscoveryProfile profile;

  @override
  State<MatchCelebration> createState() => _MatchCelebrationState();
}

class _MatchCelebrationState extends State<MatchCelebration> with SingleTickerProviderStateMixin {
  static const _impact = 0.28;

  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  late final List<_Particle> _particles = _Particle.burst(76, seed: widget.profile.id.hashCode);
  bool _bumped = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _t.addListener(() {
      if (!_bumped && _t.value >= _impact) {
        _bumped = true;
        HapticFeedback.heavyImpact();
      }
    });
    // Bande sous les boutons du téléphone : du rose du bas de l'écran (voir zNavBand).
    WidgetsBinding.instance.addPostFrameCallback((_) => zNavBand.value = const Color(0xFFE0336F));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ZMotion.reduced(context)) {
      _bumped = true;
      _t.value = 1;
    } else {
      _t.forward();
    }
  }

  @override
  void dispose() {
    zNavBand.value = null;
    _t.dispose();
    super.dispose();
  }

  /// Avancement (0 à 1) d'une phase [a, b] de l'animation, avec sa courbe.
  double _phase(double a, double b, [Curve curve = Curves.linear]) =>
      curve.transform(((_t.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final me = Session.of(context).me;
    final p = widget.profile;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(decoration: BoxDecoration(gradient: ZColors.matchGradient)),
          const Positioned.fill(child: ZSparkles(count: 22, duration: Duration(milliseconds: 5200))),
          SafeArea(
            child: AnimatedBuilder(
              animation: _t,
              builder: (context, _) {
                final fly = _phase(0, _impact, Curves.easeOutCubic);
                final bump = _phase(_impact, _impact + 0.12);
                final heart = _phase(_impact + 0.02, _impact + 0.30, Curves.elasticOut);
                final rings = _phase(_impact, _impact + 0.4, Curves.easeOutCubic);
                final confetti = _phase(_impact, 1);
                final title = _phase(0.40, 0.60, Curves.easeOutCubic);
                final body = _phase(0.50, 0.68, Curves.easeOutCubic);
                final actions = _phase(0.56, 0.78, Curves.easeOutCubic);
                // Petit rebond des photos au choc : elles grossissent puis reviennent.
                final squash = 1 + 0.07 * math.sin(math.pi * bump);
                final width = MediaQuery.sizeOf(context).width;
                final travel = width * 0.75 * (1 - fly);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          icon: const Icon(Icons.close_rounded, color: Colors.white),
                          tooltip: 'Fermer',
                          onPressed: () => Navigator.of(context).pop(false),
                        ),
                      ),
                      const Spacer(flex: 2),
                      SizedBox(
                        height: 250,
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            // Halo rose derrière les photos.
                            Transform.scale(
                              scale: 0.6 + 0.4 * fly + 0.1 * math.sin(math.pi * bump),
                              child: Container(
                                width: 360,
                                height: 360,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      ZColors.brand.withValues(alpha: 0.55 * fly),
                                      ZColors.brand.withValues(alpha: 0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _RingsPainter(progress: rings, visible: _t.value >= _impact),
                              ),
                            ),
                            Transform.translate(
                              offset: Offset(-54 - travel, 6),
                              child: Transform.rotate(
                                angle: -0.13 - 0.55 * (1 - fly),
                                child: Transform.scale(
                                  scale: squash,
                                  child: _PhotoCard(name: me?.displayName ?? '', photoPath: me?.mainPhotoPath),
                                ),
                              ),
                            ),
                            Transform.translate(
                              offset: Offset(54 + travel, -6),
                              child: Transform.rotate(
                                angle: 0.13 + 0.55 * (1 - fly),
                                child: Transform.scale(
                                  scale: squash,
                                  child: _PhotoCard(name: p.displayName, photoPath: p.photoPath),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 2,
                              child: Transform.scale(
                                scale: heart,
                                child: Container(
                                  width: 66,
                                  height: 66,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: ZColors.brand.withValues(alpha: 0.5),
                                        blurRadius: 24,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                  child: ShaderMask(
                                    blendMode: BlendMode.srcIn,
                                    shaderCallback: (b) => ZColors.brandGradient.createShader(Offset.zero & b.size),
                                    child: const Icon(Icons.favorite_rounded, size: 34, color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                            // Gerbe au premier plan : elle jaillit devant les photos, puis retombe.
                            Positioned.fill(
                              child: IgnorePointer(child: CustomPaint(painter: _ConfettiPainter(_particles, confetti))),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 34),
                      Opacity(
                        opacity: title,
                        child: Transform.scale(
                          scale: 0.8 + 0.2 * title,
                          child: ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (b) => const LinearGradient(
                              colors: [Colors.white, Color(0xFFFFD3E0)],
                            ).createShader(Offset.zero & b.size),
                            child: Text(
                              'C’est un match !',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.sora(
                                fontSize: 36,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Opacity(
                        opacity: body,
                        child: Transform.translate(
                          offset: Offset(0, 14 * (1 - body)),
                          child: Text(
                            '${p.displayName} et vous avez exprimé un intérêt réciproque.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              color: Colors.white.withValues(alpha: 0.9),
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(flex: 3),
                      Opacity(
                        opacity: actions,
                        child: Transform.translate(
                          offset: Offset(0, 24 * (1 - actions)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: ZColors.ink,
                                  minimumSize: const Size.fromHeight(56),
                                ),
                                onPressed: () => Navigator.of(context).pop(true),
                                icon: const Icon(Icons.chat_bubble_rounded, size: 20, color: ZColors.brand),
                                label: const Text('Envoyer un message'),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: () => Navigator.of(context).pop(false),
                                child: const Text('Continuer à découvrir'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Photo d'un membre en carte arrondie, bordée de blanc.
class _PhotoCard extends StatelessWidget {
  const _PhotoCard({required this.name, required this.photoPath});
  final String name;
  final String? photoPath;

  @override
  Widget build(BuildContext context) => Container(
    width: 132,
    height: 176,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(28),
      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 10))],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: ProfilePhotoView(name: name, photoPath: photoPath),
    ),
  );
}

/// Deux ondes de choc qui s'élargissent depuis le point de rencontre.
class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.progress, required this.visible});
  final double progress;
  final bool visible;

  @override
  void paint(Canvas canvas, Size size) {
    if (!visible || progress >= 1) return;
    final center = size.center(Offset.zero);
    for (final delay in [0.0, 0.22]) {
      final t = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - t) + 0.5
        ..color = Colors.white.withValues(alpha: 0.55 * (1 - t));
      canvas.drawCircle(center, 50 + 190 * t, paint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.progress != progress || old.visible != visible;
}

/// Une particule de la gerbe : direction, vitesse, forme, couleur et rotation tirées une fois pour toutes.
class _Particle {
  const _Particle({
    required this.angle,
    required this.speed,
    required this.size,
    required this.color,
    required this.shape,
    required this.spin,
    required this.drift,
  });
  final double angle;
  final double speed;
  final double size;
  final Color color;
  final int shape; // 0 cœur, 1 rond, 2 ruban
  final double spin;
  final double drift;

  static const _palette = [
    ZColors.brand,
    ZColors.coral,
    Color(0xFFFFD3E0),
    Colors.white,
    Color(0xFFF3D98B),
    Color(0xFFFF8FB1),
  ];

  static List<_Particle> burst(int count, {required int seed}) {
    final r = math.Random(seed);
    return List<_Particle>.generate(count, (i) {
      // Gerbe surtout vers le haut, pour que les confettis retombent ensuite sur l'écran.
      final angle = -math.pi / 2 + (r.nextDouble() - 0.5) * math.pi * 1.7;
      return _Particle(
        angle: angle,
        speed: 260 + r.nextDouble() * 460,
        size: 5 + r.nextDouble() * 7,
        color: _palette[r.nextInt(_palette.length)],
        shape: i % 5 == 0 ? 0 : (i % 3 == 0 ? 1 : 2),
        spin: (r.nextDouble() - 0.5) * 14,
        drift: (r.nextDouble() - 0.5) * 60,
      );
    });
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.particles, this.progress);
  final List<_Particle> particles;
  final double progress;

  static Path _heart(double s) {
    final w = s * 1.6;
    return Path()
      ..moveTo(0, w * 0.35)
      ..cubicTo(-w * 0.55, -w * 0.05, -w * 0.3, -w * 0.55, 0, -w * 0.2)
      ..cubicTo(w * 0.3, -w * 0.55, w * 0.55, -w * 0.05, 0, w * 0.35)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final origin = size.center(Offset.zero);
    const seconds = 1.55; // durée réelle de la gerbe
    final t = progress * seconds;
    const gravity = 620.0;
    // Les particules ralentissent (frottement de l'air), puis s'éteignent sur le dernier tiers.
    final damp = (1 - math.exp(-2.2 * t)) / 2.2;
    final alpha = progress < 0.65 ? 1.0 : (1 - progress) / 0.35;
    final paint = Paint();
    for (final p in particles) {
      final dx = math.cos(p.angle) * p.speed * damp + p.drift * t;
      final dy = math.sin(p.angle) * p.speed * damp + 0.5 * gravity * t * t;
      paint.color = p.color.withValues(alpha: alpha * (p.color == Colors.white ? 0.9 : 1));
      canvas.save();
      canvas.translate(origin.dx + dx, origin.dy + dy);
      canvas.rotate(p.spin * t);
      switch (p.shape) {
        case 0:
          canvas.drawPath(_heart(p.size), paint);
        case 1:
          canvas.drawCircle(Offset.zero, p.size * 0.45, paint);
        default:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: p.size * 1.5, height: p.size * 0.6),
              const Radius.circular(2),
            ),
            paint,
          );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.progress != progress;
}
