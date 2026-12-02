import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Barres du téléphone : transparentes en haut ; en bas, bande de la couleur des pages avec des icônes
/// lisibles (sombres en mode clair, claires en mode sombre).
SystemUiOverlayStyle get zSystemUi => ZColor.dark ? _systemUiDark : _systemUiLight;

const _systemUiLight = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemStatusBarContrastEnforced: false,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarDividerColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

const _systemUiDark = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemStatusBarContrastEnforced: false,
  systemNavigationBarColor: Color(0xFF111115),
  systemNavigationBarDividerColor: Color(0xFF111115),
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

/// Couleur de la bande posée sous les boutons de navigation du téléphone (voir `ZayaApp`). Par défaut celle des
/// pages ; un écran immersif (Premium) la remplace le temps de son affichage, puis la remet à null.
final ValueNotifier<Color?> zNavBand = ValueNotifier<Color?>(null);

/// Variante pour un contenu sombre ou une photo en haut de l'écran : icônes d'état claires.
SystemUiOverlayStyle get zSystemUiOnBrand =>
    zSystemUi.copyWith(statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark);

/// Couleur ZAYA qui suit le thème du téléphone (mode sombre du 01/12/2026).
///
/// Reste une constante (utilisable dans les `const`) : la valeur claire est donnée à la construction, la valeur
/// sombre est soit choisie à la main ([ZColor.pair]), soit calculée ([ZColor]) — un aplat clair devient un aplat
/// sombre de même teinte. Le choix se fait au moment du dessin, d'après [ZColor.dark], posé par l'application
/// au démarrage et à chaque changement de thème du téléphone (voir `ZayaApp`).
class ZColor extends Color {
  /// Couleur claire ; sa version sombre est calculée.
  const ZColor(int light) : _light = light, _dark = null, super(light);

  /// Couleur claire et couleur sombre choisies à la main.
  const ZColor.pair(int light, int dark) : _light = light, _dark = dark, super(light);

  final int _light;
  final int? _dark;

  /// Vrai quand le téléphone est en mode sombre.
  static bool dark = false;

  static final Map<int, Color> _computed = <int, Color>{};

  /// Valeur claire, quel que soit le thème.
  Color get light => Color(_light);

  /// Valeur sombre, quel que soit le thème.
  Color get night {
    final d = _dark;
    if (d != null) return Color(d);
    return _computed[_light] ??= _darken(Color(_light));
  }

  /// Aplat clair → aplat sombre de même teinte, peu saturé ; couleur foncée → couleur claire.
  static Color _darken(Color c) {
    final hsl = HSLColor.fromColor(c);
    if (hsl.lightness >= 0.5) {
      return hsl
          .withLightness((0.12 + (1 - hsl.lightness) * 0.45).clamp(0.1, 0.32))
          .withSaturation((hsl.saturation * 0.45).clamp(0.0, 0.5))
          .toColor();
    }
    return hsl.withLightness((1 - hsl.lightness).clamp(0.7, 0.95)).toColor();
  }

  @override
  double get a => dark ? night.a : super.a;

  @override
  double get r => dark ? night.r : super.r;

  @override
  double get g => dark ? night.g : super.g;

  @override
  double get b => dark ? night.b : super.b;
}

/// Tokens de couleur ZAYA — voir documentation/design/DESIGN_SYSTEM.md.
///
/// Refonte du 26/11/2026 (demande du propriétaire : « moins de couleur, pas trop de rose, pas de texte rose ») :
/// l'interface est neutre (blanc, encre, gris). Le rose de marque ([brand]) est réservé au logo, au bouton d'action
/// principal, au bouton d'envoi de la messagerie, aux pastilles de nouveauté et au « J'aime ». Jamais pour du texte.
/// [primary], [primaryDark] et [primarySoft] restent pour les écrans existants, mais désignent désormais l'encre
/// et un gris très clair : les icônes, liens et éléments sélectionnés de toute l'application deviennent neutres.
///
/// Mode sombre (01/12/2026) : chaque token neutre a sa valeur sombre (fond presque noir, texte presque blanc). Les
/// couleurs de marque (rose, or, turquoise, bleu vérifié) restent identiques. [inverse] / [onInverse] servent aux
/// éléments « pleins » (pastille d'onglet, puce forte) : encre sur blanc en clair, blanc cassé sur noir en sombre.
class ZColors {
  // ── Marque (identique dans les deux thèmes)
  static const brand = Color(0xFFF23B78);
  static const brandDark = Color(0xFFD72B63);
  static const brandSoft = ZColor.pair(0xFFFCEAF0, 0xFF3A1F2A);
  static const coral = Color(0xFFF36D5D);
  static const gradientStart = Color(0xFFFA3976);
  static const gradientEnd = coral;
  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gradientStart, gradientEnd],
  );

  // ── Interface neutre
  static const ink = ZColor.pair(0xFF111114, 0xFFF3F3F6);
  static const ink2 = ZColor.pair(0xFF3B3B42, 0xFFD2D2DA);
  static const muted = ZColor.pair(0xFF6B6B74, 0xFFA3A3AD);
  static const subtle = ZColor.pair(0xFF9B9BA3, 0xFF73737D);
  static const line = ZColor.pair(0xFFEAEAEE, 0xFF2B2B33);

  /// Fond des champs, puces et surfaces secondaires.
  static const fill = ZColor.pair(0xFFF3F3F6, 0xFF24242B);

  /// Accent d'interface (icônes actives, liens, sélection) : l'encre, plus le rose.
  static const primary = ink;
  static const primaryDark = ink;
  static const primarySoft = ZColor.pair(0xFFF2F2F5, 0xFF26262D);

  /// Élément plein (pastille d'onglet, puce forte, bulle envoyée) et son contenu.
  static const inverse = ZColor.pair(0xFF111114, 0xFFF3F3F6);
  static const onInverse = ZColor.pair(0xFFFFFFFF, 0xFF111114);

  /// Fond de toutes les pages : blanc pur en clair (demande du propriétaire), presque noir en sombre.
  static const bg = ZColor.pair(0xFFFFFFFF, 0xFF111115);

  /// Cartes et feuilles posées sur la page.
  static const surface = ZColor.pair(0xFFFFFFFF, 0xFF1C1C22);
  static const verified = Color(0xFF1D7FE0);
  static const premium = Color(0xFFC8962E);
  static const danger = ZColor.pair(0xFFD92D20, 0xFFFF6B5E);
  static const dangerSoft = ZColor.pair(0xFFFEECEB, 0xFF3A1D1B);
  static const success = ZColor.pair(0xFF12805C, 0xFF3CC891);
  static const warningSoft = ZColor.pair(0xFFFFF6E0, 0xFF352B14);
  static const warning = ZColor.pair(0xFF7A5300, 0xFFF0C468);

  /// Point « en ligne ».
  static const online = Color(0xFF22C55E);

  /// Cartes mises en avant (Premium, portefeuille, invitations) : encre profonde au lieu du dégradé rose.
  static const darkGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B1B20), Color(0xFF34343C)],
  );

  /// Avatar sans photo : gris doux, initiale foncée.
  static const placeholder = ZColor.pair(0xFFE9E9EE, 0xFF2A2A31);
  static const placeholderGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [ZColor.pair(0xFFEDEDF1, 0xFF2C2C34), ZColor.pair(0xFFDCDCE2, 0xFF222229)],
  );

  // ── Refonte « plate » du 01/12/2026 : panneaux sable qui regroupent des cartes blanches, aplats doux pour les
  // illustrations, une couleur franche par action secondaire (fleurs, boost) et l'or pour Premium.
  /// Panneau qui regroupe une section (cartes blanches posées dessus).
  static const sand = ZColor.pair(0xFFF5F1EA, 0xFF19181A);
  static const sandDeep = ZColor.pair(0xFFEDE6DB, 0xFF2A2724);

  /// Aplats des illustrations et des tuiles de rubrique.
  static const blush = ZColor.pair(0xFFFAC3D2, 0xFF4A2433);
  static const blushSoft = ZColor.pair(0xFFFDE8EE, 0xFF35212A);
  static const mint = ZColor.pair(0xFFCFEDE5, 0xFF1B3832);
  static const sky = ZColor.pair(0xFFD9E8FB, 0xFF1D2B3E);
  static const lilac = ZColor.pair(0xFFE4E0F7, 0xFF292640);
  static const peach = ZColor.pair(0xFFFFE3CC, 0xFF3B2A1C);
  static const lemon = ZColor.pair(0xFFFFF1C2, 0xFF36301C);

  /// Actions secondaires : fleurs (indigo) et boost (turquoise).
  static const indigo = ZColor.pair(0xFF45457E, 0xFF7C7CD6);
  static const teal = Color(0xFF0FB69A);

  /// Bandeau Premium : or chaud, sobre.
  static const gold = ZColor.pair(0xFFA27F1C, 0xFFD9B24A);
  static const goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF8E6E14), Color(0xFFB8922E)],
  );

  /// Fond de l'écran de match : prune profonde vers le rose de marque.
  static const matchGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF2A0D1F), Color(0xFF6E1640), Color(0xFFE0336F)],
    stops: [0, 0.55, 1],
  );

  // ── Messagerie
  static const chatBg = ZColor.pair(0xFFF5F3F0, 0xFF0E0E11);
  static const bubbleMine = ZColor.pair(0xFF151515, 0xFF34343E);
  static const bubbleTheirs = ZColor.pair(0xFFFFFFFF, 0xFF1F1F26);
  static const tickRead = Color(0xFF1D8CF0);
}

class ZSpace {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32;
}

class ZRadius {
  static const double sm = 10, md = 14, lg = 20, xl = 28;
}

/// Transition de page commune à toute l'application (MaterialPageRoute et [zRoute]) : la nouvelle page glisse
/// depuis la droite, la page quittée recule légèrement (effet de profondeur), sans fondu ni clignotement.
/// Rien ne bouge si le téléphone demande de réduire les animations.
class ZPageTransitionsBuilder extends PageTransitionsBuilder {
  const ZPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => ZSlideTransition(animation: animation, secondaryAnimation: secondaryAnimation, child: child);
}

class ZSlideTransition extends StatelessWidget {
  const ZSlideTransition({super.key, required this.animation, required this.secondaryAnimation, required this.child});
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  static final _in = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero);
  static final _out = Tween<Offset>(begin: Offset.zero, end: const Offset(-0.22, 0));

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return child;
    final primary = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    final secondary = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: _out.animate(secondary),
      child: SlideTransition(
        position: _in.animate(primary),
        child: DecoratedBox(
          // Fine ombre sur le bord gauche de la page qui arrive, comme une feuille posée par-dessus.
          decoration: const BoxDecoration(
            boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 18, offset: Offset(-4, 0))],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Indicateur d'onglet en pastille, légèrement en retrait de la case de l'onglet.
class ZPillIndicator extends Decoration {
  const ZPillIndicator({
    this.color = ZColors.ink,
    this.insets = const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
  });
  final Color color;
  final EdgeInsets insets;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _ZPillPainter(this);
}

class _ZPillPainter extends BoxPainter {
  _ZPillPainter(this.decoration);
  final ZPillIndicator decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final rect = decoration.insets.deflateRect(offset & size);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      Paint()
        ..color = decoration.color
        ..isAntiAlias = true,
    );
  }
}

/// Titre d'en-tête des écrans (Mariage, Explorer, Affinités, Profil, Foyer, Messages, Notifications…) : une seule
/// taille partout, plus discrète (demande du propriétaire, 02/12/2026). La barre garde sa hauteur standard et ne
/// change ni de couleur ni d'ombre au défilement.
TextStyle zScreenTitle([Color? color]) =>
    GoogleFonts.sora(fontSize: 20, fontWeight: FontWeight.w700, color: color ?? ZColors.ink, height: 1.2);

ThemeData buildZayaTheme({bool dark = false}) {
  final base = ThemeData(
    useMaterial3: true,
    // Surfaces neutres : Material 3 teinterait sinon feuilles, dialogues et menus avec la couleur de départ.
    colorScheme: ColorScheme.fromSeed(
      seedColor: ZColors.ink.light,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: ZColors.ink,
      onPrimary: ZColors.onInverse,
      secondary: ZColors.brand,
      onSecondary: Colors.white,
      surface: ZColors.surface,
      onSurface: ZColors.ink,
      onSurfaceVariant: ZColors.muted,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: ZColors.surface,
      surfaceContainerLow: ZColors.surface,
      surfaceContainer: const ZColor.pair(0xFFF7F7F9, 0xFF1F1F25),
      surfaceContainerHigh: ZColors.surface,
      surfaceContainerHighest: ZColors.fill,
      outline: const ZColor.pair(0xFFD9D9DF, 0xFF3A3A44),
      outlineVariant: ZColors.line,
      error: ZColors.danger,
      primaryContainer: ZColors.primarySoft,
      onPrimaryContainer: ZColors.ink,
      secondaryContainer: ZColors.primarySoft,
      onSecondaryContainer: ZColors.ink,
    ),
    scaffoldBackgroundColor: ZColors.bg,
    splashFactory: InkRipple.splashFactory,
  );
  // Police Inter appliquée à chaque style du thème (google_fonts ne fournit que des TextStyle,
  // compatibles avec le paquet material_ui).
  TextStyle? inter(TextStyle? style) => style == null ? null : GoogleFonts.inter(textStyle: style);
  final t = base.textTheme;
  final text = TextTheme(
    displayLarge: inter(t.displayLarge),
    displayMedium: inter(t.displayMedium),
    displaySmall: inter(t.displaySmall),
    headlineLarge: inter(t.headlineLarge),
    headlineMedium: inter(t.headlineMedium),
    headlineSmall: inter(t.headlineSmall),
    titleLarge: inter(t.titleLarge),
    titleMedium: inter(t.titleMedium),
    titleSmall: inter(t.titleSmall),
    bodyLarge: inter(t.bodyLarge),
    bodyMedium: inter(t.bodyMedium),
    bodySmall: inter(t.bodySmall),
    labelLarge: inter(t.labelLarge),
    labelMedium: inter(t.labelMedium),
    labelSmall: inter(t.labelSmall),
  ).apply(bodyColor: ZColors.ink, displayColor: ZColors.ink);
  TextStyle sora(double size, FontWeight w) =>
      GoogleFonts.sora(fontSize: size, fontWeight: w, color: ZColors.ink, height: 1.2);
  TextStyle interStyle(double size, FontWeight w, [Color color = ZColors.ink]) =>
      GoogleFonts.inter(fontSize: size, fontWeight: w, color: color);

  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(99));
  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(ZRadius.md),
    borderSide: color == Colors.transparent ? BorderSide.none : BorderSide(color: color, width: width),
  );

  return base.copyWith(
    textTheme: text.copyWith(
      headlineLarge: sora(30, FontWeight.w700),
      headlineMedium: sora(24, FontWeight.w700),
      titleLarge: sora(20, FontWeight.w600),
      titleMedium: sora(16.5, FontWeight.w600),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 15, height: 1.45),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 13.5, height: 1.4, color: ZColors.muted),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: ZPageTransitionsBuilder(),
        TargetPlatform.iOS: ZPageTransitionsBuilder(),
        TargetPlatform.windows: ZPageTransitionsBuilder(),
        TargetPlatform.linux: ZPageTransitionsBuilder(),
        TargetPlatform.macOS: ZPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: ZColors.bg,
      foregroundColor: ZColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: zScreenTitle(),
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      iconTheme: const IconThemeData(color: ZColors.ink),
      actionsIconTheme: const IconThemeData(color: ZColors.ink),
    ),
    iconTheme: const IconThemeData(color: ZColors.ink),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ZColors.brand,
        foregroundColor: Colors.white,
        disabledBackgroundColor: ZColors.fill,
        disabledForegroundColor: ZColors.subtle,
        elevation: 0,
        minimumSize: const Size.fromHeight(52),
        shape: pill,
        textStyle: interStyle(16, FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: ZColors.fill,
        foregroundColor: ZColors.ink,
        elevation: 0,
        minimumSize: const Size.fromHeight(52),
        shape: pill,
        textStyle: interStyle(16, FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ZColors.ink,
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: ZColor.pair(0xFFDCDCE2, 0xFF3A3A44), width: 1.2),
        shape: pill,
        textStyle: interStyle(16, FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ZColors.ink,
        textStyle: interStyle(15, FontWeight.w600),
        shape: pill,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ZColors.fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: interStyle(15, FontWeight.w400, ZColors.subtle),
      labelStyle: interStyle(15, FontWeight.w500, ZColors.muted),
      floatingLabelStyle: interStyle(14, FontWeight.w600, ZColors.ink),
      prefixIconColor: ZColors.muted,
      suffixIconColor: ZColors.muted,
      border: field(Colors.transparent),
      enabledBorder: field(Colors.transparent),
      focusedBorder: field(ZColors.ink, 1.2),
      errorBorder: field(ZColors.danger),
      focusedErrorBorder: field(ZColors.danger, 1.4),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: ZColors.ink,
      selectionColor: ZColors.ink.withValues(alpha: 0.14),
      selectionHandleColor: ZColors.ink,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ZColors.onInverse : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ZColors.primary : const ZColor.pair(0xFFD8D4D8, 0xFF3A3A42),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      overlayColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? ZColors.primary.withValues(alpha: 0.14)
            : ZColors.ink.withValues(alpha: 0.08),
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashRadius: 24,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ZColors.ink : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(ZColors.onInverse),
      side: const BorderSide(color: ZColor.pair(0xFFC4C4CC, 0xFF5A5A64), width: 1.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ZColors.ink : const ZColor.pair(0xFFC4C4CC, 0xFF5A5A64),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ZColors.ink,
      linearTrackColor: ZColors.line,
      circularTrackColor: Colors.transparent,
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: ZColors.ink,
      inactiveTrackColor: ZColors.line,
      thumbColor: ZColors.ink,
      overlayColor: Color(0x14111114),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: ZColors.surface,
      selectedColor: ZColors.primarySoft,
      checkmarkColor: ZColors.ink,
      side: const BorderSide(color: ZColors.line),
      shape: pill,
      labelStyle: interStyle(13.5, FontWeight.w500),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: ZColors.surface,
      indicatorColor: Colors.transparent,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => interStyle(
          11.5,
          states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          states.contains(WidgetState.selected) ? ZColors.ink : ZColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(color: states.contains(WidgetState.selected) ? ZColors.ink : ZColors.muted),
      ),
    ),
    // Onglets en pastille (refonte du 01/12/2026) : l'onglet ouvert est une pastille foncée qui glisse d'un
    // onglet à l'autre ; plus de trait de séparation sous la barre.
    tabBarTheme: TabBarThemeData(
      labelColor: ZColors.onInverse,
      unselectedLabelColor: ZColors.muted,
      indicator: const ZPillIndicator(),
      indicatorSize: TabBarIndicatorSize.tab,
      indicatorAnimation: TabIndicatorAnimation.elastic,
      dividerColor: Colors.transparent,
      dividerHeight: 0,
      splashBorderRadius: BorderRadius.circular(99),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      labelPadding: const EdgeInsets.symmetric(horizontal: 12),
      labelStyle: interStyle(14.5, FontWeight.w700),
      unselectedLabelStyle: interStyle(14.5, FontWeight.w600),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: ZColors.ink,
      textColor: ZColors.ink,
      titleTextStyle: interStyle(15.5, FontWeight.w500),
      subtitleTextStyle: interStyle(13, FontWeight.w400, ZColors.muted),
    ),
    cardTheme: CardThemeData(
      color: ZColors.sand,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.lg + 2)),
    ),
    dividerTheme: const DividerThemeData(color: ZColors.line, space: 1, thickness: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ZColors.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: ZColors.surface,
      modalBarrierColor: Color(0x66000000),
      dragHandleColor: ZColor.pair(0xFFD6D6DC, 0xFF44444C),
      dragHandleSize: Size(36, 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ZColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: interStyle(18, FontWeight.w700),
      contentTextStyle: GoogleFonts.inter(fontSize: 15, height: 1.45, color: ZColors.ink2),
      iconColor: ZColors.ink,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ZColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: const Color(0x33000000),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: interStyle(15, FontWeight.w500),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ZColors.ink,
      contentTextStyle: interStyle(14, FontWeight.w500, ZColors.onInverse),
      actionTextColor: ZColors.onInverse,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: ZColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: interStyle(12.5, FontWeight.w500, ZColors.onInverse),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: ZColors.brand,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: CircleBorder(),
    ),
    badgeTheme: const BadgeThemeData(backgroundColor: ZColors.brand, textColor: Colors.white),
  );
}
