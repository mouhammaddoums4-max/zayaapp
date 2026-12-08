# Erreurs et pièges connus — à revoir au démarrage

But : qu'une session (Claude, Codex) vérifie ces points **avant** de conclure qu'une fonction est cassée, et ne
réintroduise pas une erreur déjà corrigée. Chaque ligne dit l'état **vérifié** ou **non vérifié**, avec la date.
Corriger une ligne quand la situation change ; ne jamais effacer un constat sans le remplacer par le nouveau.

Dernière revue : **2026-12-08** (session zaya-app-cc).

## 1. Notifications push Firebase — la clé FONCTIONNE (doc précédente périmée)

- **Croyance répandue, fausse depuis le 02/12/2026** : « la livraison push est bloquée par une clé Firebase
  incorrecte ». Ce n'est plus vrai.
- **Vérifié le 08/12/2026** (lecture de `net._http_response` sur Supabase `wocgmmwwopzrgleeevof`) :
  - Le compte de service `FIREBASE_SERVICE_ACCOUNT_JSON` est accepté par FCM : réponses `{"sent":2}`,
    10 envois réussis dans les dernières 24 h.
  - Le projet du compte de service correspond au `google-services.json` de l'application
    (`project_id = zaya-55b84`, `project_number = 137806269669`, paquet `com.zaya.app.zaya`).
  - `push-dispatch` **supprime déjà** les jetons périmés que FCM signale `404 UNREGISTERED`
    (`index.ts`, autour de la ligne 191) : rien à corriger de ce côté.
- **Reste à vérifier sur le téléphone** : qu'un nouveau message/match déclenche bien l'affichage **et le son** sur
  l'appareil. Si rien n'apparaît alors que `{"sent":N>0}` est renvoyé, la cause est côté appareil, pas la clé :
  autorisation de notifications ZAYA coupée, son du canal « Messages et matchs ZAYA » coupé, mode silencieux, ou
  jeton périmé (l'appareil doit rouvrir l'appli pour réenregistrer un jeton — table `member_push_tokens`).
- **Ne pas** remplacer la clé Firebase ni le `google-services.json` pour « réparer » le push sans avoir d'abord lu
  `net._http_response` : on casserait une configuration qui marche.

## 2. SMS Nimba — solde à 0, aucun SMS ne part (B3)

- `app_config.sms_monthly_budget_gnf = 0` : l'envoi d'OTP par SMS est **bloqué** tant que le propriétaire n'a pas
  crédité le compte Nimba (décision B3). En attendant, la connexion se fait par numéros de test (voir contexte projet).
- Conséquence directe : **la réinitialisation du code ne peut pas passer par SMS**. Décision du propriétaire
  (08/12/2026) : elle doit passer par **e-mail** (voir `DECISIONS_A_CONFIRMER.md` D18, et le besoin d'un prestataire
  e-mail — aucun n'est configuré à ce jour, Nimba ne fait que du SMS).

## 3. Appels — serveur prêt, fonction Edge de HEAD non déployée

- **Vérifié le 08/12/2026** : côté base, `calls_enabled = true`, `calls_unlock_messages_per_member = 2`,
  `can_join_call` présent (migrations 0125/0118 appliquées). Un appel est refusé tant que chacun n'a pas envoyé
  2 messages.
- **Non déployé** : la version de la fonction Edge `livekit-token` du commit 9400e51 (qui exige `call_id` et appelle
  `can_join_call`) n'est **pas** en ligne. Un déploiement Edge a été refusé par le contrôle d'accès de Claude Code
  le 03/12/2026 ; c'est au propriétaire de lancer
  `npx supabase functions deploy livekit-token --no-verify-jwt --use-api` quand il veut le contrôle d'accès renforcé.
  L'application HEAD envoie déjà `call_id`, donc le déploiement est sans risque de régression.
- **Non vérifié** : appel réel entre deux téléphones, PiP, interruption par un appel cellulaire.

## 4. Médias de messagerie — livrés sans vérification (fait, en ligne)

- **Vérifié le 08/12/2026** : `chat_media_review_required = false`. Un membre **non vérifié** peut envoyer une
  photo/vidéo dans un match actif (essai serveur réussi : `submit_chat_media` renvoie `sent`, le message média est
  créé). Le badge « Profil vérifié » ne bloque pas l'envoi en messagerie ; le contrôle de taille/type/match reste
  appliqué. Migrations 0125 (appels) et 0126 (médias + anniversaires) appliquées sur `wocgmmwwopzrgleeevof`.

## 5. Découverte sans badge / minimum de photos — en cours (zaya-app-10)

- **Vérifié le 08/12/2026** : `min_profile_photos = 1` (0128). Mais `is_discoverable` **exige encore** le badge
  vérifié (`verification_status = 'approved'`) : la migration 0127 (découverte ouverte sans badge) n'est **pas**
  appliquée. Décision produit laissée au propriétaire et à la session qui traite l'inscription (zaya-app-10).

## 6. Synthèse vocale IA — retirée (08/12/2026)

- À la demande du propriétaire (« pas de synthèse vocale IA »), l'écran **Destiny** (`features/destiny/`) et ses
  dépendances `flutter_tts`, `speech_to_text`, `model_viewer_plus` + `assets/destiny/` ont été supprimés. Ne pas les
  réintroduire. Les données `destinyRecommendations` du dépôt restent marquées `@Deprecated` (sans voix).

## 7. Suite de tests SQL — 207 réussis / 10 échoués sur HEAD

- **Vérifié le 03/12/2026** (worktree figé sur 9400e51) : `cd supabase/tests && npm test` donne **207/10**.
- Les 10 échecs portent sur des tests non alignés avec 0125/0127 et sur un `run.mjs` partagé entre plusieurs
  sessions (consentement biométrique, communauté, prix Premium, défauts ZAYA 2.0, regroupement des photos). La
  branche `lot/tests-sql` (zaya-app-ad) contient un `run.mjs` à jour annoncé à **206 réussis**. **Ne pas** considérer
  la suite globale comme validée tant que ces 10 ne sont pas réconciliés ; ce ne sont pas des régressions des lots
  récents (vérifié : les tests 0125/0126/0127 passent).

## 8. Deux langues FR/EN — détection automatique OK, mais textes encore en dur

- **Vérifié le 08/12/2026** : la détection de la langue du téléphone fonctionne déjà
  (`core/l10n/l10n.dart` : `LanguageController` suit la langue système par défaut `followsSystem`, `didChangeLocales`
  réagit à un changement en cours d'usage ; seules FR et EN sont proposées ; `englishInterfaceComplete = true`).
- **Reste (vrai défaut)** : de nombreux textes sont encore écrits **en français en dur** dans les écrans (ex. dans
  `discovery/`, `chat/`, `community/`, `profile/`, `premium/`, la table d'erreurs de `core/widgets.dart`…). Sur un
  téléphone en anglais, ces écrans affichent donc un mélange FR/EN. Chaque session doit déplacer les textes de ses
  écrans vers `core/l10n/strings_fr.dart` / `strings_en.dart` (via `context.s`) — travail à faire par fichier pour ne
  pas se marcher dessus entre sessions. Ne pas repasser `englishInterfaceComplete` à `false` sans décision explicite.

## 9. Défilement « Pour toi » (Explorer) — corrigé dans l'arbre de travail

- Bug signalé par le propriétaire : « bug lors des scroll dans "pour toi" ». Cause : la liste paresseuse
  (`ListView`) détruisait/recréait les rubriques sorties de l'écran → saut du contenu, rechargement réseau du match
  du jour et des défis, surprise ouverte qui se refermait.
- Correctif (session zaya-app-9c, 08/12/2026) : `for_you_tab.dart` passé en `SingleChildScrollView` + `Column`
  (8 rubriques, toutes maintenues) ; `zaya_panels.dart` n'affiche le squelette qu'au premier chargement et lisse la
  hauteur par `AnimatedSize`. **Présent dans l'arbre de travail** (donc dans le prochain APK) mais fichier co-édité
  avec une autre session (`_loadRecentProfiles`) : à committer par la session qui termine `discovery/`.

## 10. Rappels d'outillage (pièges déjà rencontrés)

- `flutter` n'est pas dans le PATH de bash : préfixer `export PATH="/c/src/flutter/bin:$PATH"`.
- Assembler un SQL avec `Get-Content` de PowerShell 5.1 abîme les accents (Windows-1252) : utiliser `cat` (bash) ou
  `Get-Content -Encoding UTF8`, et écrire les accents des données en `U&'\00E8'`.
- Le dossier de travail est partagé par plusieurs sessions : `git add <fichiers>` seulement ses propres fichiers, ne
  pas changer de branche dans l'arbre partagé (passer par `git worktree`), s'annoncer les fichiers et numéros de
  migration par message avant de les modifier. Numéros réservés au 03/12 : ad 0130-0131, zaya-app-10 0132-0134,
  6f 0135+, cc 0140+.
- Un seul `flutter build apk` à la fois (verrou Gradle partagé).
