import 'dart:convert';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../premium/premium_screens.dart';

/// Ouvre les filtres de découverte dans une fenêtre du bas (refonte du 02/12/2026) : Afficher, Tranche d'âge, Lieu,
/// Confession et « Plus d'options » ; chaque ligne ouvre son propre choix, validé par OK, puis « Appliquer les
/// filtres » enregistre le tout. Avec [openMore], la page « Plus d'options » s'ouvre directement.
/// Renvoie `true` si de nouveaux filtres ont été enregistrés. Les règles (Premium, âge, sens unique des villes) sont
/// appliquées par le serveur ; le niveau d'études ne fait plus partie des filtres (demande du propriétaire).
Future<bool> showDiscoveryFilters(BuildContext context, {bool openMore = false}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: ZColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _FiltersSheet(openMore: openMore),
  );
  return saved == true;
}

enum _Page { root, gender, age, place, confession }

class _FiltersSheet extends StatefulWidget {
  const _FiltersSheet({required this.openMore});
  final bool openMore;

  @override
  State<_FiltersSheet> createState() => _FiltersSheetState();
}

class _FiltersSheetState extends State<_FiltersSheet> {
  static const _conakry = 'Conakry — ';

  DiscoveryPrefs? _prefs;
  List<City> _cities = const <City>[];
  String? _error;
  bool _saving = false;
  _Page _page = _Page.root;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = Session.read(context).repo;
    final cacheKey = 'zaya_discovery_filters_${repo.userId ?? 'unknown'}';
    var restoredCache = false;
    setState(() => _error = null);
    try {
      final store = await SharedPreferences.getInstance();
      final raw = store.getString(cacheKey);
      if (raw != null) {
        final cached = jsonDecode(raw) as Map<String, dynamic>;
        final cachedPrefs = cached['prefs'] as Map<String, dynamic>;
        final cachedCities = cached['cities'] as List<dynamic>;
        if (!mounted) return;
        setState(() {
          _prefs = DiscoveryPrefs(
            ageMin: (cachedPrefs['ageMin'] as num?)?.toInt() ?? 18,
            ageMax: (cachedPrefs['ageMax'] as num?)?.toInt() ?? 60,
            confessionMode: cachedPrefs['confessionMode'] as String? ?? 'no_filter',
            confessions: (cachedPrefs['confessions'] as List<dynamic>? ?? const []).cast<String>(),
            cityIds: (cachedPrefs['cityIds'] as List<dynamic>? ?? const []).map((v) => (v as num).toInt()).toList(),
            languages: (cachedPrefs['languages'] as List<dynamic>? ?? const []).cast<String>(),
            horizons: (cachedPrefs['horizons'] as List<dynamic>? ?? const []).cast<String>(),
            maritalStatuses: (cachedPrefs['maritalStatuses'] as List<dynamic>? ?? const []).cast<String>(),
            educationKeys: (cachedPrefs['educationKeys'] as List<dynamic>? ?? const []).cast<String>(),
            childrenMax: (cachedPrefs['childrenMax'] as num?)?.toInt(),
          );
          _cities = [for (final row in cachedCities)
            City((row['id'] as num).toInt(), row['name'] as String)];
        });
        restoredCache = true;
      }
    } catch (_) {
      // Cache absente ou illisible : la lecture serveur continue.
    }
    try {
      final result = await Future.wait<Object>([repo.loadPreferences(), repo.cities()]);
      final prefs = result[0] as DiscoveryPrefs;
      final cities = result[1] as List<City>;
      if (!mounted) return;
      setState(() {
        _prefs = prefs;
        _cities = cities;
      });
      try {
        final store = await SharedPreferences.getInstance();
        await store.setString(cacheKey, jsonEncode({
          'prefs': {
            'ageMin': prefs.ageMin,
            'ageMax': prefs.ageMax,
            'confessionMode': prefs.confessionMode,
            'confessions': prefs.confessions,
            'cityIds': prefs.cityIds,
            'languages': prefs.languages,
            'horizons': prefs.horizons,
            'maritalStatuses': prefs.maritalStatuses,
            'educationKeys': prefs.educationKeys,
            'childrenMax': prefs.childrenMax,
          },
          'cities': [for (final city in cities) {'id': city.id, 'name': city.name}],
        }));
      } catch (_) {
        // Le réglage serveur reste la source de vérité si le cache local ne peut pas être écrit.
      }
      if (widget.openMore) _openMore();
    } catch (e) {
      if (mounted && !restoredCache) setState(() => _error = friendlyError(e));
      if (mounted && restoredCache && widget.openMore) _openMore();
    }
  }

  Future<void> _apply() async {
    final prefs = _prefs;
    if (prefs == null || _saving) return;
    final repo = Session.read(context).repo;
    final navigator = Navigator.of(context);
    // Le niveau d'études ne filtre plus : un ancien choix est retiré à l'enregistrement.
    prefs.educationKeys.clear();
    setState(() => _saving = true);
    try {
      await repo.savePreferences(prefs);
      navigator.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showZayaSnack(context, friendlyError(e), error: true);
    }
  }

  Future<void> _openMore() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await Navigator.of(context).push(zRoute<void>(_MoreFiltersScreen(prefs: prefs)));
    if (mounted) setState(() {});
  }

  void _go(_Page page) => setState(() => _page = page);

  String _seekingLabel() => switch (Session.read(context).me?.gender) {
    'homme' => 'Femmes',
    'femme' => 'Hommes',
    _ => '—',
  };

  String _placeLabel(DiscoveryPrefs prefs) {
    if (prefs.cityIds.isEmpty) return 'Tout le pays';
    final communes = _cities.where((c) => c.name.startsWith(_conakry)).toList();
    if (communes.isNotEmpty &&
        communes.every((c) => prefs.cityIds.contains(c.id)) &&
        prefs.cityIds.length == communes.length) {
      return 'Tout Conakry';
    }
    if (prefs.cityIds.length == 1) {
      final city = _cities.where((c) => c.id == prefs.cityIds.first).firstOrNull;
      if (city != null) return city.name.replaceFirst(_conakry, '');
    }
    return '${prefs.cityIds.length} lieux';
  }

  String _confessionLabel(DiscoveryPrefs prefs) => switch (prefs.confessionMode) {
    'mine_only' => 'La mienne',
    'selected' =>
      prefs.confessions.isEmpty
          ? 'À choisir'
          : prefs.confessions.length == 1
          ? (confessionLabels[prefs.confessions.first] ?? '1 choisie')
          : '${prefs.confessions.length} choisies',
    'all' => 'Toutes',
    _ => 'Peu importe',
  };

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: AnimatedSize(
          duration: ZMotion.of(context, ZMotion.medium),
          curve: ZMotion.emphasized,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: ZMotion.of(context, ZMotion.fast),
            child: KeyedSubtree(key: ValueKey<Object>(_prefs == null ? 'loading' : _page), child: _body()),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    final prefs = _prefs;
    final close = _SheetHeader(onClose: () => Navigator.of(context).pop(false));
    if (prefs == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          close,
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: _error == null
                ? const Column(children: [Skeleton(height: 56), SizedBox(height: 12), Skeleton(height: 56)])
                : Column(
                    children: [
                      Text(_error!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(height: 12),
                      OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                    ],
                  ),
          ),
        ],
      );
    }
    return switch (_page) {
      _Page.root => _root(prefs),
      _Page.gender => _genderPage(),
      _Page.age => _agePage(prefs),
      _Page.place => _placePage(prefs),
      _Page.confession => _confessionPage(prefs),
    };
  }

  Widget _root(DiscoveryPrefs prefs) {
    final premium = Session.of(context).me?.isPremium ?? false;
    final advanced = _advancedCount(prefs);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SheetHeader(onClose: () => Navigator.of(context).pop(false)),
        _FilterRow(label: 'Afficher', value: _seekingLabel(), onTap: () => _go(_Page.gender)),
        _FilterRow(label: 'Tranche d’âge', value: '${prefs.ageMin} – ${prefs.ageMax}', onTap: () => _go(_Page.age)),
        if (_cities.isNotEmpty) _FilterRow(label: 'Lieu', value: _placeLabel(prefs), onTap: () => _go(_Page.place)),
        _FilterRow(label: 'Confession', value: _confessionLabel(prefs), onTap: () => _go(_Page.confession)),
        _FilterRow(
          label: 'Plus d’options',
          value: advanced == 0 ? null : (advanced == 1 ? '1 actif' : '$advanced actifs'),
          badge: premium ? null : const PremiumBadge(),
          onTap: _openMore,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: _InkButton(label: 'Appliquer les filtres', busy: _saving, onTap: _apply),
        ),
      ],
    );
  }

  Widget _genderPage() {
    final seeking = _seekingLabel();
    return _ChoicePage(
      title: 'Afficher',
      subtitle:
          'Votre recherche a été fixée à l’inscription : ZAYA réunit des personnes qui se cherchent en vue du mariage.',
      onBack: () => _go(_Page.root),
      onClose: () => Navigator.of(context).pop(false),
      onOk: () => _go(_Page.root),
      children: [
        for (final option in const ['Femmes', 'Hommes'])
          _OptionPill(
            label: option,
            selected: option == seeking,
            onTap: option == seeking
                ? () {}
                : () => showZayaSnack(context, 'Ce choix est fixé à l’inscription. L’assistance peut vous aider.'),
          ),
      ],
    );
  }

  Widget _agePage(DiscoveryPrefs prefs) => _ChoicePage(
    title: 'Tranche d’âge',
    subtitle: 'Quel âge doit avoir la personne que vous cherchez ?',
    onBack: () => _go(_Page.root),
    onClose: () => Navigator.of(context).pop(false),
    onOk: () => _go(_Page.root),
    children: [
      const SizedBox(height: 6),
      Center(
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${prefs.ageMin} – ${prefs.ageMax}',
                style: GoogleFonts.sora(fontSize: 32, fontWeight: FontWeight.w700, color: ZColors.ink),
              ),
              TextSpan(
                text: '  ans',
                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w600, color: ZColors.muted),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      RangeSlider(
        min: 18,
        max: 70,
        divisions: 52,
        values: RangeValues(prefs.ageMin.toDouble(), prefs.ageMax.toDouble()),
        labels: RangeLabels('${prefs.ageMin}', '${prefs.ageMax}'),
        onChanged: (values) => setState(() {
          prefs.ageMin = values.start.round();
          prefs.ageMax = values.end.round();
        }),
      ),
    ],
  );

  Widget _placePage(DiscoveryPrefs prefs) {
    final communes = [
      for (final c in _cities)
        if (c.name.startsWith(_conakry)) c,
    ];
    final others = [
      for (final c in _cities)
        if (!c.name.startsWith(_conakry)) c,
    ];
    final allConakry = communes.isNotEmpty && communes.every((c) => prefs.cityIds.contains(c.id));
    void toggle(City c) =>
        setState(() => prefs.cityIds.contains(c.id) ? prefs.cityIds.remove(c.id) : prefs.cityIds.add(c.id));
    return _ChoicePage(
      title: 'Lieu',
      subtitle: 'Où cherchez-vous ? Choisissez une ou plusieurs villes, ou tout le pays.',
      onBack: () => _go(_Page.root),
      onClose: () => Navigator.of(context).pop(false),
      onOk: () => _go(_Page.root),
      scrollable: true,
      children: [
        _OptionPill(label: 'Tout le pays', selected: prefs.cityIds.isEmpty, onTap: () => setState(prefs.cityIds.clear)),
        if (communes.isNotEmpty)
          _OptionPill(
            label: 'Tout Conakry',
            selected: allConakry,
            onTap: () => setState(() {
              if (allConakry) {
                prefs.cityIds.removeWhere((id) => communes.any((c) => c.id == id));
              } else {
                for (final c in communes) {
                  if (!prefs.cityIds.contains(c.id)) prefs.cityIds.add(c.id);
                }
              }
            }),
          ),
        if (communes.isNotEmpty) ...[
          const _GroupLabel('Communes de Conakry'),
          for (final c in communes)
            _OptionPill(
              label: c.name.substring(_conakry.length),
              selected: prefs.cityIds.contains(c.id),
              onTap: () => toggle(c),
            ),
        ],
        if (others.isNotEmpty) ...[
          const _GroupLabel('Autres villes'),
          for (final c in others)
            _OptionPill(label: c.name, selected: prefs.cityIds.contains(c.id), onTap: () => toggle(c)),
        ],
      ],
    );
  }

  Widget _confessionPage(DiscoveryPrefs prefs) => _ChoicePage(
    title: 'Confession',
    subtitle: 'Quelles confessions souhaitez-vous voir ?',
    onBack: () => _go(_Page.root),
    onClose: () => Navigator.of(context).pop(false),
    onOk: prefs.confessionMode == 'selected' && prefs.confessions.isEmpty ? null : () => _go(_Page.root),
    scrollable: true,
    children: [
      for (final e in confessionModeLabels.entries)
        _OptionPill(
          label: e.value,
          subtitle: e.key == 'mine_only' ? 'S’applique si vous avez indiqué votre confession.' : null,
          selected: prefs.confessionMode == e.key,
          onTap: () => setState(() => prefs.confessionMode = e.key),
        ),
      if (prefs.confessionMode == 'selected') ...[
        const _GroupLabel('Confessions choisies'),
        for (final e in confessionLabels.entries)
          if (e.key != 'undisclosed')
            _OptionPill(
              label: e.value,
              selected: prefs.confessions.contains(e.key),
              onTap: () => setState(
                () =>
                    prefs.confessions.contains(e.key) ? prefs.confessions.remove(e.key) : prefs.confessions.add(e.key),
              ),
            ),
      ],
    ],
  );
}

int _advancedCount(DiscoveryPrefs prefs) =>
    (prefs.languages.isNotEmpty ? 1 : 0) +
    (prefs.horizons.isNotEmpty ? 1 : 0) +
    (prefs.maritalStatuses.isNotEmpty ? 1 : 0) +
    (prefs.childrenMax != null ? 1 : 0);

// ── Plus d'options (Premium) ────────────────────────────────────────────────────────────────────────────────────

/// Filtres avancés (Premium, migration 0025/0052), sur une page entière : une ligne par critère, avec son icône,
/// sa raison d'être et le choix en cours. Sans Premium, chaque ligne ouvre l'offre. Pas de niveau d'études.
class _MoreFiltersScreen extends StatefulWidget {
  const _MoreFiltersScreen({required this.prefs});
  final DiscoveryPrefs prefs;

  @override
  State<_MoreFiltersScreen> createState() => _MoreFiltersScreenState();
}

class _MoreFiltersScreenState extends State<_MoreFiltersScreen> {
  DiscoveryPrefs get _p => widget.prefs;

  Future<void> _offerPremium() async {
    await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
    if (mounted) setState(() {});
  }

  void _clearAll() => setState(() {
    _p.languages.clear();
    _p.horizons.clear();
    _p.maritalStatuses.clear();
    _p.educationKeys.clear();
    _p.childrenMax = null;
  });

  String? _summary(List<String> keys, Map<String, String> labels) {
    if (keys.isEmpty) return null;
    if (keys.length == 1) return labels[keys.first] ?? keys.first;
    return '${keys.length} choisis';
  }

  Future<void> _pickMany(String title, Map<String, String> options, List<String> selected) async {
    final premium = Session.read(context).me?.isPremium ?? false;
    if (!premium) return _offerPremium();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ZColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8),
          child: SafeArea(
            top: false,
            child: _ChoicePage(
              title: title,
              subtitle: 'Choisissez une ou plusieurs réponses. Sans choix, tous les profils sont proposés.',
              onClose: () => Navigator.of(sheetContext).pop(),
              onOk: () => Navigator.of(sheetContext).pop(),
              scrollable: true,
              children: [
                for (final e in options.entries)
                  _OptionPill(
                    label: e.value,
                    selected: selected.contains(e.key),
                    onTap: () =>
                        setSheet(() => selected.contains(e.key) ? selected.remove(e.key) : selected.add(e.key)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickChildren() async {
    final premium = Session.read(context).me?.isPremium ?? false;
    if (!premium) return _offerPremium();
    final s = context.s;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ZColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) => SafeArea(
          top: false,
          child: _ChoicePage(
            title: s.prefsChildren,
            subtitle: 'Combien d’enfants au plus la personne peut-elle avoir ?',
            onClose: () => Navigator.of(sheetContext).pop(),
            onOk: () => Navigator.of(sheetContext).pop(),
            children: [
              for (final max in const <int?>[null, 0, 1, 2, 3])
                _OptionPill(
                  label: max == null ? s.prefsChildrenAny : s.prefsChildrenAtMost(max),
                  selected: _p.childrenMax == max,
                  onTap: () => setSheet(() => _p.childrenMax = max),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final premium = Session.of(context).me?.isPremium ?? false;
    final any = _advancedCount(_p) > 0;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Fermer',
          onPressed: () => Navigator.of(context).pop(),
        ),
        centerTitle: true,
        title: const Text('Plus d’options'),
        actions: [
          TextButton(onPressed: any ? _clearAll : null, child: const Text('Tout effacer')),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              children: [
                Text(
                  premium
                      ? 'Ils s’ajoutent à vos filtres. Sans choix sur une ligne, tous les profils sont proposés.'
                      : 'Ces filtres sont réservés à ZAYA Premium. Touchez une ligne pour découvrir l’offre.',
                  style: GoogleFonts.inter(fontSize: 15, color: ZColors.muted, height: 1.45),
                ),
                if (!premium && _p.hasAdvancedFilters) ...[
                  const SizedBox(height: 12),
                  const InfoBanner(
                    icon: Icons.info_outline,
                    text: 'Vos choix sont conservés, mais ils ne s’appliquent pas sans ZAYA Premium.',
                  ),
                ],
                const SizedBox(height: 22),
                Text('Les plus utiles', style: zScreenTitle()),
                const SizedBox(height: 6),
                _OptionRow(
                  icon: Icons.translate_rounded,
                  title: 'Langues',
                  subtitle: 'Pour échanger facilement au quotidien',
                  value: _summary(_p.languages, {for (final l in languageOptions) l: l}),
                  locked: !premium,
                  onTap: () => _pickMany('Langues', {for (final l in languageOptions) l: l}, _p.languages),
                ),
                _OptionRow(
                  icon: Icons.diamond_outlined,
                  title: 'Projet de mariage',
                  subtitle: 'Quand chacun souhaite se marier',
                  value: _summary(_p.horizons, horizonLabels),
                  locked: !premium,
                  onTap: () => _pickMany('Projet de mariage', horizonLabels, _p.horizons),
                ),
                _OptionRow(
                  icon: Icons.favorite_border_rounded,
                  title: 'Situation matrimoniale',
                  subtitle: 'Célibataire, divorcé(e), veuf ou veuve…',
                  value: _summary(_p.maritalStatuses, maritalLabels),
                  locked: !premium,
                  onTap: () => _pickMany('Situation matrimoniale', maritalLabels, _p.maritalStatuses),
                ),
                _OptionRow(
                  icon: Icons.child_care_rounded,
                  title: s.prefsChildren,
                  subtitle: 'Le nombre d’enfants au plus',
                  value: _p.childrenMax == null ? null : s.prefsChildrenAtMost(_p.childrenMax!),
                  locked: !premium,
                  onTap: _pickChildren,
                ),
                if (!premium) ...[
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: _offerPremium,
                    icon: const Icon(Icons.workspace_premium_outlined),
                    label: const Text('Découvrir ZAYA Premium'),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: _InkButton(label: 'OK', onTap: () => Navigator.of(context).pop()),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Briques ─────────────────────────────────────────────────────────────────────────────────────────────────────

/// En-tête des pages de la fenêtre : retour à gauche (pages de choix), fermeture à droite.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.onClose, this.onBack});
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
    child: Row(
      children: [
        if (onBack != null)
          IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded), tooltip: 'Retour', onPressed: onBack),
        const Spacer(),
        IconButton(icon: const Icon(Icons.close_rounded, size: 28), tooltip: 'Fermer', onPressed: onClose),
      ],
    ),
  );
}

/// Ligne de la fenêtre principale : intitulé à gauche, choix en cours à droite, chevron.
class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.label, required this.onTap, this.value, this.badge});
  final String label;
  final String? value;
  final Widget? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 17, 14, 17),
      child: Row(
        children: [
          Text(
            label,
            style: GoogleFonts.sora(fontSize: 17, fontWeight: FontWeight.w600, color: ZColors.ink),
          ),
          if (badge != null) ...[const SizedBox(width: 8), badge!],
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w500, color: ZColors.muted),
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: ZColors.ink),
        ],
      ),
    ),
  );
}

/// Page de choix : titre centré, question, options, puis OK.
class _ChoicePage extends StatelessWidget {
  const _ChoicePage({
    required this.title,
    required this.subtitle,
    required this.onClose,
    required this.children,
    this.onBack,
    this.onOk,
    this.scrollable = false,
  });
  final String title;
  final String subtitle;
  final VoidCallback onClose;
  final VoidCallback? onBack;
  final VoidCallback? onOk;
  final bool scrollable;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final options = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SheetHeader(onClose: onClose, onBack: onBack),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 4, 28, 18),
          child: Column(
            children: [
              Text(title, textAlign: TextAlign.center, style: zScreenTitle()),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 15, color: ZColors.muted, height: 1.4),
              ),
            ],
          ),
        ),
        if (scrollable) Flexible(child: SingleChildScrollView(child: options)) else options,
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: _InkButton(label: 'OK', onTap: onOk),
        ),
      ],
    );
  }
}

/// Option en forme de grande pastille : fond doux, lilas et coche pleine une fois choisie.
class _OptionPill extends StatelessWidget {
  const _OptionPill({required this.label, required this.selected, required this.onTap, this.subtitle});
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      button: true,
      selected: selected,
      child: PressScale(
        onTap: onTap,
        child: AnimatedContainer(
          duration: ZMotion.of(context, ZMotion.fast),
          padding: const EdgeInsets.fromLTRB(20, 15, 14, 15),
          decoration: BoxDecoration(
            color: selected ? ZColors.lilac : ZColors.sand,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w600, color: ZColors.ink),
                    ),
                    if (subtitle != null)
                      Text(subtitle!, style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.3)),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: ZMotion.of(context, ZMotion.fast),
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? ZColors.inverse : Colors.transparent,
                  border: Border.all(color: ZColors.ink, width: selected ? 0 : 1.8),
                ),
                child: selected ? const Icon(Icons.check_rounded, size: 18, color: ZColors.onInverse) : null,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
    child: Text(
      text,
      style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: ZColors.muted),
    ),
  );
}

/// Ligne de « Plus d'options » : icône, critère, sa raison d'être, choix en cours, cadenas sans Premium.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.value,
    this.locked = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String? value;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 26, color: ZColors.ink),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.sora(fontSize: 17, fontWeight: FontWeight.w600, color: ZColors.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  value ?? subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: value == null ? FontWeight.w400 : FontWeight.w600,
                    color: value == null ? ZColors.muted : ZColors.primaryDark,
                  ),
                ),
              ],
            ),
          ),
          Icon(locked ? Icons.lock_outline_rounded : Icons.chevron_right_rounded, color: ZColors.ink),
        ],
      ),
    ),
  );
}

/// Grand bouton plein à l'encre (noir en clair, clair en sombre) ; grisé quand l'action est impossible.
class _InkButton extends StatelessWidget {
  const _InkButton({required this.label, required this.onTap, this.busy = false});
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: ZColors.inverse,
        foregroundColor: ZColors.onInverse,
        disabledBackgroundColor: ZColors.fill,
        shape: const StadiumBorder(),
        textStyle: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      onPressed: busy ? null : onTap,
      child: busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4, color: ZColors.onInverse),
            )
          : Text(label),
    ),
  );
}
