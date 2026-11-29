import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../events/event_screens.dart';
import 'for_you_tab.dart';

/// Explorer regroupe les recommandations personnelles et les événements publiés.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key, required this.onDiscover});

  final VoidCallback onDiscover;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Explorer'),
            bottom: TabBar(
              isScrollable: false,
              tabs: [
                Tab(text: context.s.exploreTabForYou),
                Tab(text: context.s.exploreTabEvents),
              ],
            ),
          ),
          body: TabBarView(children: [
            ForYouTab(onDiscover: onDiscover),
            const EventsTab(),
          ]),
        ),
      );
}
