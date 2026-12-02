import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import 'motion.dart';
import 'theme.dart';
import 'image_cache.dart';

enum ZayaLogoVariant { whiteOnGradient, pinkHeart, whiteTransparent }

/// Logo ZAYA : version blanche sur dégradé ou déclinaison rose sur fond clair.
class ZayaLogo extends StatelessWidget {
  const ZayaLogo({super.key, this.size = 96, this.variant = ZayaLogoVariant.whiteOnGradient});
  final double size;
  final ZayaLogoVariant variant;

  @override
  Widget build(BuildContext context) {
    if (variant == ZayaLogoVariant.pinkHeart) {
      return SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'assets/brand/zaya_logo_color.png',
          fit: BoxFit.contain,
          cacheWidth: (size * 3).round(),
          semanticLabel: 'Logo ZAYA',
        ),
      );
    }
    if (variant == ZayaLogoVariant.whiteTransparent) {
      return SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'assets/brand/zaya_logo.png',
          fit: BoxFit.contain,
          cacheWidth: (size * 3).round(),
          semanticLabel: 'Logo ZAYA',
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: ZColors.brandGradient),
        child: SizedBox(
          width: size,
          height: size,
          child: Padding(
            padding: EdgeInsets.all(size * 0.12),
            child: Image.asset(
              'assets/brand/zaya_logo.png',
              fit: BoxFit.contain,
              // Décodage à la taille d'affichage : économise la mémoire sur les téléphones modestes.
              cacheWidth: (size * 3).round(),
              semanticLabel: 'Logo ZAYA',
            ),
          ),
        ),
      ),
    );
  }
}

/// Point vert « en ligne » (0070) : affiché seulement si la personne l'autorise, et moi aussi.
class OnlineDot extends StatelessWidget {
  const OnlineDot({super.key, this.size = 14});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'En ligne',
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: ZColors.online,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: size * 0.18),
      ),
    ),
  );
}

/// Badge de contrôle de présence caméra — distinct du badge Premium.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Présence confirmée par un contrôle caméra. Ce badge ne vérifie pas l’identité civile.',
    child: Icon(Icons.verified, color: ZColors.verified, size: size, semanticLabel: 'Présence confirmée'),
  );
}

class PremiumBadge extends StatelessWidget {
  const PremiumBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: ZColors.premium, borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.workspace_premium, size: 13, color: Colors.white),
        const SizedBox(width: 3),
        Text(
          'Premium',
          style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
        ),
      ],
    ),
  );
}

/// Bouton d'action principal : rose de marque plein, en pilule (le seul grand aplat rose d'un écran).
/// [dark] : variante encre, pour une action principale sur un écran sobre ou une carte déjà colorée.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.dark = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final color = dark ? ZColors.inverse : ZColors.brand;
    final foreground = enabled || busy ? (dark ? ZColors.onInverse : Colors.white) : ZColors.subtle;
    return Material(
      color: Colors.transparent,
      child: AnimatedContainer(
        duration: ZMotion.of(context, ZMotion.fast),
        height: 54,
        decoration: BoxDecoration(
          color: enabled || busy ? color : ZColors.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          splashColor: Colors.white.withValues(alpha: 0.16),
          highlightColor: Colors.black.withValues(alpha: 0.06),
          onTap: enabled ? onPressed : null,
          child: Center(
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[Icon(icon, color: foreground, size: 20), const SizedBox(width: 8)],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w600, color: foreground),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Ligne de choix (sélection simple ou multiple) avec transition de couleur.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
  });
  final String label;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: ZMotion.of(context, ZMotion.fast),
        decoration: BoxDecoration(
          color: selected ? ZColors.primarySoft : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? ZColors.ink : ZColors.line, width: selected ? 1.6 : 1),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 22, color: selected ? ZColors.primaryDark : ZColors.muted),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: selected ? ZColors.primaryDark : ZColors.ink,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedSwitcher(
                    duration: ZMotion.of(context, ZMotion.fast),
                    child: Icon(
                      selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                      key: ValueKey<bool>(selected),
                      color: selected ? ZColors.ink : const ZColor(0xFFCFCFD6),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Champ de sélection qui ouvre une liste en bas d'écran (adapté au pouce, sans menu déroulant).
class ZPickerField<T> extends StatelessWidget {
  const ZPickerField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final Map<T, String> options;
  final T? value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = value == null ? null : options[value];
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final picked = await showModalBottomSheet<T>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (sheetContext) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.7),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 12),
                    child: Text(label, style: Theme.of(sheetContext).textTheme.titleLarge),
                  ),
                  for (final e in options.entries)
                    ChoiceTile(
                      label: e.value,
                      selected: e.key == value,
                      onTap: () => Navigator.of(sheetContext).pop(e.key),
                    ),
                ],
              ),
            ),
          ),
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        isEmpty: current == null,
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.expand_more)),
        child: current == null
            ? null
            : Text(
                current,
                style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w500, color: ZColors.ink),
              ),
      ),
    );
  }
}

/// Étiquette arrondie (langues, centres d'intérêt, informations de profil).
class ZTag extends StatelessWidget {
  const ZTag(this.label, {super.key, this.icon, this.onDark = false, this.highlighted = false});
  final String label;
  final IconData? icon;
  final bool onDark;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final background = onDark ? Colors.white.withValues(alpha: 0.18) : (highlighted ? Colors.white : ZColors.fill);
    final foreground = onDark ? Colors.white : ZColors.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
        border: highlighted && !onDark ? Border.all(color: ZColors.ink, width: 1.2) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: foreground), const SizedBox(width: 6)],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar rond : photo si disponible, sinon fond gris doux avec l'initiale.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.name, this.url, this.size = 52});
  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final placeholder = DecoratedBox(
      decoration: const BoxDecoration(gradient: ZColors.placeholderGradient),
      child: Center(
        child: Text(
          initial,
          style: GoogleFonts.sora(fontSize: size * 0.4, fontWeight: FontWeight.w700, color: ZColors.muted),
        ),
      ),
    );
    final photo = url;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: photo == null
            ? placeholder
            : ZayaNetworkImage(
                url: photo,
                width: size,
                height: size,
                fit: BoxFit.cover,
                fade: false,
                placeholder: placeholder,
              ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
    child: Row(
      children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
        if (trailing != null) trailing!,
      ],
    ),
  );
}

/// Occupe toute la hauteur disponible quand le contenu tient à l'écran (les `Spacer` répartissent
/// alors l'espace), et devient défilant sinon : petit écran, grande taille de texte.
class FillOrScroll extends StatelessWidget {
  const FillOrScroll({super.key, required this.child, this.padding = EdgeInsets.zero});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: IntrinsicHeight(
          child: Padding(padding: padding, child: child),
        ),
      ),
    ),
  );
}

/// Message contextuel. Ton « info » : simple note discrète (petite icône et texte gris, sans encadré) — les grands
/// bandeaux explicatifs ont été retirés à la demande du propriétaire (26/11/2026) : les membres connaissent déjà
/// ces usages. Avertissement, erreur et succès gardent un encadré doux et compact.
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.tone = BannerTone.info,
    this.action,
  });
  final String text;
  final IconData icon;
  final BannerTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    if (tone == BannerTone.info) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, color: ZColors.subtle, size: 16),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text, style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.4)),
                  if (action != null) action!,
                ],
              ),
            ),
          ],
        ),
      );
    }
    final (background, foreground) = switch (tone) {
      BannerTone.warning => (ZColors.warningSoft, ZColors.warning),
      BannerTone.danger => (ZColors.dangerSoft, ZColors.danger),
      _ => (const ZColor(0xFFE8F6EF), ZColors.success),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, color: foreground, size: 18),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: GoogleFonts.inter(fontSize: 13, color: foreground, height: 1.4, fontWeight: FontWeight.w500),
                ),
                if (action != null) action!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum BannerTone { info, warning, danger, success }

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: FadeSlideIn(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Illustration plate : bulle sable, icône sur pastille rose poudré, deux touches décoratives.
            SizedBox(
              width: 132,
              height: 116,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 112,
                    height: 112,
                    decoration: const BoxDecoration(color: ZColors.sand, shape: BoxShape.circle),
                  ),
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: ZColors.blushSoft, borderRadius: BorderRadius.circular(22)),
                    child: Icon(icon, size: 30, color: ZColors.ink),
                  ),
                  Positioned(
                    top: 10,
                    right: 14,
                    child: Icon(Icons.favorite_rounded, size: 18, color: ZColors.brand.withValues(alpha: 0.85)),
                  ),
                  Positioned(
                    bottom: 14,
                    left: 16,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(color: ZColors.mint, shape: BoxShape.circle),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14.5),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    ),
  );
}

void showZayaSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? ZColors.danger : ZColors.ink,
        duration: const Duration(milliseconds: 2800),
      ),
    );
}

/// Messages compréhensibles pour les erreurs connues du serveur ; jamais de détail technique affiché.
const _knownErrors = <String, String>{
  'AGE_MINIMUM_18': 'ZAYA est réservé aux personnes de 18 ans et plus.',
  'PROFILE_NOT_ACTIVE': 'Votre profil doit être actif pour effectuer cette action.',
  'PROFILE_NOT_READY': 'Complétez et faites valider votre profil et vos photos avant d’envoyer un like.',
  'PROFILE_UPDATE_NOT_APPLIED': 'La mise à jour n’a pas été enregistrée. Vérifiez votre connexion et réessayez.',
  'MARRIAGE_INTENT_SCHEMA_MISSING':
      'La mise à jour des intentions n’est pas encore installée sur le serveur (migration 0086).',
  'TARGET_UNAVAILABLE': 'Ce profil n’est plus disponible.',
  'PROFILE_NOT_FOUND': 'Ce profil n’est plus disponible.',
  'MATCH_ENDED': 'Cette conversation est terminée.',
  'MATCH_NOT_FOUND': 'Cette conversation est terminée.',
  'EDIT_WINDOW_EXPIRED': 'Le délai pour modifier ce message est dépassé.',
  'UNSEND_NOT_ALLOWED': 'Le délai pour annuler ce message est dépassé.',
  'BIOMETRIC_CONSENT_REQUIRED': 'Votre accord est nécessaire pour la vérification par selfie.',
  'PRESENCE_CONSENT_FORBIDDEN':
      'Le serveur refuse l’enregistrement de votre accord. Réessayez ou contactez l’assistance.',
  'PRESENCE_CONSENT_FAILED': 'Votre accord n’a pas pu être enregistré. Réessayez dans un instant.',
  'PRESENCE_CHECK_FORBIDDEN':
      'Le serveur refuse de terminer le contrôle de présence. La fonction doit être vérifiée sur Supabase.',
  'PRESENCE_CHECK_FAILED': 'Le contrôle n’a pas pu être enregistré. Réessayez dans un instant.',
  'PRESENCE_NETWORK': 'Connexion au serveur interrompue. Vérifiez votre réseau puis réessayez.',
  'PRESENCE_TIMEOUT': 'Le serveur met trop de temps à répondre. Réessayez avec une connexion plus stable.',
  'SELFIE_CONSENT_FORBIDDEN':
      'Le serveur refuse l’enregistrement de votre accord. La règle d’accès à la table des consentements doit être vérifiée.',
  'SELFIE_CONSENT_FAILED': 'Votre accord n’a pas pu être enregistré. Réessayez dans un instant.',
  'SELFIE_REQUEST_FORBIDDEN':
      'Le serveur refuse la création de la demande. La fonction de vérification doit être vérifiée sur Supabase.',
  'SELFIE_REQUEST_FAILED':
      'Le selfie a été déposé, mais la demande de vérification n’a pas pu être créée. Réessayez ou contactez l’assistance.',
  'SELFIE_NETWORK': 'Connexion au serveur interrompue. Vérifiez votre réseau puis réessayez.',
  'SELFIE_TIMEOUT': 'Le serveur met trop de temps à répondre. Réessayez avec une connexion plus stable.',
  'SELFIE_UPLOAD_FAILED':
      'Le dépôt du selfie a échoué sans code serveur. Relancez l’envoi; si cela continue, envoyez-nous le journal d’assistance.',
  'SELFIE_STORAGE_400': 'Supabase a refusé le fichier selfie (400). Vérifiez le format JPEG.',
  'SELFIE_STORAGE_401': 'La session a expiré avant le dépôt du selfie. Reconnectez-vous puis réessayez.',
  'SELFIE_STORAGE_403':
      'Supabase refuse l’accès au bucket de vérification (403). La règle Storage du serveur doit être contrôlée.',
  'SELFIE_STORAGE_404': 'Le bucket privé « verification » est absent du projet Supabase.',
  'SELFIE_STORAGE_409': 'Un fichier portant ce nom existe déjà. Reprenez le selfie et réessayez.',
  'SELFIE_STORAGE_413': 'Le selfie dépasse la taille autorisée par le stockage. Reprenez-le puis réessayez.',
  'SELFIE_STORAGE_408': 'Le dépôt du selfie a expiré. Vérifiez votre connexion puis réessayez.',
  'SELFIE_STORAGE_429': 'Le serveur reçoit trop de demandes. Attendez un instant puis réessayez.',
  'SELFIE_STORAGE_500': 'Le stockage du selfie est momentanément indisponible. Réessayez dans un instant.',
  'SELFIE_STORAGE_502': 'Le stockage du selfie est momentanément indisponible. Réessayez dans un instant.',
  'SELFIE_STORAGE_503': 'Le stockage du selfie est momentanément indisponible. Réessayez dans un instant.',
  'PREMIUM_REQUIRED': 'Cette fonction, dont la liste des visites, fait partie de ZAYA Premium.',
  'STATUS_CHANGE_NOT_ALLOWED': 'Ce changement n’est pas possible pour votre compte. Contactez l’assistance.',
  'NO_DELETION_REQUEST': 'Aucune demande de suppression en cours.',
  'UNANSWERED_LIMIT': 'Vous avez déjà envoyé plusieurs messages sans réponse. Attendez que la personne réponde.',
  'FEATURE_DISABLED': 'Cette fonction est momentanément indisponible.',
  'SELF_REFERRAL': 'Vous ne pouvez pas utiliser votre propre code d’invitation.',
  'ALREADY_REFERRED': 'Un code d’invitation a déjà été utilisé pour ce compte.',
  'INVALID_CODE': 'Ce code d’invitation n’est pas valide.',
  'NOT_COMPLETED': 'Ce défi n’est pas encore terminé.',
  'ALREADY_CLAIMED': 'Ce défi est déjà validé pour aujourd’hui.',
  'REWARD_CAP_REACHED': 'Limite de récompenses atteinte pour le moment. Revenez plus tard.',
  'DEVICE_LIMIT': 'Limite de récompenses atteinte sur cet appareil. Revenez plus tard.',
  'NOT_ELIGIBLE': 'Votre profil doit être vérifié pour utiliser cette fonction.',
  'FLOWER_LIMIT': 'Vous avez envoyé toutes vos fleurs du jour. Revenez demain.',
  'INVALID_FLOWER_NOTE': 'Le compliment doit contenir entre 1 et 160 caractères.',
  // Fonction ou table pas encore créée sur le serveur (migration non appliquée en ligne) : message clair.
  'PGRST202': 'Cette fonction arrive bientôt : elle n’est pas encore activée sur le serveur.',
  'PGRST205': 'Cette fonction arrive bientôt : elle n’est pas encore activée sur le serveur.',
  'Could not find the function': 'Cette fonction arrive bientôt : elle n’est pas encore activée sur le serveur.',
  'PIN_WRONG': 'Code actuel incorrect.',
  'PIN_TOO_WEAK': 'Ce code est trop facile à deviner. Choisissez-en un autre.',
  'PIN_FORMAT': 'Le code doit compter exactement 4 chiffres.',
  'PIN_ALREADY_SET': 'Vous avez déjà un code. Utilisez « Changer mon code ».',
  'PIN_LOCKED': 'Trop d’erreurs : réessayez dans un moment ou réinitialisez votre code.',
  'OTP_REQUIRED': 'Pour des raisons de sécurité, vérifiez d’abord votre numéro par SMS.',
  'PIN_NOT_CONFIGURED': 'La connexion par code n’est pas encore activée sur le serveur.',
  'INVALID_PHONE': 'Numéro invalide.',
  'TOO_MANY_CONVERSATIONS': 'Sélectionnez moins de conversations à la fois.',
  'otp_expired': 'Code incorrect ou expiré. Demandez un nouveau code.',
  'Token has expired or is invalid': 'Code incorrect ou expiré. Demandez un nouveau code.',
  'over_sms_send_rate_limit': 'Trop de demandes de code. Réessayez dans quelques minutes.',
  'sms_send_failed': 'Le SMS n’a pas pu être envoyé. Réessayez dans quelques minutes.',
  // Messages renvoyés par le hook d'envoi Nimba (supabase/functions/send-sms-hook)
  'Envoi de SMS temporairement indisponible': 'L’envoi du SMS est momentanément indisponible. Réessayez plus tard.',
  'SMS n\'a pas pu être envoyé': 'Le SMS n’a pas pu être envoyé. Vérifiez le numéro, puis réessayez.',
  'Trop de tentatives': 'Trop de demandes de code. Réessayez dans quelques minutes.',
  'phone_provider_disabled': 'La connexion par téléphone n’est pas encore activée sur le serveur.',
  'Unsupported phone provider': 'La connexion par téléphone n’est pas encore activée sur le serveur.',
  // Communauté
  'COMMUNITY_DISABLED': 'La communauté ouvrira bientôt.',
  'VERIFICATION_REQUIRED': 'Pour publier ou commenter, votre profil doit d’abord être vérifié.',
  'ACCOUNT_RESTRICTED': 'Votre compte ne peut pas publier pour le moment. Contactez l’assistance.',
  // Avant RATE_LIMITED : la recherche se fait par inclusion, dans l'ordre (migration 0051).
  'MESSAGE_RATE_LIMITED': 'Vous envoyez beaucoup de messages en peu de temps. Patientez une minute, puis réessayez.',
  'RATE_LIMITED': 'Vous avez beaucoup publié récemment. Réessayez un peu plus tard.',
  'COMMENTS_DISABLED': 'Les commentaires sont désactivés sur cette publication.',
  'POST_NOT_FOUND': 'Cette publication n’est plus disponible.',
  'COMMENT_NOT_FOUND': 'Ce commentaire n’est plus disponible.',
  'COMMUNITY_NOT_FOUND': 'Cette communauté n’est plus disponible.',
  'NOT_A_MEMBER': 'Rejoignez d’abord cette communauté.',
};

String friendlyError(Object error) {
  final raw = error.toString();
  for (final entry in _knownErrors.entries) {
    if (raw.contains(entry.key)) return entry.value;
  }
  if (raw.startsWith('Exception: ')) return raw.substring('Exception: '.length);
  return 'Une erreur est survenue. Vérifiez votre connexion et réessayez.';
}

// ── Composants plats de la refonte du 01/12/2026 ──────────────────────────────────────────────────────────────
// Panneaux sable qui regroupent des cartes blanches, aplats colorés en guise d'illustration, pilules d'action.
// Sans ombre ni bordure : la hiérarchie vient des aplats et des espacements.

/// Panneau sable qui regroupe une section (titre facultatif, puis les cartes de la section).
class ZPanel extends StatelessWidget {
  const ZPanel({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.color = ZColors.sand,
  });
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(26)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: EdgeInsets.fromLTRB(6, 4, 4, subtitle == null ? 12 : 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    style: GoogleFonts.sora(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: ZColors.ink,
                      height: 1.25,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
            child: Text(subtitle!, style: GoogleFonts.inter(fontSize: 13, color: ZColors.muted, height: 1.4)),
          ),
        child,
      ],
    ),
  );
}

/// Petite pilule d'action colorée (« Booster », « Passer à Premium »…).
class ZPill extends StatelessWidget {
  const ZPill({
    super.key,
    required this.label,
    required this.onTap,
    this.color = ZColors.brand,
    this.foreground = Colors.white,
    this.icon,
    this.expand = false,
  });
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color foreground;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: PressScale(
      onTap: onTap,
      pressedScale: 0.95,
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 17, color: foreground), const SizedBox(width: 6)],
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: foreground, height: 1.2),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Petite illustration plate : l'icône dans une bulle claire, avec deux touches décoratives (cœur, point).
class ZFlatIllustration extends StatelessWidget {
  const ZFlatIllustration({super.key, required this.icon, this.size = 58, this.iconColor = ZColors.ink});
  final IconData icon;
  final double size;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size + 18,
    height: size + 18,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.62), shape: BoxShape.circle),
          child: Icon(icon, size: size * 0.5, color: iconColor),
        ),
        Positioned(
          top: 2,
          right: 4,
          child: Icon(Icons.favorite_rounded, size: size * 0.24, color: ZColors.brand.withValues(alpha: 0.85)),
        ),
        Positioned(
          bottom: 6,
          left: 4,
          child: Container(
            width: size * 0.12,
            height: size * 0.12,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), shape: BoxShape.circle),
          ),
        ),
      ],
    ),
  );
}

/// Carte blanche avec, à gauche, un aplat coloré portant une illustration plate.
class ZIllustratedCard extends StatelessWidget {
  const ZIllustratedCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.onTap,
    this.action,
    this.badge,
    this.height = 118,
    this.width,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final VoidCallback? onTap;
  final Widget? action;
  final Widget? badge;
  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) => PressScale(
    onTap: onTap,
    pressedScale: 0.98,
    // Hauteur minimale [height], mais la carte grandit avec son texte (grandes polices, traduction plus longue).
    child: Container(
      width: width,
      constraints: BoxConstraints(minHeight: height),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(20)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 96,
              constraints: BoxConstraints(minHeight: height),
              color: color,
              alignment: Alignment.center,
              child: ZFlatIllustration(icon: icon, size: 52),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ZColors.ink,
                              height: 1.2,
                            ),
                          ),
                        ),
                        if (badge != null) ...[const SizedBox(width: 6), badge!],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      body,
                      maxLines: action == null ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 12.8, color: ZColors.muted, height: 1.35),
                    ),
                    if (action != null) ...[const SizedBox(height: 8), action!],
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

/// Carte chiffrée (likes restants, fleurs, boost…) : grand chiffre, libellé, explication et action.
class ZStatCard extends StatelessWidget {
  const ZStatCard({
    super.key,
    required this.value,
    required this.label,
    required this.body,
    this.action,
    this.valueColor = ZColors.ink,
  });
  final String value;
  final String label;
  final String body;
  final Widget? action;
  final Color valueColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
    decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(22)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: GoogleFonts.sora(fontSize: 28, fontWeight: FontWeight.w700, color: valueColor, height: 1.1),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: GoogleFonts.inter(fontSize: 14.5, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
        const SizedBox(height: 2),
        Text(body, style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.35)),
        if (action != null) ...[const SizedBox(height: 12), action!],
      ],
    ),
  );
}
