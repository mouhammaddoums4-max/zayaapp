import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Durées et courbes d'animation ZAYA.
/// Toutes les animations respectent le réglage système « réduire les animations ».
///
/// Refonte du 26/11/2026 : aucune animation ne fait trembler ni décaler l'écran (demande du propriétaire). Pas de
/// rebond exagéré, pas de boucle permanente, pas de glissement des éléments de liste.
class ZMotion {
  static const fast = Duration(milliseconds: 150);
  static const medium = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 380);
  static const Curve emphasized = Curves.easeOutCubic;

  /// Arrivée douce, sans dépassement (l'ancien rebond `easeOutBack` donnait une impression de tremblement).
  static const Curve spring = Curves.easeOutQuart;

  static bool reduced(BuildContext context) => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  /// Boucles d'ambiance sans fin (bulles de cœurs, halo du Boost, cœur du chargement). Les tests les coupent : une
  /// boucle infinie empêcherait l'écran de se stabiliser (pumpAndSettle).
  static bool ambientAnimations = !_underFlutterTest;
  static final bool _underFlutterTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// Vrai si une boucle d'ambiance peut tourner : interrupteur actif et animations non réduites par le téléphone.
  static bool ambient(BuildContext context) => ambientAnimations && !reduced(context);

  static Duration of(BuildContext context, Duration duration) => reduced(context) ? Duration.zero : duration;

  static DateTime _screenChange = DateTime.now();
  static final Expando<DateTime> _routeSeen = Expando<DateTime>('zaya-route-seen');

  /// À appeler quand un nouvel écran devient visible sans changement de route (onglet de la barre du bas).
  static void markScreenChange() => _screenChange = DateTime.now();

  /// Vrai pendant la première seconde d'un écran : seule fenêtre où les listes peuvent faire une apparition animée.
  static bool entranceWindow(BuildContext context) {
    final now = DateTime.now();
    final route = ModalRoute.of(context);
    var start = _screenChange;
    if (route != null) {
      final seen = _routeSeen[route] ??= now;
      if (seen.isAfter(start)) start = seen;
    }
    return now.difference(start) < const Duration(milliseconds: 1100);
  }
}

/// Transition de page ZAYA : la même que celle de toute l'application (voir [ZPageTransitionsBuilder]).
Route<T> zRoute<T>(Widget page) {
  const builder = ZPageTransitionsBuilder();
  return PageRouteBuilder<T>(
    transitionDuration: builder.transitionDuration,
    reverseTransitionDuration: builder.reverseTransitionDuration,
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        ZSlideTransition(animation: animation, secondaryAnimation: secondaryAnimation, child: child),
  );
}

/// Ouverture d'une fiche profil sans déplacement latéral de tout l'écran.
/// Le fondu léger garde la transition Hero de la photo lisible dans les listes d'activité.
Route<T> zProfileRoute<T>(Widget page) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 260),
  reverseTransitionDuration: const Duration(milliseconds: 210),
  pageBuilder: (_, __, ___) => page,
  transitionsBuilder: (context, animation, secondaryAnimation, child) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return child;
    final eased = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: eased,
      child: ScaleTransition(scale: Tween<double>(begin: 0.985, end: 1).animate(eased), child: child),
    );
  },
);

/// Apparition en fondu, en cascade selon [index], uniquement pour les premiers éléments et juste après l'ouverture
/// de l'écran. Un élément qui revient à l'écran pendant un défilement s'affiche tout de suite : avant, chaque
/// élément d'une liste paresseuse repartait de l'opacité 0 (« les informations disparaissent quand on défile vite »).
/// [distance] est conservé pour compatibilité mais n'est plus utilisé : plus aucun décalage.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0, this.distance = 0});
  final Widget child;
  final int index;
  final double distance;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> {
  bool? _animate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate ??= widget.index <= 5 && !ZMotion.reduced(context) && ZMotion.entranceWindow(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_animate != true) return widget.child;
    final step = widget.index < 0 ? 0 : widget.index;
    final total = 220 + 45 * step;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval((45 * step) / total, 1, curve: Curves.easeOut),
      onEnd: () => _animate = false,
      builder: (context, t, child) => t >= 1 ? child! : Opacity(opacity: t.clamp(0.0, 1.0).toDouble(), child: child),
      child: widget.child,
    );
  }
}

/// Réduit légèrement l'élément pendant l'appui, pour un retour tactile immédiat.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, required this.onTap, this.pressedScale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1,
        duration: ZMotion.of(context, const Duration(milliseconds: 120)),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Reflet lumineux qui balaie l'élément en diagonale (cartes et boutons Premium). Quelques passages espacés,
/// puis l'élément reste immobile : pas de boucle permanente. Coupé si le téléphone réduit les animations.
class ZShine extends StatefulWidget {
  const ZShine({
    super.key,
    required this.child,
    this.radius = 0,
    this.passes = 3,
    this.pause = const Duration(milliseconds: 2600),
    this.delay = const Duration(milliseconds: 500),
    this.opacity = 0.32,
  });
  final Widget child;
  final double radius;

  /// Nombre de passages du reflet (0 = aucun).
  final int passes;
  final Duration pause;
  final Duration delay;
  final double opacity;

  @override
  State<ZShine> createState() => _ZShineState();
}

class _ZShineState extends State<ZShine> with SingleTickerProviderStateMixin {
  static const _sweepMs = 1100;

  // Un seul contrôleur couvre l'attente, les passages et les pauses : aucune minuterie à annuler.
  late final int _totalMs =
      widget.delay.inMilliseconds +
      widget.passes * _sweepMs +
      (widget.passes > 1 ? (widget.passes - 1) * widget.pause.inMilliseconds : 0);
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _totalMs < 1 ? 1 : _totalMs),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || ZMotion.reduced(context) || widget.passes <= 0) return;
    _started = true;
    _clock.forward();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  /// Avancement du passage en cours (0 à 1), ou null entre deux passages.
  double? _sweepAt(double clock) {
    final t = clock * _totalMs - widget.delay.inMilliseconds;
    if (t <= 0) return null;
    final cycle = _sweepMs + widget.pause.inMilliseconds;
    final k = t ~/ cycle;
    if (k >= widget.passes) return null;
    final inCycle = t - k * cycle;
    return inCycle >= _sweepMs ? null : inCycle / _sweepMs;
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, _) {
                final v = _sweepAt(_clock.value);
                if (v == null) return const SizedBox.shrink();
                final x = -2.2 + 4.4 * Curves.easeInOutSine.transform(v);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(x - 0.7, -1),
                      end: Alignment(x + 0.7, 1),
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: widget.opacity),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: const [0.3, 0.5, 0.7],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ],
  );
}

/// Étincelles qui scintillent (en-têtes Premium, écran de match) pendant quelques secondes, puis s'éteignent
/// doucement. Positions fixes et déterministes : rien ne saute d'une image à l'autre.
class ZSparkles extends StatefulWidget {
  const ZSparkles({super.key, this.count = 14, this.color = Colors.white, this.duration = const Duration(seconds: 6)});
  final int count;
  final Color color;
  final Duration duration;

  @override
  State<ZSparkles> createState() => _ZSparklesState();
}

class _ZSparklesState extends State<ZSparkles> with SingleTickerProviderStateMixin {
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
          painter: _SparklePainter(progress: _t.value, count: widget.count, color: widget.color),
        ),
      ),
    );
  }
}

class _SparklePainter extends CustomPainter {
  _SparklePainter({required this.progress, required this.count, required this.color});
  final double progress;
  final int count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    // Extinction progressive sur la dernière seconde.
    final fade = progress > 0.8 ? (1 - progress) / 0.2 : 1.0;
    for (var i = 0; i < count; i++) {
      final x = size.width * (((i * 37) % 100) / 100 * 0.92 + 0.04);
      final y = size.height * (((i * 61 + 13) % 100) / 100 * 0.86 + 0.07);
      final phase = (progress * 5 + i * 0.37) % 1;
      final twinkle = phase < 0.5 ? phase * 2 : (1 - phase) * 2;
      final r = 1.6 + (i % 4) * 1.1;
      final paint = Paint()..color = color.withValues(alpha: (0.25 + 0.75 * twinkle) * fade * 0.9);
      // Étoile à quatre branches : deux losanges fins croisés.
      final s = r * (0.6 + 0.6 * twinkle);
      final star = Path()
        ..moveTo(x, y - s * 2.2)
        ..quadraticBezierTo(x, y, x + s * 2.2, y)
        ..quadraticBezierTo(x, y, x, y + s * 2.2)
        ..quadraticBezierTo(x, y, x - s * 2.2, y)
        ..quadraticBezierTo(x, y, x, y - s * 2.2)
        ..close();
      canvas.drawPath(star, paint);
    }
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.progress != progress;
}

/// Bloc de chargement animé (reflet qui traverse), utilisé à la place d'un indicateur tournant.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = 14});
  final double? width;
  final double? height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ZMotion.reduced(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final shift = -2 + 4 * _controller.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(shift - 1, 0),
              end: Alignment(shift + 1, 0),
              colors: const [ZColors.fill, ZColor(0xFFFAFAFC), ZColors.fill],
            ),
          ),
        );
      },
    );
  }
}
