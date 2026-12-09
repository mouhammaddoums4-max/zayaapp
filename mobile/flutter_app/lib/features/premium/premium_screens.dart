import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';

/// Couleurs de la gamme Premium : prune profonde (identique en clair et en sombre) et or.
class _Gold {
  static const night = Color(0xFF17120A);
  static const light = Color(0xFFF3D98B);
  static const plumTop = Color(0xFF34172A);
  static const plumBottom = Color(0xFF1B0D16);
  static const plum = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [plumTop, Color(0xFF26111E), plumBottom],
  );
}

/// ZAYA Premium (refonte immersive du 01/12/2026) : fond prune profond, carrousel des avantages avec points,
/// formules en cartes horizontales (durée en grand, prix, équivalent par semaine), mention claire du paiement
/// unique et gros bouton blanc « Continuer ». Claire, stable, sans compte à rebours ni prix barré (V3.0 §4.4, §5).
/// Les prix viennent de `app_config.premium_plans`. Aucun achat n'est possible tant que le paiement dédié n'est
/// pas configuré (C7) : « Continuer » l'explique au lieu de lancer un paiement.
class PremiumScreen extends StatefulWidget {
  const PremiumScreen({super.key});

  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends State<PremiumScreen> with WidgetsBindingObserver {
  static const _rows = <(String, bool, bool)>[
    ('Créer et gérer son profil', true, true),
    ('Découvrir tous les profils, Gratuit et Premium', true, true),
    ('Likes quotidiens', true, true),
    ('Matchs réciproques et messagerie', true, true),
    ('Bloquer, signaler, masquer son profil', true, true),
    ('Exporter et supprimer ses données', true, true),
    ('Voir qui a aimé votre profil', false, true),
    ('Davantage de likes par jour', false, true),
    ('Envoyer des fleurs pour vous faire remarquer', false, true),
    ('Filtres de recherche avancés', false, true),
    ('Statistiques détaillées du profil', false, true),
  ];

  /// Avantages réellement inclus dans Premium (mêmes lignes que le comparatif).
  static const _perks = <(IconData, String, String)>[
    (
      Icons.favorite_rounded,
      'Voyez qui vous aime',
      'Les membres qui ont aimé votre profil apparaissent tout de suite. Répondez à ceux qui vous plaisent.',
    ),
    (
      Icons.all_inclusive_rounded,
      'Davantage de likes',
      'Plus de likes chaque jour, pour ne pas laisser passer une belle rencontre.',
    ),
    (
      Icons.volunteer_activism_rounded,
      'Envoyez des compliments',
      'Un mot personnel accompagne votre compliment : faites-vous remarquer avant même le match.',
    ),
    (
      Icons.tune_rounded,
      'Filtres détaillés',
      'Langues, projet de mariage, situation, études, enfants : trouvez quelqu’un qui partage vos priorités.',
    ),
    (
      Icons.insights_rounded,
      'Statistiques du profil',
      'Visites et intérêt suscité : comprenez ce qui attire, et présentez-vous encore mieux.',
    ),
  ];

  final PageController _perkPager = PageController();
  int _perk = 0;
  int? _selected;
  // Achat Djomy en cours : référence serveur, vérifiée au retour du portail de paiement.
  bool _paying = false;
  bool _checking = false;
  String? _pendingReference;
  int _pendingDays = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Bande sous les boutons du téléphone : de la couleur de l'écran (voir zNavBand).
    WidgetsBinding.instance.addPostFrameCallback((_) => zNavBand.value = _Gold.plumBottom);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    zNavBand.value = null;
    _perkPager.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingReference != null) unawaited(_checkPayment());
  }

  bool _paymentsOpen(Session session) =>
      session.publicConfigCache['premium_payments_enabled'] == true && !session.repo.isDemo;

  /// Le statut est relu par le serveur chez Djomy ; Premium n'est jamais activé par le téléphone.
  Future<void> _checkPayment() async {
    final reference = _pendingReference;
    if (reference == null || _checking) return;
    final session = Session.read(context);
    setState(() => _checking = true);
    try {
      final status = await session.repo.premiumPaymentStatus(reference);
      if (!mounted) return;
      if (status == 'paid') {
        final days = _pendingDays;
        setState(() => _pendingReference = null);
        await session.refresh();
        if (!mounted) return;
        await _showConfirmed(days);
      } else if (const {'failed', 'cancelled', 'refunded', 'expired'}.contains(status)) {
        setState(() => _pendingReference = null);
        showZayaSnack(context, context.s.premiumPaymentFailed, error: true);
      }
    } catch (_) {
      // Statut vérifiable au prochain retour dans l'application ou avec le bouton.
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _showConfirmed(int days) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: _CrownBadge(size: 72)),
            const SizedBox(height: 14),
            Text(
              sheet.s.premiumPaymentConfirmedTitle,
              textAlign: TextAlign.center,
              style: GoogleFonts.sora(fontSize: 21, fontWeight: FontWeight.w700, color: ZColors.ink),
            ),
            const SizedBox(height: 8),
            Text(
              sheet.s.premiumPaymentConfirmedBody(days),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 14.5, color: ZColors.muted, height: 1.45),
            ),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ZColors.inverse, foregroundColor: ZColors.onInverse),
              onPressed: () => Navigator.of(sheet).pop(),
              child: Text(sheet.s.close),
            ),
          ],
        ),
      ),
    ),
  );

  List<Map<String, Object?>> _plans(Map<String, Object?> config) {
    if (config['premium_offers_enabled'] != true) return const <Map<String, Object?>>[];
    return (config['premium_plans'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((row) => Map<String, Object?>.from(row))
        .where((row) => _toInt(row['price_gnf']) > 0 && _toInt(row['duration_days']) > 0)
        .toList()
      ..sort((a, b) => ((a['position'] as num?)?.toInt() ?? 0).compareTo((b['position'] as num?)?.toInt() ?? 0));
  }

  /// Formule au meilleur prix par jour : calcul honnête sur les tarifs publiés, rien d'inventé.
  static int? _bestValue(List<Map<String, Object?>> plans) {
    if (plans.length < 2) return null;
    var best = 0;
    double perDay(Map<String, Object?> p) => _toInt(p['price_gnf']) / _toInt(p['duration_days']);
    for (var i = 1; i < plans.length; i++) {
      if (perDay(plans[i]) < perDay(plans[best]) - 0.01) best = i;
    }
    return best;
  }

  /// Économie d'une formule, en %, par rapport à la formule la plus chère au jour. Calcul honnête sur les
  /// tarifs publiés (aucun prix barré inventé). Renvoie 0 s'il n'y a pas d'économie réelle.
  static int _savingsPercent(List<Map<String, Object?>> plans, int index) {
    if (plans.length < 2) return 0;
    double perDay(Map<String, Object?> p) => _toInt(p['price_gnf']) / _toInt(p['duration_days']);
    var maxPerDay = 0.0;
    for (final p in plans) {
      final d = perDay(p);
      if (d > maxPerDay) maxPerDay = d;
    }
    if (maxPerDay <= 0) return 0;
    final pct = ((1 - perDay(plans[index]) / maxPerDay) * 100).round();
    return pct > 0 ? pct : 0;
  }

  Future<void> _continue(Map<String, Object?>? chosen) async {
    HapticFeedback.mediumImpact();
    final session = Session.read(context);
    final planCode = chosen?['code'];
    if (_paymentsOpen(session) && planCode is String) {
      if (_paying) return;
      setState(() => _paying = true);
      try {
        final checkout = await session.repo.startPremiumPayment(planCode);
        if (!mounted) return;
        final uri = Uri.tryParse(checkout.checkoutUrl);
        if (uri == null || uri.scheme != 'https') throw const EventPaymentException('payment_checkout_unavailable');
        setState(() {
          _pendingReference = checkout.reference;
          _pendingDays = checkout.durationDays;
        });
        final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!mounted) return;
        showZayaSnack(
          context,
          opened ? context.s.premiumPaymentPending : context.s.eventPaymentError('payment_checkout_unavailable'),
          error: !opened,
        );
      } on EventPaymentException catch (error) {
        if (mounted) showZayaSnack(context, context.s.eventPaymentError(error.code), error: true);
      } catch (_) {
        if (mounted) showZayaSnack(context, context.s.eventPaymentError('payment_provider_unavailable'), error: true);
      } finally {
        if (mounted) setState(() => _paying = false);
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: _CrownBadge(size: 64)),
              const SizedBox(height: 14),
              Text(
                'Paiement en préparation',
                textAlign: TextAlign.center,
                style: GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.w700, color: ZColors.ink),
              ),
              const SizedBox(height: 8),
              Text(
                context.s.premiumPaymentsPaused,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 14.5, color: ZColors.muted, height: 1.45),
              ),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: ZColors.inverse, foregroundColor: ZColors.onInverse),
                onPressed: () => Navigator.of(sheet).pop(),
                child: const Text('Compris'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    final premium = session.me?.isPremium ?? false;
    final plans = _plans(session.publicConfigCache);
    final best = _bestValue(plans);
    final defaultIndex = plans.indexWhere((p) => _toInt(p['duration_days']) == 30);
    final selected = plans.isEmpty
        ? null
        : (_selected ?? (defaultIndex >= 0 ? defaultIndex : 0)).clamp(0, plans.length - 1);
    final chosen = selected == null ? null : plans[selected];
    final showCta = premium || chosen != null;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final white70 = Colors.white.withValues(alpha: 0.72);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: zSystemUiOnBrand.copyWith(
        systemNavigationBarColor: _Gold.plumBottom,
        systemNavigationBarDividerColor: _Gold.plumBottom,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: _Gold.plumBottom,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          centerTitle: true,
          title: Text(
            'Premium',
            style: GoogleFonts.sora(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          systemOverlayStyle: zSystemUiOnBrand,
        ),
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: _Gold.plum),
          child: Stack(
            children: [
              const Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 420,
                child: ZSparkles(count: 18, color: _Gold.light, duration: Duration(seconds: 7)),
              ),
              ListView(
                padding: EdgeInsets.fromLTRB(
                  0,
                  MediaQuery.paddingOf(context).top + kToolbarHeight + 8,
                  0,
                  (showCta ? 118 : 28) + bottomInset,
                ),
                children: [
                  // Carrousel des avantages : une grande icône, un titre, une phrase ; les points suivent.
                  SizedBox(
                    height: 318,
                    child: PageView.builder(
                      controller: _perkPager,
                      itemCount: _perks.length,
                      onPageChanged: (p) {
                        HapticFeedback.selectionClick();
                        setState(() => _perk = p);
                      },
                      itemBuilder: (context, index) => _PerkPage(perk: _perks[index], first: index == 0),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var d = 0; d < _perks.length; d++)
                        AnimatedContainer(
                          duration: ZMotion.of(context, ZMotion.medium),
                          curve: Curves.easeOutCubic,
                          margin: const EdgeInsets.symmetric(horizontal: 3.5),
                          width: d == _perk ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: d == _perk ? Colors.white : Colors.white.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  if (premium)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: ZShine(
                        radius: 22,
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: ZColors.goldGradient,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 30),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.s.planPremiumTitle,
                                      style: GoogleFonts.sora(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      context.s.planPremiumBody,
                                      style: GoogleFonts.inter(fontSize: 13.5, color: Colors.white, height: 1.4),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (plans.isNotEmpty) ...[
                    SizedBox(
                      height: 214,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                        clipBehavior: Clip.none,
                        itemCount: plans.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) => _PlanCard(
                          plan: plans[index],
                          selected: index == selected,
                          best: index == best,
                          savings: _savingsPercent(plans, index),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selected = index);
                          },
                        ),
                      ),
                    ),
                    if (chosen != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 14, 28, 0),
                        child: AnimatedSwitcher(
                          duration: ZMotion.of(context, ZMotion.medium),
                          child: Text(
                            key: ValueKey<int>(selected!),
                            'Paiement unique de ${_formatGnf(_toInt(chosen['price_gnf']))} FG pour '
                            '${_toInt(chosen['duration_days'])} jours de Premium. Ce n’est pas un abonnement : '
                            'aucun renouvellement automatique.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(fontSize: 13, color: white70, height: 1.45),
                          ),
                        ),
                      ),
                    if (chosen != null && !premium && _paymentsOpen(session))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
                        child: Text(
                          context.s.premiumPaymentSandbox,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 12.5, color: _Gold.light, height: 1.4),
                        ),
                      ),
                    if (_pendingReference != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Center(
                          child: TextButton.icon(
                            style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 44)),
                            onPressed: _checking ? null : _checkPayment,
                            icon: _checking
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.refresh_rounded),
                            label: Text(context.s.eventPaymentVerify),
                          ),
                        ),
                      ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Text(
                        context.s.premiumPaymentsPaused,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(fontSize: 13.5, color: white70, height: 1.45),
                      ),
                    ),
                  const SizedBox(height: 26),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _CompareTable(rows: _rows),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 16, 28, 0),
                    child: Text(
                      'Premium ne permet jamais de contourner les réglages de confidentialité d’un autre membre, '
                      'et ne garantit ni match, ni réponse, ni relation.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.55),
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              if (showCta)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _CtaBar(
                    label: premium ? context.s.planMySubscription : 'Continuer',
                    onTap: premium
                        ? () => Navigator.of(context).push(zRoute<void>(const SubscriptionsScreen()))
                        : (_paying ? () {} : () => _continue(chosen)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Une page du carrousel : grande pastille blanche avec l'icône, titre, explication.
class _PerkPage extends StatelessWidget {
  const _PerkPage({required this.perk, required this.first});
  final (IconData, String, String) perk;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final (icon, title, body) = perk;
    final reduced = ZMotion.reduced(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: reduced || !first ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.elasticOut,
            builder: (context, t, child) => Transform.scale(scale: 0.5 + 0.5 * t, child: child),
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: _Gold.light.withValues(alpha: 0.25), blurRadius: 30)],
              ),
              child: Icon(icon, size: 44, color: _Gold.plumTop),
            ),
          ),
          const SizedBox(height: 26),
          Text(
            title,
            style: GoogleFonts.sora(fontSize: 30, fontWeight: FontWeight.w700, color: Colors.white, height: 1.15),
          ),
          const SizedBox(height: 12),
          Text(
            body,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(fontSize: 16.5, color: Colors.white.withValues(alpha: 0.82), height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _CrownBadge extends StatelessWidget {
  const _CrownBadge({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF6DE8D), Color(0xFFC59A2E), Color(0xFF8E6A12)],
      ),
      boxShadow: [BoxShadow(color: const Color(0xFFE0B64A).withValues(alpha: 0.45), blurRadius: size * 0.45)],
    ),
    child: Icon(Icons.workspace_premium_rounded, color: Colors.white, size: size * 0.52),
  );
}

/// Durée affichée en grand : « 1 / semaine », « 1 / mois », « 3 / mois », « 1 / an »…
(String, String) _durationParts(int days, bool english) => switch (days) {
  7 => ('1', english ? 'week' : 'semaine'),
  14 => ('2', english ? 'weeks' : 'semaines'),
  30 || 31 => ('1', english ? 'month' : 'mois'),
  60 || 61 || 62 => ('2', english ? 'months' : 'mois'),
  90 || 91 || 92 => ('3', english ? 'months' : 'mois'),
  180 || 181 || 182 || 183 => ('6', english ? 'months' : 'mois'),
  365 || 366 => ('1', english ? 'year' : 'an'),
  _ => ('$days', english ? 'days' : 'jours'),
};

/// Une formule en carte verticale : durée en grand, prix, équivalent par semaine (calculé sur le tarif publié).
/// La carte choisie est entourée de blanc et grossit légèrement ; la moins chère par jour porte « Meilleur prix ».
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.selected,
    required this.best,
    required this.savings,
    required this.onTap,
  });
  final Map<String, Object?> plan;
  final bool selected;
  final bool best;
  final int savings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final english = Localizations.localeOf(context).languageCode == 'en';
    final days = _toInt(plan['duration_days']);
    final price = _toInt(plan['price_gnf']);
    final (big, unit) = _durationParts(days, english);
    final weekly = days > 7 ? (price * 7 / days).round() : null;
    final motion = ZMotion.of(context, const Duration(milliseconds: 260));
    return Semantics(
      selected: selected,
      button: true,
      label: '$big $unit, ${_formatGnf(price)} FG',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          duration: motion,
          curve: Curves.easeOutCubic,
          scale: selected ? 1 : 0.96,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: motion,
                curve: Curves.easeOutCubic,
                width: 138,
                height: 188,
                padding: const EdgeInsets.fromLTRB(10, 20, 10, 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: selected ? 0.12 : 0.07),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: selected ? Colors.white : Colors.white.withValues(alpha: 0.0), width: 2.6),
                ),
                child: Column(
                  children: [
                    Text(
                      big,
                      style: GoogleFonts.sora(
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      unit,
                      style: GoogleFonts.sora(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${_formatGnf(price)} FG',
                        style: GoogleFonts.inter(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      weekly == null
                          ? (english ? 'one-off payment' : 'paiement unique')
                          : '${_formatGnf(weekly)} FG / ${english ? 'wk' : 'sem.'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.62)),
                    ),
                  ],
                ),
              ),
              if (best)
                Positioned(
                  top: -12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: selected ? Colors.white : _Gold.light,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        english ? 'BEST PRICE' : 'MEILLEUR PRIX',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _Gold.night,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ),
              if (savings > 0)
                Positioned(
                  top: -8,
                  right: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF17A673),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: Text(
                      '-$savings%',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barre d'action fixe : gros bouton blanc avec reflet doré, sur le bas de l'écran prune.
class _CtaBar extends StatelessWidget {
  const _CtaBar({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(20, 22, 20, 12 + MediaQuery.paddingOf(context).bottom),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_Gold.plumBottom.withValues(alpha: 0), _Gold.plumBottom, _Gold.plumBottom],
        stops: const [0, 0.35, 1],
      ),
    ),
    child: Semantics(
      button: true,
      child: PressScale(
        onTap: onTap,
        pressedScale: 0.97,
        child: ZShine(
          radius: 99,
          opacity: 0.55,
          passes: 4,
          delay: const Duration(milliseconds: 1200),
          child: Container(
            height: 60,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
            child: Text(
              label,
              style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: _Gold.plumBottom),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Comparatif Gratuit / Premium, toujours visible sur le fond prune.
class _CompareTable extends StatelessWidget {
  const _CompareTable({required this.rows});
  final List<(String, bool, bool)> rows;

  static TextStyle _head(Color color) => GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: color);

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(22)),
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            context.s.premiumCompareTitle,
            style: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              const Expanded(child: SizedBox.shrink()),
              SizedBox(
                width: 64,
                child: Center(child: Text('Gratuit', style: _head(Colors.white.withValues(alpha: 0.6)))),
              ),
              SizedBox(
                width: 72,
                child: Center(child: Text('Premium', style: _head(_Gold.light))),
              ),
            ],
          ),
        ),
        for (final row in rows) ...[
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.1)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.$1,
                    style: GoogleFonts.inter(fontSize: 13.5, color: Colors.white.withValues(alpha: 0.85)),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: _Mark(included: row.$2, color: const Color(0xFF3CC891)),
                ),
                SizedBox(
                  width: 72,
                  child: _Mark(included: row.$3, color: _Gold.light),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

int _toInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

String _formatGnf(int amount) => amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');

class _Mark extends StatelessWidget {
  const _Mark({required this.included, required this.color});
  final bool included;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: Icon(
      included ? Icons.check_circle : Icons.remove,
      size: 20,
      color: included ? color : Colors.white.withValues(alpha: 0.25),
      semanticLabel: included ? 'Inclus' : 'Non inclus',
    ),
  );
}

/// « Mes abonnements » : offre actuelle, statut, dates, mode d'obtention et historique (V6.4 §40.1).
/// Premium actif : carte or avec reflet ; Gratuit : carte sable. Historique en frise.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  late Future<List<PremiumGrant>> _future = Session.read(context).repo.premiumHistory();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes abonnements')),
      body: FutureBuilder<List<PremiumGrant>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(16), child: Skeleton(height: 190, radius: 24));
          }
          final grants = snapshot.data;
          if (snapshot.hasError || grants == null) {
            return EmptyState(
              icon: Icons.wifi_off,
              title: 'Connexion interrompue',
              message: 'Vos abonnements ne peuvent pas être chargés.',
              action: FilledButton(
                onPressed: () => setState(() {
                  _future = Session.read(context).repo.premiumHistory();
                }),
                child: const Text('Réessayer'),
              ),
            );
          }
          PremiumGrant? active;
          for (final g in grants) {
            if (g.isActive) {
              active = g;
              break;
            }
          }
          final onGold = active != null;
          final fg = onGold ? Colors.white : ZColors.ink;
          final card = Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: onGold ? ZColors.goldGradient : null,
              color: onGold ? null : ZColors.sand,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Offre actuelle',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: onGold ? Colors.white.withValues(alpha: 0.85) : ZColors.muted,
                        ),
                      ),
                    ),
                    Icon(onGold ? Icons.workspace_premium_rounded : Icons.favorite_outline_rounded, color: fg),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  active == null ? 'Gratuit' : 'Premium',
                  style: GoogleFonts.sora(fontSize: 28, fontWeight: FontWeight.w700, color: fg),
                ),
                const SizedBox(height: 10),
                if (active == null)
                  Text(
                    'Toutes les fonctions essentielles de rencontre sont incluses.',
                    style: GoogleFonts.inter(fontSize: 14.5, color: ZColors.ink2, height: 1.4),
                  )
                else ...[
                  _Line(label: 'Statut', value: active.statusLabel, onGold: true),
                  _Line(label: 'Début', value: formatDate(active.startsAt), onGold: true),
                  _Line(label: 'Fin', value: formatDate(active.endsAt), onGold: true),
                  _Line(label: 'Obtenu par', value: active.sourceLabel, onGold: true),
                  const _Line(label: 'Renouvellement', value: 'Aucun renouvellement automatique', onGold: true),
                ],
              ],
            ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              FadeSlideIn(child: onGold ? ZShine(radius: 24, child: card) : card),
              const SizedBox(height: 22),
              const SectionTitle('Historique'),
              if (grants.isEmpty)
                Text('Aucun abonnement pour le moment.', style: Theme.of(context).textTheme.bodyMedium)
              else
                for (var k = 0; k < grants.length; k++)
                  FadeSlideIn(
                    index: k + 1,
                    child: _TimelineRow(
                      first: k == 0,
                      last: k == grants.length - 1,
                      active: grants[k].isActive,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: ZColors.sand, borderRadius: BorderRadius.circular(18)),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Premium · ${grants[k].sourceLabel}',
                                    style: GoogleFonts.inter(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: ZColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Du ${formatDate(grants[k].startsAt)} au ${formatDate(grants[k].endsAt)}',
                                    style: Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                            _StatusChip(label: grants[k].statusLabel, positive: grants[k].isActive),
                          ],
                        ),
                      ),
                    ),
                  ),
              const SizedBox(height: 12),
              Text(
                'Les dates sont affichées dans le fuseau horaire de votre téléphone. '
                'Un abonnement offert n’est jamais compté comme un paiement.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Ligne de frise : un point (doré si actif) relié aux autres par un trait fin.
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.first, required this.last, required this.active, required this.child});
  final bool first;
  final bool last;
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 26,
          child: Column(
            children: [
              Expanded(child: Container(width: 2, color: first ? Colors.transparent : ZColors.sandDeep)),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? ZColors.gold : Colors.white,
                  border: Border.all(color: active ? ZColors.gold : ZColors.sandDeep, width: 2),
                ),
              ),
              Expanded(child: Container(width: 2, color: last ? Colors.transparent : ZColors.sandDeep)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: child),
        ),
      ],
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value, this.onGold = false});
  final String label;
  final String value;
  final bool onGold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              color: onGold ? Colors.white.withValues(alpha: 0.8) : ZColors.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: onGold ? Colors.white : ZColors.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.positive, this.negative = false});
  final String label;
  final bool positive;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final color = positive ? ZColors.success : (negative ? ZColors.danger : ZColors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
      child: Text(
        label,
        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

/// « Mes paiements » : opérations du membre, statut clairement distingué (V6.4 §39.4). Présentées comme des reçus.
class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  late Future<List<PaymentTx>> _future = Session.read(context).repo.payments();

  String _amount(PaymentTx tx) {
    // Séparateur de milliers pour les montants en GNF (ex. 25 000 GNF).
    final whole = tx.amount.round().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) buffer.write(' ');
      buffer.write(whole[i]);
    }
    return '$buffer ${tx.currency}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes paiements')),
      body: FutureBuilder<List<PaymentTx>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(16), child: Skeleton(height: 120, radius: 22));
          }
          final items = snapshot.data;
          if (snapshot.hasError || items == null) {
            return EmptyState(
              icon: Icons.wifi_off,
              title: 'Connexion interrompue',
              message: 'Vos paiements ne peuvent pas être chargés.',
              action: FilledButton(
                onPressed: () => setState(() {
                  _future = Session.read(context).repo.payments();
                }),
                child: const Text('Réessayer'),
              ),
            );
          }
          if (items.isEmpty) {
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Aucun paiement',
              message:
                  'Vos achats et leurs reçus apparaîtront ici. Aucun paiement n’est nécessaire pour utiliser '
                  'les fonctions essentielles de ZAYA.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final tx = items[i];
              final failed = tx.status == 'failed' || tx.status == 'cancelled' || tx.status == 'disputed';
              final tint = tx.isConfirmed ? ZColors.success : (failed ? ZColors.danger : ZColors.gold);
              return FadeSlideIn(
                index: i,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: ZColors.sand, borderRadius: BorderRadius.circular(22)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), shape: BoxShape.circle),
                        child: Icon(
                          tx.isConfirmed
                              ? Icons.check_rounded
                              : failed
                              ? Icons.close_rounded
                              : Icons.schedule_rounded,
                          color: tint,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tx.serviceLabel,
                                    style: GoogleFonts.inter(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: ZColors.ink,
                                    ),
                                  ),
                                ),
                                _StatusChip(label: tx.statusLabel, positive: tx.isConfirmed, negative: failed),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _amount(tx),
                              style: GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.w700, color: ZColors.ink),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${formatDate(tx.createdAt)} à ${formatTime(tx.createdAt)} · ${tx.method}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            Text('Référence : ${tx.reference}', style: Theme.of(context).textTheme.bodyMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
