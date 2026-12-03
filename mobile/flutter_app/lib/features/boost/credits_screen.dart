import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'boost_button.dart';

/// Montant en francs guinéens avec espaces de milliers : 22 500 FG.
String formatGnf(int amount) => '${amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} FG';

/// « Rechargez vos crédits » (02/12/2026, migration 0124) : ce que permettent les crédits en haut (aujourd'hui le
/// Boost : 1 crédit = 1 Boost), les packs fixés par le serveur en cartes, le pack mis en avant présélectionné, puis
/// « Continuer » vers le paiement Djomy. Les crédits ne sont ajoutés que par le serveur, après confirmation de
/// Djomy ; le téléphone ne fait qu'afficher le statut.
class CreditsScreen extends StatefulWidget {
  const CreditsScreen({super.key});

  @override
  State<CreditsScreen> createState() => _CreditsScreenState();
}

class _CreditsScreenState extends State<CreditsScreen> {
  late Future<CreditStore> _store;
  String? _selected;
  bool _paying = false;
  bool _checking = false;
  String? _reference;
  int _pendingCredits = 0;
  int? _addedCredits;
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () {
      if (_reference != null) unawaited(_check());
    },
  );

  @override
  void initState() {
    super.initState();
    _store = Session.read(context).repo.creditStore();
    _lifecycle; // Écoute le retour depuis le portail de paiement.
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _pay(CreditPack pack) async {
    if (_paying) return;
    final repo = Session.read(context).repo;
    setState(() => _paying = true);
    try {
      final checkout = await repo.startCreditPayment(pack.code);
      if (!mounted) return;
      final uri = Uri.tryParse(checkout.checkoutUrl);
      if (uri == null || uri.scheme != 'https') throw const EventPaymentException('payment_checkout_unavailable');
      setState(() {
        _reference = checkout.reference;
        _pendingCredits = checkout.credits;
      });
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!mounted) return;
      if (!opened) {
        showZayaSnack(context, context.s.eventPaymentError('payment_checkout_unavailable'), error: true);
      }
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
          _addedCredits = _pendingCredits;
          _reference = null;
          _store = repo.creditStore();
        });
      } else if (const {'failed', 'cancelled', 'refunded', 'expired'}.contains(status)) {
        setState(() => _reference = null);
        showZayaSnack(context, 'Le paiement n’a pas abouti. Aucun crédit n’a été débité.', error: true);
      }
    } catch (_) {
      // Statut vérifiable au prochain retour ou avec le bouton.
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(centerTitle: true, title: const Text('Rechargez vos crédits')),
    body: FutureBuilder<CreditStore>(
      future: _store,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done && snap.data == null) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Column(children: [Skeleton(height: 220), SizedBox(height: 16), Skeleton(height: 170)]),
          );
        }
        final store = snap.data ?? CreditStore.closed;
        if (!store.enabled || store.packs.isEmpty) {
          return const EmptyState(
            icon: Icons.toll_outlined,
            title: 'Les crédits arrivent bientôt',
            message: 'L’achat de crédits n’est pas encore ouvert. Vous serez prévenu dès qu’il le sera.',
          );
        }
        final featured = store.packs.where((p) => p.featured).firstOrNull ?? store.packs.first;
        final selected = store.packs.where((p) => p.code == _selected).firstOrNull ?? featured;
        final boostCost = store.uses['boost'] ?? 1;
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  _UsesCarousel(boostCost: boostCost),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    child: Row(
                      children: [
                        const Icon(Icons.toll_rounded, size: 20, color: ZColors.muted),
                        const SizedBox(width: 8),
                        Text(
                          store.balance <= 1 ? 'Solde : ${store.balance} crédit' : 'Solde : ${store.balance} crédits',
                          style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600, color: ZColors.ink2),
                        ),
                      ],
                    ),
                  ),
                  if (_addedCredits != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                      child: InfoBanner(
                        tone: BannerTone.success,
                        icon: Icons.check_circle_outline_rounded,
                        text: _addedCredits! <= 1
                            ? '$_addedCredits crédit ajouté. Vous pouvez lancer un Boost.'
                            : '$_addedCredits crédits ajoutés. Vous pouvez lancer un Boost.',
                        action: TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                          onPressed: () {
                            Navigator.of(context).pop();
                            showBoostSheet(context);
                          },
                          child: const Text('Booster maintenant', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  SizedBox(
                    height: 196,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                      itemCount: store.packs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, i) {
                        final pack = store.packs[i];
                        return _PackCard(
                          pack: pack,
                          selected: pack.code == selected.code,
                          onTap: () => setState(() => _selected = pack.code),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
                    child: Text(
                      '${context.s.premiumPaymentSandbox} Les crédits servent au Boost : 1 Boost = ${boostCost <= 1 ? '1 crédit' : '$boostCost crédits'}.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    SizedBox(
                      height: 56,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: ZColors.inverse,
                          foregroundColor: ZColors.onInverse,
                          shape: const StadiumBorder(),
                          textStyle: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        onPressed: _paying ? null : () => _pay(selected),
                        child: _paying
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.4, color: ZColors.onInverse),
                              )
                            : Text('Continuer · ${formatGnf(selected.priceGnf)}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Ce que permettent les crédits : une page par avantage, avec points de pagination.
class _UsesCarousel extends StatefulWidget {
  const _UsesCarousel({required this.boostCost});
  final int boostCost;

  @override
  State<_UsesCarousel> createState() => _UsesCarouselState();
}

class _UsesCarouselState extends State<_UsesCarousel> {
  final _pager = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cost = widget.boostCost <= 1 ? '1 crédit' : '${widget.boostCost} crédits';
    final slides = <(IconData, Color, String, String)>[
      (
        Icons.keyboard_double_arrow_up_rounded,
        ZColors.lilac,
        'Passez en tête de Mariage',
        'Avec $cost, votre profil est proposé en premier aux membres compatibles pendant le Boost.',
      ),
      (
        Icons.local_fire_department_rounded,
        ZColors.blush,
        'Plus de visites, plus de matchs',
        'Davantage de personnes découvrent votre profil : vos chances de match augmentent.',
      ),
      (
        Icons.shield_moon_outlined,
        ZColors.mint,
        'Vos règles respectées',
        'Le Boost ne contourne jamais les filtres, les blocages ni la confidentialité.',
      ),
    ];
    return Column(
      children: [
        SizedBox(
          height: 268,
          child: PageView(
            controller: _pager,
            onPageChanged: (i) => setState(() => _page = i),
            children: [
              for (final s in slides)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(color: s.$2, shape: BoxShape.circle),
                        child: Icon(s.$1, size: 34, color: ZColors.ink),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        s.$3,
                        style: GoogleFonts.sora(fontSize: 22, fontWeight: FontWeight.w700, color: ZColors.ink),
                      ),
                      const SizedBox(height: 8),
                      Text(s.$4, style: GoogleFonts.inter(fontSize: 15.5, color: ZColors.muted, height: 1.45)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < slides.length; i++)
              AnimatedContainer(
                duration: ZMotion.of(context, ZMotion.fast),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: i == _page ? ZColors.ink : ZColors.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

/// Carte d'un pack : nombre de crédits, ancien prix barré s'il existe, prix ; le pack mis en avant porte une étiquette.
class _PackCard extends StatelessWidget {
  const _PackCard({required this.pack, required this.selected, required this.onTap});
  final CreditPack pack;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '${pack.credits} crédits, ${formatGnf(pack.priceGnf)}',
    child: PressScale(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: ZMotion.of(context, ZMotion.fast),
            width: 148,
            padding: const EdgeInsets.fromLTRB(10, 20, 10, 14),
            decoration: BoxDecoration(
              color: ZColors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: selected ? ZColors.ink : ZColors.line, width: selected ? 2.5 : 1.2),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${pack.credits}',
                  style: GoogleFonts.sora(fontSize: 34, fontWeight: FontWeight.w700, color: ZColors.ink),
                ),
                Text(
                  pack.credits <= 1 ? 'crédit' : 'crédits',
                  style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w600, color: ZColors.ink),
                ),
                const Spacer(),
                if (pack.compareAtGnf != null && pack.compareAtGnf! > pack.priceGnf)
                  Text(
                    formatGnf(pack.compareAtGnf!),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: ZColors.muted,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: ZColors.muted,
                    ),
                  ),
                FittedBox(
                  child: Text(
                    formatGnf(pack.priceGnf),
                    style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700, color: ZColors.ink),
                  ),
                ),
              ],
            ),
          ),
          if (pack.featured)
            Positioned(
              top: -12,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: ZColors.inverse, borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    'LE PLUS CHOISI',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: ZColors.onInverse,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
