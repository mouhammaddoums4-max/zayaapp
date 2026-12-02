import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/geo_distance.dart';
import '../../core/image_cache.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../ads/feed_ads.dart';
import '../zaya2/zaya2_api.dart' show tr;

class EventsTab extends StatefulWidget {
  const EventsTab({super.key});

  @override
  State<EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends State<EventsTab> {
  late Future<({bool canManage, List<ZayaEvent> events})> _future = _load();
  late final FeedAds _ads;
  String _category = 'all';

  @override
  void initState() {
    super.initState();
    _ads = FeedAds.forRepository('event_feed', Session.read(context).repo);
    _ads.load();
  }

  @override
  void dispose() {
    _ads.dispose();
    super.dispose();
  }

  Future<({bool canManage, List<ZayaEvent> events})> _load() async {
    final repo = Session.read(context).repo;
    final canManage = await repo.canManageEvents();
    final events = await repo.events();
    return (canManage: canManage, events: events);
  }

  Future<void> _reload() async {
    final future = _load();
    setState(() => _future = future);
    try {
      await future;
    } catch (_) {}
  }

  Future<void> _createEvent() async {
    final created = await Navigator.of(context).push<bool>(zRoute<bool>(const EventEditorScreen()));
    if (created == true && mounted) {
      showZayaSnack(context, context.s.eventPublishedNotice);
      await _reload();
    }
  }

  Future<void> _cancelEvent(ZayaEvent event) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.s.eventCancelAction),
        content: Text(context.s.eventCancelConfirm),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.s.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ZColors.danger),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.s.eventCancelAction),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    try {
      await Session.read(context).repo.cancelEvent(event.id);
      if (!mounted) return;
      showZayaSnack(context, context.s.eventCancelledNotice);
      await _reload();
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<({bool canManage, List<ZayaEvent> events})>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done && !snapshot.hasError) {
        return ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: 4,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, __) => const Skeleton(height: 152, radius: 20),
        );
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return EmptyState(
          icon: Icons.wifi_off,
          title: context.s.loadError,
          message: friendlyError(snapshot.error ?? 'EVENTS_UNAVAILABLE'),
          action: FilledButton(onPressed: _reload, child: Text(context.s.retry)),
        );
      }
      final data = snapshot.data!;
      final events = _category == 'all'
          ? data.events
          : data.events.where((event) => event.category == _category).toList(growable: false);
      return Column(
        children: [
          SizedBox(
            height: 54,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              children: [
                _categoryChip('all', context.s.eventCategoryAll),
                _categoryChip('rencontre', context.s.eventCategoryMeetup),
                _categoryChip('communaute', context.s.eventCategoryCommunity),
                _categoryChip('concert', context.s.eventCategoryConcert),
                _categoryChip('sortie', context.s.eventCategoryOuting),
                _categoryChip('autre', context.s.eventCategoryOther),
              ],
            ),
          ),
          if (data.canManage)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _createEvent,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(context.s.eventPublishAction),
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              color: ZColors.primary,
              onRefresh: _reload,
              child: events.isEmpty
                  ? ListView(
                      children: [
                        SizedBox(
                          height: MediaQuery.sizeOf(context).height * 0.55,
                          child: EmptyState(
                            icon: Icons.event_outlined,
                            title: context.s.eventEmptyTitle,
                            message: context.s.eventEmptyBody,
                          ),
                        ),
                      ],
                    )
                  : ListenableBuilder(
                      listenable: _ads,
                      builder: (context, _) => ListView(
                        padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
                        children: [
                          for (var index = 0; index < events.length; index++) ...[
                            _EventCard(
                              event: events[index],
                              admin: data.canManage,
                              onCancel: () => _cancelEvent(events[index]),
                            ),
                            if (_ads.slotAfter(index) case final slot?) ...[
                              const SizedBox(height: 12),
                              FeedAdSlot(ads: _ads, slot: slot),
                            ],
                            if (index + 1 < events.length) const SizedBox(height: 12),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
        ],
      );
    },
  );

  Widget _categoryChip(String key, String label) => Padding(
    padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
    child: ChoiceChip(
      label: Text(label),
      selected: _category == key,
      onSelected: (_) => setState(() => _category = key),
    ),
  );
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, required this.admin, required this.onCancel});

  final ZayaEvent event;
  final bool admin;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.of(context).push<void>(zRoute<void>(EventDetailScreen(event: event))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 150,
            child: event.posterUrl == null
                ? const DecoratedBox(
                    decoration: BoxDecoration(gradient: ZColors.brandGradient),
                    child: Center(child: Icon(Icons.event_available_rounded, color: Colors.white, size: 48)),
                  )
                : ZayaNetworkImage(
                    url: event.posterUrl!,
                    cacheKey: 'event-poster:${event.id}:${event.posterUrl}',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const ColoredBox(
                      color: ZColors.primarySoft,
                      child: Center(child: Icon(Icons.event_rounded, color: ZColors.primary, size: 42)),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: ZColors.primarySoft, borderRadius: BorderRadius.circular(24)),
                        child: Text(switch (event.category) {
                          'rencontre' => context.s.eventCategoryMeetup,
                          'communaute' => context.s.eventCategoryCommunity,
                          'concert' => context.s.eventCategoryConcert,
                          'sortie' => context.s.eventCategoryOuting,
                          _ => context.s.eventCategoryOther,
                        }, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: ZColors.primaryDark)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        event.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${formatDate(event.startsAt.toLocal())} · ${formatTime(event.startsAt.toLocal())}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${event.city}, ${event.countryName} ${countryFlag(event.countryCode)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        event.ticketPriceGnf == 0
                            ? context.s.eventFree
                            : context.s.eventPriceGnf(_formatGnf(event.ticketPriceGnf)),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: ZColors.primaryDark),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.s.eventSeatsAvailable(event.remainingSeats),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                if (admin)
                  PopupMenuButton<String>(
                    onSelected: (_) => onCancel(),
                    itemBuilder: (context) => [
                      PopupMenuItem(value: 'cancel', child: Text(context.s.eventCancelAction)),
                    ],
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 20, right: 8),
                    child: Text(
                      context.s.eventSeeDetails,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: ZColors.primary),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({super.key, required this.event});
  final ZayaEvent event;

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> with WidgetsBindingObserver {
  final _promo = TextEditingController();
  int _quantity = 1;
  EventQuote? _quote;
  bool _quoting = false;
  bool _reserving = false;
  bool _checkingPayment = false;
  String? _pendingPaymentReference;
  int _pendingPaymentQuantity = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _promo.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingPaymentReference != null) {
      unawaited(_checkPaymentStatus());
    }
  }

  Future<void> _checkPaymentStatus() async {
    final reference = _pendingPaymentReference;
    if (reference == null || _checkingPayment) return;
    _checkingPayment = true;
    try {
      final status = await Session.read(context).repo.eventPaymentStatus(reference);
      if (!mounted) return;
      if (status == 'paid') {
        final quantity = _pendingPaymentQuantity;
        setState(() {
          _pendingPaymentReference = null;
          _pendingPaymentQuantity = 0;
        });
        await Navigator.of(context).push(
          zRoute<void>(
            _TicketConfirmedScreen(event: widget.event, reference: reference, quantity: quantity, paid: true),
          ),
        );
      } else if (status == 'failed' || status == 'cancelled' || status == 'refunded' || status == 'expired') {
        setState(() {
          _pendingPaymentReference = null;
          _pendingPaymentQuantity = 0;
        });
        showZayaSnack(context, context.s.eventPaymentFailed, error: true);
      }
    } catch (_) {
      // Le statut reste vérifiable au prochain retour dans l'application.
    } finally {
      _checkingPayment = false;
    }
  }

  Future<void> _applyPromo() async {
    setState(() => _quoting = true);
    try {
      final quote = await Session.read(
        context,
      ).repo.eventQuote(widget.event.id, _quantity, promoCode: _promo.text.trim().isEmpty ? null : _promo.text.trim());
      if (mounted) setState(() => _quote = quote);
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    } finally {
      if (mounted) setState(() => _quoting = false);
    }
  }

  Future<void> _reserve() async {
    final repo = Session.read(context).repo;
    final promoCode = _promo.text.trim().isEmpty ? null : _promo.text.trim();
    final paymentUnavailableMessage = context.s.eventPaymentUnavailable;
    final paymentsEnabled = Session.read(context).publicConfigCache['event_ticket_payments_enabled'] == true;
    setState(() => _reserving = true);
    try {
      final quote = await repo.eventQuote(widget.event.id, _quantity, promoCode: promoCode);
      if (quote.totalGnf > 0) {
        if (!mounted) return;
        if (!paymentsEnabled || repo.isDemo) {
          showZayaSnack(context, paymentUnavailableMessage, error: true);
          return;
        }
        final checkout = await repo.startEventPayment(widget.event.id, _quantity, promoCode: promoCode);
        if (!mounted) return;
        final checkoutUri = Uri.tryParse(checkout.checkoutUrl);
        if (checkoutUri == null || checkoutUri.scheme != 'https') {
          showZayaSnack(context, paymentUnavailableMessage, error: true);
          return;
        }
        setState(() {
          _pendingPaymentReference = checkout.reference;
          _pendingPaymentQuantity = checkout.quantity;
        });
        final opened = await launchUrl(checkoutUri, mode: LaunchMode.externalApplication);
        if (!mounted) return;
        if (!opened) {
          showZayaSnack(context, paymentUnavailableMessage, error: true);
          return;
        }
        showZayaSnack(context, context.s.eventPaymentPending);
        return;
      }
      final reservation = await repo.reserveFreeEvent(widget.event.id, _quantity, promoCode: promoCode);
      if (!mounted) return;
      await Navigator.of(context).push(
        zRoute<void>(
          _TicketConfirmedScreen(
            event: widget.event,
            reference: reservation.reference,
            quantity: reservation.quantity,
            paid: false,
          ),
        ),
      );
    } on EventPaymentException catch (error) {
      if (mounted) showZayaSnack(context, context.s.eventPaymentError(error.code), error: true);
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    } finally {
      if (mounted) setState(() => _reserving = false);
    }
  }

  /// Fiche d'achat (refonte du 01/12/2026) : affiche, informations en panneaux, compteur de billets, code promo et
  /// récapitulatif ; le bouton d'achat est fixé en bas, au-dessus de la barre du téléphone, avec le total.
  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final quote = _quote;
    final isFree = (quote?.totalGnf ?? event.ticketPriceGnf) == 0;
    final paymentsEnabled = Session.read(context).publicConfigCache['event_ticket_payments_enabled'] == true;
    final canContinue = isFree || (paymentsEnabled && !Session.read(context).repo.isDemo);
    final flag = countryFlag(event.countryCode);
    final subtotal = quote?.subtotalGnf ?? event.ticketPriceGnf * _quantity;
    final total = quote?.totalGnf ?? subtotal;
    final maxQuantity = event.remainingSeats > 0 && event.remainingSeats < 8 ? event.remainingSeats : 8;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      bottomNavigationBar: _BuyBar(
        totalLabel: isFree ? tr(context, 'Gratuit', 'Free') : '${_formatGnf(total)} GNF',
        label: isFree ? tr(context, 'Réserver', 'Reserve') : tr(context, 'Payer', 'Pay'),
        busy: _reserving,
        onTap: _reserving || !canContinue ? null : _reserve,
      ),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 320,
            pinned: true,
            stretch: true,
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (event.posterUrl == null)
                    const DecoratedBox(
                      decoration: BoxDecoration(gradient: ZColors.brandGradient),
                      child: Center(child: Icon(Icons.event_available_rounded, color: Colors.white, size: 64)),
                    )
                  else
                    ZayaNetworkImage(
                      url: event.posterUrl!,
                      cacheKey: 'event-poster:${event.id}:${event.posterUrl}',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(color: ZColors.primarySoft),
                    ),
                  // Voile en haut : la flèche de retour reste lisible sur toutes les affiches.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x66000000), Color(0x00000000)],
                        stops: [0, 0.35],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            sliver: SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(event.title, style: textTheme.headlineMedium),
                ),
                const SizedBox(height: 14),
                ZPanel(
                  padding: const EdgeInsets.all(10),
                  child: Container(
                    decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        _InfoRow(
                          icon: Icons.calendar_month_rounded,
                          tint: ZColors.sky,
                          title: formatDate(event.startsAt.toLocal()),
                          subtitle: formatTime(event.startsAt.toLocal()),
                        ),
                        const Divider(height: 1, indent: 64),
                        _InfoRow(
                          icon: Icons.place_rounded,
                          tint: ZColors.blush,
                          title: '${event.city} $flag',
                          subtitle: event.countryName,
                        ),
                        const Divider(height: 1, indent: 64),
                        _InfoRow(
                          icon: Icons.people_alt_rounded,
                          tint: ZColors.mint,
                          title: context.s.eventSeatsAvailable(event.remainingSeats),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ZPanel(
                  title: context.s.eventAboutTitle,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                    child: Text(event.description, style: textTheme.bodyLarge),
                  ),
                ),
                const SizedBox(height: 12),
                ZPanel(
                  title: context.s.eventTicketsTitle,
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                        decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tr(context, 'Prix du billet', 'Ticket price'),
                                    style: textTheme.bodyLarge,
                                  ),
                                ),
                                Text(
                                  event.ticketPriceGnf == 0
                                      ? tr(context, 'Gratuit', 'Free')
                                      : context.s.eventPriceGnf(_formatGnf(event.ticketPriceGnf)),
                                  style: textTheme.titleMedium,
                                ),
                                const SizedBox(width: 6),
                              ],
                            ),
                            const Divider(height: 22),
                            Row(
                              children: [
                                Expanded(child: Text(context.s.eventQuantity, style: textTheme.bodyLarge)),
                                _QuantityStepper(
                                  value: _quantity,
                                  max: maxQuantity,
                                  onChanged: (value) => setState(() {
                                    _quantity = value;
                                    _quote = null;
                                  }),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _promo,
                              textCapitalization: TextCapitalization.characters,
                              decoration: InputDecoration(
                                labelText: context.s.eventPromoCodeField,
                                prefixIcon: const Icon(Icons.local_offer_outlined),
                                filled: true,
                                fillColor: ZColors.surface,
                              ),
                              onChanged: (_) => setState(() => _quote = null),
                            ),
                          ),
                          const SizedBox(width: 10),
                          // Le thème donne aux boutons toute la largeur : dans une ligne, il faut une largeur minimale finie.
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                            onPressed: _quoting ? null : _applyPromo,
                            child: Text(context.s.eventApplyPromo),
                          ),
                        ],
                      ),
                      if (quote != null) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            children: [
                              Icon(
                                quote.promoValid ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                                size: 18,
                                color: quote.promoValid ? ZColors.success : ZColors.danger,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  quote.promoValid ? context.s.eventPromoApplied : context.s.eventPromoInvalid,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: quote.promoValid ? ZColors.success : ZColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
                        child: Column(
                          children: [
                            _SummaryLine(
                              label: tr(context, 'Billets × $_quantity', 'Tickets × $_quantity'),
                              value: '${_formatGnf(subtotal)} GNF',
                            ),
                            if ((quote?.discountGnf ?? 0) > 0)
                              _SummaryLine(
                                label: tr(context, 'Réduction', 'Discount'),
                                value: '− ${_formatGnf(quote!.discountGnf)} GNF',
                                color: ZColors.success,
                              ),
                            const Divider(height: 20),
                            _SummaryLine(
                              label: tr(context, 'Total', 'Total'),
                              value: isFree ? tr(context, 'Gratuit', 'Free') : '${_formatGnf(total)} GNF',
                              strong: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (!canContinue) InfoBanner(icon: Icons.lock_clock_outlined, text: context.s.eventPaymentUnavailable),
                if (canContinue && !isFree)
                  InfoBanner(icon: Icons.science_outlined, text: context.s.eventPaymentSandbox),
                if (_pendingPaymentReference != null) ...[
                  const SizedBox(height: 10),
                  ZPanel(
                    color: ZColors.warningSoft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.hourglass_top_rounded, size: 20, color: ZColors.warning),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  context.s.eventPaymentPending,
                                  style: textTheme.bodyMedium?.copyWith(color: ZColors.warning),
                                ),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _checkingPayment ? null : _checkPaymentStatus,
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(context.s.eventPaymentVerify),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class EventEditorScreen extends StatefulWidget {
  const EventEditorScreen({super.key});

  @override
  State<EventEditorScreen> createState() => _EventEditorScreenState();
}

class _EventEditorScreenState extends State<EventEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _imagePicker = ImagePicker();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _city = TextEditingController();
  final _country = TextEditingController(text: 'GN');
  final _poster = TextEditingController();
  final _price = TextEditingController(text: '0');
  final _capacity = TextEditingController(text: '100');
  final _promo = TextEditingController();
  final _discount = TextEditingController();
  final _promoLimit = TextEditingController();
  Uint8List? _posterBytes;
  String? _posterExtension;
  String _category = 'concert';
  DateTime _startsAt = DateTime.now().add(const Duration(days: 1));
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _city.dispose();
    _country.dispose();
    _poster.dispose();
    _price.dispose();
    _capacity.dispose();
    _promo.dispose();
    _discount.dispose();
    _promoLimit.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_startsAt));
    if (time == null || !mounted) return;
    setState(() => _startsAt = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _choosePoster() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 88,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 10 * 1024 * 1024) {
        showZayaSnack(context, context.s.eventPosterInvalid, error: true);
        return;
      }
      final extension = picked.name.split('.').last.toLowerCase();
      if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(extension)) {
        showZayaSnack(context, context.s.eventPosterInvalid, error: true);
        return;
      }
      setState(() {
        _posterBytes = bytes;
        _posterExtension = extension == 'jpeg' ? 'jpg' : extension;
        _poster.clear();
      });
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    }
  }

  String? _requiredText(String? value) => (value ?? '').trim().length < 2 ? context.s.requiredField : null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_startsAt.isAfter(DateTime.now())) {
      showZayaSnack(context, context.s.eventDateInvalid, error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = Session.read(context).repo;
      var posterUrl = _poster.text.trim().isEmpty ? null : _poster.text.trim();
      final posterBytes = _posterBytes;
      if (posterBytes != null) {
        posterUrl = await repo.uploadEventPoster(posterBytes, extension: _posterExtension ?? 'jpg');
      }
      await repo.saveEvent(
        title: _title.text.trim(),
        category: _category,
        description: _description.text.trim(),
        city: _city.text.trim(),
        countryCode: _country.text.trim().toUpperCase(),
        startsAt: _startsAt,
        ticketPriceGnf: int.parse(_price.text.trim()),
        capacity: int.parse(_capacity.text.trim()),
        posterUrl: posterUrl,
        promoCode: _promo.text.trim().isEmpty ? null : _promo.text.trim().toUpperCase(),
        promoPercent: _discount.text.trim().isEmpty ? null : int.parse(_discount.text.trim()),
        promoLimit: _promoLimit.text.trim().isEmpty ? null : int.parse(_promoLimit.text.trim()),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.s.eventCreateTitle)),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          TextFormField(
            controller: _title,
            maxLength: 100,
            decoration: InputDecoration(labelText: context.s.eventTitleField),
            validator: _requiredText,
          ),
          TextFormField(
            controller: _description,
            minLines: 3,
            maxLines: 6,
            maxLength: 3000,
            decoration: InputDecoration(labelText: context.s.eventDescriptionField),
            validator: _requiredText,
          ),
          TextFormField(
            controller: _city,
            decoration: InputDecoration(labelText: context.s.eventCityField),
            validator: _requiredText,
          ),
          TextFormField(
            controller: _country,
            maxLength: 2,
            decoration: InputDecoration(labelText: context.s.eventCountryField),
            validator: _requiredText,
          ),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: InputDecoration(labelText: context.s.eventCategoryAll),
            items: [
              DropdownMenuItem(value: 'concert', child: Text(context.s.eventCategoryConcert)),
              DropdownMenuItem(value: 'rencontre', child: Text(context.s.eventCategoryMeetup)),
              DropdownMenuItem(value: 'communaute', child: Text(context.s.eventCategoryCommunity)),
              DropdownMenuItem(value: 'sortie', child: Text(context.s.eventCategoryOuting)),
              DropdownMenuItem(value: 'autre', child: Text(context.s.eventCategoryOther)),
            ],
            onChanged: (value) => setState(() => _category = value ?? 'concert'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _saving ? null : _choosePoster,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_posterBytes == null ? context.s.eventPosterPick : context.s.eventPosterSelected),
          ),
          if (_posterBytes != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.memory(_posterBytes!, height: 140, width: double.infinity, fit: BoxFit.cover),
            ),
          ],
          TextFormField(
            controller: _poster,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: context.s.eventPosterUrl),
            validator: (value) =>
                value == null || value.trim().isEmpty || _isHttpsUrl(value) ? null : context.s.eventPosterInvalid,
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text('${context.s.eventDateField} · ${formatDate(_startsAt)} · ${formatTime(_startsAt)}'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: context.s.eventPriceField),
            validator: (value) {
              final amount = int.tryParse((value ?? '').trim());
              return amount == null || amount < 0 ? context.s.eventPriceInvalid : null;
            },
          ),
          TextFormField(
            controller: _capacity,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: context.s.eventCapacityField),
            validator: (value) => int.tryParse((value ?? '').trim()) == null || int.parse(value!.trim()) < 1
                ? context.s.eventCapacityInvalid
                : null,
          ),
          const SizedBox(height: 12),
          Text(context.s.eventPromoSection, style: Theme.of(context).textTheme.titleMedium),
          TextFormField(
            controller: _promo,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: context.s.eventPromoCodeField),
          ),
          TextFormField(
            controller: _discount,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: context.s.eventPromoPercentField),
            validator: (value) {
              final codeIsEmpty = _promo.text.trim().isEmpty;
              final percentIsEmpty = (value ?? '').trim().isEmpty;
              if (codeIsEmpty && percentIsEmpty) return null;
              if (codeIsEmpty || percentIsEmpty) return context.s.eventPromoPercentInvalid;
              final percent = int.tryParse((value ?? '').trim());
              return percent == null || percent < 1 || percent > 100 ? context.s.eventPromoPercentInvalid : null;
            },
          ),
          TextFormField(
            controller: _promoLimit,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: context.s.eventPromoLimitField),
            validator: (value) {
              if ((value ?? '').trim().isEmpty) return null;
              final limit = int.tryParse(value!.trim());
              return limit == null || limit < 1 ? context.s.eventPromoLimitInvalid : null;
            },
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.publish_rounded),
            label: Text(context.s.eventPublishButton),
          ),
        ],
      ),
    ),
  );
}

bool _isHttpsUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

String _formatGnf(int amount) {
  final value = amount.toString();
  final result = StringBuffer();
  for (var index = 0; index < value.length; index++) {
    if (index > 0 && (value.length - index) % 3 == 0) result.write(' ');
    result.write(value[index]);
  }
  return result.toString();
}

// ── Fiche d'achat et billet confirmé (refonte du 01/12/2026) ────────────────────────────────────────────────

/// Barre d'achat fixée en bas de la fiche : total à gauche, bouton à droite. Elle reste au-dessus de la barre de
/// navigation du téléphone (marge sûre), le bouton n'est donc jamais caché.
class _BuyBar extends StatelessWidget {
  const _BuyBar({required this.totalLabel, required this.label, required this.busy, required this.onTap});
  final String totalLabel;
  final String label;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: ZColors.surface,
    child: SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: ZColors.line)),
        ),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'Total', 'Total'), style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted)),
                Text(
                  totalLabel,
                  style: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w700, color: ZColors.ink),
                ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: FilledButton.icon(
                onPressed: onTap,
                icon: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.confirmation_number_rounded),
                label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.tint, required this.title, this.subtitle});
  final IconData icon;
  final Color tint;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, size: 20, color: ZColors.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600, color: ZColors.ink),
              ),
              if (subtitle != null) Text(subtitle!, style: GoogleFonts.inter(fontSize: 13, color: ZColors.muted)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Compteur − n + : remplace la liste déroulante, plus rapide au pouce.
class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.value, required this.max, required this.onChanged});
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: ZColors.sand, borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tr(context, 'Un billet de moins', 'One ticket less'),
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove_rounded),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: GoogleFonts.sora(fontSize: 17, fontWeight: FontWeight.w700, color: ZColors.ink),
          ),
        ),
        IconButton(
          tooltip: tr(context, 'Un billet de plus', 'One more ticket'),
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
  );
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.value, this.strong = false, this.color});
  final String label;
  final String value;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: strong ? 16 : 14.5,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              color: color ?? (strong ? ZColors.ink : ZColors.muted),
            ),
          ),
        ),
        Text(
          value,
          style: strong
              ? GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w700, color: ZColors.ink)
              : GoogleFonts.inter(fontSize: 14.5, fontWeight: FontWeight.w600, color: color ?? ZColors.ink),
        ),
      ],
    ),
  );
}

/// Billet confirmé (payé ou réservé gratuitement) : coche qui éclot, étincelles, billet détachable avec la
/// référence à copier. Remplace l'ancienne petite fenêtre de confirmation.
class _TicketConfirmedScreen extends StatelessWidget {
  const _TicketConfirmedScreen({
    required this.event,
    required this.reference,
    required this.quantity,
    required this.paid,
  });
  final ZayaEvent event;
  final String reference;
  final int quantity;
  final bool paid;

  @override
  Widget build(BuildContext context) {
    final reduced = ZMotion.reduced(context);
    final when = event.startsAt.toLocal();
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: Stack(
        children: [
          const Positioned(left: 0, right: 0, top: 0, height: 260, child: ZSparkles(color: ZColors.brand)),
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: reduced ? 1 : 0, end: 1),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.elasticOut,
                  builder: (context, t, child) => Transform.scale(scale: 0.3 + 0.7 * t, child: child),
                  child: Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      color: ZColors.teal,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: ZColors.teal.withValues(alpha: 0.35), blurRadius: 28)],
                    ),
                    child: const Icon(Icons.check_rounded, color: Colors.white, size: 52),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                paid ? tr(context, 'Paiement confirmé !', 'Payment confirmed!') : context.s.eventReservationConfirmed,
                textAlign: TextAlign.center,
                style: GoogleFonts.sora(fontSize: 26, fontWeight: FontWeight.w700, color: ZColors.ink),
              ),
              const SizedBox(height: 6),
              Text(
                context.s.eventReservationReference(reference, quantity),
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 14, color: ZColors.muted, height: 1.4),
              ),
              const SizedBox(height: 22),
              _TicketCard(event: event, when: when, reference: reference, quantity: quantity, paid: paid),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr(context, 'Terminé', 'Done')),
          ),
        ),
      ),
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({
    required this.event,
    required this.when,
    required this.reference,
    required this.quantity,
    required this.paid,
  });
  final ZayaEvent event;
  final DateTime when;
  final String reference;
  final int quantity;
  final bool paid;

  @override
  Widget build(BuildContext context) => ZShine(
    radius: 24,
    passes: 2,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            decoration: const BoxDecoration(gradient: ZColors.brandGradient),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.confirmation_number_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      tr(context, 'BILLET ZAYA', 'ZAYA TICKET'),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  event.title,
                  style: GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(
                  '${formatDate(when)} · ${formatTime(when)}\n${event.city}, ${event.countryName}',
                  style: GoogleFonts.inter(fontSize: 14, color: Colors.white.withValues(alpha: 0.92), height: 1.4),
                ),
              ],
            ),
          ),
          // Ligne de découpe du billet : deux encoches et des pointillés.
          SizedBox(
            height: 22,
            child: Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: ZColors.sand)),
                Positioned.fill(child: CustomPaint(painter: _PerforationPainter())),
              ],
            ),
          ),
          Container(
            color: ZColors.sand,
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 18),
            child: Column(
              children: [
                _SummaryLine(label: tr(context, 'Billets', 'Tickets'), value: '$quantity'),
                _SummaryLine(
                  label: tr(context, 'Statut', 'Status'),
                  value: paid ? tr(context, 'Payé', 'Paid') : tr(context, 'Réservé', 'Reserved'),
                  color: ZColors.success,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(context, 'Référence', 'Reference'),
                            style: GoogleFonts.inter(fontSize: 13, color: ZColors.muted),
                          ),
                          SelectableText(
                            reference,
                            style: GoogleFonts.sora(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: ZColors.ink,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr(context, 'Copier la référence', 'Copy the reference'),
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: reference));
                        if (context.mounted)
                          showZayaSnack(context, tr(context, 'Référence copiée', 'Reference copied'));
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _PerforationPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final notch = Paint()..color = ZColors.bg;
    canvas.drawCircle(Offset(0, size.height / 2), 11, notch);
    canvas.drawCircle(Offset(size.width, size.height / 2), 11, notch);
    final dash = Paint()
      ..color = ZColors.sandDeep
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var x = 20.0; x < size.width - 20; x += 12) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(x + 6, size.height / 2), dash);
    }
  }

  @override
  bool shouldRepaint(_PerforationPainter old) => false;
}
