import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../profile/verification_screen.dart';

/// Bouton « Booster mon profil » de l'en-tête de Découvrir.
///
/// La flamme (rappel du logo ZAYA) s'anime brièvement de temps en temps pour signaler la fonction.
/// L'animation ne bloque jamais l'interaction et reste immobile quand le système demande de
/// réduire les animations (CDC §13).
class BoostButton extends StatefulWidget {
  const BoostButton({super.key});

  @override
  State<BoostButton> createState() => _BoostButtonState();
}

class _BoostButtonState extends State<BoostButton> with SingleTickerProviderStateMixin {
  /// Une flambée dure un peu plus d'une seconde et revient toutes les 7 secondes.
  static const _burn = Duration(milliseconds: 1100);
  static const _every = Duration(seconds: 7);
  static const _firstDelay = Duration(milliseconds: 1500);

  late final AnimationController _flame = AnimationController(vsync: this, duration: _burn);
  Timer? _timer;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = ZMotion.reduced(context);
    if (reduced == _reduced && (_timer != null || reduced)) return;
    _reduced = reduced;
    _timer?.cancel();
    _timer = null;
    if (reduced) {
      _flame.value = 0;
      return;
    }
    Future<void>.delayed(_firstDelay, _burnOnce);
    _timer = Timer.periodic(_every, (_) => _burnOnce());
  }

  void _burnOnce() {
    if (mounted && !_reduced) _flame.forward(from: 0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _flame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Booster mon profil',
      onPressed: () {
        if (Session.read(context).me?.isVerified != true) {
          unawaited(requireVerifiedProfile(context));
          return;
        }
        showBoostSheet(context);
      },
      icon: AnimatedBuilder(
        animation: _flame,
        builder: (context, child) {
          final t = _flame.value;
          // La flamme gonfle puis revient, avec un vacillement qui s'amortit.
          final scale = 1 + 0.2 * math.sin(math.pi * t);
          final angle = 0.12 * math.sin(4 * math.pi * t) * (1 - t);
          return Transform.rotate(
            angle: angle,
            child: Transform.scale(scale: scale, alignment: Alignment.bottomCenter, child: child),
          );
        },
        child: const _Flame(size: 26),
      ),
    );
  }
}

/// Icône de flamme aux couleurs du dégradé de marque.
class _Flame extends StatelessWidget {
  const _Flame({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: (bounds) => ZColors.brandGradient.createShader(bounds),
    child: Icon(Icons.local_fire_department_rounded, size: size, color: Colors.white),
  );
}

/// Fenêtre Boost (refonte du 02/12/2026) : flamme qui palpite au centre d'ondes lumineuses, ce que fait le Boost
/// (sans promesse chiffrée), le tarif fixé côté serveur. L'achat reste fermé tant que le paiement Boost n'a pas de
/// parcours serveur dédié ; le point d'entrée Djomy actuel est réservé aux billets et à Premium.
Future<void> showBoostSheet(BuildContext context) {
  final verified = Session.read(context).me?.isVerified ?? false;
  final config = Session.read(context).publicConfigCache;
  final boostEnabled = config['boost_offer_enabled'] == true;
  final boostPrice = (config['boost_offer_price_gnf'] as num?)?.toInt();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _BoostHero()),
            const SizedBox(height: 8),
            Text(
              'Booster mon profil',
              textAlign: TextAlign.center,
              style: Theme.of(sheetContext).textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Pendant une durée limitée, votre profil passe devant les membres qui correspondent à vos préférences.',
              textAlign: TextAlign.center,
              style: Theme.of(sheetContext).textTheme.bodyLarge?.copyWith(color: ZColors.muted),
            ),
            if (boostEnabled && boostPrice != null) ...[
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: ZColors.teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${boostPrice.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} FG',
                    style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(color: ZColors.teal),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            ZPanel(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                children: const [
                  _BoostPerk(
                    icon: Icons.trending_up_rounded,
                    title: 'En tête de Mariage',
                    body: 'Votre profil est proposé en premier aux membres compatibles.',
                  ),
                  _BoostPerk(
                    icon: Icons.visibility_rounded,
                    title: 'Plus de visites',
                    body: 'Davantage de personnes découvrent votre profil pendant le Boost.',
                  ),
                  _BoostPerk(
                    icon: Icons.shield_moon_outlined,
                    title: 'Vos règles respectées',
                    body: 'Le Boost ne contourne jamais les filtres, les blocages ni la confidentialité.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            InfoBanner(icon: Icons.schedule, text: sheetContext.s.boostPaymentsPaused),
            if (!verified) ...[
              const SizedBox(height: 8),
              const InfoBanner(
                tone: BannerTone.warning,
                icon: Icons.verified_outlined,
                text: 'Votre profil doit d’abord être vérifié pour apparaître dans Découvrir.',
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ZColors.teal),
              onPressed: () => Navigator.of(sheetContext).pop(),
              child: const Text('Compris'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Flamme qui palpite au centre de trois ondes qui s'élargissent (boucle douce tant que la fenêtre est ouverte).
class _BoostHero extends StatefulWidget {
  const _BoostHero();

  @override
  State<_BoostHero> createState() => _BoostHeroState();
}

class _BoostHeroState extends State<_BoostHero> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ZMotion.reduced(context)) {
      _t.stop();
    } else if (!_t.isAnimating) {
      _t.repeat();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 150,
    height: 150,
    child: AnimatedBuilder(
      animation: _t,
      builder: (context, _) {
        final v = _t.value;
        final pulse = 1 + 0.08 * math.sin(2 * math.pi * v);
        return Stack(
          alignment: Alignment.center,
          children: [
            for (var k = 0; k < 3; k++)
              Builder(
                builder: (context) {
                  final p = (v + k / 3) % 1;
                  return Container(
                    width: 70 + 80 * p,
                    height: 70 + 80 * p,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: ZColors.teal.withValues(alpha: 0.45 * (1 - p)), width: 2),
                    ),
                  );
                },
              ),
            Transform.scale(
              scale: pulse,
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF34D8B9), Color(0xFF0B8F79)],
                  ),
                  boxShadow: [BoxShadow(color: ZColors.teal.withValues(alpha: 0.45), blurRadius: 26)],
                ),
                child: const Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 40),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _BoostPerk extends StatelessWidget {
  const _BoostPerk({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: ZColors.teal.withValues(alpha: 0.14), shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: ZColors.teal),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(body, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    ),
  );
}
