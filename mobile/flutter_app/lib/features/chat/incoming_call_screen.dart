import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../discovery/profile_widgets.dart';
import 'call_service.dart';

/// Écran d'appel entrant : photo ronde de la personne, type d'appel, « Refuser » et « Répondre ».
/// La sonnerie vient de l'alerte Android ; l'écran se ferme seul quand l'appel n'attend plus de réponse.
class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({
    super.key,
    required this.invite,
    required this.onAccept,
    required this.onDecline,
    this.updates,
    this.now,
    this.avatar,
  });

  /// Photo ronde à afficher ; par défaut la photo principale autorisée par le serveur.
  final Widget? avatar;

  final CallInvite invite;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;

  /// Relit l'état de l'appel quand le serveur signale un changement (annulé par l'appelant, par exemple).
  final Stream<CallInvite?>? updates;

  /// Horloge injectable pour les tests.
  final DateTime Function()? now;

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  StreamSubscription<CallInvite?>? _updates;
  Timer? _timeout;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final now = (widget.now ?? DateTime.now)();
    final left = widget.invite.ringEndsAt(now).difference(now);
    _timeout = Timer(left.isNegative ? Duration.zero : left, _close);
    _updates = widget.updates?.listen((invite) {
      if (invite != null && invite.callId == widget.invite.callId && !invite.ringing) _close();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ZMotion.reduced(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _updates?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _close() {
    if (mounted && !_busy) Navigator.of(context).maybePop();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    _timeout?.cancel();
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final invite = widget.invite;
    return Scaffold(
      backgroundColor: const Color(0xFF17121B),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.35),
            radius: 1.1,
            colors: [Color(0xFF4A1F33), Color(0xFF17121B)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            const Spacer(flex: 2),
            SizedBox(
              width: 220,
              height: 220,
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (context, child) => CustomPaint(
                  painter: _RingsPainter(progress: _pulse.value, color: ZColors.brand),
                  child: child,
                ),
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    child: widget.avatar ??
                        RemoteAvatar(name: invite.otherName, photoPath: invite.otherPhotoPath, size: 132),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                invite.otherName,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.sora(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white),
              ),
            ),
            const SizedBox(height: 10),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(invite.video ? Icons.videocam_rounded : Icons.call_rounded, color: Colors.white70, size: 18),
              const SizedBox(width: 6),
              Text(
                invite.video ? s.callIncomingVideo : s.callIncomingAudio,
                style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w500, color: Colors.white70),
              ),
            ]),
            const Spacer(flex: 3),
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 0, 36, 36),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _RoundAction(
                  icon: Icons.call_end_rounded,
                  label: s.callDecline,
                  color: ZColors.danger,
                  onTap: _busy ? null : () => _run(widget.onDecline),
                ),
                _RoundAction(
                  icon: invite.video ? Icons.videocam_rounded : Icons.call_rounded,
                  label: s.callAccept,
                  color: ZColors.success,
                  onTap: _busy ? null : () => _run(widget.onAccept),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          button: true,
          label: label,
          child: Material(
            color: onTap == null ? color.withValues(alpha: 0.5) : color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: 72, height: 72, child: Icon(icon, color: Colors.white, size: 32)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Le libellé sous le rond répond aussi au toucher (cible plus grande).
        ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(label,
                  style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
            ),
          ),
        ),
      ]);
}

/// Deux ondes qui s'éloignent de la photo, comme un téléphone qui sonne.
class _RingsPainter extends CustomPainter {
  const _RingsPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const inner = 69.0;
    final outer = size.shortestSide / 2;
    for (final offset in const [0.0, 0.5]) {
      final t = (progress + offset) % 1;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: (1 - t) * 0.55);
      canvas.drawCircle(center, inner + (outer - inner) * t, paint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.progress != progress || old.color != color;
}
