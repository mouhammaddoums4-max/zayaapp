import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/image_cache.dart';
import '../../core/motion.dart';
import '../../core/phone_mask.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import 'chat_stickers.dart';
import 'chat_voice.dart';

/// Messages du plus ancien au plus récent, quel que soit l’ordre de la source (le flux temps réel de Supabase
/// trie par défaut du plus récent au plus ancien) : affichés en liste inversée, le dernier message reste en bas.
List<ChatMessage> chronologique(List<ChatMessage> messages) =>
    [...messages]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

const _joursSemaine = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _mois = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

/// Séparateur de date de la messagerie : « Aujourd’hui », « Hier », le jour de la semaine pendant une semaine,
/// puis la date (avec l’année si elle diffère).
String libelleJour(DateTime jour, {DateTime? maintenant}) {
  final n = maintenant ?? DateTime.now();
  final aujourdhui = DateTime(n.year, n.month, n.day);
  final d = DateTime(jour.year, jour.month, jour.day);
  final ecart = aujourdhui.difference(d).inDays;
  if (ecart == 0) return 'Aujourd’hui';
  if (ecart == 1) return 'Hier';
  if (ecart > 1 && ecart < 7) {
    final nom = _joursSemaine[d.weekday - 1];
    return nom[0].toUpperCase() + nom.substring(1);
  }
  final date = '${d.day == 1 ? '1er' : d.day} ${_mois[d.month - 1]}';
  return d.year == aujourdhui.year ? date : '$date ${d.year}';
}

/// Pictogrammes emoji (smileys, personnes, objets, symboles, drapeaux, tons de peau).
bool _estEmoji(int r) =>
    (r >= 0x1F000 && r <= 0x1FAFF) ||
    (r >= 0x2600 && r <= 0x27BF) ||
    (r >= 0x2300 && r <= 0x23FF) ||
    (r >= 0x2B00 && r <= 0x2BFF) ||
    (r >= 0xE0020 && r <= 0xE007F);

/// Liants d’emoji : jonction (ZWJ), sélecteur de présentation, touche de clavier, espace.
bool _liantEmoji(int r) => r == 0x200D || r == 0xFE0F || r == 0x20E3 || r == 0x20;

/// Message composé uniquement d’emojis (au plus 6 caractères visibles) : affiché en grand, sans bulle.
bool queDesEmojis(String texte) {
  final t = texte.trim();
  return t.isNotEmpty &&
      t.characters.length <= 6 &&
      t.runes.any(_estEmoji) &&
      t.runes.every((r) => _estEmoji(r) || _liantEmoji(r));
}

/// État d'envoi d'un de mes messages : horloge (en cours), une coche (envoyé), deux coches (reçu), deux coches
/// bleues (lu).
enum Delivery { pending, sent, delivered, read }

Delivery deliveryOf(ChatMessage m, {bool pending = false}) {
  if (pending) return Delivery.pending;
  if (m.readAt != null) return Delivery.read;
  if (m.deliveredAt != null) return Delivery.delivered;
  return Delivery.sent;
}

final TextStyle _metaStyle = GoogleFonts.inter(fontSize: 11, color: ZColors.muted, height: 1.2);

/// Heure (et « Modifié »), puis l'état d'envoi pour mes messages.
class MessageMeta extends StatelessWidget {
  const MessageMeta({super.key, required this.time, this.edited = false, this.delivery});
  final String time;
  final bool edited;
  final Delivery? delivery;

  static String label(String time, bool edited) => edited ? 'Modifié  $time' : time;

  /// Largeur occupée, pour réserver la place de l'heure à la fin du texte (heure dans la bulle, comme d'usage).
  static double widthOf(String time, {bool edited = false, bool withTick = false}) {
    final painter = TextPainter(
      text: TextSpan(text: label(time, edited), style: _metaStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return painter.width + (withTick ? 20 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final d = delivery;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label(time, edited), style: _metaStyle),
      if (d != null) ...[
        const SizedBox(width: 3),
        Semantics(
          label: switch (d) {
            Delivery.pending => 'Envoi en cours',
            Delivery.sent => 'Envoyé',
            Delivery.delivered => 'Reçu',
            Delivery.read => 'Lu',
          },
          child: AnimatedSwitcher(
            duration: ZMotion.of(context, ZMotion.fast),
            child: Icon(
              switch (d) {
                Delivery.pending => Icons.schedule_rounded,
                Delivery.sent => Icons.check_rounded,
                _ => Icons.done_all_rounded,
              },
              key: ValueKey<Delivery>(d),
              size: d == Delivery.pending ? 13 : 16,
              color: d == Delivery.read ? ZColors.tickRead : ZColors.muted,
            ),
          ),
        ),
      ],
    ]);
  }
}

/// Contour d'une bulle : coins arrondis et petite pointe en haut, côté expéditeur, sur le premier message d'une
/// série. Une bande de [tailWidth] reste réservée côté pointe pour que toutes les bulles d'une série s'alignent.
Path bubblePath(Size size, {required bool mine, required bool tail}) {
  const r = 17.0;
  const t = ChatBubble.tailWidth;
  final w = size.width, h = size.height;
  final b = w - t;
  final p = Path()..moveTo(r, 0);
  if (tail) {
    p.lineTo(w - 2, 0);
    p.quadraticBezierTo(w + 0.4, 0.3, w - 1.2, 2.6);
    p.lineTo(b, 12);
  } else {
    p.lineTo(b - r, 0);
    p.arcToPoint(Offset(b, r), radius: const Radius.circular(r));
  }
  p.lineTo(b, h - r);
  p.arcToPoint(Offset(b - r, h), radius: const Radius.circular(r));
  p.lineTo(r, h);
  p.arcToPoint(Offset(0, h - r), radius: const Radius.circular(r));
  p.lineTo(0, r);
  p.arcToPoint(const Offset(r, 0), radius: const Radius.circular(r));
  p.close();
  if (mine) return p;
  // Bulle de l'autre personne : même dessin, retourné horizontalement (pointe à gauche).
  final flip = Matrix4.diagonal3Values(-1, 1, 1)..setTranslationRaw(w, 0, 0);
  return p.transform(flip.storage);
}

class _BubbleClipper extends CustomClipper<Path> {
  const _BubbleClipper({required this.mine, required this.tail});
  final bool mine;
  final bool tail;

  @override
  Path getClip(Size size) => bubblePath(size, mine: mine, tail: tail);

  @override
  bool shouldReclip(_BubbleClipper oldClipper) => oldClipper.mine != mine || oldClipper.tail != tail;
}

/// Aperçu d'un message cité dans une réponse.
class ChatQuote {
  const ChatQuote({required this.text, this.author, this.mine = false});
  final String text;
  final String? author;

  /// La citation est un de mes messages (trait de couleur différent).
  final bool mine;
}

/// Une bulle de la conversation, avec ses réactions. Texte, média, note vocale, sticker ou emojis seuls.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.mine,
    this.tail = true,
    this.pending = false,
    this.animateIn = false,
    this.revealed = const <String>{},
    this.onReveal,
    this.quote,
    this.reactions = const <MessageReaction>[],
    this.myId,
    this.onReact,
    this.onLongPress,
    this.onDoubleTap,
    this.onSwipeReply,
    this.coreKey,
    this.voiceAvatar,
    this.previewOnly = false,
  });

  static const double tailWidth = 7;

  final ChatMessage message;
  final bool mine;

  /// Premier message d'une série du même expéditeur : bulle avec pointe et un peu plus d'espace au-dessus.
  final bool tail;

  /// Envoi en cours (affiché aussitôt, avant la confirmation du serveur).
  final bool pending;

  /// Message arrivé pendant la conversation : apparition douce, sticker joué une fois.
  final bool animateIn;
  final Set<String> revealed;
  final void Function(String key)? onReveal;
  final ChatQuote? quote;
  final List<MessageReaction> reactions;
  final String? myId;
  final void Function(String emoji)? onReact;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onSwipeReply;

  /// Repère la bulle seule (sans les réactions), pour placer le menu de l'appui long juste au-dessus.
  final GlobalKey? coreKey;
  final Widget? voiceAvatar;

  /// Copie de la bulle affichée dans le menu de l'appui long : bulle seule, sans geste.
  final bool previewOnly;

  static double _emojiSize(String text) => switch (text.trim().characters.length) {
        1 => 64,
        2 => 52,
        3 => 46,
        _ => 38,
      };

  @override
  Widget build(BuildContext context) {
    final core = KeyedSubtree(key: coreKey, child: _core(context));
    if (previewOnly) return core;
    final counts = <String, int>{};
    for (final r in reactions) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    final myEmoji = reactions.where((r) => r.userId == myId).map((r) => r.emoji).firstOrNull;
    Widget row = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(onLongPress: onLongPress, onDoubleTap: onDoubleTap, child: core),
          if (counts.isNotEmpty && !message.unsent)
            Padding(
              padding: EdgeInsets.only(left: mine ? 0 : tailWidth + 10, right: mine ? tailWidth + 10 : 0),
              child: Transform.translate(
                offset: const Offset(0, -5),
                child: Wrap(spacing: 4, children: [
                  for (final e in counts.entries)
                    _ReactionPill(
                      emoji: e.key,
                      count: e.value,
                      mine: e.key == myEmoji,
                      onTap: onReact == null ? null : () => onReact!(e.key),
                    ),
                ]),
              ),
            ),
        ],
      ),
    );
    row = Padding(padding: EdgeInsets.only(top: tail ? 6 : 1.5, bottom: counts.isNotEmpty ? 0 : 1), child: row);
    if (onSwipeReply != null) row = SwipeToReply(onReply: onSwipeReply!, child: row);
    if (!animateIn || ZMotion.reduced(context)) return row;
    // Nouveau message : il apparaît en fondu en grandissant légèrement depuis son coin, sans rien décaler.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => t >= 1
          ? child!
          : Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.94 + 0.06 * t,
                alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft,
                child: child,
              ),
            ),
      child: row,
    );
  }

  Widget _core(BuildContext context) {
    final time = formatTime(message.createdAt);
    final delivery = mine && !message.unsent ? deliveryOf(message, pending: pending) : null;
    final meta = MessageMeta(time: time, edited: message.edited && !message.unsent, delivery: delivery);
    final maxWidth = MediaQuery.sizeOf(context).width * 0.8;

    // Sticker et emojis seuls : en grand, sans bulle, l'heure dans une petite étiquette.
    if (!message.unsent && message.isAnimatedSticker) {
      return _bare(StickerView(sticker: stickerById(message.stickerId!), size: 128, play: animateIn), meta);
    }
    if (!message.unsent && message.kind == 'text' && queDesEmojis(message.body)) {
      final text = message.body.trim();
      return _bare(StickerView.emoji(text, size: _emojiSize(text), play: animateIn), meta);
    }

    final textStyle = GoogleFonts.inter(fontSize: 15.5, color: ZColors.ink, height: 1.34);
    final reserve = MessageMeta.widthOf(time, edited: meta.edited, withTick: delivery != null) + 8;
    final children = <Widget>[];
    final q = quote;
    if (q != null && !message.unsent) children.add(_QuoteBlock(quote: q));
    final scam = message.scamCategory != null && !message.unsent;

    if (message.isVoice && !message.unsent) {
      children.add(VoiceNotePlayer(
        message: message,
        mine: mine,
        avatar: voiceAvatar,
        meta: meta,
        resolveUrl: () => Session.read(context).repo.voiceMessageUrl(message.mediaPath!),
      ));
    } else if (message.isMedia && !message.unsent) {
      children.add(_ChatMediaAttachment(message: message, mine: mine));
      children.add(
          Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(top: 4), child: meta)));
    } else {
      final List<InlineSpan> spans;
      if (message.unsent) {
        spans = [
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: EdgeInsets.only(right: 5),
              child: Icon(Icons.block_rounded, size: 15, color: ZColors.subtle),
            ),
          ),
          TextSpan(
              text: 'Message retiré', style: textStyle.copyWith(fontStyle: FontStyle.italic, color: ZColors.muted)),
        ];
      } else {
        spans = [
          // Chez le destinataire, un numéro de téléphone reste masqué jusqu'à une action volontaire.
          for (final segment in splitPhones(message.body))
            if (!segment.isPhone || mine || revealed.contains('${message.id}:${segment.text}'))
              TextSpan(text: segment.text)
            else
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: _MaskedPhone(
                  masked: maskPhone(segment.text),
                  onTap: onReveal == null ? null : () => onReveal!('${message.id}:${segment.text}'),
                ),
              ),
        ];
      }
      final text = Text.rich(TextSpan(style: textStyle, children: [
        ...spans,
        // Place réservée pour l'heure : elle se loge à la fin de la dernière ligne quand il y a la place.
        if (!scam) WidgetSpan(child: SizedBox(width: reserve, height: 12)),
      ]));
      children.add(scam
          ? text
          : Stack(clipBehavior: Clip.none, children: [
              text,
              Positioned(right: 0, bottom: -1, child: meta),
            ]));
      if (scam) {
        children.add(_ScamNotice(category: message.scamCategory!));
        children.add(Align(
            alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(top: 4), child: meta)));
      }
    }

    const t = tailWidth;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: PhysicalShape(
        clipper: _BubbleClipper(mine: mine, tail: tail),
        color: mine ? ZColors.bubbleMine : ZColors.bubbleTheirs,
        elevation: 0.8,
        shadowColor: const Color(0x55000000),
        child: Padding(
          padding: EdgeInsets.fromLTRB(mine ? 10 : 10 + t, 6, mine ? 10 + t : 10, 6),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }

  Widget _bare(Widget art, MessageMeta meta) => Padding(
        padding: EdgeInsets.only(left: mine ? 0 : tailWidth, right: mine ? tailWidth : 0),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            art,
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: ZColors.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(9),
                boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: meta,
            ),
          ],
        ),
      );
}

class _ChatMediaAttachment extends StatelessWidget {
  const _ChatMediaAttachment({required this.message, required this.mine});
  final ChatMessage message;
  final bool mine;

  Future<String?> _url(BuildContext context) {
    final path = message.mediaPath!;
    if (path.startsWith('local:')) return Future.value(null);
    return Session.read(context).repo.chatMediaUrl(path);
  }

  Future<void> _open(BuildContext context, String? url) async {
    final path = message.mediaPath!;
    final uri = path.startsWith('local:') ? Uri.file(path.substring(6)) : (url == null ? null : Uri.tryParse(url));
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final mime = message.mediaMimeType!;
    final name = message.mediaFileName ?? message.body;
    final localPath = message.mediaPath!.startsWith('local:') ? message.mediaPath!.substring(6) : null;
    final image = mime.startsWith('image/');
    final video = mime.startsWith('video/');
    return FutureBuilder<String?>(
      future: _url(context),
      builder: (context, snap) {
        final url = snap.data;
        if (image && localPath != null) {
          return GestureDetector(
            onTap: () => _open(context, null),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(File(localPath), width: 220, height: 210, fit: BoxFit.cover),
            ),
          );
        }
        if (image && url != null) {
          return GestureDetector(
            onTap: () => _open(context, url),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ZayaNetworkImage(
                url: url,
                width: 220,
                height: 210,
                cacheKey: 'chat-media:${message.mediaPath}',
                isPrivate: true,
                fit: BoxFit.cover,
                placeholder: const ColoredBox(color: ZColors.line),
                errorBuilder: (_, __, ___) => _fileTile(name, mime, mine),
              ),
            ),
          );
        }
        if (!snap.hasData && localPath == null) {
          return const SizedBox(
              width: 180, height: 54, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        return InkWell(onTap: () => _open(context, url), child: _fileTile(name, video ? 'video/*' : mime, mine));
      },
    );
  }

  Widget _fileTile(String name, String mime, bool mine) => Container(
        width: 220,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: mine ? Colors.white.withValues(alpha: 0.14) : ZColors.fill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          Icon(
            mime.startsWith('video/') ? Icons.play_circle_fill_rounded : Icons.insert_drive_file_outlined,
            color: mine ? Colors.white : ZColors.primary,
            size: 30,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      );
}

class _ReactionPill extends StatelessWidget {
  const _ReactionPill({required this.emoji, required this.count, required this.mine, this.onTap});
  final String emoji;
  final int count;
  final bool mine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        excludeSemantics: true,
        label: 'Réaction $emoji, $count',
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: mine ? const ZColor(0xFFF1F1F4) : Colors.white,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white, width: 1.5),
              boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 3, offset: Offset(0, 1))],
            ),
            child: Text(count > 1 ? '$emoji $count' : emoji,
                style: GoogleFonts.inter(fontSize: 13, color: ZColors.ink2, fontWeight: FontWeight.w600)),
          ),
        ),
      );
}

class _QuoteBlock extends StatelessWidget {
  const _QuoteBlock({required this.quote});
  final ChatQuote quote;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 5, top: 1),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(8),
        ),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 3.5,
              decoration: BoxDecoration(
                color: quote.mine ? ZColors.brand : ZColors.ink2,
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
              ),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 5, 10, 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (quote.author != null)
                    Text(quote.author!,
                        style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: ZColors.ink)),
                  Text(quote.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 13, color: ZColors.muted, height: 1.3)),
                ]),
              ),
            ),
          ]),
        ),
      );
}

/// Avertissement anti-arnaque sous un message signalé : visible par les deux personnes (migration 0067).
class _ScamNotice extends StatelessWidget {
  const _ScamNotice({required this.category});
  final String category;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        decoration: BoxDecoration(color: ZColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.warning_amber_rounded, size: 16, color: ZColors.danger),
          const SizedBox(width: 6),
          Flexible(
            child: Text(scamWarnings[category] ?? scamWarnings['money_request']!,
                style: GoogleFonts.inter(fontSize: 12, height: 1.3, color: ZColors.danger)),
          ),
        ]),
      );
}

class _MaskedPhone extends StatelessWidget {
  const _MaskedPhone({required this.masked, this.onTap});
  final String masked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Numéro de téléphone masqué. Appuyez pour l’afficher.',
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration:
                BoxDecoration(color: Colors.black.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.visibility_off_outlined, size: 14, color: ZColors.ink2),
              const SizedBox(width: 5),
              Text('$masked · Afficher',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: ZColors.ink)),
            ]),
          ),
        ),
      );
}

/// Glisser une bulle vers la droite ou la gauche pour y répondre : une flèche apparaît, une légère vibration
/// confirme le seuil, la bulle revient en douceur à sa place.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.child, required this.onReply});
  final Widget child;
  final VoidCallback onReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> with SingleTickerProviderStateMixin {
  static const _threshold = 58.0;
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 200))
    ..addListener(() => setState(() => _dx = _from * (1 - Curves.easeOutCubic.transform(_back.value))));
  double _dx = 0;
  double _from = 0;
  bool _armed = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    _back.stop();
    final next = (_dx + d.delta.dx * 0.65).clamp(-84.0, 84.0).toDouble();
    final armed = next.abs() >= _threshold;
    if (armed && !_armed) HapticFeedback.lightImpact();
    setState(() {
      _dx = next;
      _armed = armed;
    });
  }

  void _end([DragEndDetails? _]) {
    if (_armed) widget.onReply();
    _armed = false;
    _from = _dx;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_dx.abs() / _threshold).clamp(0.0, 1.0);
    final movingRight = _dx >= 0;
    final icon = Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(movingRight ? 1 : -1, 1, 1),
      child: const Icon(Icons.reply_rounded, size: 19, color: ZColors.ink2),
    );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(clipBehavior: Clip.none, children: [
        if (_dx != 0)
          Positioned(
            left: movingRight ? 2 : null,
            right: movingRight ? null : 2,
            top: 0,
            bottom: 0,
            child: Center(
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.6 + 0.4 * progress,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: ZColors.surface.withValues(alpha: 0.9), shape: BoxShape.circle),
                    child: icon,
                  ),
                ),
              ),
            ),
          ),
        Transform.translate(offset: Offset(_dx, 0), child: widget.child),
      ]),
    );
  }
}

/// Séparateur de date centré (« Aujourd’hui », « Hier »…).
class DateChip extends StatelessWidget {
  const DateChip({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: ZColors.surface,
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: Text(label,
                style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: ZColors.muted)),
          ),
        ),
      );
}

/// Repère « Messages non lus » placé avant le premier message non lu à l'ouverture.
class UnreadMarker extends StatelessWidget {
  const UnreadMarker({super.key});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(vertical: 6),
        color: ZColors.surface.withValues(alpha: 0.7),
        alignment: Alignment.center,
        child: Text('Messages non lus',
            style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: ZColors.ink2)),
      );
}

/// Note discrète en tête de conversation (charte, conversation terminée) : petite étiquette centrée qui défile
/// avec les messages, à la place des grands bandeaux d'information.
class SystemNote extends StatelessWidget {
  const SystemNote({super.key, required this.text, this.icon = Icons.lock_outline_rounded, this.onTap});
  final String text;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 6, 28, 6),
        child: Center(
          child: Material(
            color: const ZColor(0xFFFFF8E6),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Text.rich(
                  TextSpan(children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Icon(icon, size: 13, color: const Color(0xFF6B5A2E)),
                      ),
                    ),
                    TextSpan(text: text),
                  ]),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(fontSize: 12, height: 1.4, color: ZColors.warning),
                ),
              ),
            ),
          ),
        ),
      );
}
