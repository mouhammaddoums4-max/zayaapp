import 'dart:async';

import 'package:livekit_client/livekit_client.dart' hide Session;
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../discovery/profile_widgets.dart';

class LiveKitCallScreen extends StatefulWidget {
  const LiveKitCallScreen({super.key, required this.match, required this.video});
  final MatchSummary match;
  final bool video;

  @override
  State<LiveKitCallScreen> createState() => _LiveKitCallScreenState();
}

class _LiveKitCallScreenState extends State<LiveKitCallScreen> {
  Room? _room;
  bool _connecting = true;
  bool _microphoneEnabled = true;
  bool _cameraEnabled = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      final credentials = await Session.read(context).repo.liveKitCallToken(widget.match.matchId, video: widget.video);
      final room = Room(roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
      _room = room;
      room.addListener(_roomChanged);
      await room.prepareConnection(credentials.serverUrl, credentials.token);
      await room.connect(credentials.serverUrl, credentials.token);
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (widget.video) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
        } catch (_) {
          if (mounted) setState(() => _cameraEnabled = false);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _error = context.s.callSetupError);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _roomChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleMicrophone() async {
    final next = !_microphoneEnabled;
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(next);
      if (mounted) setState(() => _microphoneEnabled = next);
    } catch (_) {
      // L'état du contrôle ne change que si le micro a réellement changé.
    }
  }

  Future<void> _toggleCamera() async {
    final next = !_cameraEnabled;
    try {
      await _room?.localParticipant?.setCameraEnabled(next);
      if (mounted) setState(() => _cameraEnabled = next);
    } catch (_) {
      // L'état du contrôle ne change que si la caméra a réellement changé.
    }
  }

  Future<void> _disposeRoom(Room? room) async {
    if (room == null) return;
    room.removeListener(_roomChanged);
    try {
      await room.disconnect();
      await room.dispose();
    } catch (_) {
      // La fermeture de l'écran ne dépend pas de la fermeture réseau.
    }
  }

  @override
  void dispose() {
    unawaited(_disposeRoom(_room));
    super.dispose();
  }

  Widget _remoteVideo(Room? room) {
    if (room != null) {
      for (final participant in room.remoteParticipants.values) {
        for (final publication in participant.videoTrackPublications) {
          final track = publication.track;
          if (track != null && !publication.muted) {
            return Positioned.fill(child: VideoTrackRenderer(track, fit: VideoViewFit.cover));
          }
        }
      }
    }
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        RemoteAvatar(name: widget.match.displayName, photoPath: widget.match.photoPath, size: 124),
        const SizedBox(height: 18),
        Text(widget.match.displayName,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
        if (room == null || room.remoteParticipants.isEmpty) ...[
          const SizedBox(height: 9),
          Text(context.s.callWaiting, style: const TextStyle(color: Colors.white70)),
        ],
      ]),
    );
  }

  Widget? _localPreview(Room room) {
    if (!widget.video || !_cameraEnabled) return null;
    final publications = room.localParticipant?.videoTrackPublications ?? const [];
    for (final publication in publications) {
      final track = publication.track;
      if (track != null && !publication.muted) {
        return Positioned(
          right: 16,
          top: MediaQuery.paddingOf(context).top + 76,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(width: 104, height: 150, child: VideoTrackRenderer(track, fit: VideoViewFit.cover)),
          ),
        );
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    return Scaffold(
      backgroundColor: const Color(0xFF17121B),
      body: SafeArea(
        child: Stack(fit: StackFit.expand, children: [
          if (room != null && widget.video)
            _remoteVideo(room)
          else
            _remoteVideo(room),
          if (room != null) _localPreview(room) ?? const SizedBox.shrink(),
          Positioned(
            left: 16,
            top: 10,
            child: IconButton.filledTonal(
              tooltip: context.s.callEnd,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
          ),
          if (_connecting || _error != null)
            Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_connecting) const CircularProgressIndicator(color: ZColors.brand),
                    const SizedBox(height: 10),
                    Text(_error ?? context.s.callConnecting, textAlign: TextAlign.center),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(context.s.close)),
                    ],
                  ]),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + MediaQuery.paddingOf(context).bottom),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _CallControl(
                  icon: _microphoneEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                  label: context.s.callMicrophone,
                  onTap: _toggleMicrophone,
                ),
                if (widget.video) ...[
                  const SizedBox(width: 20),
                  _CallControl(
                    icon: _cameraEnabled ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                    label: context.s.callCamera,
                    onTap: _toggleCamera,
                  ),
                ],
                const SizedBox(width: 20),
                _CallControl(
                  icon: Icons.call_end_rounded,
                  label: context.s.callEnd,
                  color: ZColors.danger,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton.filled(
        tooltip: label,
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: color ?? Colors.white.withValues(alpha: 0.18),
          foregroundColor: Colors.white,
          fixedSize: const Size(58, 58),
        ),
        icon: Icon(icon, size: 26),
      );
}
