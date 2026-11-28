import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Barres du téléphone (Android) transparentes : l'application s'affiche en plein écran (main.dart), sous la barre
/// d'état et sous la barre de navigation, qui prennent donc la couleur de l'écran affiché.
/// Icônes sombres sur les écrans clairs ; [zSystemUiOnBrand] sur les écrans sombres ou photo plein écran.
const zSystemUi = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemStatusBarContrastEnforced: false,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

/// Variante pour les écrans sombres (photo plein écran, accueil) : icônes claires.
const zSystemUiOnBrand = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemStatusBarContrastEnforced: false,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

/// Tokens de couleur ZAYA — voir documentation/design/DESIGN_SYSTEM.md.
///
/// Refonte du 26/11/2026 (demande du propriétaire : « moins de couleur, pas trop de rose, pas de texte rose ») :
/// l'interface est neutre (blanc, encre, gris). Le rose de marque ([brand]) est réservé au logo, au bouton d'action
/// principal, au bouton d'envoi de la messagerie, aux pastilles de nouveauté et au « J'aime ». Jamais pour du texte.
/// [primary], [primaryDark] et [primarySoft] restent pour les écrans existants, mais désignent désormais l'encre
/// et un gris très clair : les icônes, liens et éléments sélectionnés de toute l'application deviennent neutres.
class ZColors {
  // ── Marque
  static const brand = Color(0xFFF23B78);
  static const brandDark = Color(0xFFD72B63);
  static const brandSoft = Color(0xFFFCEAF0);
  static const coral = Color(0xFFF36D5D);
  static const gradientStart = Color(0xFFFA3976);
  static const gradientEnd = coral;
  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gradientStart, gradientEnd],
  );

  // ── Interface neutre
  static const ink = Color(0xFF111114);
  static const ink2 = Color(0xFF3B3B42);
  static const muted = Color(0xFF6B6B74);
  static const subtle = Color(0xFF9B9BA3);
  static const line = Color(0xFFEAEAEE);

  /// Fond des champs, puces et surfaces secondaires.
  static const fill = Color(0xFFF3F3F6);

  /// Accent d'interface (icônes actives, liens, sélection) : l'encre, plus le rose.
  static const primary = ink;
  static const primaryDark = ink;
  static const primarySoft = Color(0xFFF2F2F5);

  /// Fond de toutes les pages : blanc pur (demande du propriétaire), sans teinte.
  static const bg = Colors.white;
  static const surface = Colors.white;
  static const verified = Color(0xFF1D7FE0);
  static const premium = Color(0xFFC8962E);
  static const danger = Color(0xFFD92D20);
  static const dangerSoft = Color(0xFFFEECEB);
  static const success = Color(0xFF12805C);
  static const warningSoft = Color(0xFFFFF6E0);
  static const warning = Color(0xFF7A5300);

  /// Point « en ligne ».
  static const online = Color(0xFF22C55E);

  /// Cartes mises en avant (Premium, portefeuille, invitations) : encre profonde au lieu du dégradé rose.
  static const darkGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B1B20), Color(0xFF34343C)],
  );

  /// Avatar sans photo : gris doux, initiale foncée.
  static const placeholder = Color(0xFFE9E9EE);
  static const placeholderGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEDEDF1), Color(0xFFDCDCE2)],
  );

  // ── Messagerie
  static const chatBg = Color(0xFFF5F3F0);
  static const bubbleMine = Color(0xFF151515);
  static const bubbleTheirs = Colors.white;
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
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      ZSlideTransition(animation: animation, secondaryAnimation: secondaryAnimation, child: child);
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
    final secondary =
        CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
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

ThemeData buildZayaTheme() {
  final base = ThemeData(
    useMaterial3: true,
    // Surfaces neutres : Material 3 teinterait sinon feuilles, dialogues et menus avec la couleur de départ.
    colorScheme: ColorScheme.fromSeed(
      seedColor: ZColors.ink,
      primary: ZColors.ink,
      onPrimary: Colors.white,
      secondary: ZColors.brand,
      onSecondary: Colors.white,
      surface: ZColors.surface,
      onSurface: ZColors.ink,
      onSurfaceVariant: ZColors.muted,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: const Color(0xFFF7F7F9),
      surfaceContainerHigh: Colors.white,
      surfaceContainerHighest: ZColors.fill,
      outline: const Color(0xFFD9D9DF),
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
    pageTransitionsTheme: const PageTransitionsTheme(builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: ZPageTransitionsBuilder(),
      TargetPlatform.iOS: ZPageTransitionsBuilder(),
      TargetPlatform.windows: ZPageTransitionsBuilder(),
      TargetPlatform.linux: ZPageTransitionsBuilder(),
      TargetPlatform.macOS: ZPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: ZColors.bg,
      foregroundColor: ZColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: sora(19, FontWeight.w700),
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
        side: const BorderSide(color: Color(0xFFDCDCE2), width: 1.2),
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
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ZColors.primary : const Color(0xFFD8D4D8),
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
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: const BorderSide(color: Color(0xFFC4C4CC), width: 1.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ZColors.ink : const Color(0xFFC4C4CC),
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
      backgroundColor: Colors.white,
      selectedColor: ZColors.primarySoft,
      checkmarkColor: ZColors.ink,
      side: const BorderSide(color: ZColors.line),
      shape: pill,
      labelStyle: interStyle(13.5, FontWeight.w500),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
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
    tabBarTheme: TabBarThemeData(
      labelColor: ZColors.ink,
      unselectedLabelColor: ZColors.muted,
      indicatorColor: ZColors.ink,
      dividerColor: ZColors.line,
      labelStyle: interStyle(14.5, FontWeight.w700),
      unselectedLabelStyle: interStyle(14.5, FontWeight.w500),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: ZColors.ink,
      textColor: ZColors.ink,
      titleTextStyle: interStyle(15.5, FontWeight.w500),
      subtitleTextStyle: interStyle(13, FontWeight.w400, ZColors.muted),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZRadius.lg),
        side: const BorderSide(color: ZColors.line),
      ),
    ),
    dividerTheme: const DividerThemeData(color: ZColors.line, space: 1, thickness: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: Colors.white,
      modalBarrierColor: Color(0x66000000),
      dragHandleColor: Color(0xFFD6D6DC),
      dragHandleSize: Size(36, 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: interStyle(18, FontWeight.w700),
      contentTextStyle: GoogleFonts.inter(fontSize: 15, height: 1.45, color: ZColors.ink2),
      iconColor: ZColors.ink,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: const Color(0x33000000),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: interStyle(15, FontWeight.w500),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ZColors.ink,
      contentTextStyle: interStyle(14, FontWeight.w500, Colors.white),
      actionTextColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: ZColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: interStyle(12.5, FontWeight.w500, Colors.white),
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
