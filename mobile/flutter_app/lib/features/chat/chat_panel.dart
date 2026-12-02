import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import 'chat_stickers.dart';

const _recentKey = 'zaya_recent_emojis';

/// Panneau Emojis / Stickers de la messagerie. Il prend la place du clavier, à la même hauteur : passer de l'un
/// à l'autre ne fait rien sauter à l'écran.
class EmojiStickerPanel extends StatefulWidget {
  const EmojiStickerPanel({
    super.key,
    required this.height,
    required this.onEmoji,
    required this.onBackspace,
    required this.onSticker,
    required this.onBigEmoji,
    this.stickersEnabled = true,
    this.zayaPackEnabled = false,
  });
  final double height;
  final ValueChanged<String> onEmoji;
  final VoidCallback onBackspace;
  final ValueChanged<ZSticker> onSticker;
  final ValueChanged<String> onBigEmoji;

  /// Stickers animés acceptés par le serveur (réglage `animated_stickers_enabled`).
  final bool stickersEnabled;

  /// Stickers ZAYA à légende (migration 0072).
  final bool zayaPackEnabled;

  @override
  State<EmojiStickerPanel> createState() => _EmojiStickerPanelState();
}

class _EmojiStickerPanelState extends State<EmojiStickerPanel> {
  static int _lastTab = 0;
  late int _tab = _lastTab;
  List<String> _recent = const [];
  final _scroll = ScrollController();
  final _sectionKeys = <String, GlobalKey>{};
  String? _currentCategory;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getStringList(_recentKey);
      if (mounted && saved != null && saved.isNotEmpty) setState(() => _recent = saved);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(String emoji) {
    widget.onEmoji(emoji);
    final next = [emoji, ..._recent.where((e) => e != emoji)].take(24).toList();
    // La rangée « Récents » n'est mise à jour qu'à la prochaine ouverture : la grille ne bouge pas sous le doigt.
    SharedPreferences.getInstance().then((prefs) => prefs.setStringList(_recentKey, next), onError: (Object _) {});
  }

  void _jumpTo(String label) {
    setState(() => _currentCategory = label);
    final ctx = _sectionKeys[label]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: ZMotion.of(context, ZMotion.medium), curve: Curves.easeOutCubic);
    } else {
      // Section pas encore construite (plus bas dans la liste) : on fait défiler par étapes jusqu'à elle.
      final index = emojiCategories.indexWhere((c) => c.label == label);
      final approx = index * 330.0;
      _scroll.animateTo(approx.clamp(0, _scroll.position.maxScrollExtent),
          duration: ZMotion.of(context, ZMotion.medium), curve: Curves.easeOutCubic);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final again = _sectionKeys[label]?.currentContext;
        if (again != null) Scrollable.ensureVisible(again);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stickers = widget.stickersEnabled;
    return Container(
      height: widget.height,
      decoration: const BoxDecoration(
        color: ZColors.surface,
        border: Border(top: BorderSide(color: ZColors.line, width: 0.8)),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
          child: Row(children: [
            const SizedBox(width: 44),
            Expanded(
              child: Center(
                child: _Segmented(
                  index: _tab,
                  labels: const ['Emojis', 'Stickers'],
                  icons: const [Icons.emoji_emotions_outlined, Icons.sticky_note_2_outlined],
                  onChanged: (i) => setState(() => _tab = _lastTab = i),
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: _tab == 0
                  ? IconButton(
                      tooltip: 'Effacer',
                      onPressed: widget.onBackspace,
                      icon: const Icon(Icons.backspace_outlined, color: ZColors.ink2, size: 22),
                    )
                  : null,
            ),
          ]),
        ),
        Expanded(
          child: IndexedStack(index: _tab, children: [
            _emojiTab(),
            stickers
                ? _stickerTab()
                : Center(
                    child: Text('Les stickers sont momentanément indisponibles.',
                        style: GoogleFonts.inter(fontSize: 14, color: ZColors.muted)),
                  ),
          ]),
        ),
      ]),
    );
  }

  Widget _emojiTab() {
    final sections = <(String, IconData, List<String>)>[
      if (_recent.isNotEmpty) ('Récents', Icons.access_time_rounded, _recent),
      for (final c in emojiCategories) (c.label, c.icon, c.list),
    ];
    return Column(children: [
      Expanded(
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            for (final (label, _, emojis) in sections) ...[
              SliverToBoxAdapter(
                child: Padding(
                  key: _sectionKeys.putIfAbsent(label, GlobalKey.new),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Text(label, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: ZColors.muted)),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _EmojiCell(emoji: emojis[i], onTap: () => _pick(emojis[i])),
                    childCount: emojis.length,
                  ),
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
          ],
        ),
      ),
      Container(
        height: 44,
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: ZColors.line, width: 0.8))),
        child: Row(children: [
          for (final (label, icon, _) in sections)
            Expanded(
              child: Tooltip(
                message: label,
                child: InkResponse(
                  onTap: () => _jumpTo(label),
                  radius: 22,
                  child: Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _currentCategory == label ? ZColors.fill : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 20, color: _currentCategory == label ? ZColors.ink : ZColors.subtle),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _stickerTab() {
    final packs = <(String, List<Widget>)>[
      if (widget.zayaPackEnabled)
        (
          'ZAYA',
          [
            for (final s in zayaStickers)
              _StickerCell(
                label: s.caption ?? s.emoji,
                onTap: () => widget.onSticker(s),
                child: StickerView(sticker: s, size: 78, replayOnTap: false),
              ),
          ]
        ),
      (
        'Animés',
        [
          for (final s in baseStickers)
            _StickerCell(
              label: s.emoji,
              onTap: () => widget.onSticker(s),
              child: StickerView(sticker: s, size: 64, replayOnTap: false),
            ),
        ]
      ),
      (
        'Grands emojis',
        [
          for (final e in bigEmojis)
            _StickerCell(
              label: e,
              onTap: () => widget.onBigEmoji(e),
              child: Text(e, style: const TextStyle(fontSize: 40, height: 1)),
            ),
        ]
      ),
    ];
    return CustomScrollView(slivers: [
      for (final (title, cells) in packs) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Text(title, style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: ZColors.muted)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          sliver: SliverGrid.count(crossAxisCount: 4, mainAxisSpacing: 6, crossAxisSpacing: 6, children: cells),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
    ]);
  }
}

class _EmojiCell extends StatelessWidget {
  const _EmojiCell({required this.emoji, required this.onTap});
  final String emoji;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkResponse(
        onTap: onTap,
        radius: 22,
        child: Center(child: Text(emoji, style: const TextStyle(fontSize: 28, height: 1.1))),
      );
}

class _StickerCell extends StatelessWidget {
  const _StickerCell({required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Envoyer : $label',
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Center(child: child),
          ),
        ),
      );
}

/// Sélecteur à deux pastilles (Emojis / Stickers).
class _Segmented extends StatelessWidget {
  const _Segmented({required this.index, required this.labels, required this.icons, required this.onChanged});
  final int index;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: ZColors.fill, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < labels.length; i++)
            Semantics(
              button: true,
              selected: i == index,
              label: labels[i],
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: ZMotion.of(context, ZMotion.fast),
                  width: 64,
                  height: 32,
                  decoration: BoxDecoration(
                    color: i == index ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: i == index
                        ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 4, offset: Offset(0, 1))]
                        : null,
                  ),
                  child: Icon(icons[i], size: 20, color: i == index ? ZColors.ink : ZColors.muted),
                ),
              ),
            ),
        ]),
      );
}
