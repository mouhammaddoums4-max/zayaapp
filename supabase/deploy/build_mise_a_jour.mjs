// Construit les fichiers « à coller » dans Supabase > SQL Editor pour une suite de migrations :
//   supabase/deploy/mise_a_jour_<première>_<dernière>.sql
// Chaque migration ne s'exécute que si l'objet qu'elle crée est absent : le fichier est rejouable, et sûr même si une
// partie a déjà été appliquée en ligne. Une seule transaction : en cas d'erreur, rien n'est modifié.
// Usage : node supabase/deploy/build_mise_a_jour.mjs   (régénère les fichiers de déploiement)
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');

/** Objet créé par chaque migration : s'il existe déjà, la migration est considérée comme appliquée. */
const marqueurs = {
  '0060_jetons_notifications': `to_regclass('public.member_push_tokens') is not null`,
  '0061_webhook_notifications': `exists (select 1 from pg_trigger where tgname = 'member_signals_push_webhook')`,
  '0062_messages_vocaux': `exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'message_kind')`,
  '0063_statuts_reception_messages': `exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'delivered_at')`,
  '0064_stickers_animes': `exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'sticker_id')`,
  '0065_badge_messages': `exists (select 1 from pg_proc where proname = 'unread_message_count')`,
  '0066_reactions_reponses': `exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'reply_to_id')`,
  '0067_socle_zaya2': `to_regclass('public.reward_ledger') is not null`,
  '0068_lot1_match_pulse_invitation': `to_regclass('public.daily_matches') is not null`,
  '0069_lot2_questions_surprise_challenge': `to_regclass('public.marriage_questions') is not null`,
  '0070_fleur_conversations_en_ligne': `to_regclass('public.conversation_hidden') is not null`,
  '0071_connexion_par_code': `to_regclass('private.member_pins') is not null`,
  '0072_historique_notifications': `to_regclass('public.member_notifications') is not null`,
  '0073_fleur_compliment': `to_regprocedure('public.send_flower(uuid,text)') is not null`,
  '0074_boutique_cadeaux_sans_compliments': `exists (select 1 from public.app_config where key = 'shop_compliments_enabled')`,
  '0075_pieces_jointes_messagerie': `to_regclass('public.chat_media_submissions') is not null`,
  '0076_suppression_boutique_cadeaux': `position('FEATURE_DISABLED' in pg_get_functiondef('public.send_shop_item(uuid,uuid)'::regprocedure)) > 0`,
  '0077_messagerie_position_et_medias': `to_regprocedure('public.send_chat_location(uuid,double precision,double precision)') is not null`,
  '0078_indicateur_saisie': `exists (select 1 from pg_policy where polname = 'chat_typing_members_read')`,
  '0079_moderation_messages_trois_infractions': `to_regclass('public.message_violation_streaks') is not null`,
  '0080_notifications_sources_visiteurs_premium': `to_regprocedure('public.my_profile_visitors(integer)') is not null`,
  '0081_exploration_historique': `to_regprocedure('public.my_explore_history(integer)') is not null`,
  '0082_evenements_admin': `to_regclass('public.zaya_events') is not null`,
  '0083_notifications_admin': `to_regclass('public.system_notifications') is not null`,
  '0084_explorer_pour_toi': `to_regprocedure('public.my_viewed_profiles(integer)') is not null`,
  '0085_derniere_connexion_matchs': `to_regprocedure('public.my_match_last_seen(uuid[])') is not null`,
  '0086_intentions_mariage_detail': `exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'marriage_plan_timing')`,
  '0087_notification_preferences': `to_regclass('public.member_notification_preferences') is not null`,
  '0141_notification_preferences_all_events': `position('flower' in pg_get_functiondef('public.save_my_notification_preferences(boolean,jsonb)'::regprocedure)) > 0
    and position('call' in pg_get_functiondef('public.save_my_notification_preferences(boolean,jsonb)'::regprocedure)) > 0`,
  '0142_foyer_member_circles': `to_regprocedure('public.foyer_members(integer)') is not null`,
  '0143_foyer_polls': `to_regclass('public.community_polls') is not null and to_regprocedure('public.vote_community_poll(uuid,uuid)') is not null`,
  '0144_block_compliments_after_match': `position('MATCH_ALREADY_EXISTS' in pg_get_functiondef('public.send_flower(uuid,text)'::regprocedure)) > 0`,
  '0145_profile_visit_notifications_each_view': `position('new.kind = ''visit''' in pg_get_functiondef('public.notification_from_signal()'::regprocedure)) > 0 and position('if not new.discreet' in lower(pg_get_functiondef('public.signals_after_change()'::regprocedure))) > 0 and position('insert into public.profile_views' in lower(pg_get_functiondef('public.record_profile_view(uuid)'::regprocedure))) > 0`,
  '0146_foyer_anonymous_posts': `exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'posts' and column_name = 'is_anonymous') and to_regprocedure('public.create_community_post(uuid,public.post_kind,text,boolean)') is not null`,
  '0147_premium_unlimited_swipes': `position('unlimited' in lower(pg_get_functiondef('public.my_swipe_quota()'::regprocedure))) > 0`,
  '0148_block_inactive_pin_login': `position('account_unavailable' in pg_get_functiondef('public.pin_login_check(text,text,text)'::regprocedure)) > 0`,
  '0088_community_bootstrap': `exists (select 1 from public.app_config where key = 'community_enabled' and value = 'true'::jsonb)
    and exists (select 1 from public.communities where slug = 'langues-regions')`,
  '0089_photos_validation_admin': `exists (select 1 from pg_trigger where tgname = 'photos_zz_require_admin_review_trg')
    and to_regprocedure('public.admin_pending_profile_photos(integer)') is not null
    and exists (select 1 from public.app_config where key = 'photo_auto_publish' and value = 'false'::jsonb)`,
  '0090_publicites_evenements_mariage': `exists (select 1 from public.app_config where key = 'ads_event_every')
    and exists (select 1 from pg_constraint where conname = 'ad_campaigns_placements_check')`,
  '0091_profils_proches': `to_regprocedure('public.discovery_feed_nearby(integer)') is not null`,
  '0092_likes_expediteur_visible': `position('PROFILE_NOT_READY' in pg_get_functiondef('public.send_like(uuid)'::regprocedure)) > 0`,
  '0093_notification_profil_verifie': `exists (select 1 from pg_constraint where conrelid = 'public.member_notifications'::regclass
    and conname = 'member_notifications_kind_check' and position('verification' in pg_get_constraintdef(oid)) > 0)`,
  '0094_sessions_appareils_securite': `to_regprocedure('public.my_auth_device_sessions()') is not null`,
  '0095_documents_legaux_propositions': `(select count(*) from public.legal_documents where version = 'v0-proposition-2026-11' and lang = 'fr') >= 3`,
  '0096_localisation_ville_appareils': `to_regprocedure('public.update_my_device_presence(text,text)') is not null
    and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'member_device_presence' and column_name = 'city')`,
  '0097_storage_verification_owner_upload': `exists (select 1 from storage.buckets where id = 'verification' and public = false
      and file_size_limit = 10485760 and allowed_mime_types = array['image/jpeg']::text[])
    and exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
      and policyname = 'verification_owner_insert' and position('verification' in coalesce(with_check, '')) > 0
      and position('auth.uid' in coalesce(with_check, '')) > 0)`,
  '0098_storage_policy_helper_permissions': `position('cfg_bool(''chat_media_enabled'', false)' in pg_get_functiondef('public.can_upload_chat_media()'::regprocedure)) > 0
    and exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
      and policyname = 'chat_media_upload_match_member' and position('case' in lower(coalesce(with_check, ''))) > 0)`,
  '0099_presence_check_required_signup': `to_regprocedure('public.complete_presence_check()') is not null
    and exists (select 1 from information_schema.columns where table_schema = 'public'
      and table_name = 'profiles' and column_name = 'presence_checked_at')
    and position('update profile_photos set moderation' in lower(pg_get_functiondef('public.admin_decide_verification(uuid,verification_status,text)'::regprocedure))) = 0
    and (select count(*) from pg_trigger where not tgisinternal and tgname like 'preview_guard_%') >= 11`,
  '0100_destiny_magic_admin_community_retirement': `to_regprocedure('public.destiny_recommendations(jsonb,integer)') is not null
    and to_regprocedure('public.admin_update_runtime_config(text,jsonb)') is not null
    and exists (select 1 from public.app_config where key = 'community_enabled' and value = 'false'::jsonb)`,
  '0101_admin_console_security': `to_regprocedure('public.admin_permissions()') is not null
    and to_regprocedure('public.admin_set_staff_role(uuid,public.staff_role,boolean,text)') is not null
    and to_regprocedure('public.admin_list_transactions(text,integer,integer)') is not null`,
  '0102_admin_batch_photo_review': "to_regprocedure('public.admin_moderate_photos(uuid[],public.moderation_status,text)') is not null\n    and to_regprocedure('public.admin_photo_review_groups(text,integer)') is not null\n    and position('u.phone' in pg_get_functiondef('public.admin_list_users(text,text,integer,integer)'::regprocedure)) > 0",
  '0103_admin_dashboard_metrics': "to_regprocedure('public.admin_dashboard_snapshot()') is not null",
  '0104_admin_force_pin_change': "to_regprocedure('public.admin_require_pin_change(uuid,text)') is not null",
  '0105_compliment_notifications': "to_regprocedure('public.signal_flower_after_update()') is not null",
  '0106_admin_marketing_contacts': "to_regprocedure('public.admin_marketing_contacts(text,integer,integer)') is not null",
  '0107_profile_visit_history': "position('15 minutes' in pg_get_functiondef('public.record_profile_view(uuid)'::regprocedure)) > 0",
  '0108_activate_english_interface': "exists (select 1 from public.app_config where key = 'active_languages' and value @> '[\"en\"]'::jsonb)",
  '0109_livekit_call_runtime': "exists (select 1 from public.app_config where key = 'calls_enabled')",
  '0110_presence_decouverte': "to_regprocedure('public.my_online_discovery_profiles()') is not null",
  '0111_fil_officiel_zaya': "exists (select 1 from public.system_notifications where created_by is null and kind = 'announcement' and title = 'Bienvenue sur ZAYA / Welcome to ZAYA')",
  '0112_djomy_sandbox_event_tickets': "to_regclass('public.event_payment_attempts') is not null",
  '0113_activate_livekit_calls': "exists (select 1 from public.app_config where key = 'calls_enabled' and value = 'true'::jsonb)",
  '0114_retire_destiny': "exists (select 1 from public.app_config where key = 'destiny_enabled' and value = 'false'::jsonb) and not has_function_privilege('authenticated', 'public.destiny_recommendations(jsonb,integer)', 'EXECUTE')",
  '0115_fix_profile_visitors_verification_status': "position('verification_status = ''approved''' in pg_get_functiondef('public.my_profile_visitors(integer)'::regprocedure)) > 0",
  '0116_tarifs_boost_premium': "(select count(*) from public.premium_plans where (code = 'week' and price_gnf = 6250) or (code = 'month' and price_gnf = 25000) or (code = 'quarter' and price_gnf = 75000)) = 3 and exists (select 1 from public.app_config where key = 'boost_offer_price_gnf' and value = '5000'::jsonb) and exists (select 1 from public.app_config where key = 'boost_offer_enabled' and value = 'true'::jsonb) and exists (select 1 from public.app_config where key = 'premium_offers_enabled' and value = 'true'::jsonb)",
  '0117_djomy_paiement_securise': "to_regclass('public.event_payment_verifications') is not null and to_regprocedure('public.djomy_settle_event_payment(text,text,text,bigint,text,text,text,text)') is not null",
  '0119_djomy_premium_sandbox': "to_regprocedure('public.djomy_settle_premium_payment(text,text,text,bigint,text,text,text,text)') is not null",
  '0122_djomy_boost_sandbox': "to_regclass('public.profile_boosts') is not null and to_regprocedure('public.djomy_create_boost_order(uuid)') is not null",
  '0124_credits_djomy': "to_regclass('public.credit_ledger') is not null and to_regprocedure('public.credit_store()') is not null",
  '0128_minimum_une_photo': "exists (select 1 from public.app_config where key = 'min_profile_photos' and value = '1'::jsonb)",
  '0129_email_contact_prive': "to_regclass('public.profile_contact_details') is not null and to_regprocedure('public.export_my_data_without_contact()') is not null",
  '0137_chat_photo_stacks': "exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'media_group_id') and to_regprocedure('public.submit_chat_media(uuid,text,text,text,uuid)') is not null",
};

const lots = [
  {
    fichier: 'mise_a_jour_0060_0065.sql',
    titre: 'migrations 0060 à 0065 (notifications push, notes vocales, accusés de réception, animations, badge)',
    prealable: [
      [`to_regclass('public.member_signals') is null`, `Il manque la mise à jour 0055 à 0059 : collez-la d''abord.`],
    ],
    migrations: ['0060_jetons_notifications', '0061_webhook_notifications', '0062_messages_vocaux',
      '0063_statuts_reception_messages', '0064_stickers_animes', '0065_badge_messages'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0066_0071.sql',
    titre: 'migrations 0066 à 0071 (réactions et réponses, ZAYA+, fleur, conversations, en ligne, connexion par code)',
    prealable: [
      [`not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'sticker_id')`,
        `Il manque la mise à jour 0060 à 0065 (notes vocales, animations) : collez-la d''abord.`],
    ],
    migrations: ['0066_reactions_reponses', '0067_socle_zaya2', '0068_lot1_match_pulse_invitation',
      '0069_lot2_questions_surprise_challenge', '0070_fleur_conversations_en_ligne', '0071_connexion_par_code'],
    apres: [
      '-- Secret « poivre » des codes de connexion, créé dans le coffre Vault s\'il n\'existe pas (valeur aléatoire,',
      '-- jamais écrite dans Git ni affichée).',
      'do $zaya$',
      'begin',
      "  if not exists (select 1 from vault.decrypted_secrets where name = 'zaya_pin_pepper') then",
      "    perform vault.create_secret(replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),",
      "                                'zaya_pin_pepper');",
      '  end if;',
      'end $zaya$;',
    ],
  },
  {
    fichier: 'mise_a_jour_0072_0080.sql',
    titre: 'migrations 0072 a 0080 (historique des notifications, Fleur, Boutique, medias, moderation, visiteurs Premium)',
    prealable: [
      [`not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'sticker_id')`,
        `Il manque la mise a jour 0060 a 0065 : collez-la d''abord.`],
      [`to_regclass('public.conversation_hidden') is null`,
        `Il manque la mise a jour 0066 a 0071 : collez-la d''abord.`],
    ],
    migrations: ['0072_historique_notifications', '0073_fleur_compliment', '0074_boutique_cadeaux_sans_compliments',
      '0075_pieces_jointes_messagerie', '0076_suppression_boutique_cadeaux', '0077_messagerie_position_et_medias',
      '0078_indicateur_saisie', '0079_moderation_messages_trois_infractions',
      '0080_notifications_sources_visiteurs_premium'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0081_0081.sql',
    titre: 'migration 0081 (historique des profils consultes dans Mariage)',
    prealable: [
      [`to_regclass('public.swipe_events') is null`, `La migration 0016 (historique des swipes) doit d'abord etre appliquee.`],
    ],
    migrations: ['0081_exploration_historique'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0082_0082.sql',
    titre: 'migration 0082 (evenements publies, reservation, affiches et codes promo)',
    prealable: [
      [`to_regclass('public.staff_roles') is null`, `Le schema de base de ZAYA doit d'abord etre applique.`],
    ],
    migrations: ['0082_evenements_admin'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0083_0085.sql',
    titre: 'migrations 0083 a 0085 (notifications systeme, Explorer Pour toi, derniere connexion des matchs)',
    prealable: [
      [`to_regclass('public.member_notifications') is null`, `La mise a jour 0072 doit d''abord etre appliquee.`],
      [`to_regprocedure('public.my_explore_history(integer)') is null`, `La migration 0081 doit d''abord etre appliquee.`],
      [`to_regprocedure('public.send_flower(uuid,text)') is null`, `La migration 0073 doit d''abord etre appliquee.`],
    ],
    migrations: ['0083_notifications_admin', '0084_explorer_pour_toi', '0085_derniere_connexion_matchs'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0086_0086.sql',
    titre: 'migration 0086 (intentions de mariage détaillées dans les profils)',
    prealable: [
      [`to_regprocedure('public.get_profile(uuid)') is null`, `La base ZAYA doit d'abord etre installee.`],
    ],
    migrations: ['0086_intentions_mariage_detail'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0087_0087.sql',
    titre: 'migration 0087 (preferences personnelles des notifications push)',
    prealable: [
      [`to_regclass('public.member_push_tokens') is null`, `La mise a jour 0060 a 0065 doit d'abord etre appliquee.`],
      [`to_regclass('public.member_notifications') is null`, `La migration 0072 (historique des notifications) doit d'abord etre appliquee.`],
      [`to_regclass('public.system_notifications') is null`, `La migration 0083 (notifications systeme) doit d'abord etre appliquee.`],
    ],
    migrations: ['0087_notification_preferences'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0088_0088.sql',
    titre: 'migration 0088 (initialisation des espaces CommunautÃ© sans changement de modÃ©ration des photos)',
    prealable: [
      [`to_regclass('public.communities') is null`, `La mise Ã  jour 0006 (CommunautÃ©) doit d'abord Ãªtre appliquÃ©e.`],
    ],
    migrations: ['0088_community_bootstrap'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0089_0089.sql',
    titre: 'migration 0089 (validation obligatoire des photos avant affichage)',
    prealable: [
      [`to_regprocedure('public.admin_moderate_photo(uuid,moderation_status,text)') is null`,
        `La mise a jour 0032 (moderation des photos) doit d'abord etre appliquee.`],
    ],
    migrations: ['0089_photos_validation_admin'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0088_0090.sql',
    titre: 'migrations 0088 à 0090 (espaces Communauté, validation des photos, annonces Événements et Mariage)',
    prealable: [
      [`to_regclass('public.communities') is null`, `La mise à jour 0006 (Communauté) doit d'abord être appliquée.`],
      [`to_regprocedure('public.admin_moderate_photo(uuid,moderation_status,text)') is null`,
        `La mise à jour 0032 (modération des photos) doit d'abord être appliquée.`],
      [`to_regclass('public.ad_campaigns') is null`, `La mise à jour 0015 (régie publicitaire) doit d'abord être appliquée.`],
    ],
    migrations: ['0088_community_bootstrap', '0089_photos_validation_admin', '0090_publicites_evenements_mariage'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0091_0091.sql',
    titre: 'migration 0091 (profils compatibles de la même commune dans Pour toi)',
    prealable: [
      [`to_regprocedure('public.discovery_feed(integer)') is null`, `Les migrations de découverte de base doivent d''abord être appliquées.`],
    ],
    migrations: ['0091_profils_proches'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0092_0092.sql',
    titre: 'migration 0092 (likes recus coherents avec la visibilite des profils)',
    prealable: [
      [`to_regprocedure('public.send_like(uuid)') is null`, `Les migrations de likes de base doivent d'abord etre appliquees.`],
      [`to_regprocedure('public.consume_swipe(uuid,uuid,text)') is null`, `La migration 0016 (historique et quota des swipes) doit d'abord etre appliquee.`],
    ],
    migrations: ['0092_likes_expediteur_visible'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0093_0093.sql',
    titre: 'migration 0093 (notification lors de la validation du profil)',
    prealable: [
      [`to_regclass('public.member_signals') is null`, `La mise à jour 0055 (signaux instantanés) doit d'abord être appliquée.`],
      [`to_regclass('public.member_notification_preferences') is null`, `La mise à jour 0087 (préférences de notifications) doit d'abord être appliquée.`],
      [`to_regprocedure('public.signal_member_event(uuid,text,uuid,uuid)') is null`, `La mise à jour 0080 (notifications) doit d'abord être appliquée.`],
    ],
    migrations: ['0093_notification_profil_verifie'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0094_0094.sql',
    titre: 'migration 0094 (sessions et appareils connectes du membre)',
    prealable: [
      [`to_regclass('auth.sessions') is null`, `Les sessions Supabase Auth ne sont pas disponibles sur ce projet.`],
    ],
    migrations: ['0094_sessions_appareils_securite'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0095_0095.sql',
    titre: 'migration 0095 (propositions de documents juridiques v0)',
    prealable: [
      [`to_regclass('public.legal_documents') is null`, `Le schema principal ZAYA doit d'abord etre applique.`],
    ],
    migrations: ['0095_documents_legaux_propositions'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0096_0096.sql',
    titre: 'migration 0096 (ville et appareil de chaque session, sans GPS en arriere-plan)',
    prealable: [
      [`to_regclass('auth.sessions') is null`, `Les sessions Supabase Auth ne sont pas disponibles sur ce projet.`],
    ],
    migrations: ['0096_localisation_ville_appareils'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0097_0097.sql',
    titre: 'migration 0097 (reparation du depot prive des selfies de verification)',
    prealable: [
      [`to_regclass('storage.buckets') is null or to_regclass('storage.objects') is null`, `Supabase Storage doit d'abord etre active.`],
    ],
    migrations: ['0097_storage_verification_owner_upload'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0098_0098.sql',
    titre: 'migration 0098 (corrige les droits d’evaluation des policies Storage sans exposer les reglages internes)',
    prealable: [
      [`to_regprocedure('public.can_upload_chat_media()') is null`, `La migration 0075 (pieces jointes de messagerie) doit d'abord etre appliquee.`],
    ],
    migrations: ['0098_storage_policy_helper_permissions'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0099_0099.sql',
    titre: 'migration 0099 (controle de presence automatique a l’inscription, photos toujours moderees)',
    prealable: [
      [`to_regprocedure('public.complete_onboarding()') is null or to_regprocedure('public.admin_decide_verification(uuid,verification_status,text)') is null`, `Le socle des profils et de la verification doit d'abord etre applique.`],
    ],
    migrations: ['0099_presence_check_required_signup'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0100_0100.sql',
    titre: 'migration 0100 (Zaya Destiny et Magic, administration et retrait de Communauté)',
    prealable: [
      [`to_regprocedure('public.discovery_feed(integer)') is null or to_regprocedure('public.complete_presence_check()') is null`,
        `Les migrations de découverte et de vérification locale doivent d'abord être appliquées.`],
      [`to_regclass('public.zaya_events') is null or to_regclass('public.system_notifications') is null`,
        `Les migrations 0082 et 0083 (événements et notifications admin) doivent d'abord être appliquées.`],
    ],
    migrations: ['0100_destiny_magic_admin_community_retirement'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0101_0101.sql',
    titre: 'migration 0101 (sécurité de la console admin, utilisateurs, signalements, personnel, annonces, paiements et audit)',
    prealable: [
      [`to_regclass('public.staff_roles') is null or to_regclass('public.audit_log') is null`,
        `Le schéma d’administration initial doit d’abord être appliqué.`],
      [`to_regclass('public.ad_campaigns') is null or to_regclass('public.transactions') is null`,
        `Les migrations des annonces et paiements doivent d’abord être appliquées.`],
    ],
    migrations: ['0101_admin_console_security'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0102_0102.sql',
    titre: 'migration 0102 (recherche des utilisateurs par numéro et validation groupée des photos)',
    prealable: [
      ["to_regprocedure('public.admin_permissions()') is null or to_regprocedure('public.admin_moderate_photo(uuid,moderation_status,text)') is null",
        "Les migrations 0101 (sécurité de la console) et 0089 (revue des photos) doivent d'abord être appliquées."],
    ],
    migrations: ['0102_admin_batch_photo_review'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0103_0103.sql',
    titre: 'migration 0103 (indicateurs agrégés du tableau de bord admin)',
    prealable: [
      ["to_regprocedure('public.admin_permissions()') is null or to_regclass('public.profile_views') is null",
        "La sécurité admin 0101 et les tables de profils 0001 doivent d'abord être appliquées."],
    ],
    migrations: ['0103_admin_dashboard_metrics'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0104_0104.sql',
    titre: 'migration 0104 (changement obligatoire du code PIN a la prochaine connexion, avec audit admin)',
    prealable: [
      ["to_regclass('private.member_pins') is null or to_regprocedure('public.admin_permissions()') is null",
        "La connexion par code 0071 et la securite admin 0101 doivent d'abord etre appliquees."],
    ],
    migrations: ['0104_admin_force_pin_change'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0105_0107.sql',
    titre: 'migrations 0105 a 0107 (notifications de compliments, contacts marketing consentis, historique des visites)',
    prealable: [
      ["to_regclass('public.member_signals') is null or to_regclass('public.member_notifications') is null or to_regprocedure('public.signal_member_event(uuid,text,uuid,uuid)') is null",
        "Les migrations 0080, 0072 et 0093 (signaux et historique des notifications) doivent d'abord etre appliquees."],
      ["to_regclass('public.consents') is null or to_regprocedure('public.write_audit(text,text,text,jsonb,jsonb,text)') is null or to_regprocedure('public.admin_permissions()') is null",
        "Le schema des consentements et la migration 0101 (securite admin) doivent d'abord etre appliques."],
      ["to_regprocedure('public.record_profile_view(uuid)') is null or to_regclass('public.profile_views') is null",
        "Le schema des visites de profil doit d'abord etre applique."],
    ],
    migrations: ['0105_compliment_notifications', '0106_admin_marketing_contacts', '0107_profile_visit_history'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0108_0109.sql',
    titre: 'migrations 0108 et 0109 (anglais et préparation serveur des appels LiveKit)',
    prealable: [
      ["to_regclass('public.app_config') is null", "Le registre de configuration ZAYA doit d'abord etre applique."],
    ],
    migrations: ['0108_activate_english_interface', '0109_livekit_call_runtime'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0110_0111.sql',
    titre: 'migrations 0110 et 0111 (presence dans Pour toi et fil officiel ZAYA)',
    prealable: [
      ["to_regprocedure('public.discovery_feed(integer)') is null or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'show_online')",
        "Le fil de decouverte et le reglage de presence doivent d'abord etre installes."],
      ["to_regclass('public.system_notifications') is null or to_regclass('public.system_notification_reads') is null or to_regprocedure('public.my_notifications(integer)') is null",
        "La migration 0083 (notifications systeme) doit d'abord etre appliquee."],
    ],
    migrations: ['0110_presence_decouverte', '0111_fil_officiel_zaya'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0112_0112.sql',
    titre: 'migration 0112 (paiement sandbox Djomy des billets avec webhook signe)',
    prealable: [
      ["to_regclass('public.event_orders') is null or to_regclass('public.zaya_events') is null or to_regprocedure('public.is_discoverable(uuid)') is null",
        "Les evenements admin 0082 et la regle de profil valide 0099 doivent d'abord etre appliques."],
    ],
    migrations: ['0112_djomy_sandbox_event_tickets'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0113_0113.sql',
    titre: 'migration 0113 (activation des appels audio et video LiveKit)',
    prealable: [
      ["to_regclass('public.app_config') is null", "Le registre de configuration ZAYA doit d'abord etre applique."],
    ],
    migrations: ['0113_activate_livekit_calls'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0114_0114.sql',
    titre: 'migration 0114 (retrait de Destiny et de son RPC)',
    prealable: [
      ["to_regprocedure('public.destiny_recommendations(jsonb,integer)') is null", "La fonction Destiny attendue est introuvable."],
    ],
    migrations: ['0114_retire_destiny'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0115_0115.sql',
    titre: 'migration 0115 (correction du statut de vérification dans les visites de profil)',
    prealable: [
      ["to_regprocedure('public.my_profile_visitors(integer)') is null", "La migration 0080 des visites de profil doit d'abord être appliquée."],
    ],
    migrations: ['0115_fix_profile_visitors_verification_status'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0116_0116.sql',
    titre: 'migration 0116 (tarifs Premium et Boost en GNF)',
    prealable: [
      ["to_regclass('public.premium_plans') is null or to_regclass('public.app_config') is null", "Les formules Premium (0022) et la configuration ZAYA doivent d'abord etre installees."],
      ["(select count(*) from public.premium_plans where code in ('week', 'month', 'quarter')) <> 3", "Les trois formules Premium (semaine, mois, trimestre) doivent etre presentes."],
    ],
    migrations: ['0116_tarifs_boost_premium'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0112_0117.sql',
    titre: 'migrations 0112 et 0117 (billets payants Djomy sandbox, confirmation verifiee aupres de Djomy)',
    prealable: [
      ["to_regclass('public.event_orders') is null or to_regclass('public.zaya_events') is null or to_regprocedure('public.is_discoverable(uuid)') is null",
        "Les evenements admin 0082 et la regle de profil valide 0099 doivent d'abord etre appliques."],
    ],
    migrations: ['0112_djomy_sandbox_event_tickets', '0117_djomy_paiement_securise'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0119_0119.sql',
    titre: 'migration 0119 (achat Premium par Djomy sandbox, Premium accorde apres confirmation Djomy)',
    prealable: [
      ["to_regprocedure('public.djomy_settle_event_payment(text,text,text,bigint,text,text,text,text)') is null",
        "La mise a jour 0112-0117 (paiement Djomy des billets) doit d'abord etre appliquee."],
    ],
    migrations: ['0119_djomy_premium_sandbox'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0122_0122.sql',
    titre: 'migration 0122 (achat Boost par Djomy sandbox, profils boostes en tete de Decouvrir)',
    prealable: [
      ["to_regprocedure('public.djomy_settle_premium_payment(text,text,text,bigint,text,text,text,text)') is null",
        "La mise a jour 0119 (achat Premium Djomy) doit d'abord etre appliquee."],
    ],
    migrations: ['0122_djomy_boost_sandbox'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0124_0124.sql',
    titre: 'migration 0124 (achat de credits par Djomy sandbox, Boost paye en credits)',
    prealable: [
      ["to_regclass('public.profile_boosts') is null", "La mise a jour 0122 (Boost Djomy) doit d'abord etre appliquee."],
    ],
    migrations: ['0124_credits_djomy'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0128_0129.sql',
    titre: 'migrations 0128-0129 (minimum d’une photo pour la verification, e-mail de contact prive)',
    prealable: [
      [`to_regclass('public.app_config') is null`, `La base ZAYA doit etre installee avant cette mise a jour.`],
      [`to_regprocedure('public.export_my_data()') is null`, `La migration 0008 (export des donnees) doit etre appliquee avant cette mise a jour.`],
    ],
    migrations: ['0128_minimum_une_photo', '0129_email_contact_prive'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0137_0137.sql',
    titre: 'migration 0137 (photos empilées dans les messages)',
    prealable: [
      [`to_regclass('public.messages') is null or to_regclass('public.app_config') is null`,
        `La base ZAYA doit etre installee avant cette mise a jour.`],
      [`to_regprocedure('public.submit_chat_media(uuid,text,text,text)') is null`,
        `La migration 0126 (livraison immédiate des médias de conversation) doit d'abord etre appliquee.`],
    ],
    migrations: ['0137_chat_photo_stacks'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0138_0138.sql',
    titre: 'migration 0138 (fil unique du Foyer)',
    prealable: [
      [`to_regclass('public.posts') is null or to_regclass('public.app_config') is null`,
        `La base ZAYA doit etre installee avant cette mise a jour.`],
      [`to_regprocedure('public.post_query(uuid,uuid,uuid,boolean,boolean,timestamp with time zone,integer)') is null`,
        `La migration 0006 (publications du Foyer) doit d'abord etre appliquee.`],
    ],
    migrations: ['0138_foyer_fil_unique'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0139_0139.sql',
    titre: 'migration 0139 (accès gratuit à la découverte après inscription)',
    prealable: [
      [`to_regclass('public.profiles') is null or to_regclass('public.discovery_preferences') is null`,
        `La base ZAYA doit etre installee avant cette mise a jour.`],
      [`to_regprocedure('public.complete_onboarding()') is null`,
        `La migration 0002 (inscription) doit d'abord etre appliquee.`],
    ],
    migrations: ['0139_signup_free_browse'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0140_0140.sql',
    titre: 'migration 0140 (unicité des e-mails de contact et garde-fou de l’inscription)',
    prealable: [
      [`to_regclass('public.profiles') is null or to_regclass('public.profile_contact_details') is null`,
        `Les migrations 0001 (profils) et 0129 (e-mail de contact privé) doivent d'abord etre appliquees.`],
    ],
    migrations: ['0140_signup_unique_phone_email'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0141_0141.sql',
    titre: 'migration 0141 (préférences de notifications Compliment et Appel)',
    prealable: [
      [`to_regclass('public.member_notification_preferences') is null or to_regprocedure('public.save_my_notification_preferences(boolean,jsonb)') is null`,
        `La migration 0087 (préférences de notifications) doit d'abord etre appliquee.`],
    ],
    migrations: ['0141_notification_preferences_all_events'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0142_0142.sql',
    titre: 'migration 0142 (membres visibles du Foyer)',
    prealable: [
      [`to_regprocedure('public.community_guard(boolean)') is null or to_regprocedure('public.is_discoverable(uuid)') is null`,
        `Les migrations 0006 et 0127 (Foyer et visibilité des profils) doivent d'abord être appliquées.`],
    ],
    migrations: ['0142_foyer_member_circles'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0143_0145.sql',
    titre: 'sondages du Foyer, compliments après match et notifications de visite',
    prealable: [],
    migrations: ['0143_foyer_polls', '0144_block_compliments_after_match', '0145_profile_visit_notifications_each_view'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0143_0146.sql',
    titre: 'sondages, confidentialité des compliments, visites et publications anonymes du Foyer',
    prealable: [],
    migrations: ['0143_foyer_polls', '0144_block_compliments_after_match', '0145_profile_visit_notifications_each_view', '0146_foyer_anonymous_posts'],
    apres: [],
  },
  {
    fichier: 'mise_a_jour_0147_0148.sql',
    titre: 'swipes Premium illimités et refus de connexion des comptes bannis ou supprimés',
    prealable: [
      [`to_regprocedure('public.my_swipe_quota()') is null or to_regprocedure('public.pin_login_check(text,text,text)') is null`,
        `Les migrations 0016 (swipes) et 0071 (connexion par code) doivent d'abord être appliquées.`],
    ],
    migrations: ['0147_premium_unlimited_swipes', '0148_block_inactive_pin_login'],
    apres: [],
  },
];

for (const lot of lots) {
  const out = [
    `-- ZAYA — MISE À JOUR : ${lot.titre}.`,
    '-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.',
    '--',
    '-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».',
    '-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée',
    '-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.',
    '',
    'begin;',
    '',
  ];
  if (lot.prealable.length) {
    out.push('do $zaya$', 'begin');
    for (const [cond, message] of lot.prealable) {
      const escapedMessage = message.replaceAll("'", "''");
      out.push(`  if ${cond} then raise exception '${escapedMessage}'; end if;`);
    }
    out.push('end $zaya$;', '');
  }
  for (const m of lot.migrations) {
    const sql = readFileSync(join(root, 'migrations', `${m}.sql`), 'utf8').replace(/\r\n/g, '\n').trim();
    const tag = `$m${m.slice(0, 4)}$`;
    if (sql.includes(tag)) throw new Error(`le marqueur ${tag} apparaît dans ${m}`);
    out.push(`-- ═════════════════════════════ ${m}.sql`);
    out.push('do $zaya$', 'begin');
    out.push(`  if ${marqueurs[m]} then`);
    out.push(`    raise notice '${m} : déjà présente, ignorée';`);
    out.push('  else');
    out.push(`    execute ${tag}`);
    out.push(sql);
    out.push(`${tag};`);
    out.push(`    raise notice '${m} : appliquée';`);
    out.push('  end if;');
    out.push('end $zaya$;', '');
  }
  out.push(...lot.apres);
  if (lot.apres.length) out.push('');
  out.push('commit;', '');
  writeFileSync(join(root, 'deploy', lot.fichier), out.join('\n'));
  console.log(`Fichier généré : supabase/deploy/${lot.fichier}`);
}
