import 'dart:async';

import 'package:livekit_client/livekit_client.dart' hide Session;
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../discovery/profile_widgets.dart';
import 'call_service.dart';

class LiveKitCallScreen extends StatefulWidget {
  const LiveKitCallScreen({super.key, required this.match, required this.video, this.callId});
  final MatchSummary match;
  final bool video;

  /// Appel entrant déjà décroché (0118). Sans identifiant, l'écran lance l'appel et fait sonner l'autre téléphone.
  final String? callId;

  @override
  State<LiveKitCallScreen> createState() => _LiveKitCallScreenState();
}

class _LiveKitCallScreenState extends State<LiveKitCallScreen> {
  Room? _room;
  bool _connecting = true;
  bool _microphoneEnabled = true;
  bool _cameraEnabled = true;
  String? _error;
  late final CallService _calls = CallService.forRepository(Session.read(context).repo);
  String? _callId;
  String _callStatus = 'accepted';
  String? _ended;
  Timer? _ringTimeout;
  StreamSubscription<String>? _signals;

  bool get _outgoing => widget.callId == null;

  @override
  void initState() {
    super.initState();
    _callId = widget.callId;
    _signals = Session.read(context).signals.listen((kind) {
      if (kind == 'call_update') unawaited(_refreshCallStatus());
    });
    unawaited(_connect());
  }

  /// Lance l'invitation : le téléphone de l'autre membre sonne jusqu'à la réponse ou la fin du délai.
  Future<bool> _invite() async {
    try {
      final started = await _calls.start(widget.match.matchId, video: widget.video);
      if (started == null) return true;
      _callId = started.callId;
      _callStatus = 'ringing';
      _ringTimeout = Timer(Duration(seconds: started.ringSeconds + 2), _onRingTimeout);
      return true;
    } catch (error) {
      if (mounted) {
        final message = error.toString();
        setState(() => _error = message.contains('CALL_RATE_LIMITED') ? context.s.callRateLimited : context.s.callSetupError);
      }
      return false;
    }
  }

  void _onRingTimeout() {
    final room = _room;
    if (!mounted || _callStatus != 'ringing' || (room != null && room.remoteParticipants.isNotEmpty)) return;
    final callId = _callId;
    if (callId != null) unawaited(_calls.end(callId).catchError((Object _) => null));
    _finish(context.s.callNoAnswer);
  }

  Future<void> _refreshCallStatus() async {
    final callId = _callId;
    if (callId == null) return;
    CallInvite? invite;
    try {
      invite = await _calls.details(callId);
    } catch (_) {
      return;
    }
    if (!mounted || invite == null) return;
    final status = invite.status;
    setState(() => _callStatus = status);
    switch (status) {
      case 'declined':
        _finish(context.s.callDeclined);
      case 'missed':
        _finish(context.s.callNoAnswer);
      case 'ended' || 'cancelled':
        _finish(context.s.callEndedByOther);
    }
  }

  /// Affiche brièvement la raison de la fin, puis ferme l'écran.
  void _finish(String message) {
    if (!mounted || _ended != null) return;
    _ringTimeout?.cancel();
    setState(() => _ended = message);
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _connect() async {
    try {
      // Jeton d'abord : si le service d'appel n'est pas prêt, le téléphone de l'autre ne sonne pas pour rien.
      final credentials = await Session.read(context).repo.liveKitCallToken(widget.match.matchId, video: widget.video);
      if (!mounted) return;
      if (_outgoing && !await _invite()) return;
      if (!mounted) return;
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
    final room = _room;
    // L'autre personne a rejoint : l'appel est en cours, même si le signal du serveur arrive après.
    if (room != null && room.remoteParticipants.isNotEmpty && _callStatus == 'ringing') {
      _callStatus = 'accepted';
      _ringTimeout?.cancel();
    }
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
    _ringTimeout?.cancel();
    _signals?.cancel();
    // Raccrocher : annule l'appel qui sonne encore ou termine l'appel en cours, des deux côtés.
    final callId = _callId;
    if (callId != null && _ended == null) unawaited(_calls.end(callId).then((_) {}, onError: (Object _) {}));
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
        if (_ended != null) ...[
          const SizedBox(height: 9),
          Text(_ended!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ] else if (room == null || room.remoteParticipants.isEmpty) ...[
          const SizedBox(height: 9),
          Text(_callStatus == 'ringing' ? context.s.callRinging : context.s.callWaiting,
              style: const TextStyle(color: Colors.white70)),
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
          if ((_connecting || _error != null) && _ended == null)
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
