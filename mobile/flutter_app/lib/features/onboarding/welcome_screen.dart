import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/system_bars.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'onboarding_flow.dart';
import 'phone_login_screen.dart';
import '../settings/legal_screen.dart';

/// Écran d'accueil : photo de marque en plein écran, fondu d'entrée, logo et bouton unique pour choisir la connexion
/// ou l'inscription ; les liens légaux restent visibles avant de continuer.
/// Les engagements de ZAYA sont expliqués plus loin, dans l'inscription.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  // Plein écran complet sur l'accueil (01/12/2026) : barre de navigation du téléphone cachée, y compris après un
  // toucher (mode immersif, voir ZSystemBars). Rendue pendant l'inscription, la connexion et les documents légaux.
  bool _holdingFullScreen = false;

  Future<void> _hideBottomNavigationBar() async {
    if (_holdingFullScreen) return;
    _holdingFullScreen = true;
    ZSystemBars.hold();
  }

  Future<void> _showBottomNavigationBar() async {
    if (!_holdingFullScreen) return;
    _holdingFullScreen = false;
    ZSystemBars.release();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_hideBottomNavigationBar());
  }

  @override
  void dispose() {
    unawaited(_showBottomNavigationBar());
    super.dispose();
  }

  Future<void> _chooseAccountAction(BuildContext context) async {
    final action = await showModalBottomSheet<_WelcomeAction>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: ZColors.line, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              sheetContext.s.welcomeActionTitle,
              textAlign: TextAlign.center,
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () => Navigator.of(sheetContext).pop(_WelcomeAction.signUp),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(sheetContext.s.welcomeSignUp),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(sheetContext).pop(_WelcomeAction.signIn),
              icon: const Icon(Icons.login_rounded),
              label: Text(sheetContext.s.welcomeSignIn),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    final page = switch (action) {
      _WelcomeAction.signUp => const OnboardingFlow(),
      _WelcomeAction.signIn => const PhoneLoginScreen(),
    };
    // La barre système revient en parallèle : la navigation n'attend jamais la réponse de la plateforme.
    unawaited(_showBottomNavigationBar());
    await Navigator.of(context).push(zRoute<void>(page));
    if (mounted) unawaited(_hideBottomNavigationBar());
  }

  Future<void> _openLegalDocument(BuildContext context, String kind) async {
    try {
      final documents = await Session.read(context).repo.legalDocuments();
      if (!context.mounted) return;
      final lang = LanguageScope.maybeOf(context)?.language.code ?? 'fr';
      final selected = pickLegalDocument(documents, kind, lang);
      final document = selected.doc;
      if (document == null) {
        showZayaSnack(context, context.s.legalMissing, error: true);
        return;
      }
      unawaited(_showBottomNavigationBar());
      await Navigator.of(
        context,
      ).push(zRoute<void>(LegalDocumentScreen(document: document, frenchFallback: selected.fallback)));
      if (mounted) unawaited(_hideBottomNavigationBar());
    } catch (_) {
      if (context.mounted) showZayaSnack(context, context.s.loadError, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDemo = Session.of(context).repo.isDemo;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: ZMotion.of(context, ZMotion.medium),
      curve: Curves.easeOutCubic,
      builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // Icônes de la barre d'état en blanc sur la photo.
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.white,
          systemNavigationBarDividerColor: Colors.white,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(decoration: BoxDecoration(gradient: ZColors.brandGradient)),
              Image.asset(
                _photo,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                frameBuilder: (context, child, frame, synchrone) => synchrone
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: ZMotion.of(context, ZMotion.medium),
                        child: child,
                      ),
              ),
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0, 0.16, 0.42, 0.72, 1],
                      colors: [
                        Color(0x73000000),
                        Color(0x00000000),
                        Color(0x00000000),
                        Color(0xB3000000),
                        Color(0xEB000000),
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                minimum: const EdgeInsets.only(bottom: 32),
                child: FillOrScroll(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 28,
                        child: isDemo
                            ? Align(
                                alignment: Alignment.centerRight,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: ZColors.primarySoft,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    'Mode démo',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: ZColors.primaryDark,
                                    ),
                                  ),
                                ),
                              )
                            : null,
                      ),
                      const Spacer(),
                      const FadeSlideIn(index: 1, child: ZayaLogo(size: 84, variant: ZayaLogoVariant.whiteTransparent)),
                      const SizedBox(height: 4),
                      Text(
                        'Zaya',
                        style: GoogleFonts.sora(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.1,
                          color: Colors.white,
                          shadows: const [Shadow(color: Color(0x66000000), blurRadius: 8)],
                        ),
                      ),
                      const SizedBox(height: 14),
                      FadeSlideIn(
                        index: 2,
                        child: Text(
                          'Des rencontres sérieuses,\npour construire à deux',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.sora(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.25,
                            shadows: const [Shadow(color: Color(0x66000000), blurRadius: 12)],
                          ),
                        ),
                      ),
                      const SizedBox(height: 26),
                      FadeSlideIn(
                        index: 3,
                        child: Column(
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: () => _chooseAccountAction(context),
                                child: Text(context.s.welcomeAccountAction),
                              ),
                            ),
                            const SizedBox(height: 10),
                            _WelcomeConsentText(
                              prefix: context.s.welcomeConsentPrefix,
                              terms: context.s.welcomeTermsLabel,
                              middle: context.s.welcomeConsentMiddle,
                              privacy: context.s.welcomePrivacyLabel,
                              suffix: context.s.welcomeConsentSuffix,
                              onTermsTap: () => _openLegalDocument(context, 'tos'),
                              onPrivacyTap: () => _openLegalDocument(context, 'privacy'),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Réservé aux personnes de 18 ans et plus.',
                              style: GoogleFonts.inter(fontSize: 12, color: Colors.white.withValues(alpha: 0.85)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _WelcomeAction { signUp, signIn }

class _WelcomeConsentText extends StatefulWidget {
  const _WelcomeConsentText({
    required this.prefix,
    required this.terms,
    required this.middle,
    required this.privacy,
    required this.suffix,
    required this.onTermsTap,
    required this.onPrivacyTap,
  });

  final String prefix;
  final String terms;
  final String middle;
  final String privacy;
  final String suffix;
  final VoidCallback onTermsTap;
  final VoidCallback onPrivacyTap;

  @override
  State<_WelcomeConsentText> createState() => _WelcomeConsentTextState();
}

class _WelcomeConsentTextState extends State<_WelcomeConsentText> {
  late final TapGestureRecognizer _termsRecognizer = TapGestureRecognizer()..onTap = widget.onTermsTap;
  late final TapGestureRecognizer _privacyRecognizer = TapGestureRecognizer()..onTap = widget.onPrivacyTap;

  @override
  void didUpdateWidget(covariant _WelcomeConsentText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _termsRecognizer.onTap = widget.onTermsTap;
    _privacyRecognizer.onTap = widget.onPrivacyTap;
  }

  @override
  void dispose() {
    _termsRecognizer.dispose();
    _privacyRecognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text.rich(
      TextSpan(
        style: GoogleFonts.inter(fontSize: 11, height: 1.4, color: Colors.white.withValues(alpha: 0.9)),
        children: [
          TextSpan(text: widget.prefix),
          TextSpan(
            text: widget.terms,
            recognizer: _termsRecognizer,
            style: const TextStyle(decoration: TextDecoration.underline, fontWeight: FontWeight.w600),
          ),
          TextSpan(text: widget.middle),
          TextSpan(
            text: widget.privacy,
            recognizer: _privacyRecognizer,
            style: const TextStyle(decoration: TextDecoration.underline, fontWeight: FontWeight.w600),
          ),
          TextSpan(text: widget.suffix),
        ],
      ),
      textAlign: TextAlign.center,
    ),
  );
}

/// Photo fournie pour l'écran d'accueil (`assets/brand/demarrage.webp`, optimisée en 1080 × 1920).
const _photo = 'assets/brand/demarrage.webp';
