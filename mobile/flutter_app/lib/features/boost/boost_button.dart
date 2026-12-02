import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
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
/// (sans promesse chiffrée), le tarif fixé côté serveur. Achat par Djomy SANDBOX (migration 0122) : prix et durée
/// sont fixés par le serveur, et le Boost ne démarre qu'après confirmation de Djomy.
Future<void> showBoostSheet(BuildContext context) {
  final session = Session.read(context);
  final verified = session.me?.isVerified ?? false;
  final config = session.publicConfigCache;
  final boostEnabled = config['boost_offer_enabled'] == true;
  final boostPrice = (config['boost_offer_price_gnf'] as num?)?.toInt();
  final paymentOpen =
      boostEnabled && boostPrice != null && config['boost_payments_enabled'] == true && !session.repo.isDemo;
  final priceLabel = boostPrice?.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ') ?? '';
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
            if (!paymentOpen) ...[
              const SizedBox(height: 14),
              InfoBanner(icon: Icons.schedule, text: sheetContext.s.boostPaymentsPaused),
            ],
            if (!verified) ...[
              const SizedBox(height: 8),
              const InfoBanner(
                tone: BannerTone.warning,
                icon: Icons.verified_outlined,
                text: 'Votre profil doit d’abord être vérifié pour apparaître dans Découvrir.',
              ),
            ],
            const SizedBox(height: 18),
            if (paymentOpen)
              _BoostPayment(priceLabel: priceLabel, canPay: verified)
            else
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

/// Bouton « Payer X FG » : ouvre le portail Djomy, puis vérifie le paiement au retour dans l'application
/// (et avec « Vérifier le paiement »). Le Boost n'est jamais activé par le téléphone, seulement par le serveur.
class _BoostPayment extends StatefulWidget {
  const _BoostPayment({required this.priceLabel, required this.canPay});
  final String priceLabel;
  final bool canPay;

  @override
  State<_BoostPayment> createState() => _BoostPaymentState();
}

class _BoostPaymentState extends State<_BoostPayment> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () {
      if (_reference != null) unawaited(_check());
    },
  );
  bool _paying = false;
  bool _checking = false;
  String? _reference;
  int _minutes = 0;
  bool _confirmed = false;

  @override
  void initState() {
    super.initState();
    _lifecycle; // Écoute le retour depuis le portail de paiement.
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    if (_paying) return;
    final repo = Session.read(context).repo;
    setState(() => _paying = true);
    try {
      final checkout = await repo.startBoostPayment();
      if (!mounted) return;
      final uri = Uri.tryParse(checkout.checkoutUrl);
      if (uri == null || uri.scheme != 'https') throw const EventPaymentException('payment_checkout_unavailable');
      setState(() {
        _reference = checkout.reference;
        _minutes = checkout.durationMinutes;
      });
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!mounted) return;
      showZayaSnack(
        context,
        opened ? context.s.boostPaymentPending : context.s.eventPaymentError('payment_checkout_unavailable'),
        error: !opened,
      );
    } on EventPaymentException catch (error) {
      if (mounted) showZayaSnack(context, context.s.eventPaymentError(error.code), error: true);
    } catch (_) {
      if (mounted) showZayaSnack(context, context.s.eventPaymentError('payment_provider_unavailable'), error: true);
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _check() async {
    final reference = _reference;
    if (reference == null || _checking) return;
    final repo = Session.read(context).repo;
    setState(() => _checking = true);
    try {
      final status = await repo.premiumPaymentStatus(reference);
      if (!mounted) return;
      if (status == 'paid') {
        setState(() {
          _confirmed = true;
          _reference = null;
        });
      } else if (const {'failed', 'cancelled', 'refunded', 'expired'}.contains(status)) {
        setState(() => _reference = null);
        showZayaSnack(context, context.s.boostPaymentFailed, error: true);
      }
    } catch (_) {
      // Statut vérifiable au prochain retour ou avec le bouton.
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_confirmed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoBanner(
            tone: BannerTone.success,
            icon: Icons.local_fire_department_rounded,
            text: context.s.boostPaymentConfirmed(_minutes),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ZColors.teal),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.s.close),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_reference != null) ...[
          OutlinedButton.icon(
            onPressed: _checking ? null : _check,
            icon: _checking
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
            label: Text(context.s.eventPaymentVerify),
          ),
          const SizedBox(height: 10),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: ZColors.teal),
          onPressed: _paying || !widget.canPay ? null : _pay,
          icon: _paying
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.local_fire_department_rounded),
          label: Text(context.s.boostPayButton(widget.priceLabel)),
        ),
        const SizedBox(height: 8),
        Text(
          context.s.premiumPaymentSandbox,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.muted),
        ),
      ],
    );
  }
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
    if (!ZMotion.ambient(context)) {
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
