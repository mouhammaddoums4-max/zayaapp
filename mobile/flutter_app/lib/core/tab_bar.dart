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

/// Barre d'onglets ZAYA, sobre comme les grandes applications : icône pleine et libellé foncés pour l'onglet
/// ouvert, gris pour les autres ; seules les pastilles de nouveauté sont roses. À la sélection, l'icône fait un
/// petit « pop » (réduction puis retour à sa taille), sans rebond ni décalage de la barre.
class ZayaTabBar extends StatelessWidget {
  const ZayaTabBar({
    super.key,
    required this.index,
    required this.onChanged,
    required this.items,
    this.badges = const <int, int>{},
  });

  final int index;
  final ValueChanged<int> onChanged;
  final List<ZTabItem> items;

  /// Compteurs par position d'onglet (0 = pas de pastille).
  final Map<int, int> badges;

  @override
  Widget build(BuildContext context) {
    // Barre du téléphone transparente sur le blanc de la barre d'onglets, icônes sombres (voir zSystemUi).
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: zSystemUi,
      child: Material(
        color: Colors.white,
        shape: const Border(top: BorderSide(color: ZColors.line, width: 0.8)),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _TabButton(
                    item: items[i],
                    selected: i == index,
                    badge: badges[i] ?? 0,
                    onTap: () => onChanged(i),
                  ),
                ),
            ]),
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
    final icon = item.builder?.call(selected, color) ??
        Icon(selected ? item.activeIcon : item.icon, color: color, size: 25);
    return Semantics(
      button: true,
      selected: selected,
      label: badge > 0 ? '${item.label}, $badge nouveautés' : item.label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 34,
        highlightColor: Colors.transparent,
        splashColor: ZColors.ink.withValues(alpha: 0.06),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 44,
            height: 28,
            child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
              // Petit « pop » à la sélection : l'icône se resserre puis reprend sa taille (jamais plus grande).
              TweenAnimationBuilder<double>(
                key: ValueKey<bool>(selected),
                tween: Tween<double>(begin: selected && !ZMotion.reduced(context) ? 0.82 : 1, end: 1),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                child: icon,
              ),
              if (badge > 0)
                Positioned(
                  top: -4,
                  left: 24,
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
                          fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white, height: 1.25),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 3),
          // Même graisse pour tous les libellés : un libellé qui s'épaissit change de largeur et « bouge ».
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(item.label,
                maxLines: 1,
                style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: color, height: 1.2)),
          ),
        ]),
      ),
    );
  }
}
