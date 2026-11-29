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
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.985, end: 1).animate(eased),
            child: child,
          ),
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
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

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
              colors: const [ZColors.fill, Color(0xFFFAFAFC), ZColors.fill],
            ),
          ),
        );
      },
    );
  }
}
