import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/theme.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/like_actions.dart';
import '../discovery/profile_widgets.dart';
import '../premium/premium_screens.dart';

/// Visiteurs récents visibles seulement avec Premium et lorsque leur réglage de discrétion le permet.
class ProfileVisitorsScreen extends StatefulWidget {
  const ProfileVisitorsScreen({super.key});

  @override
  State<ProfileVisitorsScreen> createState() => _ProfileVisitorsScreenState();
}

class _ProfileVisitorsScreenState extends State<ProfileVisitorsScreen> {
  late Future<List<ProfileVisitor>> _visitors = Session.read(context).repo.profileVisitors();

  void _reload() => setState(() => _visitors = Session.read(context).repo.profileVisitors());

  @override
  Widget build(BuildContext context) {
    final premium = Session.of(context).me?.isPremium == true;
    return Scaffold(
      appBar: AppBar(title: Text(context.s.profileVisitorsTitle)),
      body: premium
          ? FutureBuilder<List<ProfileVisitor>>(
              future: _visitors,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return EmptyState(
                    icon: Icons.wifi_off,
                    title: context.s.loadError,
                    message: '',
                    action: OutlinedButton(onPressed: _reload, child: Text(context.s.retry)),
                  );
                }
                final visitors = snap.data ?? const <ProfileVisitor>[];
                if (visitors.isEmpty) {
                  return EmptyState(
                    icon: Icons.visibility_outlined,
                    title: context.s.profileVisitorsEmptyTitle,
                    message: context.s.profileVisitorsEmptyBody,
                  );
                }
                return RefreshIndicator(
                  color: ZColors.primary,
                  onRefresh: () async => _reload(),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: visitors.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final visitor = visitors[index];
                      final p = visitor.profile;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        leading: RemoteAvatar(name: p.displayName, photoPath: p.photoPath, size: 48),
                        title: Text(p.displayName, style: Theme.of(context).textTheme.titleSmall),
                        subtitle: Text(context.s.profileVisitorViewedAt(formatDate(visitor.viewedAt))),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await openProfileWithActions(context, p, heroTag: 'visitor-${p.id}');
                          if (mounted) _reload();
                        },
                      );
                    },
                  ),
                );
              },
            )
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.workspace_premium_outlined, size: 48, color: ZColors.premium),
                  const SizedBox(height: 12),
                  Text(context.s.profileVisitorsPremiumTitle,
                      textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(context.s.profileVisitorsPremiumBody, textAlign: TextAlign.center),
                  const SizedBox(height: 18),
                  GradientButton(
                    label: context.s.profileVisitorsPremiumButton,
                    icon: Icons.workspace_premium_outlined,
                    onPressed: () => Navigator.of(context).push(zRoute<void>(const PremiumScreen())),
                  ),
                ]),
              ),
            ),
    );
  }
}
