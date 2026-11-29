import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/profile_widgets.dart';

class ProfilePhotoModerationScreen extends StatefulWidget {
  const ProfilePhotoModerationScreen({super.key});

  @override
  State<ProfilePhotoModerationScreen> createState() => _ProfilePhotoModerationScreenState();
}

class _ProfilePhotoModerationScreenState extends State<ProfilePhotoModerationScreen> {
  late Future<List<ProfilePhotoReview>> _pending = Session.read(context).repo.pendingProfilePhotos();
  final Set<String> _busy = <String>{};

  Future<void> _reload() async {
    final future = Session.read(context).repo.pendingProfilePhotos();
    setState(() => _pending = future);
    try {
      await future;
    } catch (_) {}
  }

  Future<String?> _rejectReason() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(dialogContext.s.profilePhotoReject),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 240,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: dialogContext.s.profilePhotoRejectReason),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(dialogContext.s.cancel)),
            FilledButton(
              onPressed: () {
                final reason = controller.text.trim();
                if (reason.isNotEmpty) Navigator.pop(dialogContext, reason);
              },
              child: Text(dialogContext.s.profilePhotoReject),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _decide(ProfilePhotoReview photo, {required bool approve}) async {
    final reason = approve ? null : await _rejectReason();
    if (!approve && (reason == null || reason.trim().isEmpty)) return;
    setState(() => _busy.add(photo.id));
    try {
      await Session.read(context).repo.moderateProfilePhoto(photo.id, approve: approve, reason: reason);
      if (!mounted) return;
      showZayaSnack(context, approve ? context.s.profilePhotoApprove : context.s.profilePhotoReject);
      await _reload();
    } catch (error) {
      if (mounted) showZayaSnack(context, friendlyError(error), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(photo.id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.s.profilePhotoModerationTitle)),
        body: FutureBuilder<List<ProfilePhotoReview>>(
          future: _pending,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return EmptyState(
                icon: Icons.wifi_off_rounded,
                title: context.s.loadError,
                message: friendlyError(snapshot.error!),
                action: OutlinedButton(onPressed: _reload, child: Text(context.s.retry)),
              );
            }
            final photos = snapshot.data ?? const <ProfilePhotoReview>[];
            if (photos.isEmpty) {
              return EmptyState(
                icon: Icons.verified_user_outlined,
                title: context.s.profilePhotoModerationEmpty,
                message: '',
              );
            }
            return RefreshIndicator(
              color: ZColors.brand,
              onRefresh: _reload,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: photos.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final photo = photos[index];
                  final busy = _busy.contains(photo.id);
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SizedBox(
                        height: 280,
                        child: ProfilePhotoView(name: photo.displayName, photoPath: photo.path, initialSize: 64),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(photo.displayName, style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 4),
                          Text(context.s.profilePhotoModerationSubtitle,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.muted)),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: busy ? null : () => _decide(photo, approve: false),
                                icon: const Icon(Icons.close_rounded),
                                label: Text(context.s.profilePhotoReject),
                                style: OutlinedButton.styleFrom(foregroundColor: ZColors.danger),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: busy ? null : () => _decide(photo, approve: true),
                                icon: busy
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.check_rounded),
                                label: Text(context.s.profilePhotoApprove),
                              ),
                            ),
                          ]),
                        ]),
                      ),
                    ]),
                  );
                },
              ),
            );
          },
        ),
      );
}
