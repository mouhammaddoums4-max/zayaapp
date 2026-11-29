import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../auth/pin_screens.dart';

class ConnectedDevicesScreen extends StatefulWidget {
  const ConnectedDevicesScreen({super.key});

  @override
  State<ConnectedDevicesScreen> createState() => _ConnectedDevicesScreenState();
}

class _ConnectedDevicesScreenState extends State<ConnectedDevicesScreen> {
  late Future<List<AuthDeviceSession>> _sessions = Session.read(context).repo.authDeviceSessions();
  bool _revoking = false;
  bool _updatingPresence = true;
  String? _presenceMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateCurrentPresence();
    });
  }

  void _reload() => setState(() => _sessions = Session.read(context).repo.authDeviceSessions());

  Future<void> _refresh() async {
    final next = Session.read(context).repo.authDeviceSessions();
    setState(() => _sessions = next);
    try {
      await next;
    } catch (_) {}
  }

  Future<String> _deviceLabel() async {
    final plugin = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final info = await plugin.androidInfo;
      final brand = _titleCase(info.brand.trim());
      final model = info.model.trim();
      final readableModel = model.isNotEmpty &&
          model.contains(' ') &&
          !RegExp(r'^[A-Z0-9._-]+$').hasMatch(model);
      return [if (brand.isNotEmpty) brand, if (readableModel) model, 'Android'].join(' · ');
    }
    if (Platform.isIOS) {
      final info = await plugin.iosInfo;
      final model = info.model.toLowerCase().contains('ipad') ? 'iPad' : 'iPhone';
      return '$model · iOS';
    }
    return Platform.operatingSystem;
  }

  String _titleCase(String value) => value
      .split(RegExp(r'[\s_-]+'))
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}')
      .join(' ');

  Future<String?> _currentCity() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _presenceMessage = context.s.securityLocationGpsOff;
      return null;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      _presenceMessage = context.s.securityLocationPermissionDenied;
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
        timeLimit: Duration(seconds: 15),
      ),
    );
    final placemarks = await Geocoding().placemarkFromCoordinates(position.latitude, position.longitude);
    if (placemarks.isEmpty) return null;
    final place = placemarks.first;
    final city = [place.locality, place.subAdministrativeArea, place.administrativeArea]
        .map((value) => value?.trim() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (city.isEmpty) return null;
    final country = place.country?.trim() ?? '';
    return country.isEmpty ? city : '$city, $country';
  }

  Future<void> _updateCurrentPresence() async {
    if (!mounted) return;
    final repo = Session.read(context).repo;
    if (repo.isDemo) {
      setState(() {
        _updatingPresence = false;
        _presenceMessage = null;
      });
      return;
    }
    setState(() {
      _updatingPresence = true;
      _presenceMessage = context.s.securityLocationUpdating;
    });
    String deviceLabel = Platform.isIOS ? 'iPhone · iOS' : 'Android';
    String? city;
    try {
      deviceLabel = await _deviceLabel();
    } catch (_) {}
    try {
      city = await _currentCity();
      if (city == null && _presenceMessage == context.s.securityLocationUpdating) {
        _presenceMessage = context.s.securityLocationUnavailable;
      }
    } catch (_) {
      _presenceMessage = context.s.securityLocationUnavailable;
    }
    try {
      await repo.updateMyDevicePresence(deviceLabel: deviceLabel, city: city);
      if (!mounted) return;
      setState(() {
        _sessions = repo.authDeviceSessions();
        _updatingPresence = false;
        if (city != null) _presenceMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _updatingPresence = false;
        _presenceMessage = context.s.securityPresenceServerFailed;
      });
    }
  }

  Future<void> _revokeOtherDevices() async {
    final s = context.s;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.securityRevokeConfirmTitle),
        content: Text(s.securityRevokeConfirmBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(s.securityRevokeOthers)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _revoking = true);
    try {
      await Session.read(context).repo.signOutOtherDevices();
      if (!mounted) return;
      showZayaSnack(context, s.securityRevokeDone);
      _reload();
    } catch (_) {
      if (mounted) showZayaSnack(context, s.securityRevokeFailed, error: true);
    } finally {
      if (mounted) setState(() => _revoking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(s.securityDevicesTitle)),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<AuthDeviceSession>>(
          future: _sessions,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return ListView(
                children: [SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))],
              );
            }
            if (snapshot.hasError) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  EmptyState(
                    icon: Icons.wifi_off_rounded,
                    title: s.loadError,
                    message: '',
                    action: FilledButton(onPressed: _reload, child: Text(s.retry)),
                  ),
                ],
              );
            }

            final sessions = snapshot.data ?? const <AuthDeviceSession>[];
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 16, 16, 28 + MediaQuery.paddingOf(context).bottom),
              children: [
                InfoBanner(icon: Icons.shield_outlined, text: s.securityDevicesIntro),
                const SizedBox(height: 14),
                if (sessions.isEmpty)
                  EmptyState(icon: Icons.devices_other_outlined, title: s.securityDevicesEmpty, message: '')
                else ...[
                  for (final device in sessions) _SessionCard(session: device),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _revoking ? null : _revokeOtherDevices,
                    icon: _revoking
                        ? const SizedBox.square(dimension: 17, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.logout_rounded),
                    label: Text(s.securityRevokeOthers),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () =>
                        Navigator.of(context).push(zRoute<void>(PinSetupScreen(mode: PinSetupMode.change))),
                    icon: const Icon(Icons.password_rounded),
                    label: Text(s.securityChangePin),
                  ),
                ],
                const SizedBox(height: 14),
                if (_updatingPresence || _presenceMessage != null) ...[
                  InfoBanner(
                    tone: _updatingPresence ? BannerTone.info : BannerTone.warning,
                    icon: _updatingPresence ? Icons.location_searching_rounded : Icons.location_off_outlined,
                    text: _presenceMessage ?? s.securityLocationUpdating,
                  ),
                  if (!_updatingPresence &&
                      (_presenceMessage == s.securityLocationGpsOff ||
                          _presenceMessage == s.securityLocationPermissionDenied))
                    TextButton.icon(
                      onPressed: () async {
                        if (_presenceMessage == s.securityLocationGpsOff) {
                          await Geolocator.openLocationSettings();
                        } else {
                          await Geolocator.openAppSettings();
                        }
                      },
                      icon: const Icon(Icons.settings_outlined),
                      label: Text(s.securityOpenLocationSettings),
                    ),
                  const SizedBox(height: 10),
                ],
                Text(
                  s.securityPrivacyNote,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.muted),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.session});

  final AuthDeviceSession session;

  String _date(DateTime value) {
    final local = value.toLocal();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${twoDigits(local.day)}/${twoDigits(local.month)}/${local.year} · '
        '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final label = session.deviceLabel ?? s.securityUnknownDevice;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: session.isCurrent ? ZColors.primarySoft : ZColors.fill,
                  child: Icon(Icons.devices_rounded, color: session.isCurrent ? ZColors.primaryDark : ZColors.ink),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (session.isCurrent)
                        Text(
                          s.securityCurrentDevice,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZColors.success),
                        ),
                    ],
                  ),
                ),
                if (session.isCurrent) const Icon(Icons.check_circle_rounded, color: ZColors.success, size: 20),
              ],
            ),
            const SizedBox(height: 12),
            _SessionDetail(label: s.securityStartedAt, value: _date(session.startedAt)),
            const SizedBox(height: 5),
            _SessionDetail(label: s.securityLastActiveAt, value: _date(session.lastActiveAt)),
            const SizedBox(height: 5),
            _SessionDetail(
              label: s.securityLocationCity,
              value: session.city ?? s.securityLocationDetailsMissing,
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionDetail extends StatelessWidget {
  const _SessionDetail({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: 112, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
      Expanded(
        child: Text(value, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
    ],
  );
}
