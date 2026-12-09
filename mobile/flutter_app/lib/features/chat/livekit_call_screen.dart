import 'dart:async';

import 'package:livekit_client/livekit_client.dart' hide Session;
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../discovery/profile_widgets.dart';
import 'call_service.dart';

Route<void> liveCallRoute(Widget page) => PageRouteBuilder<void>(
  opaque: false,
  barrierColor: Colors.transparent,
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
);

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
  bool _cameraEnabled = false;
  bool _minimized = false;
  bool _ending = false;
  bool _endFailure = false;
  String? _error;
  String? _networkStatus;
  late final CallService _calls = CallService.forRepository(Session.read(context).repo);
  String? _callId;
  String _callStatus = 'accepted';
  String? _ended;
  Timer? _ringTimeout;
  StreamSubscription<String>? _signals;
  StreamSubscription<RoomEvent>? _roomEvents;
  StreamSubscription<bool>? _audioInterruptions;
  StreamSubscription<bool>? _pipModes;
  bool _interrupted = false;
  bool _resumeMicrophone = true;
  bool _resumeCamera = false;

  bool get _outgoing => widget.callId == null;

  @override
  void initState() {
    super.initState();
    _callId = widget.callId;
    _cameraEnabled = widget.video;
    _resumeCamera = widget.video;
    _interrupted = CallAudioFocus.interrupted;
    _audioInterruptions = CallAudioFocus.interruptions.listen((value) => unawaited(_setSystemInterruption(value)));
    _pipModes = CallAudioFocus.pipModes.listen(_onPipModeChanged);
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
      debugPrint('ZAYA call invite failed: ${error.runtimeType}');
      if (mounted) {
        final message = error.toString();
        setState(
          () => _error = message.contains('CALL_RATE_LIMITED') ? context.s.callRateLimited : context.s.callSetupError,
        );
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
      debugPrint('ZAYA call status refresh failed.');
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
    unawaited(_disposeRoom(_room));
    _room = null;
    setState(() => _ended = message);
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _connect() async {
    try {
      if (_outgoing && !await _invite()) return;
      if (!mounted) return;
      final callId = _callId;
      if (callId == null) throw StateError('CALL_INVITE_REQUIRED');
      final credentials = await Session.read(
        context,
      ).repo.liveKitCallToken(widget.match.matchId, callId: callId, video: _cameraEnabled);
      if (!mounted) return;
      final room = Room(roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
      _room = room;
      room.addListener(_roomChanged);
      _roomEvents = room.events.streamCtrl.stream.listen(_onRoomEvent);
      await room.prepareConnection(credentials.serverUrl, credentials.token);
      await room.connect(credentials.serverUrl, credentials.token);
      await CallAudioFocus.setActive(true);
      if (_interrupted) {
        await room.localParticipant?.setMicrophoneEnabled(false);
        await room.localParticipant?.setCameraEnabled(false);
      } else {
        await room.localParticipant?.setMicrophoneEnabled(true);
      }
      if (_cameraEnabled && !_interrupted) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
        } catch (_) {
          debugPrint('ZAYA camera could not be enabled for the call.');
          if (mounted) setState(() => _cameraEnabled = false);
        }
      }
    } catch (error) {
      debugPrint('ZAYA call connection failed: ${error.runtimeType}');
      final callId = _callId;
      if (_outgoing && callId != null && _callStatus == 'ringing') {
        unawaited(_calls.end(callId).catchError((Object _) => null));
      }
      if (mounted) {
        final value = error.toString();
        setState(
          () => _error = value.contains('CALL_NOT_UNLOCKED')
              ? context.s.callUnlockRequired
              : value.contains('CALL_NOT_AVAILABLE')
              ? context.s.callUnavailable
              : context.s.callSetupError,
        );
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _onRoomEvent(RoomEvent event) {
    if (event is RoomReconnectingEvent) {
      if (mounted) setState(() => _networkStatus = context.s.callReconnecting);
    } else if (event is RoomReconnectedEvent) {
      if (mounted) setState(() => _networkStatus = null);
    }
  }

  Future<void> _setSystemInterruption(bool interrupted) async {
    if (!mounted || interrupted == _interrupted || _ending || _ended != null) return;
    final room = _room;
    if (interrupted) {
      _resumeMicrophone = _microphoneEnabled;
      _resumeCamera = _cameraEnabled;
    }
    setState(() {
      _interrupted = interrupted;
      _networkStatus = interrupted ? context.s.callPhoneInterruption : null;
      if (interrupted) {
        _microphoneEnabled = false;
        _cameraEnabled = false;
      }
    });
    try {
      await room?.localParticipant?.setMicrophoneEnabled(interrupted ? false : _resumeMicrophone);
      await room?.localParticipant?.setCameraEnabled(interrupted ? false : _resumeCamera);
      if (!interrupted && mounted) {
        setState(() {
          _microphoneEnabled = _resumeMicrophone;
          _cameraEnabled = _resumeCamera;
        });
      }
    } catch (_) {
      debugPrint('ZAYA call interruption state could not be restored.');
      if (!interrupted && mounted) {
        setState(() => _networkStatus = context.s.callSetupError);
      }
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
    } catch (error) {
      debugPrint('ZAYA microphone toggle failed: ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.s.callMicrophoneUnavailable)));
      }
    }
  }

  Future<void> _toggleCamera() async {
    final next = !_cameraEnabled;
    try {
      await _room?.localParticipant?.setCameraEnabled(next);
      final callId = _callId;
      if (next && callId != null) await _calls.enableVideo(callId);
      if (mounted) {
        setState(() {
          _cameraEnabled = next;
          _networkStatus = null;
        });
      }
    } catch (error) {
      debugPrint('ZAYA camera mode switch failed: ${error.runtimeType}');
      if (next) {
        try {
          await _room?.localParticipant?.setCameraEnabled(false);
        } catch (rollbackError) {
          debugPrint('ZAYA camera rollback failed: ${rollbackError.runtimeType}');
        }
      }
      if (mounted) {
        setState(() => _networkStatus = context.s.callVideoUnavailable);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.s.callVideoUnavailable)));
      }
    }
  }

  void _minimize() {
    if (!mounted || _ended != null || _ending) return;
    setState(() => _minimized = true);
    unawaited(CallAudioFocus.enterPictureInPicture());
  }

  void _onPipModeChanged(bool inPip) {
    if (!mounted) return;
    setState(() => _minimized = !inPip);
  }

  Future<void> _hangUp() async {
    if (_ending) return;
    setState(() {
      _ending = true;
      _endFailure = false;
    });
    try {
      final callId = _callId;
      if (callId != null) await _calls.end(callId);
    } catch (error) {
      debugPrint('ZAYA call could not be ended: ${error.runtimeType}');
      await _disposeRoom(_room);
      _room = null;
      if (mounted) {
        setState(() {
          _ending = false;
          _endFailure = true;
          _error = context.s.callEndNetworkError;
        });
      }
      return;
    }
    await _disposeRoom(_room);
    _room = null;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _disposeRoom(Room? room) async {
    if (room == null) return;
    await CallAudioFocus.setActive(false);
    room.removeListener(_roomChanged);
    await _roomEvents?.cancel();
    _roomEvents = null;
    try {
      await room.disconnect();
      await room.dispose();
    } catch (error) {
      debugPrint('ZAYA LiveKit room cleanup failed: ${error.runtimeType}');
    }
  }

  @override
  void dispose() {
    _ringTimeout?.cancel();
    _signals?.cancel();
    _audioInterruptions?.cancel();
    _pipModes?.cancel();
    _roomEvents?.cancel();
    unawaited(CallAudioFocus.setActive(false));
    // Raccrocher : annule l'appel qui sonne encore ou termine l'appel en cours, des deux côtés.
    final callId = _callId;
    if (callId != null && _ended == null && !_ending) {
      unawaited(
        _calls
            .end(callId)
            .then(
              (_) {},
              onError: (Object error) {
                debugPrint('ZAYA call cleanup request failed: ${error.runtimeType}');
              },
            ),
      );
    }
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
    // Appel audio ou en attente : fond dégradé premium + avatar avec un halo doux.
    final String? status = _ended ??
        ((room == null || room.remoteParticipants.isEmpty)
            ? (_callStatus == 'ringing' ? context.s.callRinging : context.s.callWaiting)
            : null);
    return Positioned.fill(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.4),
            radius: 1.2,
            colors: [Color(0xFF4A1F33), Color(0xFF17121B)],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 3),
                  boxShadow: [
                    BoxShadow(color: ZColors.brand.withValues(alpha: 0.45), blurRadius: 40, spreadRadius: 4),
                  ],
                ),
                child: RemoteAvatar(name: widget.match.displayName, photoPath: widget.match.photoPath, size: 136),
              ),
              const SizedBox(height: 22),
              Text(
                widget.match.displayName,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
              ),
              if (status != null) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.video ? Icons.videocam_rounded : Icons.call_rounded,
                      size: 16,
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      status,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget? _localPreview(Room room) {
    if (!_cameraEnabled) return null;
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
    return PopScope<Object?>(
      canPop: _ending || _ended != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _minimize();
      },
      child: Scaffold(
        backgroundColor: _minimized ? Colors.transparent : const Color(0xFF17121B),
        body: SafeArea(
          child: _minimized
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    const IgnorePointer(child: SizedBox.expand()),
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Material(
                        color: const Color(0xFF29212B),
                        elevation: 10,
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => setState(() => _minimized = false),
                          child: SizedBox(
                            width: 194,
                            height: 66,
                            child: Row(
                              children: [
                                const SizedBox(width: 12),
                                Icon(
                                  _cameraEnabled ? Icons.videocam_rounded : Icons.call_rounded,
                                  color: ZColors.brand,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    _networkStatus ??
                                        (_callStatus == 'ringing' ? context.s.callRinging : widget.match.displayName),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                IconButton(
                                  tooltip: context.s.callEnd,
                                  onPressed: _hangUp,
                                  icon: const Icon(Icons.call_end_rounded, color: Colors.redAccent),
                                ),
                                const SizedBox(width: 4),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    _remoteVideo(room),
                    if (room != null) _localPreview(room) ?? const SizedBox.shrink(),
                    if (_networkStatus != null)
                      Positioned(
                        top: 62,
                        left: 20,
                        right: 20,
                        child: Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Text(
                                _networkStatus!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 16,
                      top: 10,
                      child: IconButton.filledTonal(
                        tooltip: context.s.callMinimize,
                        onPressed: _minimize,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                    ),
                    if (_error != null && _ended == null)
                      Center(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 10),
                                if (_endFailure)
                                  TextButton(onPressed: _hangUp, child: Text(context.s.callEndRetry))
                                else
                                  TextButton(onPressed: _hangUp, child: Text(context.s.close)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + MediaQuery.paddingOf(context).bottom),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _CallControl(
                              icon: _microphoneEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                              label: context.s.callMicrophone,
                              onTap: _interrupted ? null : _toggleMicrophone,
                            ),
                            const SizedBox(width: 20),
                            _CallControl(
                              icon: _cameraEnabled ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                              label: context.s.callCamera,
                              onTap: _interrupted || _connecting || _callStatus != 'accepted' ? null : _toggleCamera,
                            ),
                            const SizedBox(width: 20),
                            _CallControl(
                              icon: Icons.call_end_rounded,
                              label: context.s.callEnd,
                              color: ZColors.danger,
                              onTap: _hangUp,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final background = color ?? Colors.white.withValues(alpha: 0.16);
    final disabled = onTap == null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: label,
          child: Material(
            color: disabled ? background.withValues(alpha: 0.4) : background,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 62,
                height: 62,
                child: Icon(icon, size: 26, color: Colors.white.withValues(alpha: disabled ? 0.6 : 1)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
