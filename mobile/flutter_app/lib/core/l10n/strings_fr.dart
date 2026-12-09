import 'l10n.dart';

/// Textes français (langue de référence de ZAYA).
class ZStringsFr extends ZStrings {
  const ZStringsFr();

  // ── Commun
  @override
  String get cancel => 'Annuler';
  @override
  String get close => 'Fermer';
  @override
  String get send => 'Envoyer';
  @override
  String get retry => 'Réessayer';
  @override
  String get comingSoon => 'Bientôt disponible';
  @override
  String get loadError => 'Impossible de charger. Vérifiez votre connexion.';
  @override
  String get signOut => 'Se déconnecter';
  @override
  String get signOutFailed => 'La déconnexion a échoué. Réessayez.';
  @override
  String get signOutConfirmTitle => 'Se déconnecter ?';
  @override
  String get signOutConfirmBody => 'Vous pourrez vous reconnecter à tout moment avec votre numéro de téléphone.';
  @override
  String get demoModeNotice => 'Mode démo — données fictives, rien n’est enregistré.';
  @override
  String get welcomeAccountAction => 'Se connecter ou s’inscrire';
  @override
  String get welcomeActionTitle => 'Bienvenue sur ZAYA';
  @override
  String get welcomeSignIn => 'Se connecter';
  @override
  String get welcomeSignUp => 'S’inscrire';
  @override
  String get welcomeConsentPrefix => 'En continuant, vous acceptez nos ';
  @override
  String get welcomeTermsLabel => 'Conditions d’utilisation';
  @override
  String get welcomeConsentMiddle => ' et notre ';
  @override
  String get welcomePrivacyLabel => 'Politique de confidentialité';
  @override
  String get welcomeConsentSuffix => '.';
  @override
  String get marriageIntentTitle => 'Projet mariage';
  @override
  String get marriageIntentDescription => 'Partagez votre rythme et vos attentes pour avancer avec clarté.';
  @override
  String get marriageIntentGetToKnow => 'J’aimerais apprendre à connaître quelqu’un pendant';
  @override
  String get marriageIntentFamily => 'J’aimerais impliquer ma famille';
  @override
  String get marriageIntentPlan => 'J’aimerais me marier d’ici';
  @override
  String get marriageIntentAbout => 'Partagez vos intentions en matière de mariage';
  @override
  String get marriageIntentSave => 'Mettre à jour';
  @override
  String get marriageIntentEdit => 'Modifier';
  @override
  String get marriageIntentMatch => 'Match';
  @override
  String get marriageIntentMarriage => 'Mariage';
  @override
  String get marriageIntentEmpty => 'Aucune intention renseignée';
  @override
  String get marriageIntentClear => 'Effacer mes intentions';
  @override
  String get marriageIntentChange => 'Choisissez une option pour chaque étape.';
  @override
  String get marriageIntentTimelineLabel => 'Mariage';
  @override
  String get marriageIntentFamilyLabel => 'Famille';
  @override
  String get marriageIntentGetToKnowLabel => 'Se connaître';
  @override
  String marriageIntentOption(String group, String key) => switch ('$group:$key') {
    'know:1_2_months' => '1 à 2 mois',
    'know:3_4_months' => '3 à 4 mois',
    'know:4_12_months' => '4 à 12 mois',
    'know:1_2_years' => '1 à 2 ans',
    'family:immediately' => 'Immédiatement',
    'family:together' => 'À définir ensemble',
    'family:later' => 'Plus tard',
    'plan:1_2_months' => '1 à 2 mois',
    'plan:3_4_months' => '3 à 4 mois',
    'plan:4_12_months' => '4 à 12 mois',
    'plan:1_2_years' => '1 à 2 ans',
    'plan:3_4_years' => '3 à 4 ans',
    'plan:over_4_years' => 'Plus de 4 ans',
    'plan:together' => 'À définir ensemble',
    _ => key,
  };
  @override
  String get profileVerificationBenefitsTitle => 'Pourquoi faire vérifier mon profil ?';
  @override
  String profileVerificationBenefitsBody(int minimumPhotos) =>
      'Le badge rassure les autres membres et met votre profil en avant, '
      'dès $minimumPhotos photo${minimumPhotos > 1 ? 's' : ''}.';
  @override
  String get verificationProfileVerified => 'Profil vérifié';
  @override
  String get verificationProfileNotVerified => 'Profil non vérifié';
  @override
  String get verificationProfileBadgeTooltip =>
      'Badge attribué après le contrôle caméra. Les photos sont visibles dès leur envoi et peuvent être modérées ensuite. '
      'Ce badge ne vérifie pas l’identité civile.';
  @override
  String get verificationPresenceCheckComplete =>
      'Contrôle caméra terminé. Vos photos sont visibles dès leur envoi et peuvent être modérées après publication.';
  @override
  String get verificationProfileApproved => 'Profil vérifié. Vos photos sont visibles dès leur envoi.';
  @override
  String get verificationCameraTitle => 'Vérification de présence';
  @override
  String get verificationCameraIntro => 'Placez votre visage dans le cercle et suivez le geste demandé.';
  @override
  String get verificationCameraPermission => 'Autorisez l’accès à la caméra dans les réglages du téléphone.';
  @override
  String get verificationCameraUnavailable =>
      'La caméra n’est pas disponible. Vérifiez son autorisation puis réessayez.';
  @override
  String get verificationCameraNoFace => 'Placez un seul visage au centre du cercle.';
  @override
  String get verificationCameraMultipleFaces => 'Une seule personne doit apparaître dans le cadre.';
  @override
  String get verificationCameraCenterFace => 'Recentrez votre visage dans le cercle.';
  @override
  String get verificationCameraBlink => 'Clignez des yeux, puis gardez le visage face à l’écran.';
  @override
  String get verificationCameraTurnHead => 'Tournez doucement la tête, puis revenez face à l’écran.';
  @override
  String get verificationCameraReady => 'Contrôle réussi. Vous pouvez prendre le selfie.';
  @override
  String get verificationCameraAnalyzing => 'Analyse en cours…';
  @override
  String get verificationCameraCapture => 'Prendre le selfie';
  @override
  String get verificationCameraRetake => 'Reprendre';
  @override
  String get verificationCameraUsePhoto => 'Utiliser ce selfie';
  @override
  String get verificationCameraRetry => 'Réessayer';
  @override
  String get verificationCameraLocalProcessing =>
      'Le contrôle du visage se fait sur ce téléphone. Seul le selfie choisi est envoyé à l’équipe de vérification.';
  @override
  String genderLabel(String gender) => switch (gender) {
    'femme' => 'Femme',
    'homme' => 'Homme',
    _ => 'Non renseigné',
  };

  @override
  String lastActiveLabel(DateTime lastActiveAt) {
    final minutes = DateTime.now().difference(lastActiveAt.toLocal()).inMinutes;
    if (minutes < 1) return 'À l’instant';
    if (minutes < 60) return 'Il y a $minutes min';
    final hours = minutes ~/ 60;
    if (hours < 24) return 'Il y a $hours h';
    final days = hours ~/ 24;
    if (days < 7) return 'Il y a $days j';
    final weeks = days ~/ 7;
    return 'Il y a $weeks sem.';
  }

  // ── Réglages
  @override
  String get settingsTitle => 'Réglages';
  @override
  String get settingsEntrySubtitle => 'Compte, confidentialité, langue, aide';
  @override
  String get settingsPersonalInfo => 'Informations personnelles';
  @override
  String get settingsDisplayName => 'Nom affiché';
  @override
  String get settingsEmail => 'E-mail de contact';
  @override
  String get settingsBirthDate => 'Date de naissance';
  @override
  String get settingsGender => 'Genre';
  @override
  String get settingsPhone => 'Numéro de téléphone';
  @override
  String get settingsFixedInfoTitle => 'Information non modifiable';
  @override
  String get settingsFixedInfoBody =>
      'Votre date de naissance et votre genre sont fixés à l’inscription, pour protéger '
      'les membres contre les faux profils. En cas d’erreur, écrivez à l’assistance.';
  @override
  String get settingsPhoneInfoTitle => 'Votre numéro de téléphone';
  @override
  String get settingsPhoneInfoBody =>
      'Il sert uniquement à vous connecter et à sécuriser votre compte. Il n’apparaît '
      'jamais sur votre profil. Pour le changer, écrivez à l’assistance.';
  @override
  String get settingsChangePhone => 'Changer de numéro';
  @override
  String get settingsPhoneVerificationTitle => 'Vérification en deux étapes';
  @override
  String get settingsPhoneVerificationBody =>
      'Votre numéro changera après validation du code envoyé à l’ancien numéro, puis du code envoyé au nouveau.';
  @override
  String get settingsPhoneOld => 'Ancien numéro';
  @override
  String get settingsPhoneNew => 'Nouveau numéro';
  @override
  String get settingsPhoneOldCode => 'Code reçu sur l’ancien numéro';
  @override
  String get settingsPhoneNewCode => 'Code reçu sur le nouveau numéro';
  @override
  String settingsPhoneOldCodeSent(String phone) => 'Un code vient d’être envoyé au $phone.';
  @override
  String settingsPhoneNewCodeSent(String phone) => 'Confirmez le nouveau numéro : $phone.';
  @override
  String get settingsPhoneOldMismatch => 'Saisissez le numéro actuellement associé à votre compte.';
  @override
  String get settingsPhoneInvalidNew => 'Vérifiez le nouveau numéro et son indicatif international.';
  @override
  String get settingsPhoneSendOldCode => 'Recevoir un code sur l’ancien numéro';
  @override
  String get settingsPhoneConfirmOld => 'Confirmer l’ancien numéro';
  @override
  String get settingsPhoneConfirmNew => 'Confirmer le nouveau numéro';
  @override
  String get settingsApp => 'Application';
  @override
  String get settingsLanguage => 'Langue';
  @override
  String get settingsPrivacySection => 'Confidentialité';
  @override
  String get settingsPrivacy => 'Confidentialité et sécurité';
  @override
  String get settingsPrivacySubtitle => 'Visibilité, personnes bloquées, mes données';
  @override
  String get settingsDevices => 'Appareils connectés';
  @override
  String get settingsDevicesSubtitle => 'Consultez vos connexions et déconnectez les autres appareils.';
  @override
  String get securityDevicesTitle => 'Appareils connectés';
  @override
  String get securityDevicesIntro =>
      'À l’ouverture de cet écran, ZAYA demande une position ponctuelle pour indiquer la ville de cette connexion. Le service de localisation de la plateforme peut traiter brièvement cette position ; ZAYA ne conserve que la ville.';
  @override
  String get securityDevicesEmpty => 'Aucune session active n’a été renvoyée par le serveur.';
  @override
  String get securityCurrentDevice => 'Cet appareil';
  @override
  String get securityUnknownDevice => 'Ancien appareil — détails non disponibles';
  @override
  String get securityStartedAt => 'Connexion';
  @override
  String get securityLastActiveAt => 'Dernier renouvellement';
  @override
  String get securityIpAddress => 'Adresse IP de connexion';
  @override
  String get securityLocationUnavailable =>
      'Ville indisponible. Vérifiez l’autorisation GPS et réessayez en ouvrant cet écran.';
  @override
  String get securityLocationUpdating => 'Localisation ponctuelle en cours…';
  @override
  String get securityLocationPermissionDenied =>
      'Autorisez la localisation pendant l’utilisation de ZAYA pour indiquer la ville de cette connexion.';
  @override
  String get securityLocationGpsOff => 'Activez le service de localisation du téléphone, puis réessayez.';
  @override
  String get securityLocationCity => 'Ville de connexion';
  @override
  String get securityLocationDetailsMissing => 'Ouvrez une fois cet écran depuis cet appareil pour l’identifier.';
  @override
  String get securityOpenLocationSettings => 'Ouvrir les réglages de localisation';
  @override
  String get securityPresenceServerFailed =>
      'La mise à jour des appareils n’est pas encore activée sur le serveur (migration 0096).';
  @override
  String get securityRevokeOthers => 'Déconnecter les autres appareils';
  @override
  String get securityRevokeConfirmTitle => 'Déconnecter les autres appareils ?';
  @override
  String get securityRevokeConfirmBody => 'Toutes les autres sessions seront révoquées. Cet appareil restera connecté.';
  @override
  String get securityRevokeDone => 'Les autres sessions ont été déconnectées.';
  @override
  String get securityRevokeFailed => 'Impossible de déconnecter les autres appareils. Réessayez.';
  @override
  String get securityPrivacyNote =>
      'ZAYA ne suit pas la position en arrière-plan et ne conserve aucune coordonnée GPS. La ville est mise à jour uniquement quand cet écran est ouvert. Les anciennes sessions peuvent ne pas encore avoir de modèle ou de ville enregistrés.';
  @override
  String get securityChangePin => 'Changer le code de connexion';
  @override
  String get settingsSafetyTips => 'Conseils de sécurité';
  @override
  String get settingsSafetyTipsSubtitle => 'Rencontres, arnaques, signalement';
  @override
  String get settingsPurchases => 'Achats';
  @override
  String get settingsSubscriptions => 'Mes abonnements';
  @override
  String get settingsSubscriptionPremium => 'Premium';
  @override
  String get settingsSubscriptionFree => 'Offre Gratuit';
  @override
  String get settingsPayments => 'Mes paiements';
  @override
  String get settingsPaymentsSubtitle => 'Historique et reçus';
  @override
  String get settingsHelpSection => 'Aide';
  @override
  String get settingsHelp => 'Aide et assistance';
  @override
  String get settingsHelpSubtitle => 'Questions fréquentes, écrire à l’assistance';
  @override
  String get settingsLegal => 'Documents légaux';
  @override
  String get settingsLegalSubtitle => 'Conditions, confidentialité, règles communautaires';
  @override
  String get settingsAccount => 'Compte';
  @override
  String get settingsManageAccount => 'Gérer mon compte';
  @override
  String get settingsManageAccountSubtitle => 'Mettre en pause ou supprimer mon compte';
  @override
  String settingsVersion(String version) => 'Version $version';

  // ── Mises à jour et avis
  @override
  String get updateUnavailable => 'La mise à jour n’est pas encore disponible sur Google Play.';
  @override
  String get updateRequiredTitle => 'Mise à jour nécessaire';
  @override
  String updateRequiredBody(String current, String latest) =>
      'Votre version ($current) n’est plus prise en '
      'charge. Installez la version $latest pour continuer à utiliser ZAYA en toute sécurité.';
  @override
  String get updateNow => 'Mettre à jour';
  @override
  String get updateLater => 'Plus tard';
  @override
  String get updateAvailableTitle => 'Nouvelle version disponible';
  @override
  String updateAvailableBody(String latest) =>
      'La version $latest de ZAYA est disponible, avec des améliorations et des corrections.';
  @override
  String get storeUnavailable => 'ZAYA n’est pas encore publiée sur Google Play.';
  @override
  String get settingsRate => 'Noter ZAYA';
  @override
  String get settingsRateSubtitle => 'Votre avis sur Google Play nous aide à améliorer l’application';
  @override
  String get settingsUpdates => 'Mises à jour';
  @override
  String get settingsUpToDate => 'Vous avez la dernière version';
  @override
  String settingsUpdateAvailable(String latest) => 'Version $latest disponible : mettre à jour';

  // ── Profil (menu)
  @override
  String get profileTitle => 'Profil';
  @override
  String get profileVisitorsTitle => 'Visites du profil';
  @override
  String get profileVisitorsSubtitle => 'Profils récents qui vous ont consulté';
  @override
  String get profileVisitorsEmptyTitle => 'Aucune visite récente';
  @override
  String get profileVisitorsEmptyBody =>
      'Aucune visite identifiable pour le moment. Les personnes en mode discret n’apparaissent pas ici.';
  @override
  String get profileVisitorsPremiumTitle => 'Découvrez qui visite votre profil';
  @override
  String get profileVisitorsPremiumBody => 'La liste des visiteurs récents est une fonction Premium.';
  @override
  String get profileVisitorsPremiumButton => 'Découvrir Premium';
  @override
  String get profilePhotoModerationTitle => 'Photos à vérifier';
  @override
  String get profilePhotoModerationEmpty => 'Aucune photo en attente de validation.';
  @override
  String get profilePhotoModerationSubtitle => 'Validez chaque photo avant sa publication';
  @override
  String get profilePhotoApprove => 'Valider';
  @override
  String get profilePhotoReject => 'Refuser';
  @override
  String get profilePhotoRejectReason => 'Motif du refus';
  @override
  String get profilePhotoSubmitted =>
      'Photo reçue et visible dès maintenant. Elle pourra être modérée après publication.';
  @override
  String profileVisitorViewedAt(String date) => 'A visité votre profil · $date';
  @override
  String get profileEdit => 'Modifier';
  @override
  String get profileShare => 'Partager';
  @override
  String get profileIncomplete => 'Profil incomplet';
  @override
  String get chipSubscription => 'Abonnement';
  @override
  String get chipInvite => 'Inviter';
  @override
  String get chipHelp => 'Aide';
  @override
  String get chipSafety => 'Sécurité & conseils';
  @override
  String get planFreeTitle => 'Offre Gratuit';
  @override
  String planFreeSwipes(int count, int hours) => '$count swipes toutes les $hours h';
  @override
  String get planFreeEssentials => 'Découvrir, matcher, discuter et vous protéger restent gratuits.';
  @override
  String get planDiscoverPremium => 'Découvrir Premium';
  @override
  String get planPremiumTitle => 'Vous êtes Premium';
  @override
  String get planPremiumBody => 'Retrouvez vos avantages et les dates de votre abonnement.';
  @override
  String get planMySubscription => 'Mon abonnement';
  @override
  String get premiumPageTitle => 'ZAYA Premium';
  @override
  String get premiumIntroTitle => 'Plus de choix pour construire une belle rencontre';
  @override
  String get premiumIntroBody =>
      'Des outils pour personnaliser ta découverte et mieux suivre ton profil. Les fonctions essentielles de ZAYA restent accessibles à tous.';
  @override
  String get premiumPersonalizeTitle => 'Personnaliser ta recherche';
  @override
  String get premiumRevealFiltersTitle => 'Affiner tes préférences';
  @override
  String get premiumRevealFiltersBody => 'Retrouve les critères que tu as choisis pour guider ta découverte.';
  @override
  String get premiumAdvancedFiltersTitle => 'Filtres détaillés';
  @override
  String get premiumAdvancedFiltersBody => 'Ajoute des critères disponibles dans les préférences ZAYA.';
  @override
  String get premiumStandOutTitle => 'Te faire remarquer';
  @override
  String get premiumBoostTitle => 'Booster ton profil';
  @override
  String get premiumBoostBody => 'Mets ton profil en avant auprès de membres compatibles.';
  @override
  String get premiumInterestTitle => 'Mieux suivre ton activité';
  @override
  String get premiumVisitsTitle => 'Visites de ton profil';
  @override
  String get premiumVisitsBody => 'Retrouve les personnes qui ont consulté ton profil.';
  @override
  String get premiumCompareTitle => 'Comparer les avantages';
  @override
  String get premiumPaymentsPaused =>
      'Les tarifs sont affichés. Les achats Premium ne sont pas encore ouverts : le paiement dédié doit être configuré.';
  @override
  String get premiumPaymentSandbox => 'Mode essai Djomy (sandbox) : aucun montant réel n’est débité.';
  @override
  String get premiumPaymentPending =>
      'Paiement en cours. Premium s’active dès que Djomy confirme le paiement, à ton retour dans ZAYA.';
  @override
  String get premiumPaymentFailed =>
      'Le paiement n’a pas été confirmé. Premium n’a pas été activé ; tu peux réessayer.';
  @override
  String get premiumPaymentConfirmedTitle => 'Bienvenue dans Premium';
  @override
  String premiumPaymentConfirmedBody(int days) =>
      'Paiement confirmé par Djomy : tes avantages Premium sont actifs pour $days jours, sans renouvellement automatique.';
  @override
  String get premiumOffersTitle => 'Formules Premium et tarifs';
  @override
  String get boostPaymentsPaused =>
      'Le tarif du Boost est défini. Son achat sera disponible après configuration du paiement dédié.';
  @override
  String boostPayButton(String price) => 'Payer $price FG';
  @override
  String get boostPaymentPending =>
      'Paiement en cours. Le Boost démarre dès que Djomy confirme le paiement, à ton retour dans ZAYA.';
  @override
  String get boostPaymentFailed => 'Le paiement n’a pas été confirmé. Le Boost n’a pas démarré ; tu peux réessayer.';
  @override
  String boostPaymentConfirmed(int minutes) =>
      'Paiement confirmé par Djomy : ton profil est en tête de Mariage pendant $minutes minutes.';
  @override
  String get likesLeftTitle => 'Swipes restants';
  @override
  String likesRenewAt(String time) => 'nouvelle période à $time';
  @override
  String get likesMore => 'Plus de swipes avec Premium';
  @override
  String get likesUnlimitedPremium => 'Avec Premium, vous disposez de davantage de likes chaque jour.';
  @override
  String get flowerComplimentTitle => 'Ajouter un compliment';
  @override
  String get flowerComplimentHint => 'Écrivez un mot sincère et respectueux (160 caractères maximum).';
  @override
  String get flowerComplimentAction => 'Envoyer';
  @override
  String flowerComplimentSentTo(String name) => 'Envoyé à $name.';
  @override
  String get flowerComplimentReceivedTitle => 'Compliment reçu';
  @override
  String get flowerReceivedFallback => 'Cette personne vous a envoyé une fleur Premium.';
  @override
  String get flowerComplimentFiltered =>
      'Ce texte ne peut pas être envoyé. Évitez les propos blessants, les liens, les coordonnées et les demandes d’argent.';
  @override
  String get flowerComplimentUnavailable => 'Les compliments avec une fleur ne sont pas encore activés sur le serveur.';
  @override
  String get notifTitle => 'Notifications';
  @override
  String get notifTabAll => 'Toutes';
  @override
  String get notifTabActivity => 'Activité';
  @override
  String get notifTabEvents => 'Événements';
  @override
  String get notifTabSystem => 'Système';
  @override
  String get notifNoCategoryItems => 'Aucune notification dans cette catégorie.';
  @override
  String get notifEmptyTitle => 'Aucune notification';
  @override
  String get notifEmptyBody => 'Les nouveaux likes, matchs et messages apparaîtront ici.';
  @override
  String notifLike(int count) =>
      count == 1 ? 'Quelqu’un a aimé votre profil.' : '$count personnes ont aimé votre profil.';
  @override
  String notifMatch(int count) => count == 1 ? 'Vous avez un nouveau match.' : '$count nouveaux matchs.';
  @override
  String notifMatchFrom(String name, int count) =>
      count == 1 ? 'Nouveau match avec $name.' : '$count matchs avec $name.';
  @override
  String notifMessage(int count) => count == 1 ? 'Vous avez reçu un nouveau message.' : '$count nouveaux messages.';
  @override
  String notifMessageFrom(String name, int count) =>
      count == 1 ? 'Nouveau message de $name.' : '$count nouveaux messages de $name.';
  @override
  String notifVisit(int count) => count == 1 ? 'Quelqu’un a visité votre profil.' : '$count nouvelles visites.';
  @override
  String get notifPremium => 'Votre statut Premium a changé.';
  @override
  String get notifVerifiedProfile =>
      'Votre profil a été vérifié et validé. Il peut maintenant apparaître aux membres compatibles.';
  @override
  String get notifRead => 'Lue';
  @override
  String get notifUnread => 'Non lue';
  @override
  String get notifMarkAllRead => 'Tout marquer comme lu';
  @override
  String get notifAdminPublish => 'Publier dans Zaya';
  @override
  String get notifAdminPublishDone => 'Message publié dans Zaya.';
  @override
  String get notifAdminArchive => 'Archiver';
  @override
  String get notifAdminArchived => 'Notification archivée.';
  @override
  String get notifSystemTitleField => 'Titre';
  @override
  String get notifSystemBodyField => 'Message';
  @override
  String get notifSystemLinkField => 'Lien facultatif (https:// ou zaya://)';
  @override
  String get notifKindPromotion => 'Promotion';
  @override
  String get notifKindAdvertisement => 'Publicité';
  @override
  String get notifKindAnnouncement => 'Annonce';
  @override
  String get notifKindMaintenance => 'Information système';
  @override
  String get notifKindEvent => 'Événement';
  @override
  String get notifPublishSystemAction => 'Publier';
  @override
  String get notifPermissionTitle => 'Chaque notification manquée est une occasion manquée';
  @override
  String get notifPermissionBody =>
      'Activez les notifications pour ne manquer ni nouveau message, ni match, ni information importante.';
  @override
  String get notifPermissionAction => 'Autoriser les notifications';
  @override
  String get notifSettingsTitle => 'Préférences de notification';
  @override
  String get notifSettingsDescription =>
      'Choisissez les alertes push que vous souhaitez recevoir. Vos notifications restent visibles dans l’application.';
  @override
  String get notifPushEnabled => 'Notifications push';
  @override
  String get notifPushDisabledHint => 'Les notifications sont désactivées dans les réglages du téléphone.';
  @override
  String get notifCategoryMessages => 'Nouveaux messages';
  @override
  String get notifCategoryMatches => 'Nouveaux matchs';
  @override
  String get notifCategoryLikes => 'Likes reçus';
  @override
  String get notifCategoryVisits => 'Visites de profil';
  @override
  String get notifCategoryPremium => 'Compte et Premium';
  @override
  String get notifCategoryVerification => 'Vérification du profil';
  @override
  String get notifCallTitle => 'Appel';
  @override
  String get notifPreferencesSaved => 'Préférences enregistrées.';
  @override
  String get notifPreferencesFailed => 'Impossible d’enregistrer les préférences. Réessayez.';
  @override
  String get notifSystemLinkInvalid => 'Le lien doit commencer par https:// ou zaya://.';
  @override
  String inviteMessage(String url) =>
      'Je t’invite à découvrir ZAYA, l’application de rencontres sérieuses en vue du mariage : $url';

  // ── Publicité
  @override
  String get adSponsored => 'Sponsorisé';
  @override
  String get adLearnMore => 'En savoir plus';
  @override
  String get adLabel => 'Publicité';

  // ── Portefeuille et publicités récompensées
  @override
  String get walletTitle => 'Mon portefeuille';
  @override
  String get walletSubtitle => 'Crédits publicitaires, pièces, Premium';
  @override
  String get walletAdCredits => 'Crédits publicitaires';
  @override
  String get walletAdCreditsBody =>
      'Gagnés en regardant volontairement une publicité. Personnels, non transférables, '
      'jamais convertibles en argent.';
  @override
  String walletSwipes(int n) => '$n swipes supplémentaires gagnés';
  @override
  String walletBoosts(int n) => '$n crédits de boost';
  @override
  String get walletCoins => 'Pièces';
  @override
  String walletCoinsBalance(int n) => 'Solde : $n pièces';
  @override
  String get walletCoinsClosed => 'L’achat de pièces n’est pas encore ouvert.';
  @override
  String get walletPremium => 'Premium';
  @override
  String walletPremiumUntil(String date) => 'Actif jusqu’au $date';
  @override
  String get walletPremiumNone => 'Offre Gratuit';
  @override
  String get walletHistory => 'Historique';
  @override
  String get walletEmpty => 'Aucune opération pour le moment.';
  @override
  String rewardedCta(String label, int amount) => 'Regarder une publicité : $label +$amount';
  @override
  String rewardedRemaining(int n) => 'encore $n aujourd’hui';
  @override
  String get rewardedConfirmTitle => 'Regarder une publicité ?';
  @override
  String rewardedConfirmBody(String label, int amount) =>
      'Une courte publicité, puis $label +$amount, '
      'crédités après vérification par Google. La récompense est personnelle et non transférable.';
  @override
  String get rewardedWatch => 'Regarder';
  @override
  String get rewardedPending => 'Récompense en cours de vérification…';
  @override
  String rewardedCredited(String label, int amount) => '$label +$amount ajoutés.';
  @override
  String get rewardedUnavailable => 'Aucune publicité disponible pour le moment. Réessayez plus tard.';

  // ── Boîte mystère de bienvenue
  @override
  String get mysteryTitle => 'Votre boîte mystère de bienvenue';
  @override
  String get mysterySubtitle => 'Offerte aux premiers membres de ZAYA. Gratuite, une seule ouverture par compte.';
  @override
  String get mysteryChances => 'Ce que la boîte peut contenir (chances réelles)';
  @override
  String mysteryChance(String label, String percent) => '$label : $percent %';
  @override
  String get mysteryOpen => 'Ouvrir ma boîte';
  @override
  String get mysteryOpening => 'Ouverture…';
  @override
  String get mysteryWon => 'Vous avez gagné';
  @override
  String get mysteryCredited => 'C’est déjà ajouté à votre compte. Récompense personnelle, non transférable.';
  @override
  String get mysteryAlreadyOpened => 'Votre boîte est déjà ouverte.';
  @override
  String get mysteryContinue => 'Continuer';
  @override
  String get mysteryEntry => 'Boîte mystère de bienvenue';
  @override
  String get mysteryEntrySubtitle => 'Un cadeau vous attend';
  @override
  String get walletBonus => 'Cadeaux ZAYA';
  @override
  String get walletBonusBody => 'Offerts par ZAYA (boîte mystère de bienvenue). Personnels, non transférables.';
  @override
  String walletBonusPremiumDays(int n) => '$n jours de Premium offerts';

  // ── Verrouillage de l'application
  @override
  String get lockTitle => 'ZAYA est verrouillé';
  @override
  String get lockEnterPin => 'Saisissez votre code';
  @override
  String get lockWrongPin => 'Code incorrect';
  @override
  String get lockUseDevice => 'Empreinte ou visage';
  @override
  String get lockReason => 'Déverrouiller ZAYA';
  @override
  String get lockForgot => 'Code oublié ?';
  @override
  String get lockForgotBody =>
      'Pour protéger votre compte, le verrouillage sera désactivé et vous devrez vous reconnecter avec votre numéro de téléphone.';
  @override
  String get lockForgotConfirm => 'Me reconnecter';
  @override
  String get lockSettingsTitle => 'Verrouillage de l’application';
  @override
  String get lockSettingsSubtitle => 'Code PIN, empreinte digitale, Face ID';
  @override
  String get lockSwitch => 'Verrouiller ZAYA par un code';
  @override
  String get lockBiometricSwitch => 'Empreinte digitale ou reconnaissance faciale';
  @override
  String get lockBiometricUnavailable => 'Aucune empreinte ni aucun visage enregistré sur ce téléphone.';
  @override
  String get lockDelayTitle => 'Verrouiller';
  @override
  String get lockChangePin => 'Changer le code';
  @override
  String get lockPrivacyNote => 'Votre code et votre empreinte restent sur ce téléphone : ZAYA ne les reçoit jamais.';
  @override
  String get lockNewPin => 'Choisissez un code à 4 chiffres';
  @override
  String get lockConfirmPin => 'Confirmez le code';
  @override
  String get lockPinMismatch => 'Les deux codes ne correspondent pas.';
  @override
  String get lockCurrentPin => 'Saisissez votre code actuel';
  @override
  String get lockEnabled => 'Verrouillage activé';
  @override
  String lockWait(int seconds) => 'Trop d’essais. Réessayez dans $seconds s.';
  @override
  String lockDelay(int seconds) => seconds == 0
      ? 'Immédiatement'
      : seconds < 120
      ? 'Après 1 minute'
      : 'Après ${seconds ~/ 60} minutes';

  // ── Boutique
  @override
  String get shopTitle => 'Boutique';
  @override
  String get shopSubtitle => 'Cadeaux à offrir';
  @override
  String get shopGifts => 'Cadeaux';
  @override
  @override
  String get shopBuyCoins => 'Acheter des pièces';
  @override
  String get shopNotOnSale => 'Bientôt';
  @override
  String get shopSend => 'Offrir';
  @override
  String get shopSent => 'Envoyé !';
  @override
  String get shopInsufficient => 'Solde de pièces insuffisant.';
  @override
  String get shopLimit => 'Limite du jour atteinte. Réessayez demain.';
  @override
  String get shopUnavailable => 'Ce membre ne peut pas recevoir de cadeau.';
  @override
  String get shopDisabled => 'La boutique n’est pas encore ouverte.';
  @override
  String get shopBrowseHint => 'Ouvrez le profil d’un membre pour lui offrir un cadeau ou un compliment.';
  @override
  String get shopHistoryTitle => 'Mes cadeaux';
  @override
  String get shopReceived => 'Reçus';
  @override
  String get shopSentTab => 'Envoyés';
  @override
  String get shopHistoryEmpty => 'Aucun cadeau pour le moment.';
  @override
  String get shopGiveGift => 'Offrir un cadeau';
  @override
  String shopPrice(int n) => '$n pièces';
  @override
  String shopSendTo(String name) => 'Offrir à $name';
  @override
  String shopConfirm(String item, String name) => 'Offrir « $item » à $name ?';
  @override
  String shopConfirmBody(int price) => '$price pièces seront débitées de votre solde. Cet envoi est définitif.';
  @override
  String shopFrom(String name) => 'De $name';
  @override
  String shopTo(String name) => 'À $name';

  // ── Langue
  @override
  String get languageTitle => 'Langue de l’application';
  @override
  String get languageIntro =>
      'Choisissez la langue des écrans de ZAYA. Elle ne change pas les langues parlées '
      'indiquées sur votre profil.';
  @override
  String get languageFollowPhone => 'Suivre la langue du téléphone';
  @override
  String languagePhoneCurrent(String language) => 'Langue actuelle du téléphone : $language';
  @override
  String languageName(AppLanguage language) => switch (language) {
    AppLanguage.fr => 'Français',
    AppLanguage.en => 'Anglais',
  };
  @override
  String get languageChanged => 'Langue modifiée.';
  @override
  String get languageReportTitle => 'Une traduction vous semble incorrecte ?';
  @override
  String get languageReportButton => 'Signaler une erreur de traduction';

  // ── Aide et assistance
  @override
  String get helpTitle => 'Aide et assistance';
  @override
  String get helpFaqTitle => 'Questions fréquentes';
  @override
  String get helpContactTitle => 'Nous contacter';
  @override
  String get helpWriteSupport => 'Écrire à l’assistance';
  @override
  String get helpWriteSupportSubtitle => 'Réponse dans l’application';
  @override
  String get helpMyRequests => 'Mes demandes';
  @override
  String get helpMyRequestsSubtitle => 'Suivre mes demandes et les réponses';
  @override
  String get helpWhatsapp => 'Assistance sur WhatsApp';
  @override
  String get helpWhatsappSubtitle => 'Numéro officiel de ZAYA';
  @override
  String get helpSafetyTitle => 'Un problème de sécurité ?';
  @override
  String get helpSafetyBody =>
      'Menace, chantage, demande d’argent, photo diffusée sans accord : signalez-le, '
      'il sera traité en priorité.';
  @override
  String get helpSafetyButton => 'Signaler un problème de sécurité';
  @override
  String get helpEmergency => 'En cas de danger immédiat, contactez d’abord les services d’urgence.';

  // ── Demandes à l'assistance
  @override
  String get supportTitle => 'Écrire à l’assistance';
  @override
  String get supportCategoryLabel => 'Sujet';
  @override
  String supportCategory(String category) => switch (category) {
    'account' => 'Mon compte',
    'verification' => 'Vérification du profil',
    'payment' => 'Abonnement ou paiement',
    'safety' => 'Problème de sécurité',
    'translation' => 'Erreur de traduction',
    'bug' => 'Problème technique',
    _ => 'Autre',
  };
  @override
  String get supportMessageHint => 'Décrivez votre demande…';
  @override
  String get supportTranslationHint => 'Indiquez l’écran, le texte affiché et la correction proposée…';
  @override
  String get supportSafetyNotice => 'Les problèmes de sécurité sont traités en priorité.';
  @override
  String get supportCodeWarning => 'Ne communiquez jamais votre code de connexion, même à l’assistance.';
  @override
  String get supportSent => 'Demande envoyée. Vous suivrez la réponse dans « Mes demandes ».';
  @override
  String get supportRateLimited =>
      'Vous avez envoyé plusieurs demandes aujourd’hui. Réessayez demain, ou complétez '
      'une demande existante.';
  @override
  String get supportMessageTooShort => 'Décrivez votre demande en quelques mots (10 caractères au moins).';
  @override
  String get myRequestsTitle => 'Mes demandes';
  @override
  String get myRequestsEmptyTitle => 'Aucune demande';
  @override
  String get myRequestsEmptyBody => 'Vos demandes à l’assistance et leurs réponses apparaîtront ici.';
  @override
  String supportStatus(String status) => switch (status) {
    'in_progress' => 'En cours de traitement',
    'answered' => 'Réponse reçue',
    'closed' => 'Clôturée',
    _ => 'Envoyée',
  };
  @override
  String get supportReplyLabel => 'Réponse de l’assistance';

  // ── Inscription : nationalité et profession
  @override
  String get onbNationalityTitle => 'Votre nationalité';
  @override
  String get onbNationalitySubtitle => 'Facultatif. Vous choisissez ce que vous souhaitez indiquer.';
  @override
  String get onbProfessionTitle => 'Quelle est votre profession ?';
  @override
  String get onbProfessionSubtitle => 'Facultatif. Choisissez dans la liste ou précisez la vôtre.';
  @override
  String get onbProfessionSearch => 'Rechercher un métier';
  @override
  String get onbProfessionNoResult => 'Aucun métier ne correspond : précisez le vôtre ci-dessous.';
  @override
  String get onbProfessionOther => 'Autre profession (facultatif)';
  @override
  String get onbListUnavailable =>
      'La liste n’a pas pu être chargée. Vous pouvez passer cette étape et compléter '
      'votre profil plus tard.';

  // ── Fin d'inscription et code de connexion
  @override
  String get signupDoneTitle => 'Inscription réussie';
  @override
  String get signupDoneBody =>
      'Votre inscription est gratuite. Vous pouvez accéder aux menus et consulter les profils dès maintenant. '
      'Ajoutez une photo et terminez le contrôle de présence plus tard pour activer les actions de mise en relation.';
  @override
  List<String> get photoTips => const [
    'Votre visage bien visible, sans lunettes de soleil',
    'Vous seul(e) sur la photo principale',
    'Des photos récentes, de vous uniquement',
    'Rien de suggestif, ni coordonnées sur les photos',
  ];
  @override
  String get signupDoneAddPhotos => 'Vérifier mon profil';
  @override
  String get signupDoneEnterApp => 'Accéder à ZAYA';
  @override
  String get onboardingEmailTitle => 'Ajouter une adresse e-mail ?';
  @override
  String get onboardingEmailSubtitle => 'Facultatif. Votre numéro de téléphone reste le seul moyen de vous connecter.';
  @override
  String get onboardingEmailLabel => 'E-mail de contact (facultatif)';
  @override
  String get onboardingEmailHint => 'nom@exemple.com';
  @override
  String get onboardingEmailNote => 'Cette adresse est privée et ne sert pas à vous connecter.';
  @override
  String get onboardingEmailInvalid => 'Saisissez une adresse e-mail valide ou laissez le champ vide.';
  @override
  String otpResendIn(int seconds) => 'Vous pourrez demander un nouveau code dans $seconds s';
  @override
  String get otpResend => 'Renvoyer le code';
  @override
  String get otpResent => 'Nouveau code envoyé.';

  // ── Matchs terminés
  @override
  String get conversationsMatchesTitle => 'Vos matchs';
  @override
  String get endedMatchesTitle => 'Matchs terminés';
  @override
  String get endedMatchesEntrySubtitle => 'Relire une ancienne conversation, signaler si besoin';
  @override
  String get endedMatchesExplain =>
      'Quand un match prend fin, la conversation est fermée pour vous deux : plus aucun '
      'message ne peut être envoyé. Vous pouvez relire vos anciens messages et signaler la personne si besoin. Ils '
      'sont conservés pour la sécurité et le traitement des signalements.';
  @override
  String get endedMatchesEmptyTitle => 'Aucun match terminé';
  @override
  String get endedMatchesEmptyBody => 'Les matchs auxquels vous ou l’autre personne avez mis fin apparaîtront ici.';
  @override
  String endedMatchSubtitle(String date, {required bool byMe}) =>
      'Terminé le $date · ${byMe ? 'par vous' : 'par l’autre personne'}';
  @override
  String get accountClosed => 'Compte fermé';
  @override
  String get endedChatBanner => 'Ce match est terminé : vous ne pouvez plus envoyer de message.';
  @override
  String get endedChatEmpty => 'Aucun message dans cette conversation.';
  @override
  String get chatPhotoAction => 'Envoyer une photo';
  @override
  String get chatFileAction => 'Joindre un fichier';
  @override
  String get chatVideoAction => 'Choisir une vidéo';
  @override
  String get chatMediaPreview => 'Prêt à envoyer';
  @override
  String get chatMediaTooLarge => 'Ce fichier dépasse la taille autorisée pour la messagerie.';
  @override
  String chatMediaMaxFiles(int max) => 'Vous pouvez sélectionner jusqu’à $max médias par envoi.';
  @override
  String chatMediaSelected(int count) => '$count élément${count > 1 ? 's' : ''} sélectionné${count > 1 ? 's' : ''}';
  @override
  String chatMediaPartialSent(int sent) => '$sent média(s) envoyé(s). Le reste est toujours sélectionné.';
  @override
  String chatPhotoCount(int count) => '$count photos';
  @override
  String get chatMediaUnavailable => 'Ce média n’est pas disponible pour le moment.';
  @override
  String get chatVideoPlay => 'Lire la vidéo';
  @override
  String get chatMediaFileHint => 'Photos et vidéos uniquement';
  @override
  String get chatQuickLike => 'Envoyer un pouce levé';
  @override
  String get chatPlusAction => 'Plus d’options';
  @override
  String get chatShowMediaActions => 'Afficher les actions photo et audio';
  @override
  String get chatHideMediaActions => 'Masquer les actions photo et audio';
  @override
  String get chatEmojiPicker => 'Ouvrir la bibliothèque d’émojis';
  @override
  @override
  String get chatLocationOpen => 'Voir la position';
  @override
  String get chatLocationUnavailable => 'La position est indisponible. Réessayez dans un instant.';
  @override
  String get chatLocationMessage => 'Position partagée';
  @override
  String get chatAnimatedStickerAction => 'GIF et emojis animés';
  @override
  String get chatAnimatedStickerHint => 'Touchez une animation pour l’envoyer';
  @override
  String chatAnimatedStickerName(String stickerId) => switch (stickerId) {
    'heart_bounce' => 'Cœur qui bat',
    'laugh_shake' => 'Rire',
    'kiss_pulse' => 'Bisou',
    'hug_squeeze' => 'Câlin',
    'party_spin' => 'Fête',
    'prayer_bounce' => 'Merci',
    'rose_sway' => 'Rose',
    'fire_flicker' => 'Feu',
    _ => 'Animation',
  };
  @override
  String get chatReplySuggestionsTitle => 'Suggestions de réponse';
  @override
  List<String> chatReplySuggestions(String incomingMessage) {
    final text = incomingMessage.toLowerCase();
    if (RegExp(r'\b(bonjour|bonsoir|salut|coucou)\b').hasMatch(text)) {
      return const [
        'Bonjour 😊 Comment se passe votre journée ?',
        'Bonsoir 😊 Ravi(e) de faire votre connaissance.',
        'Salut 🙂 Qu’aimez-vous faire pendant votre temps libre ?',
      ];
    }
    if (RegExp(r'\b(comment ça va|comment ca va|ça va|ca va|comment allez-vous)\b').hasMatch(text)) {
      return const [
        'Je vais bien, merci 😊 Et vous ?',
        'Ça va bien, merci. Comment se passe votre journée ?',
        'Merci de demander 😊 Et votre journée ?',
      ];
    }
    if (RegExp(r'\b(mariage|relation|engagement|sérieux|serieux|projet de vie)\b').hasMatch(text)) {
      return const [
        'Je souhaite construire une relation sincère et sérieuse.',
        'Le respect et la confiance sont essentiels pour moi.',
        'J’aimerais d’abord apprendre à vous connaître.',
      ];
    }
    if (RegExp(r'\b(famille|parents|enfants)\b').hasMatch(text)) {
      return const [
        'La famille est importante pour moi. Et vous ?',
        'J’aimerais en savoir plus sur votre vision de la famille.',
        'Je pense qu’il faut en parler avec sincérité.',
      ];
    }
    if (RegExp(r'\b(travail|études|etudes|métier|metier|profession)\b').hasMatch(text)) {
      return const [
        'C’est intéressant 😊 Depuis combien de temps ?',
        'Qu’est-ce qui vous plaît le plus dans votre activité ?',
        'Vous aimez ce que vous faites ?',
      ];
    }
    if (RegExp(r'\b(merci|remercie)\b').hasMatch(text)) {
      return const ['Avec plaisir 😊', 'Merci à vous pour cet échange !', 'Ça me fait plaisir 🙂'];
    }
    if (text.contains('?')) {
      return const [
        'C’est une bonne question 😊 Et vous, qu’en pensez-vous ?',
        'Je préfère qu’on échange là-dessus tranquillement.',
        'Pouvez-vous m’en dire un peu plus ?',
      ];
    }
    return const [
      'Merci pour votre message 😊',
      'Je suis content(e) d’échanger avec vous.',
      'Et vous, qu’en pensez-vous ?',
    ];
  }

  @override
  String get chatVoiceAction => 'Enregistrer une note vocale';
  @override
  String get chatAudioCallAction => 'Appel audio';
  @override
  String get chatVideoCallAction => 'Appel vidéo';
  @override
  String get callConnecting => 'Connexion à l’appel…';
  @override
  String get callSetupError => 'Impossible de démarrer l’appel. Vérifie la connexion et réessaie.';
  @override
  String get callMicrophone => 'Activer ou couper le micro';
  @override
  String get callCamera => 'Activer ou couper la caméra';
  @override
  String get callMinimize => 'Réduire l’écran d’appel';
  @override
  String get callReconnecting => 'Réseau instable : reconnexion automatique…';
  @override
  String get callPhoneInterruption =>
      'Appel ZAYA suspendu pendant l’interruption. Reprise automatique à la fin de l’autre appel.';
  @override
  String get birthdaysTitle => 'Anniversaires';
  @override
  String get birthdaysEmptyTitle => 'Aucun anniversaire aujourd’hui';
  @override
  String get birthdaysEmptyBody => 'Les anniversaires des matchs qui choisissent de les partager apparaîtront ici.';
  @override
  String birthdayToday(String name) => '$name fête son anniversaire aujourd’hui.';
  @override
  String get birthdayShareTitle => 'Partager mon anniversaire';
  @override
  String get birthdayShareDescription =>
      'Tes matchs actifs pourront voir ton anniversaire le jour J et recevoir une notification. Ton année de naissance reste privée.';
  @override
  String get birthdayGreetingAction => 'Joyeux anniversaire';
  @override
  String birthdayGreetingTitle(String name) => 'Envoyer un message à $name';
  @override
  String birthdayGreetingDefault(String name) =>
      'Joyeux anniversaire, $name 🎂🎉 ! Je te souhaite une journée pleine de joie. Profite bien !';
  @override
  String get birthdayGreetingSent => 'Ton message d’anniversaire a été envoyé.';
  @override
  String get notifCategoryBirthdays => 'Anniversaires';
  String get notifCategoryFlowers => 'Compliments reçus';
  String get notifCategoryCalls => 'Appels entrants';
  @override
  String notifBirthday(int count) =>
      count == 1 ? 'Un match fête son anniversaire aujourd’hui' : '$count matchs fêtent leur anniversaire aujourd’hui';
  @override
  String get notifBirthdayWish => '🎂 Joyeux anniversaire ! Toute l’équipe ZAYA vous souhaite une belle journée.';
  @override
  String notifBirthdayFrom(String name) => '🎂 $name vous souhaite un joyeux anniversaire.';
  @override
  String get birthdayWishAction => 'Souhaiter';
  @override
  String get birthdayWishedShort => 'Souhaité';
  @override
  String get birthdayAlreadyWished => 'Vous avez déjà souhaité son anniversaire cette année.';
  @override
  String birthdayWishSent(String name) => 'Joyeux anniversaire envoyé à $name 🎂';
  @override
  String get matchSlotsFullTitle => 'Emplacements occupés';
  @override
  String matchSlotsFullBody(int active, int max) =>
      'Tu as déjà $active matchs actifs sur $max. Pour en rencontrer d’autres, libère une place en terminant un match depuis Messages.';
  @override
  String get matchSlotsFullBodyPlain =>
      'Tous tes emplacements de matchs sont occupés. Libère une place depuis Messages pour en rencontrer d’autres.';
  @override
  String get matchSlotsFullPremium => 'Plus de matchs avec Premium';
  @override
  String get matchSlotsManage => 'Gérer mes matchs';
  @override
  String get callVideoUnavailable => 'La vidéo n’a pas pu être activée. Vérifie l’autorisation caméra et réessaie.';
  @override
  String get callMicrophoneUnavailable => 'Le micro n’a pas pu être modifié. Vérifie son autorisation et réessaie.';
  @override
  String get callUnlockRequired => 'Les appels seront disponibles après quelques échanges dans cette conversation.';
  @override
  String get callEndNetworkError => 'La fin de l’appel n’a pas pu être confirmée. Reste connecté et réessaie.';
  @override
  String get callEndRetry => 'Réessayer';
  @override
  String get callEnd => 'Terminer l’appel';
  @override
  String get callWaiting => 'En attente de l’autre personne';
  @override
  String get callIncomingAudio => 'Appel audio entrant';
  @override
  String get callIncomingVideo => 'Appel vidéo entrant';
  @override
  String get callAccept => 'Répondre';
  @override
  String get callDecline => 'Refuser';
  @override
  String get callRinging => 'Ça sonne…';
  @override
  String get callDeclined => 'Appel refusé';
  @override
  String get callNoAnswer => 'Pas de réponse';
  @override
  String get callEndedByOther => 'Appel terminé';
  @override
  String get callUnavailable => 'Cet appel n’est plus disponible.';
  @override
  String get callRateLimited => 'Trop d’appels en peu de temps. Réessayez dans quelques minutes.';
  @override
  String get callHistoryAudio => 'Appel audio';
  @override
  String get callHistoryVideo => 'Appel vidéo';
  @override
  String get callHistoryCompleted => 'terminé';
  @override
  String get callHistoryMissed => 'manqué';
  @override
  String get callHistoryDeclined => 'refusé';
  @override
  String get callHistoryCancelled => 'annulé';
  @override
  String callHistoryDuration(String duration) => duration;
  @override
  String get chatCallsUnlocked => 'Les appels audio et vidéo sont maintenant disponibles.';
  @override
  String notifCall(String? name, {required bool video, required bool missed}) {
    if (missed) return name == null ? 'Appel manqué' : 'Appel manqué de $name';
    final type = video ? 'Appel vidéo' : 'Appel audio';
    return name == null ? type : '$type de $name';
  }

  @override
  String notifVisitFrom(String name) => '$name a visité votre profil.';
  @override
  String get magicIdleTitle => 'Touche la boule pour parler à Magic';
  @override
  String get magicPromptTitle => 'Magic te répond';
  @override
  String get magicListeningTitle => 'Magic écoute';
  @override
  String get magicSearchingTitle => 'Magic cherche';
  @override
  String get magicUnavailable => 'Zaya Destiny est momentanément indisponible.';
  @override
  String get magicNoProfiles => 'Aucun profil ne correspond pour le moment.';
  @override
  String get magicWelcomePrompt => 'Formule un vœu. Dis-moi ce que tu recherches.';
  @override
  String get magicFollowupPrompt =>
      'Je comprends. Qu’est-ce qui compte le plus pour toi ? Tu peux préciser la ville, le projet de mariage ou les centres d’intérêt.';
  @override
  String get magicSearchingPrompt => 'Merci. Je cherche les profils qui correspondent à ce que tu m’as dit.';
  @override
  String magicResultsReply(int count, String? firstName, bool failed) {
    if (failed) return 'Je n’ai pas pu charger les profils. Réessaie quand ta connexion sera rétablie.';
    if (count == 0) return 'Je n’ai pas trouvé de profil correspondant pour le moment. Tu peux formuler un autre vœu.';
    if (firstName == null || firstName.isEmpty) return 'J’ai trouvé $count profils qui pourraient te correspondre.';
    return count == 1
        ? 'J’ai trouvé un profil qui pourrait te correspondre : $firstName.'
        : 'J’ai trouvé $count profils qui pourraient te correspondre. Voici $firstName et les autres profils.';
  }

  @override
  String get magicReplayReply => 'Écouter la réponse de Magic';
  @override
  String get magicNewWish => 'Formuler un autre vœu';
  @override
  String get chatTyping => 'Écrit…';
  @override
  String get chatMediaUnavailableTitle => 'Pièces jointes indisponibles';
  @override
  String get chatMediaUnavailableBody =>
      'L’envoi de photos et de fichiers sera activé après la configuration de leur contrôle de sécurité et de leur '
      'modération. Vous pouvez déjà envoyer des messages, des emojis et des notes vocales.';
  @override
  String get chatCallsInactiveTitle => 'Appels désactivés';
  @override
  String get chatCallsInactiveBody => 'Les appels audio et vidéo sont désactivés pour le moment.';

  // ── Documents légaux
  @override
  String get legalTitle => 'Documents légaux';
  @override
  String legalKind(String kind) => switch (kind) {
    'tos' => 'Conditions d’utilisation',
    'privacy' => 'Politique de confidentialité',
    _ => 'Règles communautaires',
  };
  @override
  String legalVersion(String version, String date) => 'Version $version · publiée le $date';
  @override
  String get legalDraftNotice => 'Version provisoire, en attente de validation juridique.';
  @override
  String get legalMissing => 'Ce document n’est pas encore publié.';
  @override
  String get legalFrenchOnly => 'Ce document n’existe pas encore dans votre langue : il est affiché en français.';

  // ── Mariage : recherche animée avant l'affichage des profils
  @override
  String get radarSearchTitle => 'Recherche de profils';
  @override
  String get radarSearchSubtitle => 'selon vos préférences';
  @override
  String get locationRequiredTitle => 'Activez la localisation du téléphone';
  @override
  String get locationRequiredBody =>
      'Activez les services de localisation dans les réglages du téléphone pour lancer la recherche. Votre position précise n’est pas enregistrée : les profils restent recherchés selon votre ville et vos filtres.';
  @override
  String get locationActivateAction => 'Activer la localisation';
  @override
  String get locationChecking => 'Vérification de la localisation…';

  // ── Explorer
  @override
  String get exploreTabForYou => 'Pour toi';
  @override
  String get exploreTabEvents => 'Événements';
  @override
  String get exploreForYouIntro => 'Retrouvez ici les profils et les nouvelles qui comptent pour vous.';
  @override
  String get exploreVisitedTitle => 'Profils visités';
  @override
  String get exploreVisitedEmpty => 'Ouvrez une fiche de profil pour la retrouver ici.';
  @override
  String get exploreLikedTitle => 'Profils aimés';
  @override
  String get exploreLikedEmpty => 'Les profils que vous aimez apparaîtront ici.';
  @override
  String get exploreReceivedLikesTitle => 'Likes reçus';
  @override
  String get exploreReceivedLikesEmpty => 'Les personnes qui aiment votre profil apparaîtront ici.';
  @override
  String get exploreReceivedLikesPremiumBody =>
      'Les identités des personnes qui vous aiment sont réservées à ZAYA Premium.';
  @override
  String get exploreReceivedLikesPremiumAction => 'Voir avec Premium';
  @override
  String exploreReceivedLikesCount(int count) => count == 1 ? '1 like' : '$count likes';
  @override
  String get exploreNearbyTitle => 'Près de toi';
  @override
  String get exploreNearbyEmpty => 'Les profils de ta ville apparaîtront ici.';
  @override
  String get exploreReadyToMarryTitle => 'Prêt(e)s';
  @override
  String get exploreReadyToMarryEmpty => 'Les profils avec un projet de mariage proche apparaîtront ici.';
  @override
  String get exploreVerifiedTitle => 'Profils vérifiés';
  @override
  String get exploreVerifiedEmpty => 'Les profils vérifiés compatibles apparaîtront ici.';
  @override
  String get exploreSeeMore => 'Voir plus';
  @override
  String get receivedLikeBadge => 'Like reçu';
  @override
  String get exploreComplimentSuggestionsTitle => 'Envoyer un compliment';
  @override
  String get exploreComplimentSuggestionsEmpty => 'Aucun nouveau profil compatible à complimenter pour le moment.';
  @override
  String get exploreComplimentBannerBody => 'Choisis un profil et accompagne ton intérêt d’un mot attentionné.';
  @override
  String get exploreComplimentAction => 'Envoyer';
  @override
  String exploreComplimentAlreadySent(String name) => 'Votre intérêt pour $name a déjà été envoyé.';
  @override
  String get exploreNewMembersTitle => 'Nouveaux membres';
  @override
  String get exploreNewMembersEmpty => 'Les nouvelles inscriptions compatibles apparaîtront ici.';
  @override
  String get exploreNewMembersSubtitle => 'Découvre les personnes qui viennent de rejoindre ZAYA.';
  @override
  String get exploreActivityUnavailable =>
      'Impossible de charger cette rubrique. Vérifiez la connexion puis réessayez.';
  @override
  String get exploreDiscoverProfilesAction => 'Découvrir des profils';
  @override
  String get exploreBoostTitle => 'Donnez plus de visibilité à votre profil';
  @override
  String get exploreBoostBody => 'Le Boost met votre profil en avant auprès de personnes compatibles.';
  @override
  String get exploreBoostAction => 'Découvrir le Boost';
  @override
  String get explorePremiumTitle => 'Fais plus de place aux belles rencontres';
  @override
  String get explorePremiumAction => 'Découvrir Premium';
  @override
  String get explorePremiumSearchTitle => 'Une recherche plus fine';
  @override
  String get explorePremiumSearchBody => 'Explore davantage de filtres avec ZAYA Premium.';
  @override
  String get explorePremiumInterestTitle => 'Tous les signes d’intérêt';
  @override
  String get explorePremiumInterestBody => 'Retrouve les visites de profil et les likes reçus.';
  @override
  String get explorePremiumComplimentTitle => 'Un compliment qui se démarque';
  @override
  String get explorePremiumComplimentBody => 'Envoie une fleur avec un mot attentionné à un profil qui te plaît.';
  @override
  String get exploreForYouDecorTitle => 'De belles rencontres, à ton rythme';
  @override
  String get exploreForYouDecorBody => 'Découvre des personnes qui partagent tes envies de construire.';
  @override
  String get exploreRecentProfilesTitle => 'Profils consultés récemment';
  @override
  String get exploreRecentProfilesEmpty => 'Les profils que tu consultes apparaîtront ici.';
  @override
  String get exploreVisibilityTitle => 'Redonne de l’élan à ton profil';
  @override
  String get exploreVisibilityBody => 'Mets ton profil en avant auprès de membres qui te correspondent.';
  @override
  String get exploreVisibilityAction => 'Essayer maintenant';
  @override
  String get exploreFilteredLikesTitle => 'Mentions J’aime avec tes filtres';
  @override
  String get exploreFilteredLikesEmpty => 'Aucun nouveau J’aime correspondant à tes filtres pour le moment.';
  @override
  String exploreFilteredLikesBody(int count) =>
      '$count ${count == 1 ? 'personne a aimé ton profil' : 'personnes ont aimé ton profil'}. Consulte tes nouveaux matchs dans Messages.';
  @override
  String get exploreOnlineNowTitle => 'Actuellement disponibles';
  @override
  String get exploreOnlineNowSubtitle => 'Membres avec au moins un créneau disponible pour discuter.';
  @override
  String get exploreOnlineNowEmpty => 'Aucun membre n’est en ligne pour le moment.';
  @override
  String get exploreAvailableSlot => 'Créneau disponible';
  @override
  String get zayaNewsTitle => 'Zaya';
  @override
  String get zayaNewsSubtitle => 'Messages et actualités de l’équipe ZAYA';
  @override
  String get zayaNewsEmpty => 'Les messages de l’équipe ZAYA apparaîtront ici.';
  @override
  String get zayaNewsOpenLink => 'Ouvrir';
  @override
  String get zayaNewsConversationPreview => 'Messages et actualités de l’équipe ZAYA';
  @override
  String get profileNewMemberBadge => 'Vient de s’inscrire';
  @override
  String get exploreEventsEmptyTitle => 'Aucun événement pour le moment';
  @override
  String get exploreEventsEmptyBody => 'Les événements publiés dans vos communautés apparaîtront ici.';
  @override
  String get communitiesUnavailableTitle => 'Aucune communauté disponible';
  @override
  String get communitiesUnavailableBody => 'Les espaces de discussion apparaîtront ici dès qu’ils seront disponibles.';
  @override
  String get communityRetryAction => 'Réessayer';
  @override
  String get communityComposerPhotoPrivacy => 'Votre photo de profil reste privée dans le Foyer.';
  @override
  String get communityComposerAddPhotos => 'Ajouter des photos';
  @override
  String get communityComposerAddVideo => 'Ajouter une vidéo';
  @override
  String get communityPostAnonymous => 'Publier anonymement';
  @override
  String get communityPostAnonymousHint => 'Votre nom et votre profil ne seront pas affichés.';
  @override
  String get communityAnonymousAuthor => 'Membre anonyme';
  @override
  String get countryGuinea => 'Guinée';
  @override
  String get distanceUnder5Km => 'À moins de 5 km environ';
  @override
  String distanceApproximateKm(int distance) => 'À environ $distance km';
  @override
  String get eventCategoryAll => 'Tous';
  @override
  String get eventCategoryConcert => 'Concert';
  @override
  String get eventCategoryMeetup => 'Rencontres';
  @override
  String get eventCategoryCommunity => 'Communauté';
  @override
  String get eventCategoryOuting => 'Sorties';
  @override
  String get eventCategoryOther => 'Autres';
  @override
  String get eventPosterPick => 'Ajouter une affiche depuis le téléphone';
  @override
  String get eventPosterSelected => 'Affiche sélectionnée';
  @override
  String get eventSeeDetails => 'Voir les détails';
  @override
  String get eventPublishAction => 'Publier un événement';
  @override
  String get eventCreateTitle => 'Nouvel événement';
  @override
  String get eventTitleField => 'Nom de l’événement';
  @override
  String get eventDescriptionField => 'Description';
  @override
  String get eventCityField => 'Ville ou lieu';
  @override
  String get eventCountryField => 'Code pays (ex. GN)';
  @override
  String get eventDateField => 'Date et heure';
  @override
  String get eventPublishButton => 'Publier';
  @override
  String get eventCancelAction => 'Annuler l’événement';
  @override
  String get eventCancelConfirm => 'L’événement ne sera plus visible et les nouvelles réservations seront fermées.';
  @override
  String get eventPublishedNotice => 'Événement publié.';
  @override
  String get eventCancelledNotice => 'Événement annulé.';
  @override
  String get eventEmptyTitle => 'Aucun événement pour le moment';
  @override
  String get eventEmptyBody => 'Les prochains événements apparaîtront ici.';
  @override
  String get eventDateInvalid => 'Choisissez une date future.';
  @override
  String get eventPosterUrl => 'Lien HTTPS de l’affiche (facultatif)';
  @override
  String get eventPosterInvalid => 'Saisissez un lien HTTPS valide.';
  @override
  String get eventPriceField => 'Prix du billet en GNF (0 = gratuit)';
  @override
  String eventPriceGnf(String amount) => '$amount GNF';
  @override
  String get eventPriceInvalid => 'Saisissez un montant valide ou 0.';
  @override
  String get eventCapacityField => 'Nombre total de places';
  @override
  String get eventCapacityInvalid => 'Saisissez au moins une place.';
  @override
  String get eventPromoSection => 'Code promotionnel (facultatif)';
  @override
  String get eventPromoCodeField => 'Code promo';
  @override
  String get eventPromoPercentField => 'Réduction en pourcentage (1 à 100)';
  @override
  String get eventPromoPercentInvalid => 'Saisissez un pourcentage entre 1 et 100.';
  @override
  String get eventPromoLimitField => 'Nombre maximal d’utilisations (facultatif)';
  @override
  String get eventPromoLimitInvalid => 'Saisissez une limite d’au moins une utilisation.';
  @override
  String get eventApplyPromo => 'Appliquer';
  @override
  String get eventPromoApplied => 'Code promo appliqué.';
  @override
  String get eventPromoInvalid => 'Code promo invalide, expiré ou déjà utilisé.';
  @override
  String eventTotalGnf(String amount) => 'Total : $amount GNF';
  @override
  String get eventPaymentUnavailable => 'Le paiement intégré des billets n’est pas encore activé.';
  @override
  String get eventPaymentPending => 'Paiement en cours. Le billet sera confirmé après validation sécurisée par Djomy.';
  @override
  String get eventPaymentFailed => 'Le paiement n’a pas été confirmé. Tu peux réessayer.';
  @override
  String get eventPaymentVerify => 'Vérifier le paiement';
  @override
  String get eventPaymentSandbox => 'Mode essai Djomy (sandbox) : aucun montant réel n’est débité.';
  @override
  String eventPaymentError(String code) => switch (code) {
    'payment_not_configured' ||
    'EVENT_PAYMENT_NOT_CONFIGURED' ||
    'PREMIUM_PAYMENT_NOT_CONFIGURED' => 'Le paiement n’est pas encore activé. Réessaie plus tard.',
    'verified_phone_required' => 'Un numéro de téléphone vérifié est nécessaire pour payer.',
    'PROFILE_NOT_READY' => 'Ton profil doit être complet et validé avant de payer.',
    'PREMIUM_PLAN_NOT_FOUND' => 'Cette formule n’est plus disponible.',
    'BOOST_PAYMENT_NOT_CONFIGURED' || 'BOOST_NOT_AVAILABLE' => 'Le Boost n’est pas disponible pour le moment.',
    'CREDIT_PAYMENT_NOT_CONFIGURED' || 'CREDIT_PACK_NOT_FOUND' => 'Ce pack de crédits n’est pas disponible.',
    'CREDIT_INSUFFICIENT' => 'Tu n’as pas assez de crédits. Recharge tes crédits pour continuer.',
    'EVENT_PAYMENT_TOO_MANY_PENDING' => 'Tu as déjà des paiements en attente. Termine-les ou attends qu’ils expirent.',
    'EVENT_PAYMENT_RATE_LIMITED' => 'Trop de tentatives de paiement. Réessaie dans une heure.',
    'EVENT_SOLD_OUT' => 'Il ne reste plus assez de places pour cet événement.',
    'EVENT_NOT_FOUND' => 'Cet événement n’est plus disponible.',
    'DJOMY_COUNTRY_UNAVAILABLE' => 'Le paiement Djomy n’est disponible que pour les événements en Guinée.',
    'network' => 'Connexion impossible. Vérifie ta connexion et réessaie.',
    _ => 'Le service de paiement ne répond pas. Réessaie dans quelques minutes.',
  };
  @override
  String get eventFree => 'Gratuit';
  @override
  String get eventTicketsTitle => 'Billets et réservation';
  @override
  String get eventAboutTitle => 'À propos de l’événement';
  @override
  String get eventQuantity => 'Nombre de billets';
  @override
  String get eventReserveButton => 'Réserver gratuitement';
  @override
  String get eventBuyButton => 'Acheter les billets';
  @override
  String eventSeatsAvailable(int count) => '$count places disponibles';
  @override
  String get eventReservationConfirmed => 'Réservation confirmée';
  @override
  String eventReservationReference(String reference, int quantity) =>
      '$quantity billet(s) réservé(s). Référence : $reference';
  @override
  String get requiredField => 'Ce champ est obligatoire.';

  // ── Niveau d'études et enfants : inscription et filtres Premium (0052)
  @override
  String get onbEducationTitle => 'Votre niveau d’études';
  @override
  String get onbEducationSubtitle => 'Facultatif. Il sera affiché sur votre profil.';
  @override
  String get onbChildrenTitle => 'Avez-vous des enfants ?';
  @override
  String get onbChildrenSubtitle => 'Facultatif. Le nombre sera affiché sur votre profil.';
  @override
  String get childrenNone => 'Aucun enfant';
  @override
  String childrenCount(int count) => count == 1 ? '1 enfant' : '$count enfants';
  @override
  String get childrenFiveOrMore => '5 enfants ou plus';
  @override
  String get prefsEducation => 'Niveau d’études';
  @override
  String get prefsChildren => 'Enfants';
  @override
  String get prefsChildrenAny => 'Peu importe';
  @override
  String get prefsResetFilters => 'Réinitialiser les filtres';
  @override
  String get prefsFiltersReset => 'Filtres réinitialisés. Enregistrez pour appliquer.';
  @override
  String prefsChildrenAtMost(int count) => count == 0 ? 'Sans enfant' : '$count au plus';
}
