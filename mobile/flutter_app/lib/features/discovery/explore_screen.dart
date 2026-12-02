import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../events/event_screens.dart';
import '../home/top_actions.dart';
import '../likes/likes_screen.dart';
import 'for_you_tab.dart';

/// Accueil (cahier des charges « Affinités », 02/12/2026 ; ancien Explorer) : recommandations personnelles
/// (« Pour toi »), événements publiés et historique des likes envoyés. Messages et Notifications en haut.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key, required this.onDiscover, this.reloadToken = 0});

  final VoidCallback onDiscover;
  final int reloadToken;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: Text(
          'Accueil',
          style: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
        actions: const [ZTopActions(), SizedBox(width: 4)],
        bottom: TabBar(
          isScrollable: false,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          tabs: [
            Tab(text: context.s.exploreTabForYou),
            Tab(text: context.s.exploreTabEvents),
            const Tab(text: 'Historique'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          ForYouTab(onDiscover: onDiscover, reloadToken: reloadToken),
          const EventsTab(),
          // Likes envoyés, du plus récent au plus ancien (annulation d'un like : étape serveur suivante).
          SentLikesTab(onDiscover: onDiscover),
        ],
      ),
    ),
  );
}
