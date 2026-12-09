import 'l10n.dart';

/// English texts. Offered to members only once every screen is translated (see `englishInterfaceComplete`).
class ZStringsEn extends ZStrings {
  const ZStringsEn();

  // ── Common
  @override
  String get cancel => 'Cancel';
  @override
  String get close => 'Close';
  @override
  String get send => 'Send';
  @override
  String get retry => 'Try again';
  @override
  String get comingSoon => 'Coming soon';
  @override
  String get loadError => 'Unable to load. Check your connection.';
  @override
  String get signOut => 'Sign out';
  @override
  String get signOutFailed => 'Sign out failed. Please try again.';
  @override
  String get signOutConfirmTitle => 'Sign out?';
  @override
  String get signOutConfirmBody => 'You can sign in again at any time with your phone number.';
  @override
  String get demoModeNotice => 'Demo mode — sample data, nothing is saved.';
  @override
  String get welcomeAccountAction => 'Sign in or sign up';
  @override
  String get welcomeActionTitle => 'Welcome to ZAYA';
  @override
  String get welcomeSignIn => 'Sign in';
  @override
  String get welcomeSignUp => 'Sign up';
  @override
  String get welcomeConsentPrefix => 'By continuing, you agree to our ';
  @override
  String get welcomeTermsLabel => 'Terms of Use';
  @override
  String get welcomeConsentMiddle => ' and ';
  @override
  String get welcomePrivacyLabel => 'Privacy Policy';
  @override
  String get welcomeConsentSuffix => '.';
  @override
  String get marriageIntentTitle => 'Marriage plans';
  @override
  String get marriageIntentDescription => 'Share your pace and expectations as you get to know someone.';
  @override
  String get marriageIntentGetToKnow => 'I would like to get to know someone for';
  @override
  String get marriageIntentFamily => 'I would like to involve my family';
  @override
  String get marriageIntentPlan => 'I would like to get married within';
  @override
  String get marriageIntentAbout => 'Share your intentions about marriage';
  @override
  String get marriageIntentSave => 'Update';
  @override
  String get marriageIntentEdit => 'Edit';
  @override
  String get marriageIntentMatch => 'Match';
  @override
  String get marriageIntentMarriage => 'Marriage';
  @override
  String get marriageIntentEmpty => 'No intentions shared';
  @override
  String get marriageIntentClear => 'Clear my intentions';
  @override
  String get marriageIntentChange => 'Choose an option for each step.';
  @override
  String get marriageIntentTimelineLabel => 'Marriage';
  @override
  String get marriageIntentFamilyLabel => 'Family';
  @override
  String get marriageIntentGetToKnowLabel => 'Getting to know';
  @override
  String marriageIntentOption(String group, String key) => switch ('$group:$key') {
    'know:1_2_months' => '1 to 2 months',
    'know:3_4_months' => '3 to 4 months',
    'know:4_12_months' => '4 to 12 months',
    'know:1_2_years' => '1 to 2 years',
    'family:immediately' => 'Immediately',
    'family:together' => 'To decide together',
    'family:later' => 'Later',
    'plan:1_2_months' => '1 to 2 months',
    'plan:3_4_months' => '3 to 4 months',
    'plan:4_12_months' => '4 to 12 months',
    'plan:1_2_years' => '1 to 2 years',
    'plan:3_4_years' => '3 to 4 years',
    'plan:over_4_years' => 'More than 4 years',
    'plan:together' => 'To decide together',
    _ => key,
  };
  @override
  String get profileVerificationBenefitsTitle => 'Why verify my profile?';
  @override
  String profileVerificationBenefitsBody(int minimumPhotos) =>
      'The badge reassures other members and highlights your profile, '
      'from $minimumPhotos photo${minimumPhotos == 1 ? '' : 's'}.';
  @override
  String get verificationProfileVerified => 'Verified profile';
  @override
  String get verificationProfileNotVerified => 'Unverified profile';
  @override
  String get verificationProfileBadgeTooltip =>
      'Badge awarded after the camera check. Photos are visible as soon as they are uploaded and may be moderated afterwards. '
      'This badge does not verify civil identity.';
  @override
  String get verificationPresenceCheckComplete =>
      'Camera check complete. Your photos are visible as soon as they are uploaded and may be moderated afterwards.';
  @override
  String get verificationProfileApproved => 'Profile verified. Your photos are visible as soon as they are uploaded.';
  @override
  String get verificationCameraTitle => 'Live presence check';
  @override
  String get verificationCameraIntro => 'Place your face inside the circle and follow the requested action.';
  @override
  String get verificationCameraPermission => 'Allow camera access in your phone settings.';
  @override
  String get verificationCameraUnavailable => 'The camera is unavailable. Check its permission and try again.';
  @override
  String get verificationCameraNoFace => 'Place one face in the center of the circle.';
  @override
  String get verificationCameraMultipleFaces => 'Only one person can appear in the frame.';
  @override
  String get verificationCameraCenterFace => 'Center your face inside the circle.';
  @override
  String get verificationCameraBlink => 'Blink, then keep facing the screen.';
  @override
  String get verificationCameraTurnHead => 'Slowly turn your head, then face the screen again.';
  @override
  String get verificationCameraReady => 'Check complete. You can take the selfie.';
  @override
  String get verificationCameraAnalyzing => 'Checking…';
  @override
  String get verificationCameraCapture => 'Take selfie';
  @override
  String get verificationCameraRetake => 'Retake';
  @override
  String get verificationCameraUsePhoto => 'Use this selfie';
  @override
  String get verificationCameraRetry => 'Try again';
  @override
  String get verificationCameraLocalProcessing =>
      'Face checks run on this phone. Only the selected selfie is sent to the verification team.';
  @override
  String genderLabel(String gender) => switch (gender) {
    'femme' => 'Woman',
    'homme' => 'Man',
    _ => 'Not specified',
  };

  @override
  String lastActiveLabel(DateTime lastActiveAt) {
    final minutes = DateTime.now().difference(lastActiveAt.toLocal()).inMinutes;
    if (minutes < 1) return 'Just now';
    if (minutes < 60) return '$minutes min ago';
    final hours = minutes ~/ 60;
    if (hours < 24) return '${hours}h ago';
    final days = hours ~/ 24;
    if (days < 7) return '${days}d ago';
    return '${days ~/ 7}w ago';
  }

  // ── Settings
  @override
  String get settingsTitle => 'Settings';
  @override
  String get settingsEntrySubtitle => 'Account, privacy, language, help';
  @override
  String get settingsPersonalInfo => 'Personal information';
  @override
  String get settingsDisplayName => 'Display name';
  @override
  String get settingsEmail => 'Contact email';
  @override
  String get settingsBirthDate => 'Date of birth';
  @override
  String get settingsGender => 'Gender';
  @override
  String get settingsPhone => 'Phone number';
  @override
  String get settingsFixedInfoTitle => 'This cannot be changed';
  @override
  String get settingsFixedInfoBody =>
      'Your date of birth and gender are set when you sign up, to protect members '
      'from fake profiles. If there is a mistake, write to support.';
  @override
  String get settingsPhoneInfoTitle => 'Your phone number';
  @override
  String get settingsPhoneInfoBody =>
      'It is only used to sign you in and secure your account. It never appears on '
      'your profile. To change it, write to support.';
  @override
  String get settingsChangePhone => 'Change phone number';
  @override
  String get settingsPhoneVerificationTitle => 'Two-step verification';
  @override
  String get settingsPhoneVerificationBody =>
      'Your number changes only after you confirm the code sent to your old number, then the code sent to your new number.';
  @override
  String get settingsPhoneOld => 'Old phone number';
  @override
  String get settingsPhoneNew => 'New phone number';
  @override
  String get settingsPhoneOldCode => 'Code sent to the old number';
  @override
  String get settingsPhoneNewCode => 'Code sent to the new number';
  @override
  String settingsPhoneOldCodeSent(String phone) => 'A code was sent to $phone.';
  @override
  String settingsPhoneNewCodeSent(String phone) => 'Confirm the new number: $phone.';
  @override
  String get settingsPhoneOldMismatch => 'Enter the phone number currently linked to your account.';
  @override
  String get settingsPhoneInvalidNew => 'Check the new number and its international dialing code.';
  @override
  String get settingsPhoneSendOldCode => 'Send a code to the old number';
  @override
  String get settingsPhoneConfirmOld => 'Confirm old number';
  @override
  String get settingsPhoneConfirmNew => 'Confirm new number';
  @override
  String get settingsApp => 'App';
  @override
  String get settingsLanguage => 'Language';
  @override
  String get settingsPrivacySection => 'Privacy';
  @override
  String get settingsPrivacy => 'Privacy and safety';
  @override
  String get settingsPrivacySubtitle => 'Visibility, blocked people, my data';
  @override
  String get settingsDevices => 'Connected devices';
  @override
  String get settingsDevicesSubtitle => 'Review sign-ins and sign out other devices.';
  @override
  String get securityDevicesTitle => 'Connected devices';
  @override
  String get securityDevicesIntro =>
      'When this screen opens, ZAYA requests a one-time location to show the city for this sign-in. The platform location service may briefly process it; ZAYA stores only the city.';
  @override
  String get securityDevicesEmpty => 'The server returned no active sessions.';
  @override
  String get securityCurrentDevice => 'This device';
  @override
  String get securityUnknownDevice => 'Previous device — details unavailable';
  @override
  String get securityStartedAt => 'Signed in';
  @override
  String get securityLastActiveAt => 'Last session refresh';
  @override
  String get securityIpAddress => 'Sign-in IP address';
  @override
  String get securityLocationUnavailable =>
      'City unavailable. Check ZAYA’s location permission and reopen this screen to try again.';
  @override
  String get securityLocationUpdating => 'Getting a one-time location…';
  @override
  String get securityLocationPermissionDenied => 'Allow location while using ZAYA to show the city for this sign-in.';
  @override
  String get securityLocationGpsOff => 'Turn on phone location services, then try again.';
  @override
  String get securityLocationCity => 'Sign-in city';
  @override
  String get securityLocationDetailsMissing => 'Open this screen once on that device to identify it.';
  @override
  String get securityOpenLocationSettings => 'Open location settings';
  @override
  String get securityPresenceServerFailed => 'Device details are not enabled on the server yet (migration 0096).';
  @override
  String get securityRevokeOthers => 'Sign out other devices';
  @override
  String get securityRevokeConfirmTitle => 'Sign out other devices?';
  @override
  String get securityRevokeConfirmBody => 'All other sessions will be revoked. This device will stay signed in.';
  @override
  String get securityRevokeDone => 'Other sessions were signed out.';
  @override
  String get securityRevokeFailed => 'Could not sign out other devices. Try again.';
  @override
  String get securityPrivacyNote =>
      'ZAYA does not track location in the background or keep GPS coordinates. The city updates only when this screen opens. Older sessions may not yet have a saved model or city.';
  @override
  String get securityChangePin => 'Change sign-in PIN';
  @override
  String get settingsSafetyTips => 'Safety tips';
  @override
  String get settingsSafetyTipsSubtitle => 'Meeting up, scams, reporting';
  @override
  String get settingsPurchases => 'Purchases';
  @override
  String get settingsSubscriptions => 'My subscriptions';
  @override
  String get settingsSubscriptionPremium => 'Premium';
  @override
  String get settingsSubscriptionFree => 'Free plan';
  @override
  String get settingsPayments => 'My payments';
  @override
  String get settingsPaymentsSubtitle => 'History and receipts';
  @override
  String get settingsHelpSection => 'Help';
  @override
  String get settingsHelp => 'Help and support';
  @override
  String get settingsHelpSubtitle => 'Frequently asked questions, write to support';
  @override
  String get settingsLegal => 'Legal documents';
  @override
  String get settingsLegalSubtitle => 'Terms, privacy, community rules';
  @override
  String get settingsAccount => 'Account';
  @override
  String get settingsManageAccount => 'Manage my account';
  @override
  String get settingsManageAccountSubtitle => 'Pause or delete my account';
  @override
  String settingsVersion(String version) => 'Version $version';

  // ── Updates and rating
  @override
  String get updateUnavailable => 'The update is not available on Google Play yet.';
  @override
  String get updateRequiredTitle => 'Update required';
  @override
  String updateRequiredBody(String current, String latest) =>
      'Your version ($current) is no longer supported. Install version $latest to keep using ZAYA safely.';
  @override
  String get updateNow => 'Update';
  @override
  String get updateLater => 'Later';
  @override
  String get updateAvailableTitle => 'New version available';
  @override
  String updateAvailableBody(String latest) => 'ZAYA version $latest is available, with improvements and fixes.';
  @override
  String get storeUnavailable => 'ZAYA is not published on Google Play yet.';
  @override
  String get settingsRate => 'Rate ZAYA';
  @override
  String get settingsRateSubtitle => 'Your review on Google Play helps us improve the app';
  @override
  String get settingsUpdates => 'Updates';
  @override
  String get settingsUpToDate => 'You have the latest version';
  @override
  String settingsUpdateAvailable(String latest) => 'Version $latest available: update';

  // ── Profile (menu)
  @override
  String get profileTitle => 'Profile';
  @override
  String get profileVisitorsTitle => 'Profile visitors';
  @override
  String get profileVisitorsSubtitle => 'Recent people who viewed your profile';
  @override
  String get profileVisitorsEmptyTitle => 'No recent visits';
  @override
  String get profileVisitorsEmptyBody => 'No identifiable visits yet. People using discreet mode do not appear here.';
  @override
  String get profileVisitorsPremiumTitle => 'See who visits your profile';
  @override
  String get profileVisitorsPremiumBody => 'The list of recent visitors is a Premium feature.';
  @override
  String get profileVisitorsPremiumButton => 'Explore Premium';
  @override
  String get profilePhotoModerationTitle => 'Photos to review';
  @override
  String get profilePhotoModerationEmpty => 'No photos are waiting for approval.';
  @override
  String get profilePhotoModerationSubtitle => 'Approve each photo before it is published';
  @override
  String get profilePhotoApprove => 'Approve';
  @override
  String get profilePhotoReject => 'Reject';
  @override
  String get profilePhotoRejectReason => 'Reason for rejection';
  @override
  String get profilePhotoSubmitted => 'Photo received and visible now. It may be moderated after publication.';
  @override
  String profileVisitorViewedAt(String date) => 'Viewed your profile · $date';
  @override
  String get profileEdit => 'Edit';
  @override
  String get profileShare => 'Share';
  @override
  String get profileIncomplete => 'Profile incomplete';
  @override
  String get chipSubscription => 'Subscription';
  @override
  String get chipInvite => 'Invite';
  @override
  String get chipHelp => 'Help';
  @override
  String get chipSafety => 'Safety & tips';
  @override
  String get planFreeTitle => 'Free plan';
  @override
  String planFreeSwipes(int count, int hours) => '$count swipes every $hours h';
  @override
  String get planFreeEssentials => 'Discovering, matching, chatting and staying safe remain free.';
  @override
  String get planDiscoverPremium => 'Discover Premium';
  @override
  String get planPremiumTitle => 'You are Premium';
  @override
  String get planPremiumBody => 'See your benefits and your subscription dates.';
  @override
  String get planMySubscription => 'My subscription';
  @override
  String get premiumPageTitle => 'ZAYA Premium';
  @override
  String get premiumIntroTitle => 'More ways to build a meaningful connection';
  @override
  String get premiumIntroBody =>
      'Tools to personalize discovery and better follow your profile. Core ZAYA features remain available to everyone.';
  @override
  String get premiumPersonalizeTitle => 'Personalize your search';
  @override
  String get premiumRevealFiltersTitle => 'Refine your preferences';
  @override
  String get premiumRevealFiltersBody => 'Review the criteria you chose to guide your discovery.';
  @override
  String get premiumAdvancedFiltersTitle => 'Detailed filters';
  @override
  String get premiumAdvancedFiltersBody => 'Add criteria available in ZAYA preferences.';
  @override
  String get premiumStandOutTitle => 'Get noticed';
  @override
  String get premiumBoostTitle => 'Boost your profile';
  @override
  String get premiumBoostBody => 'Highlight your profile to compatible members.';
  @override
  String get premiumInterestTitle => 'Keep track of your activity';
  @override
  String get premiumVisitsTitle => 'Profile visits';
  @override
  String get premiumVisitsBody => 'See people who viewed your profile.';
  @override
  String get premiumCompareTitle => 'Compare benefits';
  @override
  String get premiumPaymentsPaused =>
      'Prices are shown. Premium purchases are not open yet; dedicated payment processing still needs to be configured.';
  @override
  String get premiumPaymentSandbox => 'Djomy test mode (sandbox): no real money is charged.';
  @override
  String get premiumPaymentPending =>
      'Payment in progress. Premium turns on as soon as Djomy confirms the payment, when you return to ZAYA.';
  @override
  String get premiumPaymentFailed => 'The payment was not confirmed. Premium was not activated; you can try again.';
  @override
  String get premiumPaymentConfirmedTitle => 'Welcome to Premium';
  @override
  String premiumPaymentConfirmedBody(int days) =>
      'Payment confirmed by Djomy: your Premium benefits are active for $days days, with no automatic renewal.';
  @override
  String get premiumOffersTitle => 'Premium plans and prices';
  @override
  String get boostPaymentsPaused =>
      'The Boost price is set. Boost purchases will be available after dedicated payment processing is configured.';
  @override
  String boostPayButton(String price) => 'Pay $price FG';
  @override
  String get boostPaymentPending =>
      'Payment in progress. Your Boost starts as soon as Djomy confirms the payment, when you return to ZAYA.';
  @override
  String get boostPaymentFailed => 'The payment was not confirmed. The Boost did not start; you can try again.';
  @override
  String boostPaymentConfirmed(int minutes) =>
      'Payment confirmed by Djomy: your profile is at the top of Marriage for $minutes minutes.';
  @override
  String get likesLeftTitle => 'Swipes left';
  @override
  String likesRenewAt(String time) => 'new period at $time';
  @override
  String get likesMore => 'More swipes with Premium';
  @override
  String get likesUnlimitedPremium => 'With Premium, you get more likes every day.';
  @override
  String get flowerComplimentTitle => 'Add a compliment';
  @override
  String get flowerComplimentHint => 'Write a sincere, respectful note (up to 160 characters).';
  @override
  String get flowerComplimentAction => 'Send';
  @override
  String flowerComplimentSentTo(String name) => 'Sent to $name.';
  @override
  String get flowerComplimentReceivedTitle => 'Compliment received';
  @override
  String get flowerReceivedFallback => 'This person sent you a Premium flower.';
  @override
  String get flowerComplimentFiltered =>
      'This text cannot be sent. Avoid hurtful words, links, contact details, and requests for money.';
  @override
  String get flowerComplimentUnavailable => 'Flower compliments are not enabled on the server yet.';
  @override
  String get notifTitle => 'Notifications';
  @override
  String get notifTabAll => 'All';
  @override
  String get notifTabActivity => 'Activity';
  @override
  String get notifTabEvents => 'Events';
  @override
  String get notifTabSystem => 'System';
  @override
  String get notifNoCategoryItems => 'No notifications in this category.';
  @override
  String get notifEmptyTitle => 'No notifications';
  @override
  String get notifEmptyBody => 'New likes, matches and messages will appear here.';
  @override
  String notifLike(int count) => count == 1 ? 'Someone liked your profile.' : '$count people liked your profile.';
  @override
  String notifMatch(int count) => count == 1 ? 'You have a new match.' : '$count new matches.';
  @override
  String notifMatchFrom(String name, int count) =>
      count == 1 ? 'You matched with $name.' : '$count matches with $name.';
  @override
  String notifMessage(int count) => count == 1 ? 'You received a new message.' : '$count new messages.';
  @override
  String notifMessageFrom(String name, int count) =>
      count == 1 ? 'New message from $name.' : '$count new messages from $name.';
  @override
  String notifVisit(int count) => count == 1 ? 'Someone visited your profile.' : '$count new visits.';
  @override
  String get notifPremium => 'Your Premium status changed.';
  @override
  String get notifVerifiedProfile =>
      'Your presence was confirmed by the camera check. Your photos remain subject to moderation.';
  @override
  String get notifRead => 'Read';
  @override
  String get notifUnread => 'Unread';
  @override
  String get notifMarkAllRead => 'Mark all as read';
  @override
  String get notifAdminPublish => 'Publish to Zaya';
  @override
  String get notifAdminPublishDone => 'Message published to Zaya.';
  @override
  String get notifAdminArchive => 'Archive';
  @override
  String get notifAdminArchived => 'Notification archived.';
  @override
  String get notifSystemTitleField => 'Title';
  @override
  String get notifSystemBodyField => 'Message';
  @override
  String get notifSystemLinkField => 'Optional link (https:// or zaya://)';
  @override
  String get notifKindPromotion => 'Promotion';
  @override
  String get notifKindAdvertisement => 'Advertisement';
  @override
  String get notifKindAnnouncement => 'Announcement';
  @override
  String get notifKindMaintenance => 'System update';
  @override
  String get notifKindEvent => 'Event';
  @override
  String get notifPublishSystemAction => 'Publish';
  @override
  String get notifPermissionTitle => 'Every missed notification is a missed opportunity';
  @override
  String get notifPermissionBody =>
      'Turn on notifications so you do not miss a message, a match, or an important update.';
  @override
  String get notifPermissionAction => 'Allow notifications';
  @override
  String get notifSettingsTitle => 'Notification preferences';
  @override
  String get notifSettingsDescription =>
      'Choose which push alerts you want to receive. Your notifications remain available in the app.';
  @override
  String get notifPushEnabled => 'Push notifications';
  @override
  String get notifPushDisabledHint => 'Notifications are disabled in your phone settings.';
  @override
  String get notifCategoryMessages => 'New messages';
  @override
  String get notifCategoryMatches => 'New matches';
  @override
  String get notifCategoryLikes => 'Received likes';
  @override
  String get notifCategoryVisits => 'Profile visits';
  @override
  String get notifCategoryPremium => 'Account and Premium';
  @override
  String get notifCategoryVerification => 'Profile verification';
  @override
  String get notifCallTitle => 'Call';
  @override
  String get notifPreferencesSaved => 'Preferences saved.';
  @override
  String get notifPreferencesFailed => 'Could not save preferences. Please try again.';
  @override
  String get notifSystemLinkInvalid => 'The link must start with https:// or zaya://.';
  @override
  String inviteMessage(String url) => 'Join me on ZAYA, the app for serious relationships leading to marriage: $url';

  // ── Advertising
  @override
  String get adSponsored => 'Sponsored';
  @override
  String get adLearnMore => 'Learn more';
  @override
  String get adLabel => 'Advertisement';

  // ── Wallet and rewarded ads
  @override
  String get walletTitle => 'My wallet';
  @override
  String get walletSubtitle => 'Ad credits, coins, Premium';
  @override
  String get walletAdCredits => 'Ad credits';
  @override
  String get walletAdCreditsBody =>
      'Earned by choosing to watch an ad. Personal, not transferable, never convertible '
      'into money.';
  @override
  String walletSwipes(int n) => '$n extra swipes earned';
  @override
  String walletBoosts(int n) => '$n boost credits';
  @override
  String get walletCoins => 'Coins';
  @override
  String walletCoinsBalance(int n) => 'Balance: $n coins';
  @override
  String get walletCoinsClosed => 'Buying coins is not open yet.';
  @override
  String get walletPremium => 'Premium';
  @override
  String walletPremiumUntil(String date) => 'Active until $date';
  @override
  String get walletPremiumNone => 'Free plan';
  @override
  String get walletHistory => 'History';
  @override
  String get walletEmpty => 'No transactions yet.';
  @override
  String rewardedCta(String label, int amount) => 'Watch an ad: $label +$amount';
  @override
  String rewardedRemaining(int n) => '$n left today';
  @override
  String get rewardedConfirmTitle => 'Watch an ad?';
  @override
  String rewardedConfirmBody(String label, int amount) =>
      'A short ad, then $label +$amount, credited after Google '
      'verifies it. The reward is personal and not transferable.';
  @override
  String get rewardedWatch => 'Watch';
  @override
  String get rewardedPending => 'Checking your reward…';
  @override
  String rewardedCredited(String label, int amount) => '$label +$amount added.';
  @override
  String get rewardedUnavailable => 'No ad available right now. Try again later.';

  // ── Welcome mystery box
  @override
  String get mysteryTitle => 'Your welcome mystery box';
  @override
  String get mysterySubtitle => 'A gift for ZAYA’s first members. Free, one opening per account.';
  @override
  String get mysteryChances => 'What the box can contain (real chances)';
  @override
  String mysteryChance(String label, String percent) => '$label: $percent %';
  @override
  String get mysteryOpen => 'Open my box';
  @override
  String get mysteryOpening => 'Opening…';
  @override
  String get mysteryWon => 'You won';
  @override
  String get mysteryCredited => 'It is already added to your account. Personal reward, not transferable.';
  @override
  String get mysteryAlreadyOpened => 'Your box is already open.';
  @override
  String get mysteryContinue => 'Continue';
  @override
  String get mysteryEntry => 'Welcome mystery box';
  @override
  String get mysteryEntrySubtitle => 'A gift is waiting for you';
  @override
  String get walletBonus => 'ZAYA gifts';
  @override
  String get walletBonusBody => 'Given by ZAYA (welcome mystery box). Personal, non-transferable.';
  @override
  String walletBonusPremiumDays(int n) => '$n days of Premium offered';

  // ── App lock
  @override
  String get lockTitle => 'ZAYA is locked';
  @override
  String get lockEnterPin => 'Enter your code';
  @override
  String get lockWrongPin => 'Wrong code';
  @override
  String get lockUseDevice => 'Fingerprint or face';
  @override
  String get lockReason => 'Unlock ZAYA';
  @override
  String get lockForgot => 'Forgot your code?';
  @override
  String get lockForgotBody =>
      'To protect your account, the lock will be turned off and you will need to sign in again with your phone number.';
  @override
  String get lockForgotConfirm => 'Sign in again';
  @override
  String get lockSettingsTitle => 'App lock';
  @override
  String get lockSettingsSubtitle => 'PIN code, fingerprint, Face ID';
  @override
  String get lockSwitch => 'Lock ZAYA with a code';
  @override
  String get lockBiometricSwitch => 'Fingerprint or face recognition';
  @override
  String get lockBiometricUnavailable => 'No fingerprint or face is enrolled on this phone.';
  @override
  String get lockDelayTitle => 'Lock';
  @override
  String get lockChangePin => 'Change code';
  @override
  String get lockPrivacyNote => 'Your code and fingerprint stay on this phone: ZAYA never receives them.';
  @override
  String get lockNewPin => 'Choose a 4-digit code';
  @override
  String get lockConfirmPin => 'Confirm the code';
  @override
  String get lockPinMismatch => 'The two codes do not match.';
  @override
  String get lockCurrentPin => 'Enter your current code';
  @override
  String get lockEnabled => 'App lock turned on';
  @override
  String lockWait(int seconds) => 'Too many attempts. Try again in $seconds s.';
  @override
  String lockDelay(int seconds) => seconds == 0
      ? 'Immediately'
      : seconds < 120
      ? 'After 1 minute'
      : 'After ${seconds ~/ 60} minutes';

  // ── Shop
  @override
  String get shopTitle => 'Shop';
  @override
  String get shopSubtitle => 'Gifts to give';
  @override
  String get shopGifts => 'Gifts';
  @override
  @override
  String get shopBuyCoins => 'Buy coins';
  @override
  String get shopNotOnSale => 'Soon';
  @override
  String get shopSend => 'Give';
  @override
  String get shopSent => 'Sent!';
  @override
  String get shopInsufficient => 'Not enough coins.';
  @override
  String get shopLimit => 'Daily limit reached. Try again tomorrow.';
  @override
  String get shopUnavailable => 'This member cannot receive gifts.';
  @override
  String get shopDisabled => 'The shop is not open yet.';
  @override
  String get shopBrowseHint => 'Open a member’s profile to give them a gift or a compliment.';
  @override
  String get shopHistoryTitle => 'My gifts';
  @override
  String get shopReceived => 'Received';
  @override
  String get shopSentTab => 'Sent';
  @override
  String get shopHistoryEmpty => 'No gifts yet.';
  @override
  String get shopGiveGift => 'Give a gift';
  @override
  String shopPrice(int n) => '$n coins';
  @override
  String shopSendTo(String name) => 'Give to $name';
  @override
  String shopConfirm(String item, String name) => 'Give "$item" to $name?';
  @override
  String shopConfirmBody(int price) => '$price coins will be taken from your balance. This cannot be undone.';
  @override
  String shopFrom(String name) => 'From $name';
  @override
  String shopTo(String name) => 'To $name';

  // ── Language
  @override
  String get languageTitle => 'App language';
  @override
  String get languageIntro =>
      'Choose the language of the ZAYA screens. It does not change the languages you speak, '
      'shown on your profile.';
  @override
  String get languageFollowPhone => 'Follow phone language';
  @override
  String languagePhoneCurrent(String language) => 'Current phone language: $language';
  @override
  String languageName(AppLanguage language) => switch (language) {
    AppLanguage.fr => 'French',
    AppLanguage.en => 'English',
  };
  @override
  String get languageChanged => 'Language changed.';
  @override
  String get languageReportTitle => 'Does a translation look wrong?';
  @override
  String get languageReportButton => 'Report a translation error';

  // ── Help and support
  @override
  String get helpTitle => 'Help and support';
  @override
  String get helpFaqTitle => 'Frequently asked questions';
  @override
  String get helpContactTitle => 'Contact us';
  @override
  String get helpWriteSupport => 'Write to support';
  @override
  String get helpWriteSupportSubtitle => 'Answer in the app';
  @override
  String get helpMyRequests => 'My requests';
  @override
  String get helpMyRequestsSubtitle => 'Follow my requests and the answers';
  @override
  String get helpWhatsapp => 'Support on WhatsApp';
  @override
  String get helpWhatsappSubtitle => 'Official ZAYA number';
  @override
  String get helpSafetyTitle => 'A safety problem?';
  @override
  String get helpSafetyBody =>
      'Threats, blackmail, requests for money, photos shared without consent: report it, it '
      'will be handled first.';
  @override
  String get helpSafetyButton => 'Report a safety problem';
  @override
  String get helpEmergency => 'If you are in immediate danger, contact the emergency services first.';

  // ── Support requests
  @override
  String get supportTitle => 'Write to support';
  @override
  String get supportCategoryLabel => 'Subject';
  @override
  String supportCategory(String category) => switch (category) {
    'account' => 'My account',
    'verification' => 'Profile verification',
    'payment' => 'Subscription or payment',
    'safety' => 'Safety problem',
    'translation' => 'Translation error',
    'bug' => 'Technical problem',
    _ => 'Other',
  };
  @override
  String get supportMessageHint => 'Describe your request…';
  @override
  String get supportTranslationHint => 'Tell us the screen, the text shown and your suggested correction…';
  @override
  String get supportSafetyNotice => 'Safety problems are handled first.';
  @override
  String get supportCodeWarning => 'Never share your sign-in code, not even with support.';
  @override
  String get supportSent => 'Request sent. You can follow the answer in “My requests”.';
  @override
  String get supportRateLimited =>
      'You have sent several requests today. Try again tomorrow, or add to an existing '
      'request.';
  @override
  String get supportMessageTooShort => 'Describe your request in a few words (at least 10 characters).';
  @override
  String get myRequestsTitle => 'My requests';
  @override
  String get myRequestsEmptyTitle => 'No requests';
  @override
  String get myRequestsEmptyBody => 'Your requests to support and their answers will appear here.';
  @override
  String supportStatus(String status) => switch (status) {
    'in_progress' => 'In progress',
    'answered' => 'Answered',
    'closed' => 'Closed',
    _ => 'Sent',
  };
  @override
  String get supportReplyLabel => 'Answer from support';

  // ── Sign-up: nationality and profession
  @override
  String get onbNationalityTitle => 'Your nationality';
  @override
  String get onbNationalitySubtitle => 'Optional. You choose what you want to share.';
  @override
  String get onbProfessionTitle => 'What is your profession?';
  @override
  String get onbProfessionSubtitle => 'Optional. Choose from the list or describe your own.';
  @override
  String get onbProfessionSearch => 'Search for a job';
  @override
  String get onbProfessionNoResult => 'No job matches: describe yours below.';
  @override
  String get onbProfessionOther => 'Other profession (optional)';
  @override
  String get onbListUnavailable =>
      'The list could not be loaded. You can skip this step and complete your profile '
      'later.';

  // ── End of sign-up and sign-in code
  @override
  String get signupDoneTitle => 'Sign-up complete';
  @override
  String get signupDoneBody =>
      'Sign-up is free. You can open the app and browse profiles now. '
      'Add a photo and complete the presence check later to use matching actions.';
  @override
  List<String> get photoTips => const [
    'Your face clearly visible, no sunglasses',
    'Only you in the main photo',
    'Recent photos, of you only',
    'Nothing suggestive, and no contact details in photos',
  ];
  @override
  String get signupDoneAddPhotos => 'Verify my profile';
  @override
  String get signupDoneEnterApp => 'Open ZAYA';
  @override
  String get onboardingEmailTitle => 'Add an email address?';
  @override
  String get onboardingEmailSubtitle => 'Optional. Your phone number remains the only way to sign in.';
  @override
  String get onboardingEmailLabel => 'Contact email (optional)';
  @override
  String get onboardingEmailHint => 'name@example.com';
  @override
  String get onboardingEmailNote => 'This address is private and is not used to sign in.';
  @override
  String get onboardingEmailInvalid => 'Enter a valid email address or leave this field empty.';
  @override
  String otpResendIn(int seconds) => 'You can request a new code in $seconds s';
  @override
  String get otpResend => 'Resend the code';
  @override
  String get otpResent => 'New code sent.';

  // ── Ended matches
  @override
  String get conversationsMatchesTitle => 'Your matches';
  @override
  String get endedMatchesTitle => 'Ended matches';
  @override
  String get endedMatchesEntrySubtitle => 'Read an old conversation, report if needed';
  @override
  String get endedMatchesExplain =>
      'When a match ends, the conversation closes for both of you: no more messages can '
      'be sent. You can read your old messages and report the person if needed. They are kept for safety and for '
      'handling reports.';
  @override
  String get endedMatchesEmptyTitle => 'No ended matches';
  @override
  String get endedMatchesEmptyBody => 'Matches that you or the other person ended will appear here.';
  @override
  String endedMatchSubtitle(String date, {required bool byMe}) =>
      'Ended on $date · ${byMe ? 'by you' : 'by the other person'}';
  @override
  String get accountClosed => 'Account closed';
  @override
  String get endedChatBanner => 'This match has ended: you can no longer send messages.';
  @override
  String get endedChatEmpty => 'No messages in this conversation.';
  @override
  String get chatPhotoAction => 'Send a photo';
  @override
  String get chatFileAction => 'Attach a file';
  @override
  String get chatVideoAction => 'Choose a video';
  @override
  String get chatMediaPreview => 'Ready to send';
  @override
  String get chatMediaTooLarge => 'This file is larger than the chat limit.';
  @override
  String chatMediaMaxFiles(int max) => 'You can select up to $max media items per message.';
  @override
  String chatMediaSelected(int count) => '$count item${count == 1 ? '' : 's'} selected';
  @override
  String chatMediaPartialSent(int sent) => '$sent media item(s) sent. The remaining items are still selected.';
  @override
  String chatPhotoCount(int count) => '$count photos';
  @override
  String get chatMediaUnavailable => 'This media is unavailable right now.';
  @override
  String get chatVideoPlay => 'Play video';
  @override
  String get chatMediaFileHint => 'Photos and videos only';
  @override
  String get chatQuickLike => 'Send a thumbs up';
  @override
  String get chatPlusAction => 'More options';
  @override
  String get chatShowMediaActions => 'Show photo and audio actions';
  @override
  String get chatHideMediaActions => 'Hide photo and audio actions';
  @override
  String get chatEmojiPicker => 'Open the emoji library';
  @override
  @override
  String get chatLocationOpen => 'View location';
  @override
  String get chatLocationUnavailable => 'Location is unavailable. Please try again shortly.';
  @override
  String get chatLocationMessage => 'Location shared';
  @override
  String get chatAnimatedStickerAction => 'GIFs and animated emojis';
  @override
  String get chatAnimatedStickerHint => 'Tap an animation to send it';
  @override
  String chatAnimatedStickerName(String stickerId) => switch (stickerId) {
    'heart_bounce' => 'Beating heart',
    'laugh_shake' => 'Laughing',
    'kiss_pulse' => 'Kiss',
    'hug_squeeze' => 'Hug',
    'party_spin' => 'Party',
    'prayer_bounce' => 'Thanks',
    'rose_sway' => 'Rose',
    'fire_flicker' => 'Fire',
    _ => 'Animation',
  };
  @override
  String get chatReplySuggestionsTitle => 'Suggested replies';
  @override
  List<String> chatReplySuggestions(String incomingMessage) {
    final text = incomingMessage.toLowerCase();
    if (RegExp(r'\b(hello|hi|good morning|good evening)\b').hasMatch(text)) {
      return const [
        'Hello 😊 How is your day going?',
        'Hi 🙂 What do you enjoy doing in your free time?',
        'Good evening 😊 It’s nice to meet you.',
      ];
    }
    if (RegExp(r'\b(how are you|how is your day)\b').hasMatch(text)) {
      return const [
        'I’m doing well, thank you 😊 And you?',
        'My day is going well. How about yours?',
        'Thanks for asking 🙂',
      ];
    }
    if (RegExp(r'\b(marriage|relationship|commitment|serious|future)\b').hasMatch(text)) {
      return const [
        'I’m looking for a sincere and serious relationship.',
        'Respect and trust matter a lot to me.',
        'I’d like to get to know you better first.',
      ];
    }
    if (RegExp(r'\b(family|parents|children)\b').hasMatch(text)) {
      return const [
        'Family is important to me. What about you?',
        'I’d like to hear more about your view of family.',
        'I think it’s something to discuss openly.',
      ];
    }
    if (RegExp(r'\b(work|study|studies|job|career)\b').hasMatch(text)) {
      return const [
        'That sounds interesting 😊 How long have you been doing it?',
        'What do you enjoy most about your work?',
        'Do you enjoy what you do?',
      ];
    }
    if (RegExp(r'\b(thank you|thanks)\b').hasMatch(text)) {
      return const ['You’re welcome 😊', 'Thank you for the conversation!', 'That makes me happy 🙂'];
    }
    if (text.contains('?')) {
      return const [
        'That’s a good question 😊 What do you think?',
        'I’d be happy to talk about that.',
        'Could you tell me a little more?',
      ];
    }
    return const ['Thanks for your message 😊', 'I’m glad we’re talking.', 'What do you think?'];
  }

  @override
  String get chatVoiceAction => 'Record a voice note';
  @override
  String get chatAudioCallAction => 'Audio call';
  @override
  String get chatVideoCallAction => 'Video call';
  @override
  String get callConnecting => 'Connecting to the call…';
  @override
  String get callSetupError => 'Could not start the call. Check your connection and try again.';
  @override
  String get callMicrophone => 'Toggle microphone';
  @override
  String get callCamera => 'Toggle camera';
  @override
  String get callMinimize => 'Minimize call screen';
  @override
  String get callReconnecting => 'Unstable network: reconnecting automatically…';
  @override
  String get callPhoneInterruption =>
      'ZAYA call paused during the interruption. It will resume when the other call ends.';
  @override
  String get birthdaysTitle => 'Birthdays';
  @override
  String get birthdaysEmptyTitle => 'No birthdays today';
  @override
  String get birthdaysEmptyBody => 'Birthdays shared by your active matches will appear here.';
  @override
  String birthdayToday(String name) => '$name is celebrating a birthday today.';
  @override
  String get birthdayShareTitle => 'Share my birthday';
  @override
  String get birthdayShareDescription =>
      'Your active matches can see your birthday on the day and receive a notification. Your birth year stays private.';
  @override
  String get birthdayGreetingAction => 'Say happy birthday';
  @override
  String birthdayGreetingTitle(String name) => 'Send a message to $name';
  @override
  String birthdayGreetingDefault(String name) => 'Happy birthday, $name 🎂🎉! Wishing you a joyful day. Enjoy it!';
  @override
  String get birthdayGreetingSent => 'Your birthday message was sent.';
  @override
  String get notifCategoryBirthdays => 'Birthdays';
  String get notifCategoryFlowers => 'Compliments received';
  String get notifCategoryCalls => 'Incoming calls';
  @override
  String notifBirthday(int count) =>
      count == 1 ? 'One of your matches has a birthday today' : '$count matches have birthdays today';
  @override
  String get notifBirthdayWish => '🎂 Happy birthday! The whole ZAYA team wishes you a wonderful day.';
  @override
  String notifBirthdayFrom(String name) => '🎂 $name wishes you a happy birthday.';
  @override
  String get birthdayWishAction => 'Wish';
  @override
  String get birthdayWishedShort => 'Wished';
  @override
  String get birthdayAlreadyWished => 'You already wished them a happy birthday this year.';
  @override
  String birthdayWishSent(String name) => 'Happy birthday sent to $name 🎂';
  @override
  String get matchSlotsFullTitle => 'Your matches are full';
  @override
  String matchSlotsFullBody(int active, int max) =>
      'You already have $active active matches out of $max. To meet more people, free up a spot by ending a match from Messages.';
  @override
  String get matchSlotsFullBodyPlain =>
      'All your match spots are taken. Free up a spot from Messages to meet more people.';
  @override
  String get matchSlotsFullPremium => 'More matches with Premium';
  @override
  String get matchSlotsManage => 'Manage my matches';
  @override
  String get callVideoUnavailable => 'Could not enable video. Check camera permission and try again.';
  @override
  String get callMicrophoneUnavailable => 'Could not change the microphone. Check its permission and try again.';
  @override
  String get callUnlockRequired => 'Calls will be available after you exchange a few messages in this conversation.';
  @override
  String get callEndNetworkError => 'Could not confirm the call ended. Stay connected and try again.';
  @override
  String get callEndRetry => 'Retry';
  @override
  String get callEnd => 'End call';
  @override
  String get callWaiting => 'Waiting for the other person';
  @override
  String get callIncomingAudio => 'Incoming audio call';
  @override
  String get callIncomingVideo => 'Incoming video call';
  @override
  String get callAccept => 'Answer';
  @override
  String get callDecline => 'Decline';
  @override
  String get callRinging => 'Ringing…';
  @override
  String get callDeclined => 'Call declined';
  @override
  String get callNoAnswer => 'No answer';
  @override
  String get callEndedByOther => 'Call ended';
  @override
  String get callUnavailable => 'This call is no longer available.';
  @override
  String get callRateLimited => 'Too many calls in a short time. Please try again in a few minutes.';
  @override
  String get callHistoryAudio => 'Audio call';
  @override
  String get callHistoryVideo => 'Video call';
  @override
  String get callHistoryCompleted => 'ended';
  @override
  String get callHistoryMissed => 'missed';
  @override
  String get callHistoryDeclined => 'declined';
  @override
  String get callHistoryCancelled => 'cancelled';
  @override
  String callHistoryDuration(String duration) => duration;
  @override
  String get chatCallsUnlocked => 'Audio and video calls are now available.';
  @override
  String notifCall(String? name, {required bool video, required bool missed}) {
    if (missed) return name == null ? 'Missed call' : 'Missed call from $name';
    final type = video ? 'Video call' : 'Audio call';
    return name == null ? type : '$type from $name';
  }

  @override
  String notifVisitFrom(String name) => '$name viewed your profile.';
  @override
  String get magicIdleTitle => 'Tap the orb to talk to Magic';
  @override
  String get magicPromptTitle => 'Magic is replying';
  @override
  String get magicListeningTitle => 'Magic is listening';
  @override
  String get magicSearchingTitle => 'Magic is searching';
  @override
  String get magicUnavailable => 'Zaya Destiny is temporarily unavailable.';
  @override
  String get magicNoProfiles => 'No profiles match right now.';
  @override
  String get magicWelcomePrompt => 'Make a wish. Tell me what you are looking for.';
  @override
  String get magicFollowupPrompt =>
      'I understand. What matters most to you? You can add a city, marriage plans, or interests.';
  @override
  String get magicSearchingPrompt => 'Thanks. I am looking for profiles that match what you told me.';
  @override
  String magicResultsReply(int count, String? firstName, bool failed) {
    if (failed) return 'I could not load profiles. Please try again when your connection is back.';
    if (count == 0) return 'I could not find a matching profile right now. You can make another wish.';
    if (firstName == null || firstName.isEmpty) return 'I found $count profiles that may be a good fit.';
    return count == 1
        ? 'I found one profile that may be a good fit: $firstName.'
        : 'I found $count profiles that may be a good fit. Here is $firstName and the others.';
  }

  @override
  String get magicReplayReply => 'Hear Magic’s reply';
  @override
  String get magicNewWish => 'Make another wish';
  @override
  String get chatTyping => 'Typing…';
  @override
  String get chatMediaUnavailableTitle => 'Attachments unavailable';
  @override
  String get chatMediaUnavailableBody =>
      'Sending photos and files will be enabled after safety checks and moderation are configured. You can already send '
      'messages, emojis and voice notes.';
  @override
  String get chatCallsInactiveTitle => 'Calls are disabled';
  @override
  String get chatCallsInactiveBody => 'Audio and video calls are disabled for now.';

  // ── Legal documents
  @override
  String get legalTitle => 'Legal documents';
  @override
  String legalKind(String kind) => switch (kind) {
    'tos' => 'Terms of use',
    'privacy' => 'Privacy policy',
    _ => 'Community rules',
  };
  @override
  String legalVersion(String version, String date) => 'Version $version · published on $date';
  @override
  String get legalDraftNotice => 'Draft version, awaiting legal approval.';
  @override
  String get legalMissing => 'This document has not been published yet.';
  @override
  String get legalFrenchOnly => 'This document is not available in your language yet: it is shown in French.';

  // ── Mariage : recherche animée avant l'affichage des profils
  @override
  String get radarSearchTitle => 'Looking for profiles';
  @override
  String get radarSearchSubtitle => 'matching your preferences';
  @override
  String get locationRequiredTitle => 'Turn on phone location';
  @override
  String get locationRequiredBody =>
      'Turn on location services in your phone settings to start searching. Your precise location is not stored; profiles still use your city and filters.';
  @override
  String get locationActivateAction => 'Turn on location';
  @override
  String get locationChecking => 'Checking location…';

  // ── Explore
  @override
  String get exploreTabForYou => 'For you';
  @override
  String get exploreTabEvents => 'Events';
  @override
  String get exploreForYouIntro => 'Find the profiles and updates that matter to you.';
  @override
  String get exploreVisitedTitle => 'Profiles you visited';
  @override
  String get exploreVisitedEmpty => 'Open a profile to find it here later.';
  @override
  String get exploreLikedTitle => 'Profiles you liked';
  @override
  String get exploreLikedEmpty => 'Profiles you like will appear here.';
  @override
  String get exploreReceivedLikesTitle => 'Likes received';
  @override
  String get exploreReceivedLikesEmpty => 'People who like your profile will appear here.';
  @override
  String get exploreReceivedLikesPremiumBody => 'See who liked your profile with ZAYA Premium.';
  @override
  String get exploreReceivedLikesPremiumAction => 'View with Premium';
  @override
  String exploreReceivedLikesCount(int count) => count == 1 ? '1 like' : '$count likes';
  @override
  String get exploreNearbyTitle => 'Near you';
  @override
  String get exploreNearbyEmpty => 'Profiles from your city will appear here.';
  @override
  String get exploreReadyToMarryTitle => 'Ready soon';
  @override
  String get exploreReadyToMarryEmpty => 'Profiles with a near-term marriage plan will appear here.';
  @override
  String get exploreVerifiedTitle => 'Verified profiles';
  @override
  String get exploreVerifiedEmpty => 'Compatible verified profiles will appear here.';
  @override
  String get exploreSeeMore => 'See more';
  @override
  String get receivedLikeBadge => 'New like';
  @override
  String get exploreComplimentSuggestionsTitle => 'Send a compliment';
  @override
  String get exploreComplimentSuggestionsEmpty => 'No new compatible profiles to compliment right now.';
  @override
  String get exploreComplimentBannerBody => 'Choose a profile and add a thoughtful note to show your interest.';
  @override
  String get exploreComplimentAction => 'Send';
  @override
  String exploreComplimentAlreadySent(String name) => 'You have already sent your interest to $name.';
  @override
  String get exploreNewMembersTitle => 'New members';
  @override
  String get exploreNewMembersEmpty => 'New compatible members will appear here.';
  @override
  String get exploreNewMembersSubtitle => 'Discover people who have just joined ZAYA.';
  @override
  String get exploreActivityUnavailable => 'Could not load this section. Check your connection and try again.';
  @override
  String get exploreDiscoverProfilesAction => 'Discover profiles';
  @override
  String get exploreBoostTitle => 'Give your profile more visibility';
  @override
  String get exploreBoostBody => 'Boost highlights your profile to people who match your preferences.';
  @override
  String get exploreBoostAction => 'Explore Boost';
  @override
  String get explorePremiumTitle => 'Make more room for meaningful connections';
  @override
  String get explorePremiumAction => 'Explore Premium';
  @override
  String get explorePremiumSearchTitle => 'A more focused search';
  @override
  String get explorePremiumSearchBody => 'Explore more filters with ZAYA Premium.';
  @override
  String get explorePremiumInterestTitle => 'Every sign of interest';
  @override
  String get explorePremiumInterestBody => 'See profile visits and likes you received.';
  @override
  String get explorePremiumComplimentTitle => 'A thoughtful compliment';
  @override
  String get explorePremiumComplimentBody => 'Send a flower with a kind note to someone who interests you.';
  @override
  String get exploreForYouDecorTitle => 'Meaningful connections, at your pace';
  @override
  String get exploreForYouDecorBody => 'Discover people who share your hopes for the future.';
  @override
  String get exploreRecentProfilesTitle => 'Recently viewed profiles';
  @override
  String get exploreRecentProfilesEmpty => 'Profiles you visit will appear here.';
  @override
  String get exploreVisibilityTitle => 'Give your profile a fresh start';
  @override
  String get exploreVisibilityBody => 'Show your profile to more people who may be a good fit.';
  @override
  String get exploreVisibilityAction => 'Try it now';
  @override
  String get exploreFilteredLikesTitle => 'Likes matching your filters';
  @override
  String get exploreFilteredLikesEmpty => 'No new likes match your filters yet.';
  @override
  String exploreFilteredLikesBody(int count) =>
      '$count ${count == 1 ? 'person likes' : 'people like'} your profile. See new matches in Messages.';
  @override
  String get exploreOnlineNowTitle => 'Available now';
  @override
  String get exploreOnlineNowSubtitle => 'Members with at least one available time to chat.';
  @override
  String get exploreOnlineNowEmpty => 'No one is online right now.';
  @override
  String get exploreAvailableSlot => 'Available time to chat';
  @override
  String get zayaNewsTitle => 'Zaya';
  @override
  String get zayaNewsSubtitle => 'Messages and updates from the ZAYA team';
  @override
  String get zayaNewsEmpty => 'Messages from the ZAYA team will appear here.';
  @override
  String get zayaNewsOpenLink => 'Open';
  @override
  String get zayaNewsConversationPreview => 'Messages and updates from the ZAYA team';
  @override
  String get profileNewMemberBadge => 'Just joined';
  @override
  String get exploreEventsEmptyTitle => 'No events yet';
  @override
  String get exploreEventsEmptyBody => 'Events posted in your communities will appear here.';
  @override
  String get communitiesUnavailableTitle => 'No communities available';
  @override
  String get communitiesUnavailableBody => 'Discussion spaces will appear here when they are available.';
  @override
  String get communityRetryAction => 'Retry';
  @override
  String get communityComposerPhotoPrivacy => 'Your profile photo stays private in the Foyer.';
  @override
  String get communityComposerAddPhotos => 'Add photos';
  @override
  String get communityComposerAddVideo => 'Add a video';
  @override
  String get communityPostAnonymous => 'Post anonymously';
  @override
  String get communityPostAnonymousHint => 'Your name and profile will not be shown.';
  @override
  String get communityAnonymousAuthor => 'Anonymous member';
  @override
  String get countryGuinea => 'Guinea';
  @override
  String get distanceUnder5Km => 'About less than 5 km';
  @override
  String distanceApproximateKm(int distance) => 'About $distance km away';
  @override
  String get eventCategoryAll => 'All';
  @override
  String get eventCategoryConcert => 'Concerts';
  @override
  String get eventCategoryMeetup => 'Meetups';
  @override
  String get eventCategoryCommunity => 'Community';
  @override
  String get eventCategoryOuting => 'Outings';
  @override
  String get eventCategoryOther => 'Other';
  @override
  String get eventPosterPick => 'Add a poster from your phone';
  @override
  String get eventPosterSelected => 'Poster selected';
  @override
  String get eventSeeDetails => 'See details';
  @override
  String get eventPublishAction => 'Publish an event';
  @override
  String get eventCreateTitle => 'New event';
  @override
  String get eventTitleField => 'Event name';
  @override
  String get eventDescriptionField => 'Description';
  @override
  String get eventCityField => 'City or venue';
  @override
  String get eventCountryField => 'Country code (e.g. GN)';
  @override
  String get eventDateField => 'Date and time';
  @override
  String get eventPublishButton => 'Publish';
  @override
  String get eventCancelAction => 'Cancel event';
  @override
  String get eventCancelConfirm => 'This event will no longer appear and new reservations will be closed.';
  @override
  String get eventPublishedNotice => 'Event published.';
  @override
  String get eventCancelledNotice => 'Event cancelled.';
  @override
  String get eventEmptyTitle => 'No events yet';
  @override
  String get eventEmptyBody => 'Upcoming events will appear here.';
  @override
  String get eventDateInvalid => 'Choose a future date.';
  @override
  String get eventPosterUrl => 'HTTPS poster link (optional)';
  @override
  String get eventPosterInvalid => 'Enter a valid HTTPS link.';
  @override
  String get eventPriceField => 'Ticket price in GNF (0 = free)';
  @override
  String eventPriceGnf(String amount) => '$amount GNF';
  @override
  String get eventPriceInvalid => 'Enter a valid amount or 0.';
  @override
  String get eventCapacityField => 'Total seats';
  @override
  String get eventCapacityInvalid => 'Enter at least one seat.';
  @override
  String get eventPromoSection => 'Promo code (optional)';
  @override
  String get eventPromoCodeField => 'Promo code';
  @override
  String get eventPromoPercentField => 'Percentage discount (1 to 100)';
  @override
  String get eventPromoPercentInvalid => 'Enter a percentage between 1 and 100.';
  @override
  String get eventPromoLimitField => 'Maximum uses (optional)';
  @override
  String get eventPromoLimitInvalid => 'Enter a limit of at least one use.';
  @override
  String get eventApplyPromo => 'Apply';
  @override
  String get eventPromoApplied => 'Promo code applied.';
  @override
  String get eventPromoInvalid => 'Promo code is invalid, expired, or already used.';
  @override
  String eventTotalGnf(String amount) => 'Total: $amount GNF';
  @override
  String get eventPaymentUnavailable => 'In-app ticket payments are not active yet.';
  @override
  String get eventPaymentPending => 'Payment in progress. Your ticket will be confirmed after Djomy verifies it.';
  @override
  String get eventPaymentFailed => 'The payment was not confirmed. You can try again.';
  @override
  String get eventPaymentVerify => 'Check payment';
  @override
  String get eventPaymentSandbox => 'Djomy test mode (sandbox): no real money is charged.';
  @override
  String eventPaymentError(String code) => switch (code) {
    'payment_not_configured' ||
    'EVENT_PAYMENT_NOT_CONFIGURED' ||
    'PREMIUM_PAYMENT_NOT_CONFIGURED' => 'Payments are not active yet. Please try again later.',
    'verified_phone_required' => 'A verified phone number is required to pay.',
    'PROFILE_NOT_READY' => 'Your profile must be complete and approved before paying.',
    'PREMIUM_PLAN_NOT_FOUND' => 'This plan is no longer available.',
    'BOOST_PAYMENT_NOT_CONFIGURED' || 'BOOST_NOT_AVAILABLE' => 'Boost is not available right now.',
    'CREDIT_PAYMENT_NOT_CONFIGURED' || 'CREDIT_PACK_NOT_FOUND' => 'This credit pack is not available.',
    'CREDIT_INSUFFICIENT' => 'You do not have enough credits. Top up your credits to continue.',
    'EVENT_PAYMENT_TOO_MANY_PENDING' => 'You already have pending payments. Finish them or wait for them to expire.',
    'EVENT_PAYMENT_RATE_LIMITED' => 'Too many payment attempts. Please try again in an hour.',
    'EVENT_SOLD_OUT' => 'There are not enough seats left for this event.',
    'EVENT_NOT_FOUND' => 'This event is no longer available.',
    'DJOMY_COUNTRY_UNAVAILABLE' => 'Djomy payment is only available for events in Guinea.',
    'network' => 'Unable to connect. Check your connection and try again.',
    _ => 'The payment service is not responding. Please try again in a few minutes.',
  };
  @override
  String get eventFree => 'Free';
  @override
  String get eventTicketsTitle => 'Tickets and reservation';
  @override
  String get eventAboutTitle => 'About this event';
  @override
  String get eventQuantity => 'Number of tickets';
  @override
  String get eventReserveButton => 'Reserve for free';
  @override
  String get eventBuyButton => 'Buy tickets';
  @override
  String eventSeatsAvailable(int count) => '$count seats available';
  @override
  String get eventReservationConfirmed => 'Reservation confirmed';
  @override
  String eventReservationReference(String reference, int quantity) =>
      '$quantity ticket(s) reserved. Reference: $reference';
  @override
  String get requiredField => 'This field is required.';

  // ── Niveau d'études et enfants : inscription et filtres Premium (0052)
  @override
  String get onbEducationTitle => 'Your education';
  @override
  String get onbEducationSubtitle => 'Optional. It will be shown on your profile.';
  @override
  String get onbChildrenTitle => 'Do you have children?';
  @override
  String get onbChildrenSubtitle => 'Optional. The number will be shown on your profile.';
  @override
  String get childrenNone => 'No children';
  @override
  String childrenCount(int count) => count == 1 ? '1 child' : '$count children';
  @override
  String get childrenFiveOrMore => '5 children or more';
  @override
  String get prefsEducation => 'Education';
  @override
  String get prefsChildren => 'Children';
  @override
  String get prefsChildrenAny => 'Any';
  @override
  String get prefsResetFilters => 'Reset filters';
  @override
  String get prefsFiltersReset => 'Filters reset. Save to apply.';
  @override
  String prefsChildrenAtMost(int count) => count == 0 ? 'No children' : 'At most $count';
}
