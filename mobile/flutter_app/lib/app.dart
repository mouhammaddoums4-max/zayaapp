import 'dart:async';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'core/l10n/l10n.dart';
import 'core/image_cache.dart';
import 'core/motion.dart';
import 'core/system_bars.dart';
import 'core/theme.dart';
import 'features/discovery/profile_widgets.dart' show cacheZayaPhoto;
import 'core/widgets.dart';
import 'data/models.dart';
import 'data/repository.dart';
import 'features/app/app_update.dart';
import 'features/app/rating_prompt.dart';
import 'features/chat/incoming_calls.dart';
import 'features/home/home_shell.dart';
import 'features/onboarding/onboarding_flow.dart';
import 'features/onboarding/welcome_screen.dart';
import 'features/profile/verification_screen.dart';
import 'features/security/app_lock.dart';
import 'features/security/lock_screen.dart';

/// Fil de découverte partagé entre les onglets Découvrir et Explorer.
class FeedStore extends ChangeNotifier {
  FeedStore(this._repo);
  final ZayaRepository _repo;

  List<DiscoveryProfile> profiles = const <DiscoveryProfile>[];
  LikeQuota? quota;
  String? quickFilter;
  bool loading = false;
  bool loaded = false;
  String? error;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final repository = _repo;
      final filter = quickFilter;
      final feed = repository is QuickDiscoveryRepository
          ? await (repository as QuickDiscoveryRepository).discoveryFeedFiltered(filter)
          : await repository.discoveryFeed();
      final likeQuota = await _repo.likeQuota();
      profiles = feed;
      quota = likeQuota;
      loaded = true;
    } catch (_) {
      error = 'Impossible de charger les profils. Vérifiez votre connexion.';
    }
    loading = false;
    notifyListeners();
  }

  Future<void> setQuickFilter(String? filter) async {
    if (quickFilter == filter) return;
    quickFilter = filter;
    await load();
  }

  void remove(String userId) {
    profiles = profiles.where((p) => p.id != userId).toList();
    notifyListeners();
  }

  /// Remet un profil en tête du fil (retour arrière sur un profil passé, migration 0016).
  void restore(DiscoveryProfile profile) {
    profiles = [profile, ...profiles.where((p) => p.id != profile.id)];
    notifyListeners();
  }

  void setRemaining(int remaining) {
    final current = quota;
    if (current == null) return;
    quota = LikeQuota(limit: current.limit, remaining: remaining, resetsAt: current.resetsAt, unlimited: current.unlimited);
    notifyListeners();
  }

  void reset() {
    profiles = const <DiscoveryProfile>[];
    quota = null;
    quickFilter = null;
    loaded = false;
    loading = false;
    error = null;
  }
}

/// État de session partagé : dépôt de données, profil du membre connecté, compteurs des onglets.
class Session extends ChangeNotifier {
  Session(this.repo) : feed = FeedStore(repo);
  final ZayaRepository repo;
  final FeedStore feed;

  MyProfile? me;
  bool loading = true;

  /// Vrai quand le dernier chargement du profil a échoué alors que la session locale est toujours valide
  /// (réseau coupé). On ne déconnecte PAS : la session reste active, un état « hors ligne » non bloquant est
  /// affiché, et tout se resynchronise au retour du réseau. Faux dès qu'un chargement réussit.
  bool offline = false;

  int likesBadge = 0;
  int unreadBadge = 0;
  int unreadNotificationsBadge = 0;
  List<MatchSummary>? matchesCache;

  /// Réglages publics lus au lancement (app_config) : mise à jour proposée ou obligatoire, demande d'avis.
  UpdateStatus update = const UpdateStatus.none();
  RatingRules ratingRules = const RatingRules();

  /// Durée d'une période de swipes (app_config.swipe_window_hours, 0016).
  int swipeWindowHours = 8;

  /// Réglages publics (`app_config`, lisibles par l'application), gardés pour les interrupteurs de fonctions.
  /// Le serveur reste juge : une fonction coupée y est refusée même si l'application l'ignore encore.
  Map<String, Object?> publicConfigCache = const <String, Object?>{};
  int _photoWarmGeneration = 0;

  /// Le serveur propose-t-il ZAYA 2.0 (migrations 0066 à 0070) ? Tant que ces migrations ne sont pas appliquées en
  /// ligne, leurs interrupteurs sont absents de la configuration publique : l'application masque alors ces blocs
  /// au lieu d'appeler des fonctions qui n'existent pas encore.
  bool get zaya2Ready => publicConfigCache['feature_challenge_enabled'] != null;

  /// Fonction ZAYA 2.0 déclarée active par le serveur (`feature_<nom>_enabled`).
  bool featureOn(String name) => publicConfigCache['feature_${name}_enabled'] == true;

  Future<void> loadAppConfig() async {
    try {
      final config = await repo.publicConfig();
      publicConfigCache = config;
      update = evaluateUpdate(config);
      ratingRules = RatingRules.fromConfig(config);
      final hours = config['swipe_window_hours'];
      if (hours is num && hours > 0) swipeWindowHours = hours.toInt();
      notifyListeners();
    } catch (_) {
      // Hors connexion : rien n'est imposé, nouvel essai au prochain lancement.
    }
  }

  /// Charge les données d'accueil ; les images arrivent progressivement depuis le cache local ou le réseau.
  /// La recherche reste bloquée tant que le service de localisation n'est pas actif (sans lire les coordonnées).
  Future<void> start() async {
    // L'écran d'accueil ne doit pas rester bloqué derrière le fil ou les compteurs réseau.
    // Une requête lente au démarrage est limitée ; le profil sera retenté à la reprise.
    final profileLoad = _loadMe();
    await Future.wait([
      profileLoad.timeout(const Duration(seconds: 8), onTimeout: _keepSessionWhileProfileIsSlow),
      loadAppConfig().timeout(const Duration(seconds: 8), onTimeout: () {}),
    ]);
    final m = me;
    loading = false;
    notifyListeners();
    if (m != null && m.status == 'active') {
      unawaited(_loadInitialHomeData());
    } else {
      feed.reset();
      matchesCache = null;
    }
    _listenSignals();
    _startPresence();
    // Profil arrivé après le délai : compteurs, fil et signaux sont relancés avec le profil frais.
    if (offline) {
      unawaited(profileLoad.then((_) async {
        if (!offline && me != null) await refresh();
      }));
    }
  }

  /// Réseau coupé ou très lent au démarrage (09/12/2026, « l'application se déconnecte quand la connexion se
  /// coupe ») : la requête du profil ne répond pas, elle n'échoue pas. Sans ce repli, le délai de 8 s expirait avec
  /// `me == null` et `offline == false`, et l'accueil affichait l'écran de connexion alors que la session était
  /// toujours valide. On passe en « hors ligne » avec le dernier profil connu ; le chargement continue en fond et
  /// remplace ce profil dès qu'il aboutit.
  Future<void> _keepSessionWhileProfileIsSlow() async {
    if (!repo.isSignedIn || me != null) return;
    offline = true;
    try {
      me = await repo.cachedMyProfile();
    } catch (_) {
      // Sans profil en cache, l'écran de reconnexion garde la session et réessaie seul.
    }
    debugPrint('[réseau] profil trop lent au démarrage, session maintenue hors ligne (me=${me != null ? 'connu' : 'inconnu'})');
  }

  Future<void> refresh() async {
    await _loadMe();
    if (me != null && me!.status == 'active') {
      await _loadInitialHomeData();
    } else {
      feed.reset();
      matchesCache = null;
    }
    loading = false;
    notifyListeners();
    _listenSignals();
    _startPresence();
  }

  Future<void> _loadMe() async {
    try {
      var loaded = repo.isSignedIn ? await repo.loadMyProfile() : null;
      if (loaded?.status == 'draft' && loaded?.verificationStatus == 'not_requested') {
        try {
          // Après une interruption d'inscription, finalise tout profil déjà complet avant d'aiguiller l'écran.
          if (await repo.completeOnboarding() == 'active') loaded = await repo.loadMyProfile();
        } catch (_) {
          // Un profil incomplet reste en brouillon et sera repris dans l'inscription.
        }
      }
      me = loaded;
      offline = false;
      if (loaded != null && const {'banned', 'deleted', 'suspended'}.contains(loaded.status)) {
        pausePresence();
        _stopSignals();
        try {
          await repo.signOut();
        } catch (_) {
          // Le statut bloque l'accès côté serveur même si le téléphone est temporairement hors ligne.
        }
      }
    } catch (_) {
      // Échec du chargement : si la session locale est toujours présente, c'est presque toujours le réseau.
      // On NE déconnecte PAS l'utilisateur (demande du propriétaire) : on garde le profil déjà connu s'il y en
      // a un, et on bascule en état « hors ligne », résorbé au prochain chargement réussi.
      if (repo.isSignedIn) {
        offline = true;
        // Démarrage à froid sans réseau : on rouvre l'application avec le dernier profil connu (cache local)
        // plutôt que de rester bloqué sur un écran de reconnexion. La session reste ouverte.
        if (me == null) {
          try {
            me = await repo.cachedMyProfile();
          } catch (_) {}
        }
        debugPrint('[réseau] profil indisponible, maintien de la session hors ligne (me=${me != null ? 'connu' : 'inconnu'})');
      } else {
        me = null;
        offline = false;
      }
    }
    notifyListeners();
  }

  Future<void> _loadInitialHomeData() async {
    var locationEnabled = false;
    try {
      locationEnabled = await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      // Une plateforme sans plugin de localisation ne lance pas de recherche ni de lecture de position.
    }
    final tasks = <Future<void>>[refreshBadges()];
    if (locationEnabled) tasks.add(feed.load());
    // Livre sans attendre le souhait d'anniversaire ZAYA le jour J (le cron ne couvre pas les inscrits du jour).
    tasks.add(repo.ensureMyBirthdayWish().catchError((_) {}));
    await Future.wait(tasks);
    unawaited(_warmPhotos(_photoWarmGeneration));
  }

  Future<void> refreshDiscovery() async {
    try {
      if (await Geolocator.isLocationServiceEnabled()) await feed.load();
    } catch (_) {
      // Sans service de localisation disponible, aucune recherche n'est lancée.
    }
  }

  /// Précharge par petits lots les photos proches dans le fil. L'ouverture de l'accueil ne les attend pas.
  Future<void> _warmPhotos(int generation) async {
    await Future<void>.delayed(Duration.zero);
    if (generation != _photoWarmGeneration || !repo.isSignedIn) return;
    final paths = <String>[];
    final known = <String>{};
    void add(String? path) {
      if (path != null && path.isNotEmpty && known.add(path)) paths.add(path);
    }

    add(me?.mainPhotoPath);
    for (final profile in feed.profiles.take(8)) {
      add(profile.photoPath);
    }
    for (final match in (matchesCache ?? const <MatchSummary>[]).take(4)) {
      add(match.photoPath);
    }

    try {
      for (var i = 0; i < paths.length; i += 2) {
        if (generation != _photoWarmGeneration || !repo.isSignedIn) return;
        await Future.wait(paths.skip(i).take(2).map((path) => _cachePhoto(path, generation)));
      }
    } catch (_) {
      // Les cartes visibles chargent leur propre image ; une erreur de préchargement ne bloque pas l'application.
    }
  }

  Future<void> _cachePhoto(String path, int generation) async {
    try {
      if (generation != _photoWarmGeneration || !repo.isSignedIn) return;
      final url = repo.cachedPhotoUrl(path) ?? await repo.photoUrl(path);
      if (url == null || generation != _photoWarmGeneration || !repo.isSignedIn) return;
      await cacheZayaPhoto(url, path);
      if (generation != _photoWarmGeneration) {
        await zayaPrivateImageCache.removeFile(zayaPhotoCacheKey(path));
      }
    } catch (_) {
      // L'écran garde son placeholder et la photo sera retentée lors d'une prochaine ouverture.
    }
  }

  // ── Mises à jour instantanées (migration 0055)
  StreamSubscription<String>? _signalSubscription;
  final StreamController<String> _signalEvents = StreamController<String>.broadcast();
  final Set<String> _pendingSignals = <String>{};
  Timer? _signalDebounce;

  /// Signaux reçus en temps réel ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet') :
  /// les écrans de listes (likes, conversations, portefeuille…) peuvent s'y abonner pour se rafraîchir aussitôt.
  Stream<String> get signals => _signalEvents.stream;

  void _listenSignals() {
    if (_signalSubscription != null || me == null || !repo.isSignedIn) return;
    _signalSubscription = repo.watchSignals().listen(_onSignal, onError: (Object _) {});
  }

  void _stopSignals() {
    _signalSubscription?.cancel();
    _signalSubscription = null;
    _signalDebounce?.cancel();
    _pendingSignals.clear();
  }

  void _onSignal(String kind) {
    if (!_signalEvents.isClosed) _signalEvents.add(kind);
    _pendingSignals.add(kind);
    // Plusieurs signaux rapprochés (un match envoie aussi un message…) : un seul rafraîchissement.
    _signalDebounce?.cancel();
    _signalDebounce = Timer(const Duration(milliseconds: 300), _applySignals);
  }

  Future<void> _applySignals() async {
    final kinds = {..._pendingSignals};
    _pendingSignals.clear();
    if (kinds.any(const {'photo', 'premium', 'profile'}.contains)) {
      await _loadMe();
      notifyListeners();
    }
    if (kinds.any(const {'like', 'match', 'message', 'visit', 'premium'}.contains)) await refreshBadges();
    // Premium active ou retire les filtres avancés : le fil est recalculé.
    if (kinds.contains('premium') && feed.loaded) unawaited(refreshDiscovery());
  }

  /// Retour dans l'application : tout ce qui a pu changer pendant l'absence est relu, sans écran de chargement.
  Future<void> resume() async {
    if (me == null || !repo.isSignedIn) return;
    await _checkAccountAccess();
    if (!repo.isSignedIn) return;
    await _loadMe();
    notifyListeners();
    await refreshBadges();
    _listenSignals();
    _startPresence();
  }

  // ── Présence « en ligne » (0070) : un signal d'activité par minute tant que l'application est au premier plan.
  Timer? _presence;

  void _startPresence() {
    if (_presence != null || me == null || !repo.isSignedIn) return;
    unawaited(repo.touchActive());
    _presence = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(() async {
        await _checkAccountAccess();
        if (repo.isSignedIn) await repo.touchActive();
      }());
    });
  }

  Future<void> _checkAccountAccess() async {
    if (!repo.isSignedIn) return;
    try {
      final profile = await repo.loadMyProfile();
      if (profile != null && !const {'banned', 'deleted', 'suspended'}.contains(profile.status)) {
        if (offline) {
          // Le réseau est revenu : le bandeau « hors ligne » disparaît sans attendre une sortie de l'application.
          offline = false;
          me = profile;
          notifyListeners();
          unawaited(refreshBadges());
        } else if (me?.status != profile.status) {
          me = profile;
        }
        return;
      }
      if (profile != null) {
        me = profile;
      } else if (me != null) {
        me!.status = 'deleted';
      }
      pausePresence();
      _stopSignals();
      try {
        await repo.signOut();
      } catch (_) {}
      feed.reset();
      matchesCache = null;
      notifyListeners();
    } catch (_) {
      // Une panne réseau ne doit pas être interprétée comme une suppression de compte.
    }
  }

  /// Application en arrière-plan : plus de signal d'activité, le point vert disparaît au bout de quelques minutes.
  void pausePresence() {
    _presence?.cancel();
    _presence = null;
  }

  @override
  void dispose() {
    pausePresence();
    _stopSignals();
    _signalEvents.close();
    super.dispose();
  }

  /// Met à jour les pastilles des onglets Likes et Messages. Silencieux en cas d'échec réseau.
  Future<void> refreshBadges() async {
    if (!repo.isSignedIn) return;
    try {
      final values = await Future.wait<Object>([
        repo.receivedInterestsCount().then<Object>((value) => value),
        repo.matches().then<Object>((value) => value),
      ]);
      final likes = values[0] as int;
      final matches = values[1] as List<MatchSummary>;
      var notifications = unreadNotificationsBadge;
      try {
        notifications = await repo.unreadNotificationsCount();
      } catch (_) {
        // L'historique des notifications peut ne pas encore être installé sur cet environnement.
      }
      likesBadge = likes;
      matchesCache = matches;
      unreadBadge = matches.fold<int>(0, (sum, m) => sum + m.unread);
      unreadNotificationsBadge = notifications;
      notifyListeners();
    } catch (_) {
      // Les compteurs seront rafraîchis au prochain changement d'onglet.
    }
  }

  Future<void> signOut() async {
    _photoWarmGeneration++;
    pausePresence();
    _stopSignals();
    await repo.signOut();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    try {
      await clearZayaPrivateImageCache();
    } catch (_) {
      // La fermeture de session ne dépend pas du nettoyage du cache local.
    }
    me = null;
    likesBadge = 0;
    unreadBadge = 0;
    unreadNotificationsBadge = 0;
    matchesCache = null;
    feed.reset();
    notifyListeners();
  }

  /// Accès avec abonnement aux changements (à utiliser dans `build`).
  static Session of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_SessionScope>()!.notifier!;

  /// Accès ponctuel sans abonnement (utilisable dans `initState` et les callbacks).
  static Session read(BuildContext context) => context.getInheritedWidgetOfExactType<_SessionScope>()!.notifier!;
}

class _SessionScope extends InheritedNotifier<Session> {
  const _SessionScope({required Session session, required super.child}) : super(notifier: session);
}

/// Observateur de navigation de l'application (RouteAware : un écran apprend que celui du dessus s'est refermé).
final RouteObserver<ModalRoute<Object?>> zRouteObserver = RouteObserver<ModalRoute<Object?>>();

class ZayaApp extends StatefulWidget {
  const ZayaApp({super.key, required this.repository});
  final ZayaRepository repository;

  @override
  State<ZayaApp> createState() => _ZayaAppState();
}

class _ZayaAppState extends State<ZayaApp> with WidgetsBindingObserver {
  late final Session _session = Session(widget.repository);
  // Thèmes construits une seule fois : les reconstruire à chaque changement de langue recalculait toutes les polices.
  late final ThemeData _theme = buildZayaTheme();
  late final ThemeData _darkTheme = buildZayaTheme(dark: true);

  /// Mode sombre du téléphone (01/12/2026) : l'application suit le réglage du système, y compris quand il change
  /// pendant qu'elle est ouverte. Les couleurs ZAYA ([ZColor]) se résolvent au dessin ; pour qu'aucun écran ne
  /// garde d'anciennes couleurs en mémoire, l'interface est reconstruite (retour à l'accueil, données conservées).
  bool _dark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
  int _themeEpoch = 0;
  final LanguageController _language = LanguageController();
  // Permet d'ouvrir l'écran d'appel entrant par-dessus n'importe quel écran (0118).
  // Recréée quand le thème du téléphone change (voir didChangePlatformBrightness).
  GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    IncomingCalls.instance.attach(_session, _navigatorKey);
    _language.restore();
    // Profil, réglages publics, fil, pastilles et premières photos, pendant l'écran de démarrage.
    _session.start();
  }

  @override
  void didChangePlatformBrightness() {
    final dark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    if (dark == _dark) return;
    ZColor.dark = dark;
    SystemChrome.setSystemUIOverlayStyle(zSystemUi);
    setState(() {
      _dark = dark;
      _themeEpoch++;
      _navigatorKey = GlobalKey<NavigatorState>();
    });
    // Les appels entrants s'ouvrent par-dessus le nouveau navigateur.
    IncomingCalls.instance.detach();
    IncomingCalls.instance.attach(_session, _navigatorKey);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _session.resume();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) _session.pausePresence();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    IncomingCalls.instance.detach();
    _session.feed.dispose();
    _session.dispose();
    _language.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LanguageScope(
      controller: _language,
      child: _SessionScope(
        session: _session,
        child: ListenableBuilder(
          listenable: _language,
          builder: (context, _) => MaterialApp(
            key: ValueKey<int>(_themeEpoch),
            title: 'ZAYA',
            navigatorKey: _navigatorKey,
            debugShowCheckedModeBanner: false,
            theme: (ZColor.dark = _dark) ? _darkTheme : _theme,
            locale: _language.locale,
            supportedLocales: const [Locale('fr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            // Permet à un écran de savoir quand celui du dessus se referme (ex. choix du code après l'inscription).
            navigatorObservers: [zRouteObserver],
            home: const _RootGate(),
            // Verrouillage par code PIN, empreinte ou Face ID (CDC V6.4 §22.9), au-dessus de tous les écrans.
            // Rien ne passe sous les boutons du téléphone (01/12/2026, « ne masque pas les boutons ») : l'application
            // s'arrête au-dessus de la barre de navigation, posée sur une bande de la couleur des pages. Avant, la
            // bande était dessinée PAR-DESSUS l'écran et cachait le bas des boutons placés tout en bas (« Acheter les
            // billets »). Les écrans voient une marge basse nulle ; le clavier est corrigé de la hauteur de la bande.
            builder: (context, child) => ListenableBuilder(
              listenable: _session,
              builder: (context, _) {
                // Toutes les tailles de téléphone (03/12/2026) : la taille du texte choisie dans le téléphone est
                // respectée mais bornée (0,85 à 1,3) pour que les écrans ne débordent pas sur les petits modèles.
                final system = MediaQuery.of(context);
                final media = system.copyWith(
                  textScaler: system.textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: 1.3),
                );
                final band = media.viewPadding.bottom;
                Widget app = AppLockGate(
                  signedIn: _session.me != null && _session.me!.status != 'draft',
                  onForgot: () async {
                    await AppLock.instance.disable();
                    await _session.signOut();
                  },
                  child: child ?? const SizedBox.shrink(),
                );
                // Écran large (téléphone pliable ouvert, tablette) : l'application garde sa mise en page de
                // téléphone dans une colonne centrée de 600 au plus, sur le fond des pages.
                const maxWidth = 600.0;
                if (media.size.width > maxWidth + 40) {
                  app = ColoredBox(
                    color: ZColors.sand,
                    child: Center(
                      child: SizedBox(
                        width: maxWidth,
                        child: MediaQuery(
                          data: media.copyWith(size: Size(maxWidth, media.size.height)),
                          child: ClipRect(child: app),
                        ),
                      ),
                    ),
                  );
                }
                if (band <= 0) return MediaQuery(data: media, child: app);
                return Column(
                  children: [
                    Expanded(
                      child: MediaQuery(
                        data: media.copyWith(
                          padding: media.padding.copyWith(bottom: 0),
                          viewPadding: media.viewPadding.copyWith(bottom: 0),
                          viewInsets: media.viewInsets.copyWith(
                            bottom: (media.viewInsets.bottom - band).clamp(0.0, double.infinity),
                          ),
                          systemGestureInsets: media.systemGestureInsets.copyWith(bottom: 0),
                        ),
                        child: app,
                      ),
                    ),
                    SizedBox(
                      height: band,
                      width: double.infinity,
                      child: ValueListenableBuilder<Color?>(
                        valueListenable: zNavBand,
                        builder: (context, color, _) => ColoredBox(color: color ?? ZColors.bg),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Aiguillage : chargement → accueil / inscription → application (ou écran de compte restreint).
class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

/// Sortie du plein écran sans décalage (03/12/2026, « après le load l'écran décale un peu ») : quand on passe du
/// chargement (barre du téléphone cachée) à un écran ordinaire, la barre revient d'abord ; l'écran suivant n'est
/// affiché qu'une fois les marges du téléphone stabilisées (changement de mesures reçu, ou 700 ms au plus). Pendant
/// ce court instant, le chargement reste à l'écran, ancré sur la hauteur de l'écran : rien ne bouge.
class _RootGateState extends State<_RootGate> with WidgetsBindingObserver {
  Widget? _shown;
  bool _waitingBars = false;
  Timer? _barsTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _barsTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Les marges viennent de changer : une petite marge de sécurité, puis l'écran suivant apparaît.
    if (_waitingBars) _settleAfter(const Duration(milliseconds: 120));
  }

  void _settleAfter(Duration delay) {
    _barsTimer?.cancel();
    _barsTimer = Timer(delay, () {
      if (!mounted || !_waitingBars) return;
      if (zNavBand.value == _ReturningMemberLoadingState._bandColor) zNavBand.value = null;
      setState(() => _waitingBars = false);
    });
  }

  static bool _fullScreen(Widget? page) =>
      page is WelcomeScreen || page is _ReturningMemberLoading || page is _OfflineReconnectScreen;

  @override
  Widget build(BuildContext context) {
    // Le premier écran a pris sa propre prise plein écran s'il en a besoin : celle du démarrage peut être rendue.
    ZSystemBars.releaseStartup();
    final session = Session.of(context);
    final Widget page;
    if (session.loading) {
      page = session.repo.isSignedIn ? const _ReturningMemberLoading() : const WelcomeScreen();
    } else if (session.update.level == UpdateLevel.required) {
      page = RequiredUpdateScreen(status: session.update);
    } else {
      final me = session.me;
      if (me == null) {
        // Session locale valide mais profil injoignable (réseau) : on ne renvoie PAS vers l'accueil/connexion ;
        // un écran de reconnexion garde la session et réessaie dès que le réseau revient.
        page = (session.offline && session.repo.isSignedIn)
            ? const _OfflineReconnectScreen()
            : const WelcomeScreen();
      } else if (me.status == 'draft' && me.verificationStatus != 'not_requested') {
        page = const VerificationScreen(requiredAtSignup: true);
      } else if (me.status == 'draft') {
        page = const OnboardingFlow();
      } else if (me.status == 'suspended' || me.status == 'banned' || me.status == 'deleted') {
        page = _RestrictedAccount(status: me.status);
      } else {
        page = const HomeShell();
      }
    }
    // Écran ordinaire : les barres du téléphone reviennent tout de suite (voir ZSystemBars.releaseAll). Si elles
    // étaient cachées, le plein écran précédent reste affiché le temps que les marges se stabilisent.
    if (!_fullScreen(page)) {
      final wasImmersive = ZSystemBars.immersive;
      ZSystemBars.releaseAll();
      if (wasImmersive && _fullScreen(_shown) && !_waitingBars) {
        _waitingBars = true;
        _settleAfter(const Duration(milliseconds: 700));
      }
    }
    final Widget visible;
    if (_waitingBars && _fullScreen(_shown) && !_fullScreen(page)) {
      visible = _shown!;
    } else {
      _waitingBars = false;
      visible = page;
      _shown = page;
    }
    // Fondu enchaîné : l'ancien écran s'efface d'abord, le nouveau n'apparaît qu'ensuite, une fois les marges du
    // téléphone stabilisées. Plus de décalage visible à l'ouverture.
    final switcher = AnimatedSwitcher(
      duration: ZMotion.of(context, const Duration(milliseconds: 360)),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0.4, 1, curve: Curves.easeOut),
        ),
        child: child,
      ),
      child: KeyedSubtree(key: ValueKey<Type>(visible.runtimeType), child: visible),
    );
    // Profil déjà connu mais réseau coupé : un bandeau « hors ligne » flotte au-dessus, sans rien bloquer ni
    // décaler. Il disparaît dès que la connexion revient (voir Session.offline).
    if (!session.offline || session.me == null || _fullScreen(page)) return switcher;
    return Stack(
      children: [
        Positioned.fill(child: switcher),
        const Positioned(top: 0, left: 0, right: 0, child: _OfflineBanner()),
      ],
    );
  }
}

/// Chargement de reprise pour un membre dont la session est déjà présente sur le téléphone.
class _ReturningMemberLoading extends StatefulWidget {
  const _ReturningMemberLoading();

  @override
  State<_ReturningMemberLoading> createState() => _ReturningMemberLoadingState();
}

class _ReturningMemberLoadingState extends State<_ReturningMemberLoading> {
  static const _bandColor = ZColors.bg;

  @override
  void initState() {
    super.initState();
    ZSystemBars.hold();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) zNavBand.value = _bandColor;
    });
  }

  @override
  void dispose() {
    ZSystemBars.release();
    if (zNavBand.value == _bandColor) zNavBand.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: ZColors.bg,
    body: ZayaSplash(),
  );
}

/// Écran de démarrage de marque, volontairement calme et statique (aucune animation qui pourrait donner
/// l'impression d'un clignotement) : petit logo centré, nom, et la signature « by Nexa Group » en bas.
/// Fond identique au splash natif (blanc) pour une transition sans rupture. Aucune donnée codée en dur.
class ZayaSplash extends StatelessWidget {
  const ZayaSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ZayaLogo(size: 54, variant: ZayaLogoVariant.pinkHeart),
              const SizedBox(height: 14),
              Text(
                'Zaya',
                style: GoogleFonts.sora(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: ZColors.ink,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 28 + MediaQuery.paddingOf(context).bottom,
          child: Text(
            'by Nexa Group',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w500, color: ZColors.subtle, letterSpacing: 0.3),
          ),
        ),
      ],
    );
  }
}
/// Session locale valide mais profil injoignable (réseau coupé au lancement). On garde la session : cet écran
/// réessaie seul à intervalles réguliers et dès que l'application revient au premier plan. Dès qu'un chargement
/// réussit, Session.me se remplit et l'écran racine bascule vers l'accueil, sans jamais repasser par la connexion.
class _OfflineReconnectScreen extends StatefulWidget {
  const _OfflineReconnectScreen();

  @override
  State<_OfflineReconnectScreen> createState() => _OfflineReconnectScreenState();
}

class _OfflineReconnectScreenState extends State<_OfflineReconnectScreen> with WidgetsBindingObserver {
  Timer? _retry;
  bool _trying = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _retry = Timer.periodic(const Duration(seconds: 6), (_) => _attempt());
  }

  @override
  void dispose() {
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _attempt();
  }

  Future<void> _attempt() async {
    if (_trying || !mounted) return;
    _trying = true;
    try {
      await Session.read(context).refresh();
    } catch (_) {
      // Toujours hors ligne : l'écran reste, le prochain essai suit.
    } finally {
      _trying = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ZColors.bg,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Spacer(),
            const ZayaLogo(size: 72, variant: ZayaLogoVariant.pinkHeart),
            const SizedBox(height: 24),
            const Icon(Icons.wifi_off_rounded, size: 30, color: ZColors.muted),
            const SizedBox(height: 14),
            Text(
              'Vous êtes hors ligne',
              style: GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.w700, color: ZColors.ink),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Votre session reste active. Dès que la connexion revient, tout se recharge automatiquement — '
              'inutile de vous reconnecter.',
              style: GoogleFonts.inter(fontSize: 14, height: 1.45, color: ZColors.muted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 200,
              child: FilledButton.icon(
                onPressed: _attempt,
                style: FilledButton.styleFrom(backgroundColor: ZColors.brand, foregroundColor: Colors.white),
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text('Réessayer'),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => Session.read(context).signOut(),
              child: Text('Se déconnecter', style: GoogleFonts.inter(color: ZColors.muted)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Bandeau « hors ligne » non bloquant, posé en haut de l'écran sans décaler le contenu : informe sans gêner.
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        color: ZColors.ink.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 16, color: Colors.white),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Hors ligne — reconnexion automatique…',
                  style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Compte suspendu ou banni : explication claire, recours possible, déconnexion.
class _RestrictedAccount extends StatelessWidget {
  const _RestrictedAccount({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final suspended = status == 'suspended';
    final banned = status == 'banned';
    return Scaffold(
      body: SafeArea(
        child: FillOrScroll(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline, size: 56, color: ZColors.danger),
              const SizedBox(height: 20),
              Text(
                suspended
                    ? 'Compte suspendu'
                    : banned
                    ? 'Compte banni'
                    : 'Compte fermé',
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                suspended
                    ? 'Votre compte est temporairement suspendu à la suite d’un examen de modération. '
                          'Vous pouvez demander un réexamen auprès de l’assistance ZAYA.'
                    : banned
                    ? 'Votre compte a été banni après plusieurs violations consécutives des règles de messagerie. '
                          'Vous pouvez demander un réexamen auprès de l’assistance ZAYA.'
                    : 'Ce compte n’est plus accessible. Si vous pensez qu’il s’agit d’une erreur, '
                          'vous pouvez demander un réexamen auprès de l’assistance ZAYA.',
                style: Theme.of(context).textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              OutlinedButton(onPressed: () => Session.read(context).signOut(), child: const Text('Se déconnecter')),
            ],
          ),
        ),
      ),
    );
  }
}
