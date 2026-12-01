import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models.dart';

/// Une action du menu d'un message (répondre, copier, modifier…).
class MessageAction {
  const MessageAction(this.icon, this.label, this.onTap, {this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// Menu d'un message, façon messagerie moderne : le reste de l'écran s'assombrit, la bulle reste en place et bien
/// nette, la barre de réactions apparaît juste au-dessus et les actions juste en dessous. Un appui ailleurs ferme.
/// [anchor] est le rectangle (écran) de la bulle d'origine ; [bubble] en est une copie figée.
Future<void> showMessageActions(
  BuildContext context, {
  required Rect anchor,
  required Widget bubble,
  required bool mine,
  required bool canReact,
  required String? myEmoji,
  required ValueChanged<String> onReact,
  required List<MessageAction> actions,
}) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 200),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (context, animation, _) => _MessageActionsOverlay(
      animation: animation,
      anchor: anchor,
      bubble: bubble,
      mine: mine,
      canReact: canReact,
      myEmoji: myEmoji,
      onReact: onReact,
      actions: actions,
    ),
  ));
}

class _MessageActionsOverlay extends StatelessWidget {
  const _MessageActionsOverlay({
    required this.animation,
    required this.anchor,
    required this.bubble,
    required this.mine,
    required this.canReact,
    required this.myEmoji,
    required this.onReact,
    required this.actions,
  });
  final Animation<double> animation;
  final Rect anchor;
  final Widget bubble;
  final bool mine;
  final bool canReact;
  final String? myEmoji;
  final ValueChanged<String> onReact;
  final List<MessageAction> actions;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);

    const reactBarHeight = 54.0;
    const gap = 10.0;
    final menuWidth = (size.width * 0.62).clamp(220.0, 300.0);
    final actionsHeight = actions.length * 50.0 + 12;

    // La bulle garde sa place si tout tient ; sinon on la remonte juste assez pour loger réactions et actions.
    final topNeeded = media.padding.top + 8 + (canReact ? reactBarHeight + gap : 0);
    final bottomNeeded = size.height - media.padding.bottom - 8 - actionsHeight - gap;
    var bubbleTop = anchor.top;
    if (bubbleTop < topNeeded) bubbleTop = topNeeded;
    if (bubbleTop + anchor.height > bottomNeeded) {
      bubbleTop = (bottomNeeded - anchor.height).clamp(topNeeded, size.height);
    }

    final reactTop = bubbleTop - gap - reactBarHeight;
    final actionsTop = bubbleTop + anchor.height + gap;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Stack(children: [
        // Voile sombre et flou léger.
        FadeTransition(
          opacity: curved,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
            child: Container(color: Colors.black.withValues(alpha: 0.28)),
          ),
        ),
        if (canReact)
          Positioned(
            top: reactTop,
            left: mine ? null : anchor.left.clamp(12.0, size.width - 12),
            right: mine ? (size.width - anchor.right).clamp(12.0, size.width - 12) : null,
            child: _Appear(
              animation: curved,
              alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft,
              child: _ReactionBar(selected: myEmoji, onReact: (e) {
                Navigator.of(context).pop();
                onReact(e);
              }),
            ),
          ),
        Positioned(
          top: bubbleTop,
          left: mine ? null : anchor.left,
          right: mine ? size.width - anchor.right : null,
          width: anchor.width,
          height: anchor.height,
          child: IgnorePointer(child: bubble),
        ),
        Positioned(
          top: actionsTop,
          left: mine ? null : anchor.left.clamp(12.0, size.width - menuWidth - 12),
          right: mine ? (size.width - anchor.right).clamp(12.0, size.width - menuWidth - 12) : null,
          child: _Appear(
            animation: curved,
            alignment: mine ? Alignment.topRight : Alignment.topLeft,
            child: _ActionMenu(width: menuWidth, actions: actions),
          ),
        ),
      ]),
    );
  }
}

class _Appear extends StatelessWidget {
  const _Appear({required this.animation, required this.alignment, required this.child});
  final Animation<double> animation;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween<double>(begin: 0.9, end: 1).animate(animation), alignment: alignment, child: child),
      );
}

class _ReactionBar extends StatelessWidget {
  const _ReactionBar({required this.selected, required this.onReact});
  final String? selected;
  final ValueChanged<String> onReact;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: ZColors.surface,
          borderRadius: BorderRadius.circular(99),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 5))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final emoji in messageReactionEmojis)
            _ReactionChoice(emoji: emoji, selected: emoji == selected, onTap: () => onReact(emoji)),
        ]),
      );
}

class _ReactionChoice extends StatefulWidget {
  const _ReactionChoice({required this.emoji, required this.selected, required this.onTap});
  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ReactionChoice> createState() => _ReactionChoiceState();
}

class _ReactionChoiceState extends State<_ReactionChoice> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _down ? 1.25 : 1,
          duration: ZMotion.of(context, ZMotion.fast),
          curve: Curves.easeOut,
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.selected ? ZColors.fill : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Text(widget.emoji, style: const TextStyle(fontSize: 26)),
          ),
        ),
      );
}

class _ActionMenu extends StatelessWidget {
  const _ActionMenu({required this.width, required this.actions});
  final double width;
  final List<MessageAction> actions;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        decoration: BoxDecoration(
          color: ZColors.surface,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 52),
            _ActionRow(action: actions[i]),
          ],
        ]),
      );
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.action});
  final MessageAction action;

  @override
  Widget build(BuildContext context) {
    final color = action.danger ? ZColors.danger : ZColors.ink;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Navigator.of(context).pop();
          action.onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(children: [
            Icon(action.icon, size: 21, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Text(action.label, style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.w500, color: color)),
            ),
          ]),
        ),
      ),
    );
  }
}
