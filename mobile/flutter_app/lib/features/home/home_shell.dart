import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/tab_bar.dart';
import '../../core/theme.dart';
import '../../core/zaya_icons.dart';
import '../../core/widgets.dart';
import '../app/app_update.dart';
import '../app/rating_prompt.dart';
import '../auth/pin_screens.dart';
import '../chat/conversations_screen.dart';
import '../chat/chat_screen.dart';
import '../community/community_screen.dart';
import '../events/event_screens.dart';
import '../discovery/discovery_screen.dart';
import '../discovery/explore_screen.dart';
import '../discovery/profile_widgets.dart';
import '../mystery/mystery_box_screen.dart';
import '../mystery/mystery_box_service.dart';
import '../profile/profile_screen.dart';
import '../profile/profile_visitors_screen.dart';
import '../profile/verification_screen.dart';
import '../likes/likes_screen.dart';
import '../notifications/notifications_screen.dart';
import '../notifications/notifications_service.dart';
import '../premium/premium_screens.dart';

/// Navigation principale : Découvrir · Explorer · Messages · Communauté · Profil (décision C16).
/// Les likes reçus sont en tête de Messages, dans « Nouveaux matchs ». Le changement d'onglet est instantané, comme dans les grandes
/// applications (l'ancien fondu faisait clignoter l'écran) ; l'état de chaque onglet est conservé.
/// Retour dans l'application après une absence : tout est actualisé et l'onglet Mariage s'affiche (demande du
/// propriétaire, 26/11/2026), sauf si un écran est ouvert par-dessus (une conversation, par exemple).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with RouteAware, WidgetsBindingObserver {
  static const _exploreTab = 1;
  static const _messagesTab = 2;
  static const _communityTab = 3;

  /// Absence au-delà de laquelle le retour dans l'application ramène sur Mariage, actualisé. En dessous (simple
  /// aller-retour vers une autre application), le membre retrouve l'écran tel qu'il l'avait laissé.
  static const _freshOpenAfter = Duration(seconds: 45);

  int _index = 0;
  // Un onglet n'est construit (et ne charge ses données) qu'à sa première visite.
  final Set<int> _visited = <int>{0};
  int _messagesReload = 0;
  DateTime? _backgroundSince;
  final RatingPrompter _rating = RatingPrompter();
  static const _updateDismissedKey = 'zaya_update_dismissed';
  static const _mysteryShownKey = 'zaya_mystery_box_shown';
  static const _chatBubbleChannel = MethodChannel('com.zaya.app.zaya/chat_bubbles');
  String? _lastBubbleMatch;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _backgroundSince ??= DateTime.now();
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final since = _backgroundSince;
    _backgroundSince = null;
    if (since == null || DateTime.now().difference(since) < _freshOpenAfter || !mounted) return;
    // Session.resume (app.dart) relit déjà le profil et les pastilles ; ici : le fil Mariage et la messagerie.
    final session = Session.read(context);
    if (session.feed.loaded) unawaited(session.refreshDiscovery());
    if (_visited.contains(_messagesTab)) setState(() => _messagesReload++);
    if ((ModalRoute.of(context)?.isCurrent ?? false) && _index != 0) _select(0, silent: true);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RatingPrompter.recordSession();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_installChatBubbleHandler());
      // D'abord le code de connexion (compte sans code), puis la mise à jour et la boîte mystère.
      _ensurePin().whenComplete(() {
        if (!mounted) return;
        _offerUpdate().whenComplete(() {
          if (mounted) _offerMysteryBox();
        });
      });
    });
  }

  Future<void> _installChatBubbleHandler() async {
    _chatBubbleChannel.setMethodCallHandler((call) async {
      if (call.method == 'openChat' && call.arguments is Map) {
        final id = (call.arguments as Map)['match_id'];
        if (id is String) await _openChatFromBubble(id);
      } else if (call.method == 'openNotification' && call.arguments is Map) {
        await _openNotificationFromPush(Map<String, dynamic>.from(call.arguments as Map));
      }
    });
    try {
      final notification = await _chatBubbleChannel.invokeMapMethod<String, dynamic>('getPendingNotification');
      if (notification != null) await _openNotificationFromPush(notification);
      if (notification == null) {
        final legacyBubble = await _chatBubbleChannel.invokeMapMethod<String, dynamic>('getPendingChat');
        final id = legacyBubble?['match_id'];
        if (id is String) await _openChatFromBubble(id);
      }
    } catch (_) {
      // Les versions sans prise en charge des bulles restent sur les notifications Android classiques.
    }
  }

  Future<void> _openNotificationFromPush(Map<String, dynamic> payload) async {
    if (!mounted) return;
    final kind = payload['kind'] as String?;
    final matchId = payload['match_id'] as String?;
    final notificationId = payload['notification_id'] as String?;
    if (notificationId != null && kind != null) {
      try {
        final session = Session.read(context);
        await NotificationsService.forRepository(
          session.repo,
        ).markRead(NotificationItem(id: notificationId, kind: kind, count: 1, at: DateTime.now()));
        await session.refreshBadges();
      } catch (_) {
        // La destination reste prioritaire si l'historique est temporairement indisponible.
      }
    }
    if ((kind == 'message' || kind == 'match') && matchId != null) {
      await _openChatFromBubble(matchId);
      return;
    }
    switch (kind) {
      case 'like':
        final navigator = Navigator.of(context);
        await navigator.push(
          zRoute<void>(
            LikesScreen(
              onDiscover: () {
                navigator.pop();
                _select(_exploreTab);
              },
            ),
          ),
        );
        return;
      case 'visit':
        await Navigator.of(context).push(zRoute<void>(const ProfileVisitorsScreen()));
        return;
      case 'premium':
        await Navigator.of(context).push(zRoute<void>(const PremiumScreen()));
        return;
      case 'verification':
        await Navigator.of(context).push(zRoute<void>(const VerificationScreen()));
        return;
      case 'community':
        await Navigator.of(context).push(zRoute<void>(const CommunityScreen()));
        return;
      case 'event':
        await Navigator.of(context).push(
          zRoute<void>(
            Scaffold(
              appBar: AppBar(title: Text(context.s.eventCategoryAll)),
              body: const EventsTab(),
            ),
          ),
        );
        return;
      default:
        await Navigator.of(context).push(zRoute<void>(const NotificationsScreen()));
        return;
    }
  }

  Future<void> _openChatFromBubble(String matchId) async {
    if (!mounted || _lastBubbleMatch == matchId) return;
    _lastBubbleMatch = matchId;
    try {
      final matches = await Session.read(context).repo.matches();
      final match = matches.where((item) => item.matchId == matchId).firstOrNull;
      if (match != null && mounted) {
        await Navigator.of(context).push(zRoute<void>(ChatScreen(match: match)));
      }
    } catch (_) {
      // Un match terminé ou retiré n'ouvre pas une conversation devenue indisponible.
    } finally {
      _lastBubbleMatch = null;
    }
  }

  /// Connexion par code (0071) : un compte sans code (inscription, ancien compte connecté par SMS) choisit son
  /// code tout de suite ; l'écran ne peut pas être fermé sans l'avoir fait. Sans la migration côté serveur,
  /// rien n'est demandé.
  Future<void> _ensurePin() async {
    try {
      final status = await Session.read(context).repo.myPinStatus();
      if (!mounted || status.hasPin) return;
      // Un autre écran est au-dessus (fin d'inscription…) : le choix du code attend qu'il se referme (didPopNext).
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
        _pinPending = true;
        return;
      }
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const PinSetupScreen(mode: PinSetupMode.create, forced: true)));
    } catch (_) {
      // Serveur sans la connexion par code, ou réseau indisponible : redemandé au prochain lancement.
    }
  }

  /// Choix du code en attente : un écran couvrait l'accueil au moment de la vérification.
  bool _pinPending = false;
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && !identical(route, _route)) {
      if (_route != null) zRouteObserver.unsubscribe(this);
      _route = route;
      zRouteObserver.subscribe(this, route);
    }
  }

  /// L'écran du dessus vient de se refermer : la page d'accueil est de nouveau visible.
  @override
  void didPopNext() {
    if (!_pinPending) return;
    _pinPending = false;
    unawaited(_ensurePin());
  }

  /// Boîte mystère de bienvenue (0033) : présentée automatiquement une seule fois, si le serveur la déclare disponible.
  /// Ensuite, elle reste accessible depuis « Mon portefeuille » tant qu'elle n'est pas ouverte.
  Future<void> _offerMysteryBox() async {
    final service = MysteryBoxService.forRepository(Session.read(context).repo);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_mysteryShownKey) == true) return;
      final st = await service.status();
      if (!st.available || !mounted) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      await prefs.setBool(_mysteryShownKey, true);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MysteryBoxScreen(service: service, initial: st),
        ),
      );
    } catch (_) {
      // Sans réseau : proposée au prochain lancement.
    }
  }

  /// Mise à jour disponible (non obligatoire) : proposée une seule fois par version.
  Future<void> _offerUpdate() async {
    final status = Session.read(context).update;
    if (status.level != UpdateLevel.available) return;
    // Pas par-dessus un autre écran (fin d'inscription…) : ce sera proposé au prochain lancement.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_updateDismissedKey) == status.latest || !mounted) return;
      await prefs.setString(_updateDismissedKey, status.latest);
    } catch (_) {
      return;
    }
    if (mounted) await showUpdateAvailableDialog(context, status);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    zRouteObserver.unsubscribe(this);
    super.dispose();
  }

  void _select(int index, {bool silent = false}) {
    if (index == _index) return;
    if (!silent) HapticFeedback.selectionClick();
    ZMotion.markScreenChange();
    setState(() {
      _index = index;
      _visited.add(index);
      // Messages se recharge à chaque visite pour rester à jour.
      if (index == _messagesTab) _messagesReload++;
    });
    final session = Session.read(context);
    session.refreshBadges();
    // Changement d'onglet = moment calme : la demande d'avis éventuelle n'interrompt aucune action.
    if (!silent) _rating.maybeAsk(session.ratingRules);
  }

  // Un onglet caché ne fait plus tourner ses animations (squelettes, rebonds…) : moins de travail, batterie préservée.
  Widget _lazy(int index, Widget child) =>
      _visited.contains(index) ? TickerMode(enabled: index == _index, child: child) : const SizedBox.shrink();

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    return Scaffold(
      body: Column(
        children: [
          if (session.me?.isReadOnlyPreview == true)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: InfoBanner(
                icon: Icons.hourglass_top,
                text:
                    'Aperçu en lecture seule pendant la revue des photos. Les profils approuvés restent consultables ; '
                    'vos photos sont masquées et les likes, fleurs, publications et autres interactions sont bloqués '
                    'jusqu’à la validation complète.',
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: [
                _lazy(0, const DiscoveryScreen()),
                _lazy(_exploreTab, ExploreScreen(onDiscover: () => _select(0))),
                _lazy(
                  _messagesTab,
                  ConversationsScreen(key: ValueKey<String>('messages-$_messagesReload'), onDiscover: () => _select(0)),
                ),
                _lazy(_communityTab, const CommunityScreen()),
                _lazy(4, const ProfileScreen()),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: ZayaTabBar(
        index: _index,
        onChanged: _select,
        badges: <int, int>{_exploreTab: session.likesBadge, _messagesTab: session.unreadBadge},
        items: [
          ZTabItem(
            label: 'Mariage',
            builder: (on, color) => ZIcon(ZGlyph.ring, filled: on, color: color),
          ),
          ZTabItem(
            label: 'Explorer',
            builder: (on, color) => ZIcon(ZGlyph.hearts, filled: on, color: color),
          ),
          ZTabItem(
            label: 'Messages',
            builder: (on, color) => ZIcon(ZGlyph.chat, filled: on, color: color),
          ),
          const ZTabItem(icon: Icons.groups_outlined, activeIcon: Icons.groups, label: 'Communauté'),
          // Ma photo de profil, entourée d'un trait foncé quand l'onglet est ouvert (à défaut de photo : mon
          // initiale). Taille fixe : l'avatar ne grossit pas, la barre ne bouge pas.
          ZTabItem(
            label: 'Profil',
            builder: (on, color) => Container(
              padding: const EdgeInsets.all(1.6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: on ? ZColors.ink : Colors.transparent, width: 1.8),
              ),
              child: RemoteAvatar(name: session.me?.displayName ?? '', photoPath: session.me?.mainPhotoPath, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}
