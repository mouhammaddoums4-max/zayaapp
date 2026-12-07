import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/notifications/push_notifications.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'notifications_service.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key, required this.service});
  final NotificationsService service;

  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> {
  late Future<NotificationPreferences> _future = widget.service.preferences();
  late Future<bool?> _permission = PushNotifications.notificationPermissionAllowed();
  bool _saving = false;

  Future<void> _change(NotificationPreferences current, String? category, bool value) async {
    final before = current;
    final categories = Map<String, bool>.from(current.categories);
    if (category != null) categories[category] = value;
    final next = current.copyWith(pushEnabled: category == null ? value : null, categories: categories);
    setState(() {
      _saving = true;
      _future = Future.value(next);
    });
    try {
      await widget.service.savePreferences(next);
      if (mounted) showZayaSnack(context, context.s.notifPreferencesSaved);
    } catch (_) {
      if (mounted) {
        setState(() => _future = Future.value(before));
        showZayaSnack(context, context.s.notifPreferencesFailed, error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.s.notifSettingsTitle)),
        body: FutureBuilder<NotificationPreferences>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError || snapshot.data == null) {
              return EmptyState(
                icon: Icons.wifi_off_rounded,
                title: context.s.loadError,
                message: '',
                action: OutlinedButton(
                    onPressed: () => setState(() => _future = widget.service.preferences()),
                    child: Text(context.s.retry)),
              );
            }
            final preferences = snapshot.data!;
            final s = context.s;
            return ListView(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 28 + MediaQuery.paddingOf(context).bottom),
              children: [
                Text(s.notifSettingsDescription, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 14),
                FutureBuilder<bool?>(
                  future: _permission,
                  builder: (context, permission) => permission.data == false
                      ? Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: ZColors.primarySoft,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(s.notifPushDisabledHint, style: Theme.of(context).textTheme.bodyMedium),
                            TextButton.icon(
                              onPressed: () async {
                                final enabled = await PushNotifications.requestPermissionFromUser();
                                if (enabled != true) await Geolocator.openAppSettings();
                                if (mounted)
                                  setState(() => _permission = PushNotifications.notificationPermissionAllowed());
                              },
                              icon: const Icon(Icons.notifications_active_outlined, size: 18),
                              label: Text(s.notifPermissionAction),
                            ),
                          ]),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 12),
                _PreferenceCard(
                  children: [
                    _PreferenceSwitch(
                      title: s.notifPushEnabled,
                      value: preferences.pushEnabled,
                      enabled: !_saving,
                      onChanged: (value) => unawaited(_change(preferences, null, value)),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SectionHeading(title: s.notifTitle),
                _PreferenceCard(
                  children: [
                    _PreferenceSwitch(
                        title: s.notifCategoryMessages,
                        value: preferences.categories['message']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'message', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryMatches,
                        value: preferences.categories['match']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'match', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryLikes,
                        value: preferences.categories['like']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'like', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryVisits,
                        value: preferences.categories['visit']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'visit', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryPremium,
                        value: preferences.categories['premium']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'premium', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryVerification,
                        value: preferences.categories['verification']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'verification', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryBirthdays,
                        value: preferences.categories['birthday']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'birthday', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryFlowers,
                        value: preferences.categories['flower']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'flower', v))),
                    _PreferenceSwitch(
                        title: s.notifCategoryCalls,
                        value: preferences.categories['call']!,
                        enabled: preferences.pushEnabled && !_saving,
                        onChanged: (v) => unawaited(_change(preferences, 'call', v))),
                  ],
                ),
                if (_saving) ...[
                  const SizedBox(height: 14),
                  const Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                ],
              ],
            );
          },
        ),
      );
}

class _PreferenceCard extends StatelessWidget {
  const _PreferenceCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1) const Divider(height: 1, indent: 16, endIndent: 16),
          ]
        ]),
      );
}

class _PreferenceSwitch extends StatelessWidget {
  const _PreferenceSwitch({required this.title, required this.value, required this.enabled, required this.onChanged});
  final String title;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        activeTrackColor: ZColors.primary,
        title: Text(title, style: Theme.of(context).textTheme.bodyLarge),
        value: value,
        onChanged: enabled ? onChanged : null,
      );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      );
}
