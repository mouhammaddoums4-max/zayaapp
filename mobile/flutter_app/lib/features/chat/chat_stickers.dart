import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';

/// Mouvement d'un sticker : joué UNE fois à l'arrivée du message (ou à l'appui), puis le sticker reste immobile.
/// Les anciennes animations tournaient en boucle et faisaient « trembler » la conversation.
enum StickerMotion { pulse, wiggle, squeeze, spin, hop, sway, flicker, wave, sparkle, bounce }

/// Sticker ZAYA : dessin original (emoji en grand, légende éventuelle), aucune image tierce.
class ZSticker {
  const ZSticker(this.id, this.emoji, {this.caption, this.motion = StickerMotion.pulse});
  final String id;
  final String emoji;
  final String? caption;
  final StickerMotion motion;
}

/// Catalogue accepté par le serveur depuis la migration 0064 (`send_animated_sticker`).
const baseStickers = <ZSticker>[
  ZSticker('heart_bounce', '💖'),
  ZSticker('laugh_shake', '😂', motion: StickerMotion.wiggle),
  ZSticker('kiss_pulse', '😘'),
  ZSticker('hug_squeeze', '🤗', motion: StickerMotion.squeeze),
  ZSticker('party_spin', '🎉', motion: StickerMotion.spin),
  ZSticker('prayer_bounce', '🙏', motion: StickerMotion.hop),
  ZSticker('rose_sway', '🌹', motion: StickerMotion.sway),
  ZSticker('fire_flicker', '🔥', motion: StickerMotion.flicker),
];

/// Stickers à légende (migration 0072) : proposés seulement quand le serveur les accepte
/// (réglage public `sticker_pack_zaya_enabled`), sinon l'envoi serait refusé.
const zayaStickers = <ZSticker>[
  ZSticker('z_salam', '👋', caption: 'Salam !', motion: StickerMotion.wave),
  ZSticker('z_bonjour', '☀️', caption: 'Bonjour', motion: StickerMotion.spin),
  ZSticker('z_bonne_journee', '🌸', caption: 'Bonne journée', motion: StickerMotion.sway),
  ZSticker('z_bonne_nuit', '🌙', caption: 'Bonne nuit', motion: StickerMotion.sway),
  ZSticker('z_merci', '🙏', caption: 'Merci !', motion: StickerMotion.hop),
  ZSticker('z_inchallah', '🤲', caption: 'Inch’Allah', motion: StickerMotion.hop),
  ZSticker('z_machallah', '✨', caption: 'Machallah', motion: StickerMotion.sparkle),
  ZSticker('z_pense_a_toi', '💭', caption: 'Je pense à toi'),
  ZSticker('z_avec_plaisir', '😊', caption: 'Avec plaisir'),
  ZSticker('z_daccord', '👌', caption: 'D’accord', motion: StickerMotion.hop),
  ZSticker('z_bravo', '👏', caption: 'Bravo !', motion: StickerMotion.bounce),
  ZSticker('z_trop_drole', '🤣', caption: 'Trop drôle', motion: StickerMotion.wiggle),
  ZSticker('z_timide', '🙈', caption: 'Je suis timide', motion: StickerMotion.wiggle),
  ZSticker('z_cafe', '☕', caption: 'Un café ?', motion: StickerMotion.hop),
  ZSticker('z_courage', '💪', caption: 'Courage !', motion: StickerMotion.squeeze),
  ZSticker('z_a_bientot', '🤗', caption: 'À bientôt', motion: StickerMotion.squeeze),
  ZSticker('z_famille', '👨‍👩‍👧', caption: 'La famille d’abord', motion: StickerMotion.hop),
  ZSticker('z_pour_la_vie', '💍', caption: 'Pour la vie', motion: StickerMotion.spin),
];

ZSticker stickerById(String id) {
  for (final s in baseStickers) {
    if (s.id == id) return s;
  }
  for (final s in zayaStickers) {
    if (s.id == id) return s;
  }
  return ZSticker(id, '✨');
}

/// Grands emojis du panneau Stickers : envoyés comme un message d'emojis seuls (affiché en grand, sans bulle).
const bigEmojis = [
  '❤️',
  '😍',
  '🥰',
  '😂',
  '🤣',
  '😊',
  '🙏',
  '👏',
  '🤗',
  '😘',
  '🌹',
  '💐',
  '🎉',
  '👍',
  '🔥',
  '😢',
  '💍',
  '💒',
  '👰',
  '🤵',
  '💑',
  '💌',
  '🕊️',
  '🎊',
];

/// Catégorie d'emojis du clavier ZAYA.
class EmojiCategory {
  const EmojiCategory(this.label, this.icon, this.emojis);
  final String label;
  final IconData icon;
  final String emojis;

  List<String> get list => emojis.characters.where((c) => c.trim().isNotEmpty).toList();
}

/// Emojis courants (Unicode 13 au plus : affichés correctement sur les téléphones Android répandus en Guinée).
/// Pas d'alcool ni de geste grossier : application de rencontres sérieuses.
const emojiCategories = <EmojiCategory>[
  EmojiCategory(
      'Émotions',
      Icons.emoji_emotions_outlined,
      '😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘😗☺️😚😙😋😛😜🤪😝🤗🤭🤫🤔🤐🤨😐😑😶😏😒🙄😬😌😔😪🤤😴😷🤒🤕🤢🤧🥵🥶🥴😵🤯🤠🥳'
          '😎🤓🧐😕😟🙁☹️😮😯😲😳🥺😦😧😨😰😥😢😭😱😖😣😞😓😩😫🥱😤😡😠😈👻👽🤖😺😸😹😻😼😽🙀😿😾🙈🙉🙊'),
  EmojiCategory(
      'Gestes et personnes',
      Icons.waving_hand_outlined,
      '👋🤚🖐️✋🖖👌🤏✌️🤞🤟🤘🤙👈👉👆👇☝️👍👎✊👊🤛🤜👏🙌👐🤲🤝🙏✍️💅🤳💪👂👃🧠👀👁️👄💋👶🧒👦👧🧑👱👨🧔👩🧓👴👵'
          '🙍🙎🙅🙆💁🙋🧏🙇🤦🤷👮👷🤴👸👳🧕🤵👰🤰🤱👼🦸🧚🧞💆💇🚶🧍🧎🏃💃🕺👯🧖🧘👭👫👬💑👪'),
  EmojiCategory('Amour', Icons.favorite_border_rounded,
      '❤️🧡💛💚💙💜🤎🖤🤍💔❣️💕💞💓💗💖💘💝💟💌💍💐🌹🥀🌷🌸🌺🌻🌼💒💑😍🥰😘😻💋🎁🎀🕊️✨🌙⭐'),
  EmojiCategory('Mariage', Icons.favorite_border_rounded, '💍💒💐👰🤵💑💏💌🕊️🎂🎊🎉✨❤️💖'),
  EmojiCategory('Nouveaux', Icons.auto_awesome_outlined, '🫪🫯🫈🫍🧑‍🩰🛘🪊🪎'),
  EmojiCategory(
      'Animaux et nature',
      Icons.eco_outlined,
      '🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🐔🐧🐦🐤🦆🦅🦉🐺🐴🦄🐝🦋🐌🐞🐢🐍🦎🐙🦀🐠🐟🐬🐳🦈🐊🐆🦓🦍🐘🦛🦏🐪🦒🐄🐎🐑🐐🐕🐈🐓'
          '🦚🦜🦢🐇🌵🎄🌲🌳🌴🌱🌿☘️🍀🍃🍂🍁🍄🐚🌾🌞🌝🌛🌜🌕🌙🌍💫⭐🌟✨⚡🔥🌈☀️⛅☁️🌧️⛈️❄️☃️💧💦☔🌊'),
  EmojiCategory(
      'Nourriture',
      Icons.restaurant_outlined,
      '🍏🍎🍐🍊🍋🍌🍉🍇🍓🍈🍒🍑🥭🍍🥥🥝🍅🍆🥑🥦🥬🥒🌶️🌽🥕🧄🧅🥔🍠🥐🍞🥖🧀🥚🍳🥞🍗🍖🍔🍟🍕🥪🥙🌮🌯🥗🥘🍝🍜🍲🍛'
          '🍣🍱🍤🍙🍚🍢🍧🍨🍦🥧🧁🍰🎂🍮🍭🍬🍫🍿🍩🍪🥜🍯🥛☕🍵🧃🥤🧊🍽️'),
  EmojiCategory('Activités', Icons.sports_soccer_outlined,
      '⚽🏀🏈⚾🎾🏐🏉🎱🏓🏸🥅⛳🎣🥊🥋🎽⛸️🏋️🤸⛹️🤺🏇🧘🏄🏊🚴🏆🥇🥈🥉🏅🎖️🎫🎪🤹🎭🎨🎬🎤🎧🎼🎹🥁🎷🎺🎸🎻🎲♟️🎯🎳🎮🧩'),
  EmojiCategory(
      'Voyages et lieux',
      Icons.directions_car_outlined,
      '🚗🚕🚙🚌🏎️🚓🚑🚒🚐🚚🛵🏍️🚲🛴🚨🚘🚖🚃🚄🚅🚂✈️🛫🛬💺🚀🛸🚁⛵🚤🛳️🚢⚓⛽🚦🗺️🗽🗼🏰🏟️🎡🎢🎠⛲⛱️🏖️🏝️🏜️🌋'
          '⛰️🏔️🏕️⛺🏠🏡🏢🏬🏥🏦🏨🏪🏫💒🏛️🕌🕋⛪🌅🌄🌠🎇🎆🌇🌆🏙️🌃🌌🌉'),
  EmojiCategory(
      'Objets',
      Icons.lightbulb_outline_rounded,
      '⌚📱💻⌨️🖥️📷📸🎥📞☎️📺📻⏰⌛⏳🔋💡🕯️💸💵💰💳💎🧰🔧🔨🔑🗝️🚪🛏️🛋️🧴🧹🧺🧼🛒👓🕶️👔👕👖🧣🧤🧥🧦👗👘🥻👚👛👜🎒'
          '👞👟👠👡👢👑👒🎩🎓🧢💄💍💼🎁🎈🎉🎊✉️📩💌📦📅📆📌📍✂️🖊️📝✏️🔍🔒🔓📖📚'),
  EmojiCategory(
      'Symboles',
      Icons.emoji_symbols_outlined,
      '💯✅☑️✔️❌➕➖➗♾️‼️⁉️❓❗💲♻️⭕🆗🆕🆓🆒🆙🔴🟠🟡🟢🔵🟣🟤⚫⚪🟥🟧🟨🟩🟦🟪⬛⬜🔶🔷🔸🔹🔺🔻💠🔘☪️☮️☯️🕉️✝️'
          '♈♉♊♋♌♍♎♏♐♑♒♓🔔🔕🎵🎶💤💢💬💭🗯️♠️♥️♦️♣️'),
  EmojiCategory(
      'Drapeaux',
      Icons.flag_outlined,
      '🇬🇳🇸🇳🇲🇱🇨🇮🇸🇱🇱🇷🇬🇼🇧🇫🇳🇪🇲🇷🇬🇲🇨🇻🇹🇬🇧🇯🇳🇬🇬🇭🇨🇲🇬🇦🇨🇬🇨🇩🇲🇦🇩🇿🇹🇳🇪🇬🇫🇷🇧🇪🇨🇭🇨🇦🇺🇸🇬🇧🇩🇪🇪🇸🇮🇹'
          '🇵🇹🇸🇦🇦🇪🇹🇷🇨🇳🇧🇷🏳️🏁🚩'),
];

/// Affichage d'un sticker (ou d'un emoji seul en grand). [play] : le mouvement est joué une fois en arrivant ;
/// un appui le rejoue. Sans [play] (historique, sélecteur), le sticker est immobile.
class StickerView extends StatefulWidget {
  const StickerView({super.key, required this.sticker, this.size = 96, this.play = false, this.replayOnTap = true});

  /// Emoji seul (message texte composé uniquement d'emojis) : petit « pop » d'arrivée, puis immobile.
  StickerView.emoji(String emoji, {super.key, this.size = 56, this.play = false, this.replayOnTap = true})
      : sticker = ZSticker('emoji', emoji);

  final ZSticker sticker;
  final double size;
  final bool play;
  final bool replayOnTap;

  @override
  State<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends State<StickerView> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  @override
  void initState() {
    super.initState();
    _c.value = 1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.play && !ZMotion.reduced(context)) _c.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _replay() {
    if (!ZMotion.reduced(context)) _c.forward(from: 0);
  }

  Widget _transform(double t, Widget child) {
    if (t >= 1) return child;
    final damp = 1 - Curves.easeOut.transform(t);
    final wave = t * 2 * math.pi;
    final s = widget.size;
    // Entrée : le sticker grandit de 70 % à 100 % sur le premier quart, sans dépasser.
    final entry = 0.7 + 0.3 * Curves.easeOutCubic.transform((t / 0.28).clamp(0.0, 1.0));
    final isEmoji = widget.sticker.id == 'emoji';
    if (isEmoji) return Transform.scale(scale: entry, child: child);
    final Matrix4 m;
    switch (widget.sticker.motion) {
      case StickerMotion.pulse:
        final k = 1 + 0.14 * math.sin(wave * 2) * damp;
        m = Matrix4.diagonal3Values(k, k, 1);
      case StickerMotion.flicker:
        final k = 1 + 0.08 * math.sin(wave * 4) * damp;
        m = Matrix4.diagonal3Values(k, k, 1);
      case StickerMotion.squeeze:
        final k = 0.13 * math.sin(wave * 2) * damp;
        m = Matrix4.diagonal3Values(1 + k, 1 - k, 1);
      case StickerMotion.wiggle:
        m = Matrix4.rotationZ(0.2 * math.sin(wave * 3) * damp);
      case StickerMotion.sway:
        m = Matrix4.rotationZ(0.22 * math.sin(wave * 1.5) * damp);
      case StickerMotion.wave:
        m = Matrix4.rotationZ(0.35 * math.sin(wave * 2.5) * damp);
      case StickerMotion.spin:
        m = Matrix4.rotationZ(Curves.easeOutCubic.transform(t) * 2 * math.pi);
      case StickerMotion.hop:
        m = Matrix4.translationValues(0, -(math.sin(wave * 2).abs()) * 0.14 * s * damp, 0);
      case StickerMotion.sparkle:
        final k = 1 + 0.17 * math.sin(wave * 3) * damp;
        m = Matrix4.rotationZ(0.12 * math.sin(wave * 2) * damp)..scale(k, 2 - k, 1);
      case StickerMotion.bounce:
        final k = 1 + 0.13 * math.sin(wave * 2) * damp;
        m = Matrix4.translationValues(0, -0.08 * s * math.sin(wave * 2).abs() * damp, 0)..scale(k, k, 1);
    }
    return Transform.scale(
      scale: entry,
      child: Transform(alignment: Alignment.center, transform: m, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sticker = widget.sticker;
    final size = widget.size;
    final caption = sticker.caption;
    final glyph = Text(sticker.emoji, style: TextStyle(fontSize: size * (caption == null ? 0.72 : 0.6), height: 1));
    Widget art = SizedBox(
      width: size,
      height: size,
      child: caption == null
          ? Center(child: glyph)
          : Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
              Align(alignment: const Alignment(0, -0.55), child: glyph),
              Align(
                alignment: const Alignment(0, 0.92),
                child: Transform.rotate(angle: -0.06, child: _StickerCaption(caption, size: size)),
              ),
            ]),
    );
    art = AnimatedBuilder(animation: _c, builder: (context, child) => _transform(_c.value, child!), child: art);
    final label = caption ?? sticker.emoji;
    if (!widget.replayOnTap) return Semantics(label: label, child: art);
    return Semantics(
      label: label,
      button: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _replay, child: art),
    );
  }
}

/// Légende d'un sticker : étiquette blanche épaisse, comme une étiquette découpée.
class _StickerCaption extends StatelessWidget {
  const _StickerCaption(this.text, {required this.size});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        constraints: BoxConstraints(maxWidth: size * 1.05),
        padding: EdgeInsets.symmetric(horizontal: size * 0.07, vertical: size * 0.025),
        decoration: BoxDecoration(
          color: ZColors.surface,
          borderRadius: BorderRadius.circular(size * 0.09),
          border: Border.all(color: ZColors.ink, width: math.max(1.2, size * 0.018)),
          boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              maxLines: 1,
              style: GoogleFonts.sora(
                  fontSize: size * 0.15, fontWeight: FontWeight.w700, color: ZColors.ink, height: 1.1)),
        ),
      );
}
