import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../ads/sponsored_card.dart';
import '../boost/boost_button.dart';
import '../boost/credits_screen.dart';
import '../discovery/profile_widgets.dart';
import '../premium/premium_screens.dart';
import '../safety/safety_sheets.dart';
import '../settings/help_screen.dart';
import '../settings/settings_screen.dart';
import '../home/top_actions.dart';
import '../zaya2/invitation_screen.dart';
import '../zaya2/zaya_panels.dart';
import 'marriage_intentions_screen.dart';
import 'my_profile_screen.dart';
import 'preferences_screen.dart';
import 'privacy_center_screen.dart';
import 'profile_visitors_screen.dart';
import 'profile_menu_widgets.dart';
import 'verification_screen.dart';

/// Onglet Profil (refonte plate du 01/12/2026) : mon profil et sa complétude, mes raccourcis, mon offre, mes
/// swipes, puis des panneaux sable pour être vu, affiner ma recherche et gérer mon compte.
/// Rien n'est inventé : chaque carte ouvre une fonction existante, les prix viennent de `app_config`.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _push(BuildContext context, Widget screen) => Navigator.of(context).push(zRoute<void>(screen));

  Future<void> _openPreferences(BuildContext context, {bool more = false}) async {
    final feed = Session.read(context).feed;
    final changed = await showDiscoveryFilters(context, openMore: more);
    if (changed) feed.load();
  }

  void _boost(BuildContext context) {
    if (Session.read(context).me?.isVerified != true) {
      unawaited(requireVerifiedProfile(context));
      return;
    }
    showBoostSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final session = Session.of(context);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();
    final deletion = me.deletionScheduledFor;
    void openPlan() => _push(context, me.isPremium ? const SubscriptionsScreen() : const PremiumScreen());
    var i = 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.profileTitle),
        actions: [
          const ZTopActions(),
          IconButton(
            icon: const Icon(Icons.shield_outlined),
            tooltip: 'Confidentialité et sécurité',
            onPressed: () => _push(context, const PrivacyCenterScreen()),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: s.settingsTitle,
            onPressed: () => _push(context, const SettingsScreen()),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 28 + MediaQuery.paddingOf(context).bottom),
        children: [
          // « Mon profil » : mes photos (toutes, y compris en vérification), la complétude et l'aperçu public.
          FadeSlideIn(
            index: i++,
            child: _Header(
              me: me,
              onEdit: () => _push(context, const MyProfileScreen()),
              onPreview: () => _push(context, const MyProfileScreen(initialTab: 0)),
            ),
          ),
          const SizedBox(height: 16),
          ProfileShortcuts(
            items: [
              (Icons.workspace_premium_outlined, s.chipSubscription, openPlan),
              // Invitation avec code personnel (ZAYA 2.0) quand le serveur la propose ; sinon partage simple du lien.
              (
                Icons.person_add_alt,
                s.chipInvite,
                () =>
                    session.featureOn('invitation') ? _push(context, const InvitationScreen()) : inviteToZaya(context),
              ),
              (Icons.toll_outlined, 'Crédits', () => _push(context, const CreditsScreen())),
              (Icons.health_and_safety_outlined, s.chipSafety, () => _push(context, const SafetyTipsScreen())),
              (Icons.help_outline, s.chipHelp, () => _push(context, const HelpScreen())),
            ],
          ),
          const SizedBox(height: 16),
          if (deletion != null) ...[
            InfoBanner(
              tone: BannerTone.danger,
              icon: Icons.delete_outline,
              text:
                  'Suppression du compte prévue le ${formatDate(deletion)}. Votre profil n’est plus proposé aux autres membres.',
              action: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  foregroundColor: ZColors.danger,
                ),
                onPressed: () => _push(context, const PrivacyCenterScreen()),
                child: const Text('Gérer ma demande  →', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 12),
          ],
          // « Votre parcours » (ancien Foyer) : les étapes restantes ; masqué une fois tout fait.
          FadeSlideIn(
            index: i++,
            child: JourneyPanel(me: me, hideWhenDone: true, padding: const EdgeInsets.only(bottom: 12)),
          ),
          if (!me.isVerified) ...[
            FadeSlideIn(
              index: i++,
              child: ZPanel(
                color: ZColors.sky,
                padding: const EdgeInsets.all(10),
                child: ZIllustratedCard(
                  icon: Icons.verified_outlined,
                  color: ZColors.sky,
                  height: 128,
                  title: me.isReadOnlyPreview
                      ? 'Profil visible sans badge'
                      : me.verificationStatus == 'pending'
                      ? 'Contrôle de présence à terminer'
                      : 'Faites vérifier votre profil',
                  body: me.isReadOnlyPreview
                      ? 'Votre profil peut apparaître sans badge avec le minimum de photos requis. Les photos sont visibles dès leur envoi et peuvent être modérées après publication.'
                      : me.verificationStatus == 'pending'
                      ? 'Terminez le contrôle caméra pour finaliser la vérification de votre profil.'
                      : 'Le badge « Profil vérifié » apparaît après le contrôle caméra. Les photos sont visibles dès leur envoi.',
                  action: ZPill(
                    label: me.isReadOnlyPreview ? 'Voir le statut' : 'Commencer',
                    color: ZColors.verified,
                    onTap: () => _push(context, const VerificationScreen()),
                  ),
                  onTap: () => _push(context, const VerificationScreen()),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          FadeSlideIn(
            index: i++,
            child: PlanCard(
              premium: me.isPremium,
              freeSwipes: me.isPremium ? null : session.feed.quota?.limit,
              windowHours: session.swipeWindowHours,
              onOpen: openPlan,
            ),
          ),
          const SizedBox(height: 12),
          FadeSlideIn(
            index: i++,
            child: ZPanel(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LikesLeftCard(premium: me.isPremium, onMore: () => _push(context, const PremiumScreen())),
                  const SizedBox(height: 10),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          // Boost en cours : la carte le dit, avec le temps restant (signe demandé le 02/12/2026).
                          child: ValueListenableBuilder<DateTime?>(
                            valueListenable: BoostStatus.endsAt,
                            builder: (context, _, _) {
                              final minutes = BoostStatus.minutesLeft();
                              return _FeatureCard(
                                icon: Icons.local_fire_department_rounded,
                                tint: ZColors.teal,
                                title: minutes == null ? 'Boost' : 'Boost actif',
                                body: minutes == null
                                    ? 'Votre profil montré à plus de membres, pendant quelques heures.'
                                    : 'Votre profil est en tête de Mariage, encore ${BoostStatus.label(minutes)}.',
                                action: minutes == null ? 'Booster' : 'Voir',
                                onTap: () => _boost(context),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _FeatureCard(
                            icon: Icons.visibility_rounded,
                            tint: ZColors.indigo,
                            title: s.profileVisitorsTitle,
                            body: me.isPremium ? s.profileVisitorsSubtitle : s.profileVisitorsPremiumBody,
                            action: 'Voir',
                            onTap: () => _push(context, const ProfileVisitorsScreen()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!me.isPremium) ...[
            const SizedBox(height: 12),
            FadeSlideIn(
              index: i++,
              child: _PremiumBanner(onTap: () => _push(context, const PremiumScreen())),
            ),
          ],
          // Emplacement « Sponsorisé » de la régie : invisible tant qu'aucune campagne n'est active.
          const SponsoredSlot(placement: 'profile', padding: EdgeInsets.only(top: 12)),
          const SizedBox(height: 12),
          ZPanel(
            title: 'Affiner ma recherche',
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Projet de mariage (ancienne rubrique du Foyer) : délais, place des familles, intention.
                ZIllustratedCard(
                  icon: Icons.diamond_outlined,
                  color: ZColors.blush,
                  art: ZArt.projetMariage,
                  height: 120,
                  title: 'Mon projet de mariage',
                  body: 'Vos intentions, à votre rythme : délais, place des familles, ce qui compte pour vous.',
                  onTap: () => _push(context, const MarriageIntentionsScreen()),
                ),
                const SizedBox(height: 10),
                // Deux cartes bien distinctes (02/12/2026) : les préférences de base, pour tous, et les filtres
                // détaillés, réservés à Premium (sans Premium : présentation de l'offre).
                ZIllustratedCard(
                  icon: Icons.tune_rounded,
                  color: ZColors.mint,
                  art: ZArt.filtres,
                  height: 120,
                  title: 'Mes préférences',
                  body: 'Âge, ville ou commune, confession : qui vous est proposé dans Mariage.',
                  onTap: () => _openPreferences(context),
                ),
                const SizedBox(height: 10),
                ZIllustratedCard(
                  icon: Icons.workspace_premium_rounded,
                  color: ZColors.lemon,
                  height: 120,
                  title: s.premiumAdvancedFiltersTitle,
                  body: 'Affinez encore : langues, projet de mariage, situation matrimoniale, enfants.',
                  badge: me.isPremium ? null : const PremiumBadge(),
                  action: ZPill(
                    label: me.isPremium ? 'Régler mes filtres' : 'Débloquer avec Premium',
                    color: ZColors.gold,
                    onTap: () =>
                        me.isPremium ? _openPreferences(context, more: true) : _push(context, const PremiumScreen()),
                  ),
                  onTap: () =>
                      me.isPremium ? _openPreferences(context, more: true) : _push(context, const PremiumScreen()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ZPanel(
            title: s.settingsAccount,
            padding: const EdgeInsets.all(10),
            child: _MenuGroup(
              children: [
                _MenuTile(
                  icon: Icons.person_outline_rounded,
                  title: 'Modifier mon profil',
                  subtitle: 'Photos, présentation, projet de mariage',
                  onTap: () => _push(context, const MyProfileScreen()),
                ),
                _MenuTile(
                  icon: Icons.verified_outlined,
                  title: 'Vérification du profil',
                  subtitle: _verificationLabel(me),
                  onTap: () => _push(context, const VerificationScreen()),
                ),
                _MenuTile(
                  icon: Icons.settings_outlined,
                  title: s.settingsTitle,
                  subtitle: s.settingsEntrySubtitle,
                  onTap: () => _push(context, const SettingsScreen()),
                ),
                _MenuTile(
                  icon: Icons.lock_outline,
                  title: s.settingsPrivacy,
                  subtitle: s.settingsPrivacySubtitle,
                  onTap: () => _push(context, const PrivacyCenterScreen()),
                ),
                _MenuTile(
                  icon: Icons.help_outline,
                  title: s.settingsHelp,
                  subtitle: s.settingsHelpSubtitle,
                  onTap: () => _push(context, const HelpScreen()),
                ),
              ],
            ),
          ),
          if (session.repo.isDemo) ...[
            const SizedBox(height: 14),
            Text(s.demoModeNotice, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }

  static String _verificationLabel(MyProfile me) => switch (me.verificationStatus) {
    'approved' => 'Profil validé',
    'pending' when me.presenceCheckedAt != null => 'Photos en attente de validation',
    'pending' => 'Contrôle de présence à terminer',
    'more_info_required' => 'Informations complémentaires demandées',
    'rejected' => 'Contrôle refusé — vous pouvez réessayer',
    'redo' => 'À refaire',
    _ => 'Non vérifié',
  };
}

/// En-tête (02/12/2026) : photo dans un anneau de complétude qui se remplit (marge suffisante : l'anneau n'est plus
/// coupé), petit rond au logo ZAYA sur la photo, nom, ville, complétude, et deux boutons ronds à icône seule
/// (modifier, voir mon profil comme les autres).
class _Header extends StatelessWidget {
  const _Header({required this.me, required this.onEdit, required this.onPreview});
  final MyProfile me;
  final VoidCallback onEdit;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final percent = (me.completeness * 100).round();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          GestureDetector(
            onTap: onEdit,
            child: SizedBox(
              width: 104,
              height: 104,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: me.completeness),
                      duration: ZMotion.of(context, const Duration(milliseconds: 900)),
                      curve: ZMotion.emphasized,
                      builder: (context, value, _) => SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: value,
                          strokeWidth: 4,
                          strokeCap: StrokeCap.round,
                          backgroundColor: ZColors.sand,
                          color: ZColors.brand,
                          semanticsLabel: 'Complétude du profil',
                          semanticsValue: '$percent %',
                        ),
                      ),
                    ),
                  ),
                  RemoteAvatar(name: me.displayName, photoPath: me.mainPhotoPath, size: 82),
                  // Petit rond blanc au cœur ZAYA (logo couleur, l'autre est blanc sur transparent : invisible),
                  // centré sur le bord de la photo à 45°, détaché par un liseré couleur de fond et une ombre douce.
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      width: 30,
                      height: 30,
                      padding: const EdgeInsets.fromLTRB(5, 6, 5, 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: ZColors.bg, width: 2),
                        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 6, offset: Offset(0, 2))],
                      ),
                      child: Image.asset(
                        'assets/brand/zaya_logo_color.png',
                        fit: BoxFit.contain,
                        cacheWidth: 96,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                  if (me.isPremium)
                    const Positioned(
                      top: 0,
                      right: 2,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: ZColors.surface,
                        child: Icon(Icons.workspace_premium_rounded, size: 16, color: ZColors.gold),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        me.age == null ? me.displayName : '${me.displayName}, ${me.age}',
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sora(fontSize: 22, fontWeight: FontWeight.w700, color: ZColors.ink),
                      ),
                    ),
                    if (me.isVerified) ...[const SizedBox(width: 6), const VerifiedBadge(size: 20)],
                  ],
                ),
                if (me.city != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    me.city!,
                    style: GoogleFonts.inter(fontSize: 14, color: ZColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: percent >= 100 ? ZColors.mint : ZColors.blushSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'Profil complété à $percent %',
                    style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: ZColors.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RoundIcon(
                icon: Icons.edit_outlined,
                tooltip: percent < 100 ? 'Compléter mon profil' : 'Modifier mon profil',
                onTap: onEdit,
              ),
              const SizedBox(height: 8),
              _RoundIcon(icon: Icons.visibility_outlined, tooltip: 'Aperçu de mon profil', onTap: onPreview),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bouton rond à icône seule (modifier, aperçu), avec une info-bulle pour l'accessibilité.
class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      child: PressScale(
        onTap: onTap,
        pressedScale: 0.9,
        child: Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(color: ZColors.sand, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: ZColors.ink),
        ),
      ),
    ),
  );
}

/// Carte d'une fonction (Boost, visites) : pastille colorée, titre, explication, pilule d'action de la même couleur.
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.tint,
    required this.title,
    required this.body,
    required this.action,
    required this.onTap,
  });
  final IconData icon;
  final Color tint;
  final String title;
  final String body;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressScale(
    onTap: onTap,
    pressedScale: 0.98,
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: tint.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(icon, color: tint, size: 22),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: GoogleFonts.inter(fontSize: 14.5, fontWeight: FontWeight.w700, color: ZColors.ink),
          ),
          const SizedBox(height: 3),
          Expanded(
            child: Text(
              body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 12.3, color: ZColors.muted, height: 1.35),
            ),
          ),
          const SizedBox(height: 12),
          ZPill(label: action, color: tint, expand: true, onTap: onTap),
        ],
      ),
    ),
  );
}

/// Bandeau Premium (aplat or). Le prix affiché est celui de la formule la moins chère fixée par l'administration
/// (`premium_plans`) ; sans offre ouverte, le bandeau présente simplement Premium, sans prix.
class _PremiumBanner extends StatelessWidget {
  const _PremiumBanner({required this.onTap});
  final VoidCallback onTap;

  static int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  static String _gnf(int amount) => amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');

  @override
  Widget build(BuildContext context) {
    final config = Session.of(context).publicConfigCache;
    final plans = config['premium_offers_enabled'] == true
        ? (config['premium_plans'] as List? ?? const <dynamic>[])
              .whereType<Map>()
              .where((p) => _int(p['price_gnf']) > 0 && _int(p['duration_days']) > 0)
              .toList()
        : const <Map>[];
    plans.sort((a, b) => _int(a['price_gnf']).compareTo(_int(b['price_gnf'])));
    final cheapest = plans.isEmpty ? null : plans.first;
    final days = cheapest == null ? 0 : _int(cheapest['duration_days']);
    final period = switch (days) {
      7 => 'par semaine',
      30 || 31 => 'par mois',
      90 || 91 || 92 => 'par trimestre',
      _ => 'pour $days jours',
    };
    return PressScale(
      onTap: onTap,
      pressedScale: 0.98,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
        decoration: BoxDecoration(gradient: ZColors.goldGradient, borderRadius: BorderRadius.circular(22)),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: cheapest == null
                  ? Row(
                      children: [
                        const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 30),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Premium',
                            style: GoogleFonts.sora(fontSize: 24, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${_gnf(_int(cheapest['price_gnf']))} FG',
                            style: GoogleFonts.sora(fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                        Text(
                          period,
                          style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Voyez qui vous aime, plus de swipes et des filtres détaillés.',
                    style: GoogleFonts.inter(fontSize: 13, color: Colors.white, height: 1.35),
                  ),
                  const SizedBox(height: 10),
                  ZPill(label: 'En savoir plus', color: Colors.white, foreground: ZColors.gold, onTap: onTap),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: ZColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(indent: 64), children[i]],
      ],
    ),
  );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    leading: Container(
      width: 38,
      height: 38,
      decoration: const BoxDecoration(color: ZColors.sand, shape: BoxShape.circle),
      child: Icon(icon, color: ZColors.ink, size: 20),
    ),
    title: Text(
      title,
      style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600, color: ZColors.ink),
    ),
    subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.chevron_right_rounded, color: ZColors.subtle),
    onTap: onTap,
  );
}
