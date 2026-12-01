import 'dart:async';
import 'dart:typed_data';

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
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: const Icon(Icons.confirmation_number_rounded, color: ZColors.primary),
            title: Text(dialogContext.s.eventReservationConfirmed),
            content: Text(context.s.eventReservationReference(reference, quantity)),
            actions: [FilledButton(onPressed: () => Navigator.pop(dialogContext), child: Text(dialogContext.s.close))],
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
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.confirmation_number_outlined, color: ZColors.primary),
          title: Text(dialogContext.s.eventReservationConfirmed),
          content: Text(context.s.eventReservationReference(reservation.reference, reservation.quantity)),
          actions: [FilledButton(onPressed: () => Navigator.pop(dialogContext), child: Text(context.s.close))],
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

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final quote = _quote;
    final isFree = (quote?.totalGnf ?? event.ticketPriceGnf) == 0;
    final paymentsEnabled = Session.read(context).publicConfigCache['event_ticket_payments_enabled'] == true;
    final canContinue = isFree || (paymentsEnabled && !Session.read(context).repo.isDemo);
    final flag = countryFlag(event.countryCode);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 300,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              background: event.posterUrl == null
                  ? const DecoratedBox(
                      decoration: BoxDecoration(gradient: ZColors.brandGradient),
                      child: Center(child: Icon(Icons.event_available_rounded, color: Colors.white, size: 64)),
                    )
                  : ZayaNetworkImage(
                      url: event.posterUrl!,
                      cacheKey: 'event-poster:${event.id}:${event.posterUrl}',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(color: ZColors.primarySoft),
                    ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
            sliver: SliverList.list(
              children: [
                Text(event.title, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 14),
                _DetailLine(
                  icon: Icons.calendar_month_outlined,
                  text: '${formatDate(event.startsAt.toLocal())} · ${formatTime(event.startsAt.toLocal())}',
                ),
                _DetailLine(icon: Icons.place_outlined, text: '${event.city}, ${event.countryName} $flag'),
                _DetailLine(icon: Icons.people_alt_outlined, text: context.s.eventSeatsAvailable(event.remainingSeats)),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: ZColors.primarySoft, borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.s.eventAboutTitle, style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Text(event.description, style: Theme.of(context).textTheme.bodyLarge),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(context.s.eventTicketsTitle, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(
                  context.s.eventPriceGnf(_formatGnf(event.ticketPriceGnf)),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(color: ZColors.primaryDark),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: _quantity,
                  decoration: InputDecoration(labelText: context.s.eventQuantity),
                  items: [
                    for (var count = 1; count <= 8; count++) DropdownMenuItem(value: count, child: Text('$count')),
                  ],
                  onChanged: (value) => setState(() {
                    _quantity = value ?? 1;
                    _quote = null;
                  }),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _promo,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(labelText: context.s.eventPromoCodeField),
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
                  const SizedBox(height: 10),
                  Text(
                    quote.promoValid ? context.s.eventPromoApplied : context.s.eventPromoInvalid,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: quote.promoValid ? ZColors.success : ZColors.danger),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.s.eventTotalGnf(_formatGnf(quote.totalGnf)),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
                const SizedBox(height: 12),
                if (!canContinue)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(context.s.eventPaymentUnavailable, style: Theme.of(context).textTheme.bodySmall),
                  ),
                if (canContinue && !isFree)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.science_outlined, size: 18, color: ZColors.primaryDark),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(context.s.eventPaymentSandbox, style: Theme.of(context).textTheme.bodySmall),
                        ),
                      ],
                    ),
                  ),
                if (_pendingPaymentReference != null) ...[
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: _checkingPayment ? null : _checkPaymentStatus,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(context.s.eventPaymentVerify),
                  ),
                ],
                FilledButton.icon(
                  onPressed: _reserving || !canContinue ? null : _reserve,
                  icon: _reserving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.confirmation_number_outlined),
                  label: Text(isFree ? context.s.eventReserveButton : context.s.eventBuyButton),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Icon(icon, color: ZColors.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyLarge)),
      ],
    ),
  );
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
