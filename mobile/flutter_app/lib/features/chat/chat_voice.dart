import 'dart:async';
import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';

String formatVoiceDuration(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Hauteurs de barres d'une note vocale, stables pour un même message (la forme d'onde réelle n'est pas
/// conservée par le serveur : on dessine une onde régulière et naturelle, toujours la même pour ce message).
List<double> voiceBars(String seed, {int count = 34}) {
  final random = math.Random(seed.hashCode);
  var level = 0.4;
  return [
    for (var i = 0; i < count; i++)
      () {
        level = (level + (random.nextDouble() - 0.5) * 0.55).clamp(0.12, 1.0);
        final edge = i < 3 || i > count - 4 ? 0.55 : 1.0;
        return (level * edge).clamp(0.12, 1.0);
      }(),
  ];
}

/// Barres d'une onde sonore, la partie déjà écoutée en foncé.
class WaveformPainter extends CustomPainter {
  WaveformPainter({required this.bars, required this.progress, required this.played, required this.idle, this.knob});
  final List<double> bars;
  final double progress;
  final Color played;
  final Color idle;
  final Color? knob;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final gap = size.width / bars.length;
    final barWidth = math.min(3.0, gap * 0.62);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    final mid = size.height / 2;
    for (var i = 0; i < bars.length; i++) {
      final x = gap * i + gap / 2;
      final h = math.max(barWidth, bars[i] * size.height);
      paint.color = (i + 0.5) / bars.length <= progress ? played : idle;
      canvas.drawLine(Offset(x, mid - h / 2 + barWidth / 2), Offset(x, mid + h / 2 - barWidth / 2), paint);
    }
    final k = knob;
    if (k != null) {
      canvas.drawCircle(Offset((size.width * progress).clamp(5.0, size.width - 5), mid), 6, Paint()..color = k);
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.progress != progress || old.bars != bars || old.played != played || old.idle != idle || old.knob != knob;
}

/// Note vocale dans une bulle : photo de l'expéditeur avec un micro (ou la vitesse de lecture pendant l'écoute),
/// bouton lecture, onde avec curseur (appuyer ou glisser pour avancer), durée, heure et état d'envoi.
class VoiceNotePlayer extends StatefulWidget {
  const VoiceNotePlayer({
    super.key,
    required this.message,
    required this.mine,
    required this.resolveUrl,
    required this.meta,
    this.avatar,
  });
  final ChatMessage message;
  final bool mine;
  final Future<String?> Function() resolveUrl;
  final Widget meta;
  final Widget? avatar;

  @override
  State<VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<VoiceNotePlayer> {
  final _player = AudioPlayer();
  late final List<double> _bars = voiceBars(widget.message.id);
  bool _loaded = false;
  bool _loading = false;
  bool _started = false;
  double _speed = 1;
  String? _error;
  Future<bool>? _loadFuture;

  Future<bool> _ensureLoaded() {
    if (_loaded) return Future<bool>.value(true);
    return _loadFuture ??= _load();
  }

  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final url = await widget.resolveUrl();
      if (url == null) throw Exception('Impossible de charger cette note vocale.');
      await _player.setUrl(url);
      _loaded = true;
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
      if (!_loaded) _loadFuture = null;
    }
  }

  Future<void> _toggle() async {
    if (_player.playing) {
      await _player.pause();
      return;
    }
    if (_loading || !await _ensureLoaded()) return;
    if (_player.processingState == ProcessingState.completed) await _player.seek(Duration.zero);
    if (mounted) setState(() => _started = true);
    unawaited(_player.play());
  }

  Future<void> _seekTo(double fraction) async {
    if (!await _ensureLoaded()) return;
    final total = _player.duration ?? Duration(seconds: widget.message.mediaDurationSeconds ?? 0);
    if (total <= Duration.zero) return;
    await _player.seek(total * fraction.clamp(0.0, 1.0).toDouble());
    if (mounted) setState(() => _started = true);
  }

  Future<void> _seekBy(int seconds) async {
    if (!await _ensureLoaded()) return;
    final total = _player.duration ?? Duration(seconds: widget.message.mediaDurationSeconds ?? 0);
    if (total <= Duration.zero) return;
    final target = _player.position + Duration(seconds: seconds);
    await _player.seek(target < Duration.zero ? Duration.zero : (target > total ? total : target));
    if (mounted) setState(() => _started = true);
  }

  void _cycleSpeed() {
    final next = _speed == 1 ? 1.5 : (_speed == 1.5 ? 2.0 : 1.0);
    setState(() => _speed = next);
    unawaited(_player.setSpeed(next));
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = Duration(seconds: widget.message.mediaDurationSeconds ?? 0);
    return SizedBox(
      width: math.min(252.0, MediaQuery.sizeOf(context).width * 0.70).toDouble(),
      child: Padding(
        padding: EdgeInsets.zero,
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          // Photo de l'expéditeur avec un petit micro ; pendant l'écoute, la vitesse de lecture à la place.
          SizedBox(
            width: 34,
            height: 34,
            child: AnimatedSwitcher(
              duration: ZMotion.of(context, ZMotion.fast),
              child: _started
                  ? Center(
                      key: const ValueKey<String>('speed'),
                      child: Semantics(
                        button: true,
                        label: 'Vitesse de lecture ${_speedLabel(_speed)}',
                        excludeSemantics: true,
                        child: GestureDetector(
                          onTap: _cycleSpeed,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: ZColors.ink.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(_speedLabel(_speed),
                                style:
                                    GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      ),
                    )
                  : Stack(key: const ValueKey<String>('avatar'), clipBehavior: Clip.none, children: [
                      Positioned.fill(child: widget.avatar ?? const _MicCircle()),
                      if (widget.avatar != null)
                        const Positioned(
                          right: -3,
                          bottom: -2,
                          child: Icon(Icons.mic_rounded, size: 15, color: ZColors.ink2),
                        ),
                    ]),
            ),
          ),
          const SizedBox(width: 4),
          StreamBuilder<PlayerState>(
            stream: _player.playerStateStream,
            builder: (context, snapshot) {
              final playing =
                  snapshot.data?.playing == true && snapshot.data?.processingState != ProcessingState.completed;
              return IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                tooltip: playing ? 'Mettre en pause' : 'Écouter la note vocale',
                onPressed: _toggle,
                icon: _loading
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: ZColors.ink2))
                    : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: widget.mine ? Colors.white : ZColors.ink2, size: 27),
              );
            },
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 1),
              StreamBuilder<Duration>(
                stream: _player.positionStream,
                builder: (context, snapshot) {
                  final totalMs = (_player.duration ?? total).inMilliseconds;
                  final positionMs = snapshot.data?.inMilliseconds ?? 0;
                  final progress = !_started || totalMs <= 0 ? 0.0 : (positionMs / totalMs).clamp(0.0, 1.0).toDouble();
                  return LayoutBuilder(builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return Semantics(
                      slider: true,
                      label: 'Position de la note vocale',
                      value: '${formatVoiceDuration(Duration(milliseconds: positionMs))} / '
                          '${formatVoiceDuration(Duration(milliseconds: totalMs))}',
                      onIncrease: () => _seekBy(5),
                      onDecrease: () => _seekBy(-5),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) => width <= 0 ? null : _seekTo(d.localPosition.dx / width),
                        onHorizontalDragUpdate: (d) => width <= 0 ? null : _seekTo(d.localPosition.dx / width),
                        onDoubleTapDown: (d) => _seekBy(d.localPosition.dx < width / 2 ? -10 : 10),
                        child: SizedBox(
                          height: 16,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: WaveformPainter(
                              bars: _bars,
                              progress: progress,
                              played: widget.mine ? Colors.white : ZColors.ink2,
                              idle: (widget.mine ? Colors.white : ZColors.ink2).withValues(alpha: 0.35),
                              knob: widget.mine ? ZColors.brand : ZColors.tickRead,
                            ),
                          ),
                        ),
                      ),
                    );
                  });
                },
              ),
              const SizedBox(height: 1),
              Row(children: [
                Expanded(
                  child: _error != null
                      ? Text(_error!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(fontSize: 11, color: ZColors.danger))
                      : StreamBuilder<Duration>(
                          stream: _player.positionStream,
                          builder: (context, snapshot) {
                            final shown =
                                _started && (snapshot.data ?? Duration.zero) > Duration.zero ? snapshot.data! : total;
                            return Text(formatVoiceDuration(shown),
                                style: GoogleFonts.inter(
                                    fontSize: 10, color: widget.mine ? Colors.white70 : ZColors.muted));
                          },
                        ),
                ),
                widget.meta,
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  static String _speedLabel(double s) => s == 1 ? '1×' : (s == 1.5 ? '1,5×' : '2×');
}

class _MicCircle extends StatelessWidget {
  const _MicCircle();

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: ZColors.fill, shape: BoxShape.circle),
        child: const Icon(Icons.mic_rounded, color: ZColors.ink2, size: 17),
      );
}

/// Panneau d'enregistrement d'une note vocale (remplace la barre de saisie) : durée, onde en direct,
/// corbeille, pause / reprise et envoi.
class VoiceRecorderPanel extends StatelessWidget {
  const VoiceRecorderPanel({
    super.key,
    required this.seconds,
    required this.maxSeconds,
    required this.levels,
    required this.paused,
    required this.busy,
    required this.onDelete,
    required this.onPauseResume,
    required this.onSend,
  });
  final int seconds;
  final int maxSeconds;
  final List<double> levels;
  final bool paused;
  final bool busy;
  final VoidCallback onDelete;
  final VoidCallback onPauseResume;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final remaining = maxSeconds - seconds;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, -2))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          // Point rouge qui clignote doucement pendant l'enregistrement ; icône pause quand c'est en pause.
          SizedBox(
            width: 14,
            child: paused
                ? const Icon(Icons.pause_rounded, size: 14, color: ZColors.muted)
                : AnimatedOpacity(
                    opacity: seconds.isEven ? 1 : 0.35,
                    duration: ZMotion.of(context, const Duration(milliseconds: 450)),
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(color: ZColors.danger, shape: BoxShape.circle),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 52,
            child: Text(formatVoiceDuration(Duration(seconds: seconds)),
                style: GoogleFonts.inter(fontSize: 21, fontWeight: FontWeight.w500, color: ZColors.ink)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(height: 34, child: CustomPaint(painter: _LiveWavePainter(levels: levels, paused: paused))),
          ),
          const SizedBox(width: 8),
          Text(remaining <= 10 ? '-${formatVoiceDuration(Duration(seconds: remaining.clamp(0, maxSeconds)))}' : '',
              style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: ZColors.danger)),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          _RoundAction(
            tooltip: 'Annuler la note vocale',
            onPressed: busy ? null : onDelete,
            background: ZColors.dangerSoft,
            child: const Icon(Icons.delete_outline_rounded, color: ZColors.danger, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 52,
              child: Material(
                color: ZColors.fill,
                borderRadius: BorderRadius.circular(99),
                child: InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: busy ? null : onPauseResume,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(paused ? Icons.mic_rounded : Icons.pause_rounded, color: ZColors.ink, size: 24),
                    const SizedBox(width: 8),
                    Text(paused ? 'Reprendre' : 'Pause',
                        style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.w600, color: ZColors.ink)),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          _RoundAction(
            tooltip: 'Envoyer la note vocale',
            onPressed: busy ? null : onSend,
            background: ZColors.brand,
            child: busy
                ? const SizedBox(
                    width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : const Icon(Icons.send_rounded, color: Colors.white, size: 24),
          ),
        ]),
      ]),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.tooltip, required this.onPressed, required this.background, required this.child});
  final String tooltip;
  final VoidCallback? onPressed;
  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: background,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(width: 52, height: 52, child: Center(child: child)),
          ),
        ),
      );
}

/// Onde en direct : les derniers niveaux du micro, les plus récents à droite.
class _LiveWavePainter extends CustomPainter {
  _LiveWavePainter({required this.levels, required this.paused});
  final List<double> levels;
  final bool paused;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.0;
    const barWidth = 3.0;
    final count = (size.width / step).floor();
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth
      ..color = paused ? ZColors.subtle : ZColors.ink2;
    final mid = size.height / 2;
    final start = math.max(0, levels.length - count);
    final visible = levels.sublist(start);
    // Avant les premiers sons : une ligne de points discrets.
    final dots = Paint()..color = ZColors.line;
    for (var i = 0; i < count - visible.length; i++) {
      canvas.drawCircle(Offset(i * step + barWidth / 2, mid), 1.4, dots);
    }
    final offset = (count - visible.length) * step;
    for (var i = 0; i < visible.length; i++) {
      final x = offset + i * step + barWidth / 2;
      final h = math.max(barWidth, visible[i] * size.height);
      canvas.drawLine(Offset(x, mid - h / 2 + 1.5), Offset(x, mid + h / 2 - 1.5), paint);
    }
  }

  @override
  bool shouldRepaint(_LiveWavePainter old) => old.levels.length != levels.length || old.paused != paused;
}
