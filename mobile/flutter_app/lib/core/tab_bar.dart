import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import 'motion.dart';
import 'theme.dart';

class ZTabItem {
  const ZTabItem({this.icon, this.activeIcon, required this.label, this.builder})
    : assert(builder != null || (icon != null && activeIcon != null));
  final IconData? icon;
  final IconData? activeIcon;
  final String label;

  /// Icône dessinée (bague, cœurs, photo de profil…) à la place d'une icône Material.
  final Widget Function(bool selected, Color color)? builder;
}

/// Barre d'onglets ZAYA (refonte du 01/12/2026) : plate et blanche. Une pastille rose poudré se pose derrière
/// l'icône de l'onglet ouvert et glisse d'un onglet à l'autre ; icône et libellé restent foncés (jamais de texte
/// rose). [separatorBefore] place un fin trait vertical avant un onglet à part (l'espace « Foyer »).
/// Le glissement est coupé si le téléphone demande de réduire les animations.
class ZayaTabBar extends StatelessWidget {
  const ZayaTabBar({
    super.key,
    required this.index,
    required this.onChanged,
    required this.items,
    this.badges = const <int, int>{},
    this.separatorBefore,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final List<ZTabItem> items;

  /// Compteurs par position d'onglet (0 = pas de pastille).
  final Map<int, int> badges;

  /// Position de l'onglet précédé d'un séparateur (aucun si null).
  final int? separatorBefore;

  static const double _barHeight = 62;
  static const double _iconTop = 7;
  static const double _pillWidth = 56;
  static const double _pillHeight = 32;
  static const double _separatorWidth = 13;

  @override
  Widget build(BuildContext context) {
    final sep = separatorBefore;
    final hasSeparator = sep != null && sep > 0 && sep < items.length;
    // Barre du téléphone transparente sur le blanc de la barre d'onglets, icônes sombres (voir zSystemUi).
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: zSystemUi,
      child: Material(
        color: ZColors.surface,
        shape: const Border(top: BorderSide(color: ZColors.line, width: 0.8)),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: _barHeight,
            child: LayoutBuilder(
              builder: (context, box) {
                final tabWidth = (box.maxWidth - (hasSeparator ? _separatorWidth : 0)) / items.length;
                double centerOf(int i) =>
                    tabWidth * i + tabWidth / 2 + (hasSeparator && i >= sep ? _separatorWidth : 0);
                return Stack(
                  children: [
                    // La pastille de l'onglet ouvert : un seul élément qui glisse, plutôt qu'un fondu par onglet.
                    AnimatedPositioned(
                      duration: ZMotion.of(context, const Duration(milliseconds: 360)),
                      curve: Curves.easeOutCubic,
                      left: centerOf(index.clamp(0, items.length - 1)) - _pillWidth / 2,
                      top: _iconTop,
                      width: _pillWidth,
                      height: _pillHeight,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: ZColors.blushSoft,
                          borderRadius: BorderRadius.all(Radius.circular(99)),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < items.length; i++) ...[
                          if (hasSeparator && i == sep)
                            const SizedBox(
                              width: _separatorWidth,
                              child: Center(
                                child: SizedBox(width: 1, height: 30, child: ColoredBox(color: ZColors.line)),
                              ),
                            ),
                          SizedBox(
                            width: tabWidth,
                            child: _TabButton(
                              item: items[i],
                              selected: i == index,
                              badge: badges[i] ?? 0,
                              onTap: () => onChanged(i),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.item, required this.selected, required this.badge, required this.onTap});
  final ZTabItem item;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? ZColors.ink : ZColors.muted;
    final icon =
        item.builder?.call(selected, color) ?? Icon(selected ? item.activeIcon : item.icon, color: color, size: 24);
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '${item.label}, $badge nouveautés' : item.label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.max,
          children: [
            const SizedBox(height: ZayaTabBar._iconTop),
            SizedBox(
              width: ZayaTabBar._pillWidth,
              height: ZayaTabBar._pillHeight,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  // Petit « pop » à la sélection : l'icône se resserre puis reprend sa taille (jamais plus grande).
                  TweenAnimationBuilder<double>(
                    key: ValueKey<bool>(selected),
                    tween: Tween<double>(begin: selected && !ZMotion.reduced(context) ? 0.8 : 1, end: 1),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                    child: icon,
                  ),
                  if (badge > 0)
                    Positioned(
                      top: -2,
                      left: 32,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ZColors.brand,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: Colors.white, width: 1.8),
                        ),
                        child: Text(
                          badge > 99 ? '99+' : '$badge',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // Même graisse pour tous les libellés : un libellé qui s'épaissit change de largeur et « bouge ».
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: ZMotion.of(context, ZMotion.fast),
                  style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: color, height: 1.2),
                  child: Text(item.label, maxLines: 1),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
