import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';

/// Emojis qui déclenchent une pluie dans la messagerie (demande du propriétaire, 02/12/2026) : cœurs et fleurs.
const _rainEmojis = <String>[
  '🌹', '🌸', '💐', '🌺', '🌷', '🌻', '🥀', //
  '❤️', '❤', '💖', '💗', '💕', '💞', '💓', '💘', '💝', '😍', '🥰', '😘', '💌', '♥️',
];

/// Premier emoji « cœur » ou « fleur » du message, ou null s'il n'y en a pas.
String? rainEmojiFor(String text) {
  String? found;
  var at = text.length;
  for (final emoji in _rainEmojis) {
    final i = text.indexOf(emoji);
    if (i >= 0 && i < at) {
      at = i;
      found = emoji;
    }
  }
  return found;
}

/// Fait tomber une pluie de [emoji] sur tout l'écran pendant 2,6 s, par-dessus la conversation, sans bloquer les
/// touchers. Rien si le téléphone réduit les animations.
void showEmojiRain(BuildContext context, String emoji) {
  if (ZMotion.reduced(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  HapticFeedback.lightImpact();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _EmojiRain(emoji: emoji, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

class _EmojiRain extends StatefulWidget {
  const _EmojiRain({required this.emoji, required this.onDone});
  final String emoji;
  final VoidCallback onDone;

  @override
  State<_EmojiRain> createState() => _EmojiRainState();
}

class _Drop {
  _Drop(math.Random r)
    : x = r.nextDouble(),
      delay = r.nextDouble() * 0.45,
      speed = 0.75 + r.nextDouble() * 0.5,
      size = 22 + r.nextDouble() * 22,
      sway = 10 + r.nextDouble() * 22,
      spin = (r.nextDouble() - 0.5) * 2.4,
      phase = r.nextDouble() * math.pi * 2;
  final double x;
  final double delay;
  final double speed;
  final double size;
  final double sway;
  final double spin;
  final double phase;
}

class _EmojiRainState extends State<_EmojiRain> with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    })
    ..forward();
  final List<_Drop> _drops = List<_Drop>.generate(28, (_) => _Drop(math.Random()));

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: _t,
        builder: (context, _) => Stack(
          children: [
            for (final d in _drops)
              Builder(
                builder: (context) {
                  final local = ((_t.value - d.delay) / (1 - d.delay) * d.speed).clamp(0.0, 1.0);
                  if (local <= 0 || local >= 1) return const SizedBox.shrink();
                  final y = -d.size + local * (box.maxHeight + 2 * d.size);
                  final x = d.x * box.maxWidth + d.sway * math.sin(d.phase + local * math.pi * 3);
                  final opacity = local > 0.85 ? (1 - local) / 0.15 : 1.0;
                  return Positioned(
                    left: x - d.size / 2,
                    top: y,
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.rotate(
                        angle: d.spin * local,
                        child: Text(
                          widget.emoji,
                          style: TextStyle(fontSize: d.size, decoration: TextDecoration.none),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    ),
  );
}
