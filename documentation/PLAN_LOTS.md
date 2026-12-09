# Plan des lots — ZAYA

### Foyer, nouvelle publication et profil vérifié — 09/12/2026

- Bouton « Publier » du Foyer : passage d'un simple cercle à icône à une pastille étiquetée en dégradé de marque
  (icône + texte « Publier »), avec accessibilité (`Semantics`).
- Compositeur rapide du Foyer : avatar cerclé d'un anneau en dégradé, nouvelle formule d'invite, actions photo/vidéo
  en pastilles rondes roses (`_ComposerAction`).
- Écran « Nouvelle publication » : bouton d'en-tête `_PublishAction` (dégradé actif / gris désactivé, indicateur de
  chargement), barre du bas « Ajouter » + outils (sondage, photo, vidéo) en pastilles `_ComposeTool`.
- Écran « Contrôle de présence » (vérification) : textes nettement raccourcis à chaque étape, conformes à la règle
  « photos publiées sans modération » (pas de promesse de validation par modération).
- Corrigé en chemin : `LikeQuota` dans `lib/data/models.dart` ne déclarait pas le champ `unlimited`, déjà utilisé par
  `app.dart`, `supabase_repository.dart` et `demo_repository.dart` (lot swipes illimités Premium, migration 0147) —
  cela empêchait toute la branche `lot/verification-preview` de compiler. Champ ajouté (`bool unlimited = false`).
- Vérifié : `flutter analyze` sans nouvelle erreur après fusion avec la tête de `lot/verification-preview`
  (175eec6, b4f381a) ; aperçus visuels générés par test de golden file (clair/sombre) pour les 5 écrans listés
  ci-dessus, validés visuellement par le propriétaire.
- Non vérifié : rendu sur téléphone réel (APK), `flutter test` complet (un test préexistant,
  `test/app_flow_test.dart`, référence une fonction `startSignUp` absente — antérieur à ce lot, non corrigé ici).

### Ajustement visuel du Foyer — 07/12/2026

- Le composeur affiche l’avatar avec la photo principale du membre, y compris dans la bulle « Créer » des stories.
- Les commandes photo et vidéo restent accessibles par icônes; leurs libellés visibles sont retirés.
- Non vérifié : compilation et rendu sur téléphone.

### Déblocage de l’inscription — 07/12/2026

- Cause : l’application appelait `assert_signup_profile_available` et `set_my_contact_email`, absentes du projet Supabase. L’API renvoyait `PGRST202`, traduit à tort par « Cette fonction arrive bientôt ».
- Appliqué sur le projet Supabase utilisé par l’application : migrations 0129, 0139 et 0140 ; cache de schéma PostgREST rechargé. Les RPC sont présentes après vérification en lecture seule.
- Reprise d’un compte partiel : le parcours connexion propose le SMS si le compte n’a pas encore de PIN, puis reprend le brouillon d’inscription sauvegardé sur ce téléphone.
- Non vérifié : nouvelle inscription réelle de bout en bout. Aucune donnée de membre n’a été lue ni modifiée pendant cette vérification.
- Reprise à la connexion : le serveur tente maintenant de finaliser un profil brouillon déjà complet; si les consentements manquent, l’inscription s’ouvre à la première étape en gardant les réponses locales. Pour le compte signalé, les champs de profil et le PIN existent, mais les consentements obligatoires sont absents : ils doivent être confirmés dans l’application avant l’accès.
- APK release de préproduction recompilée avec ce correctif. Installation sur téléphone non vérifiée : aucun appareil ADB n’était connecté.

### Inscription et découverte gratuites — 07/12/2026

- Une inscription complète ouvre maintenant le compte actif en lecture seule : accès aux menus et consultation de
  profils sans paiement. Les actions de mise en relation restent protégées par la vérification existante côté serveur.
- Écran de fin d'inscription : bouton d'accès direct à ZAYA ; la vérification du profil est proposée séparément.
- Migration `0139_signup_free_browse.sql` préparée ; non appliquée.
- Non vérifié : parcours d'inscription réel, ouverture d'une session fraîche, lecture des profils sur préproduction et
  tests/analyse mobile.
- Blocage opérationnel : l'envoi SMS aux numéros ordinaires reste indisponible tant que le crédit Nimba (B3) et son
  budget ne sont pas configurés. Aucun achat de crédit ni envoi SMS réel n'a été effectué.

### Ajustements Foyer — 07/12/2026

- Interface mobile rapprochée de la maquette fournie : composeur compact, pastilles circulaires de publications média,
  cartes sans contour, publication par icône plume et suppression des choix de communauté et des types de publication.
- Le fil serveur agrège les publications sans filtre d'adhésion (migration `0138_foyer_fil_unique.sql`) ; les contrôles
  de blocage, visibilité et modération restent appliqués par `post_visible`.
- Compliment : retrait du texte d'aide et arrière-plan flouté avec panneau translucide.
- Non vérifié : tests, analyse Flutter, exécution de la migration et rendu sur appareil.
- À faire / décision requise : les stories vidéo éphémères et les compteurs de vues, partages et enregistrements
  nécessitent des données et règles serveur absentes. La décision C33 laisse encore la modération vidéo à confirmer.
  L'interface circulaire actuelle ouvre les publications média du fil ; elle ne crée pas encore de stories éphémères.

Suivi demandé par [AGENTS.md](../AGENTS.md) : lot en cours, critères d'acceptation, ce qui est vérifié et ce qui ne
l'est pas. Lots et priorités : cahier des charges V6.4 §22.18 (lots A à D), §17 (phases) et §37 (à livrer avant
l'ouverture publique). Décisions en attente : [DECISIONS_A_CONFIRMER.md](DECISIONS_A_CONFIRMER.md).
Écrans : [CARTE_ECRANS.md](design/CARTE_ECRANS.md).

Mis à jour le 03/12/2026.

Mise à jour du 01/12/2026 : migration 0116 appliquée au projet Supabase `wocgmmwwopzrgleeevof` ; une lecture distante
a confirmé Premium à 6 250 / 25 000 / 75 000 GNF et Boost à 5 000 GNF. Les achats Premium/Boost restent fermés :
l'intégration Djomy sandbox existante ne concerne que les billets d'événement.

**Statuts.** *Vérifié* : un test automatique a été exécuté et a réussi (cité dans la colonne Preuve).
*Non vérifié* : réalisé, mais jamais essayé dans la condition indiquée (vrai serveur, vrai téléphone…).
*À faire* : pas commencé. *Bloqué* : attend une décision ou un accès.

## 1. Où en est-on

- **Lot en cours : A** (indispensable avant l'ouverture). Étape actuelle : mise en route sur la préproduction et
  premier essai de l'application connectée sur un téléphone Android.
- **Dernière vérification complète** (17/11/2026, commit `05dce78`) : `flutter analyze` sans problème,
  `flutter test` 63 réussis, tests SQL 81 réussis.
- Les tests SQL tournent sur PGlite (PostgreSQL en mémoire) avec une émulation de Supabase : ils prouvent les règles
  d'accès (RLS, fonctions `security definer`), **pas** le fonctionnement sur le vrai projet. Les tests Flutter
  utilisent le mode démo (aucun serveur).

### Préproduction (projet Supabase `wocgmmwwopzrgleeevof`, décision B5)

Le projet s'appelle « zaya-production » dans le tableau de bord, mais il sert de préproduction tant qu'aucun vrai
membre n'est inscrit. Avant l'ouverture : créer un projet de production distinct, ou retirer les comptes d'essai,
les numéros de test et le rôle de modérateur d'essai.

Constaté le 17/11/2026 :

| Point | État |
|---|---|
| Base installée ([INSTALLATION_SUPABASE.md](INSTALLATION_SUPABASE.md)) | Oui : 9 pays et 18 villes lisibles ; profils et communautés refusés à un visiteur non connecté, comme prévu |
| Migrations | `0001` à `0011` appliquées (0007 et 0009 par la session « photos » ; 0008, 0010 et 0011 le 17/11/2026, sur consigne du propriétaire « toujours pousser vers GitHub et Supabase »). 0008 et 0010 vérifiées par de vrais appels : demande à l'assistance, lecture de ses seules demandes, écriture directe et visiteur refusés, matchs terminés, langues actives |
| Connexion par téléphone | **Activée** le 17/11/2026 avec l'accord du propriétaire, avec deux numéros de test, sans aucun envoi : 224620000001 et 224620000002, code 123456, valables jusqu'au 31/01/2027. Vérifié par appel réel : code demandé, session ouverte avec 123456, mauvais code refusé ; ensuite profil vide (l'application ouvrira l'inscription), villes lisibles, profils des autres invisibles |
| Envoi réel du code aux autres numéros | Non configuré (décision B3) : ces numéros ne reçoivent rien |
| Application connectée installée sur un téléphone | Oui : APK release installé et lancé sur le téléphone du propriétaire (Android 13) le 17/11/2026 ; profil d'essai créé, vérifié, 3 photos |

## 2. Lot A — indispensable avant l'ouverture

Critères d'acceptation : cahier des charges §18 (tests fonctionnels), §36 et §42 (critères V6.3 et V6.4).

| # | Bloc | Statut | Preuve | Reste à faire |
|---|---|---|---|---|
| A1 | Socle : dépôt GitHub, application Flutter (Android d'abord, iOS compatible), migrations `0001` à `0010`, fichier d'installation unique, tests | Vérifié | 80 tests SQL, 61 tests Flutter ; APK release construit | Intégration continue (§17, phase 1) ; build iOS jamais lancé (pas de Mac) ; branches `lot/<nom>` et relecture Codex (jusqu'ici, tout est poussé sur `main`) |
| A2 | Connexion par téléphone et code ; compte à rebours avant renvoi (`app_config.otp_resend_seconds`) | Vérifié sur le serveur et sur téléphone avec un numéro de test | Appel réel à la préproduction (§1) ; profil créé depuis le téléphone ; Flutter : compte à rebours affiché | Envoi réel du code (B3) ; récupération du compte (CARTE_ECRANS, Q2) |
| A3 | Inscription et consentements : 18 ans minimum, reprise du brouillon, conditions jamais restaurées ; e-mail de contact facultatif, connexion par téléphone | Vérifié localement après tests ciblés | Le téléphone reste le seul identifiant de connexion dans l'application ; l'e-mail est privé, séparé d'Auth et inclus dans l'export | Confirmer le fournisseur e-mail Supabase si l'interdiction doit aussi s'appliquer aux appels directs de l'API ; textes juridiques définitifs (B1) |
| A4 | Profil, photos, données sensibles à part (`profile_sensitive`) | Règles existantes vérifiées ; changements 0127 à 0129 locaux | 0128 règle le minimum à une photo ; 0129 ajoute l'e-mail privé, chargé et affiché dans les informations personnelles. Tests Flutter ciblés modèle/l10n réussis ; lecture réelle Supabase non vérifiée | Exécuter `npm test`, vérifier le chargement de l'e-mail sur préproduction après migration, puis essai d'envoi réel sur le stockage |
| A5 | Vérification de présence et badge « Profil vérifié » | Seuil à une photo vérifié localement ; déploiement non effectué | Une photo suffit au contrôle côté serveur ; les changements de visibilité de 0127 restent locaux | Essai sur téléphone ; revue/modération dans la console (A12) |
| A6 | Découverte et filtres réciproques (genre, âge, confession) | Comportement 0127 local, tests à exécuter | Le profil actif sans badge avec une photo doit apparaître ; pause, blocage et filtres réciproques restent appliqués | Exécuter `npm test`, puis essai sur Android d'entrée de gamme et réseau lent (A16) |
| A7 | Likes et Match réciproque ; quota quotidien côté serveur | Vérifié | SQL : like unilatéral sans match, insertion directe interdite, liste des likes reçus réservée à Premium, quota | — |
| A8 | Messagerie texte entre matchs : contrôle avant envoi, modifier, supprimer pour moi, annuler l'envoi, numéros masqués | Vérifié côté serveur et en démo ; temps réel non vérifié | SQL : 6 tests de messagerie. Flutter : message refusé, modifier / annuler / supprimer, masquage des numéros | Essai entre deux téléphones sur la préproduction |
| A9 | Signalement et blocage | Vérifié | SQL : signalement prioritaire et invisible pour la personne signalée, blocage dans les deux sens, liste et déblocage | Traitement des signalements dans la console (A12) |
| A10 | Confidentialité : pause, suppression avec délai annulable, export | Vérifié | SQL et Flutter : 3 tests chacun | Effacement définitif à la fin du délai (tâche planifiée) |
| A11 | Communauté, phase 1 : fil texte, règles, signalement, blocage, modération (décisions C13 à C16) | Vérifié | SQL : 16 tests. Flutter : 8 tests du mode démo, 3 de détection des coordonnées, 1 parcours complet | Outils de modération dans la console (A12) ; ouverture au public seulement avec une modération en place (C13) |
| A12b | Réglages, langue de l'application (FR/EN, langues nationales préparées), aide et assistance, documents légaux, matchs terminés | Vérifié (serveur, démo) ; non vérifié sur téléphone | SQL : 4 tests assistance, 3 tests matchs terminés. Flutter : parcours complet de ces écrans, tests de la langue | Traduire tous les écrans existants avant d'activer l'anglais ; textes en pular, maninka, soussou à écrire et faire relire (§22.15) ; réponses aux demandes dans la console (A12) |
| A12 | Console de modération (web) | À faire | — | Signalements, vérifications, sanctions, Premium, Communauté, journal d'audit (§37 : avant l'ouverture) |
| A13 | Premium : historique non modifiable et attribution manuelle (V6.4 §40) | Vérifié côté serveur | SQL : 8 tests (droits, motif obligatoire, prolongation, retrait, expiration, audit) | Écrans dans la console (A12) ; paiement : décisions ouvertes |
| A14 | Protection anti-capture des écrans sensibles (Android) | À faire | — | Empêcher les captures sur profils, photos et messagerie ; masquer l'aperçu dans les applications récentes |
| A15 | Site vitrine, FAQ, politiques, assistance | En partie : aide, questions fréquentes, demandes à l'assistance et documents légaux dans l'application (A12b) | — | Site vitrine ; textes juridiques définitifs (B1) |
| A16 | Essais sur Android d'entrée de gamme et réseau lent ; accessibilité ; charge | À faire | — | Exigé avant l'activation de chaque lot (§22.18) |
| A17 | Catalogue Premium/Boost : tarifs Guinée | Catalogue appliqué et tarifs vérifiés par lecture distante | Supabase `wocgmmwwopzrgleeevof` : Premium 7/30/90 j et Boost 5 000 GNF | Parcours serveur d'achat ; durée du Boost à confirmer |

**Évolution demandée — profils, photos et contact (0127–0129).** Minimum de vérification à une photo ; e-mail facultatif stocké séparément et accessible à son propriétaire seulement ; connexion de l'application par téléphone. Les migrations, les textes et les tests sont locaux ; aucun déploiement Supabase ni installation APK n’a été effectué. Le fournisseur e-mail Auth n'a pas été modifié.

## 3. Lots suivants (§22.18)

| Lot | Contenu | Quand | État |
|---|---|---|---|
| B | Visites de profil, Boost, Premium, quotas, notifications pertinentes, console de gestion | Après un pilote fonctionnel | Fonction/webhook Supabase déployés, secret FCM configuré et un jeton d'appareil précédemment présent. Le client v3 ajoute les journaux d'erreurs, le compteur non lu et le regroupement des alertes ; migration 0065 et redéploiement à faire. Le projet distant s'appelle `zaya-production` et l'auto-review a bloqué la modification distante, bien qu'il soit désigné comme préproduction dans B5. Essai réel sur téléphone à faire ; iOS/APNs reste à configurer. Historique migrations absent ; `db push` interdit jusqu'à réconciliation. |
| C | Messagerie enrichie, médias modérés, vocaux, appels audio/vidéo ; Communauté | Déploiement progressif | Appels LiveKit activés côté serveur (0113/0118) ; cette branche ajoute 0125 en local seulement : seuil d'échanges configurable, contrôle d'accès au jeton par invitation, historique dans la conversation, passage audio→vidéo et PiP Android. Livraison push : **la clé Firebase fonctionne** (vérifié le 08/12/2026, FCM accepte, projet `zaya-55b84`, voir `ERREURS_CONNUES.md` §1) ; appel réel à deux téléphones, PiP et interruption téléphonique non vérifiés sur appareil. |
| D | Packs d'emojis, langues nationales, extension multi-pays | Selon l'adoption et le budget | La Boutique de cadeaux est retirée sur demande du propriétaire ; migration 0076 à appliquer pour désactiver également le catalogue et les envois côté serveur. |

Également prévus après le pilote (§37) : moteur de compatibilité expliqué (§31 ; seuls les points communs, jamais
inventés, sont faits), révélation contrôlée des numéros, détection graduée des risques, Promotions et coupons,
statistiques, rendez-vous sécurisés.

## 4. Prochaines étapes

1. ~~Activer la connexion par téléphone sur la préproduction~~ : fait le 17/11/2026 (numéros de test, §1).
2. **Installer l'application connectée** sur un téléphone Android et faire le parcours complet, avec deux comptes
   d'essai pour le like, le match et la messagerie. Un compte seul ne voit personne dans Découvrir : c'est normal.
3. **Valider la vérification des comptes d'essai** avec
   [`supabase/preproduction/valider_verifications_essai.sql`](../supabase/preproduction/valider_verifications_essai.sql)
   (éditeur SQL de Supabase), tant que la console n'existe pas. Vérifié sur l'émulation (test SQL), non vérifié sur le
   vrai projet. Réservé à la préproduction.
4. ~~Profession, nationalité, fin d'inscription vers les photos, compte à rebours du code~~ : faits le 17/11/2026.
   Restent à arbitrer (CARTE_ECRANS §7.3) : « Comment avez-vous connu ZAYA ? », courant religieux et pratique,
   habitudes de vie.
5. Traduire en anglais tous les écrans existants (environ 800 textes), puis activer l'anglais.
6. Console de modération minimale (A12), puis protection anti-capture (A14) et intégration continue (A1).

## 5. ZAYA 2.0 et demandes du 25/11/2026 (session zaya-app-0d)

État au 25/11/2026. « Vérifié » = tests exécutés et réussis. **En ligne depuis le 25/11/2026** (projet
`wocgmmwwopzrgleeevof`) : mises à jour 0055-0059, 0060-0065 et 0066-0071 appliquées, présence de chaque migration
contrôlée ; fonction Edge `pin-login` déployée avec son secret ; connexion par code activée et essayée de bout en
bout sur un compte d'essai (code accepté, changement imposé, session ouverte). Si une fonction est coupée côté
serveur, l'application masque le bloc ou affiche « arrive bientôt » au lieu d'une erreur.

| Sujet | Migration | État | Tests |
|---|---|---|---|
| Réactions (6 emojis), réponse citée, copie, « Messages non lus », clavier qui ne se ferme plus, « + » et photo masqués pendant la saisie, bulles grises | 0066 | Vérifié (serveur + démo) ; non vérifié sur téléphone | 4 SQL, chat_reactions_test |
| Lot 0 : interrupteurs par fonction, registre de crédits (relié au portefeuille), anti-arnaque (avertissement aux deux), limite de messages sans réponse, score de confiance, doublons de photos | 0067 | Vérifié côté serveur. Empreintes de photos : fonction Edge à brancher | 8 SQL, zaya2_test |
| Lot 1 : Match du jour, Pulse (accord explicite), Invitation (anti-fraude, récompense 0 tant que non fixée) | 0068 | Vérifié (serveur + démo) | 9 SQL, zaya2_test |
| Lot 2 : Questions (visibilité par réponse), Surprise quotidienne, Défis | 0069 | Vérifié (serveur + démo) | 6 SQL, zaya2_test |
| Fleur Premium réellement envoyée, suppression de conversations (pour moi, sélection multiple), point vert « en ligne » | 0070 | Vérifié (serveur + démo) | 6 SQL, messagerie_fleur_test |
| Compliment personnel avec une Fleur Premium, filtre serveur, affichage à la personne qui la reçoit | 0073 | APK 0.1.9 compilé localement avec la configuration de préproduction ; migration non appliquée, fonctionnement téléphone non vérifié | Aucun test exécuté ; déploiement serveur à autoriser |
| Retrait des compliments de la Boutique, historique financier conservé | 0074 | Interface modifiée ; migration non appliquée | Aucun test exécuté ; déploiement serveur à autoriser |
| Suppression complète de la Boutique de cadeaux, historique conservé | 0076 | Accès retirés de l'application ; migration préparée | Aucun test exécuté ; migration non appliquée |
| Position ponctuelle dans une conversation et pièces jointes limitées aux photos/vidéos | 0077 | APK release 0.1.9 compilé ; consentement avant capture/envoi ; aucune position conservée hors du message | Migration non appliquée ; aucun test exécuté ; téléphone non installé (ADB s’est déconnecté pendant l’installation) |
| Indicateur prive « ecrit… » pendant la saisie | 0078 | Flutter et policies Realtime prepares | Migration non appliquee ; aucun test telephone execute |
| Vocabulaire bloque, trois infractions consecutives et bannissement serveur | 0079 | Seuil configurable, texte bloque non conserve ; retour profil apres bannissement | Migration non appliquee ; vocabulaire a relire avec moderation |
| Notifications avec nom de l'expediteur et ouverture de la bonne conversation ; badge non lu ; visiteurs du profil reserves a Premium | 0080 | Interfaces, RPC serveur et navigation prepares | Migration non appliquee ; push Android et visiteurs non verifies sur telephone |
| Changement du numero : OTP sur l'ancien puis confirmation OTP du nouveau | Auth Supabase + Flutter | Parcours prepare | SMS Auth et parcours telephone non verifies |
| Bulles de conversation Android, ouvrables et fermables depuis une notification | Flutter + service natif Android | Integration preparee pour Android 10+ | APK 0.1.11+14 compile ; autorisation de bulles et reponse depuis bulle non verifiees sur appareil |
| Logo officiel, déclinaison rose sur fond clair et palette rose-corail ZAYA | Assets et générateur d'icônes | Icônes Android, iOS et Web générées à partir du nouveau symbole coloré ; variante rose intégrée à l'écran de verrouillage | APK 0.1.13+16 compilé localement ; rendu à vérifier sur téléphone |
| Envoi d'images, vidéos et documents dans la messagerie avec validation modérateur avant livraison | 0075 | Interface et migration préparées ; migration non appliquée | Aucun test exécuté ; vrai stockage et validation modérateur non vérifiés |
| Localisation système obligatoire dans Découvrir, sans lecture ni stockage de coordonnées ; préchargement des photos du fil et des matchs avant affichage | — | APK 0.1.11+14 compilé ; analyse Dart sans erreur | Installation et affichage non vérifiés sur téléphone ; la recherche reste fondée sur la ville du profil |
| Connexion par numéro + code à 4 chiffres, blocage, code oublié par SMS (5 min), changement du code | 0071 + fonction Edge `pin-login` | Serveur vérifié ; fonction Edge non testée (Deno absent) ; parcours vérifiés en démo | 9 SQL, connexion_code_test |
| Mon profil : mes photos (principale, ajout, suppression), aperçu public | — (RLS existante) | Vérifié en démo | my_profile_test |
| Fond blanc partout, accueil et démarrage allégés, jeux retirés | — | Vérifié (analyse, tests) ; aperçus à refaire | — |

| Écran de démarrage avec image, fondu et un bouton de choix connexion/inscription | — | `demarrage.webp` remplacée par l'image fournie ; image affichée en plein écran avec recadrage adapté ; bouton unique ouvre le choix Se connecter / S'inscrire | APK 0.1.13+16 compilé localement ; affichage à vérifier sur téléphone |
| Déconnexion du compte | — | Confirmation, retrait du jeton de notification avec délai maximal, fermeture locale de session Supabase et retour à l'accueil ; erreur visible si la session ne peut pas être fermée | APK 0.1.13+16 compilé localement ; essai sur téléphone à faire |
| Explorer : Pour toi, Événements ; historique retiré | 0081, 0084 | « Pour toi » et « Événements » se partagent toute la barre d'onglets ; les profils proposés pour envoyer un compliment sont présentés en liste verticale | APK à jour à compiler et installer ; migration 0084 à confirmer sur le projet lié |
| Dernière connexion dans Pour toi et Messages | 0085 | Heure relative réservée aux matchs actifs si les deux membres ont activé « Afficher mon activité » | Migration confirmée présente par le propriétaire ; affichage sur téléphone à vérifier visuellement |
| Événements : vente et réservation dans l'application, avec code promo | 0082 | Liste, catégories, détail, affiches admin, devis promo vérifié serveur et réservations gratuites préparés ; les prix et réductions sont saisis par l'administration | APK 0.1.11+14 compilé ; migration non appliquée. Achat payant bloqué par C8 (aucun moyen actif) jusqu'au choix du prestataire, contrat, frais et règles de remboursement ; parcours téléphone non vérifié |

| Notifications système administrées | 0083 | Écran membre avec états lu/non lu, badge, navigation vers la cible, publication/archivage admin ; 189 tests Supabase locaux passent | Migration préparée localement et incluse dans `zaya_installation.sql`, pas appliquée au projet distant ; publication réelle non vérifiée |
| Images : cache local privé/public, décodage dimensionné et chargement progressif | Flutter | Cache disque 30 jours, borné à 100 photos privées et 80 visuels publics ; préchargement des 8 profils et 4 matchs proches par 2, indépendant de l'ouverture ; cache privé purgé à la déconnexion ; photos de chat réduites à 1920 px / qualité 82 | `dart analyze` sans erreur de compilation ; APK 0.1.13+16 compilé localement ; tests Flutter et temps réseau non mesurés |
| Intention de mariage dans le profil | Flutter | Le délai de mariage choisi est affiché dans un bloc timeline entre Match et Mariage, dans l'aperçu du profil et les profils consultés | APK 0.1.13+16 compilé localement ; vérification visuelle téléphone à faire ; les autres étapes (délai pour connaître quelqu'un, implication de la famille) ne sont pas enregistrées par le modèle de profil |
| Photo de l'expéditeur dans le cercle d'une note vocale | Flutter | Le cercle du lecteur montre la photo de l'auteur du message ; le micro n'est plus superposé à l'avatar | APK 0.1.13+16 compilé localement ; lecture à vérifier sur téléphone |

Mise en ligne :
1. ~~Appliquer 0055 à 0071~~ : fait le 25/11/2026 (`supabase/deploy/mise_a_jour_*.sql`, dans l'ordre).
2. ~~Poivre des codes dans Vault (`zaya_pin_pepper`)~~ : créé par `mise_a_jour_0066_0071.sql`.
3. ~~Fonction Edge `pin-login` et secret `PIN_LOGIN_SECRET`~~ : déployés ; `pin_login_enabled = true`.
4. ~~Code 6236 pour les comptes existants (préproduction)~~ : 142 comptes, changement imposé à la connexion.
5. À faire : durée du code SMS à 300 s (Authentication > Providers > Phone > OTP expiry) pour le « code oublié ».
6. À faire : compte 627843030 (aucun compte avec ce numéro) : à créer en s'inscrivant dans l'application ou depuis
   Authentication > Users > Add user (numéro confirmé), puis `select admin_set_member_pin(id, '6236') from auth.users
   where phone = '224627843030';` (la clé de service n'est pas accessible à l'assistant).
7. Fixer les montants de récompense (D8, D10, D11) dans `app_config` quand le propriétaire les aura décidés.
8. Fleurs et médias (0073, 0075) : appliquer les migrations au projet visé avant d'activer les options ; les pièces jointes restent invisibles au destinataire jusqu'à validation modérateur.
9. Boutique cadeaux (0076) : migration préparée pour désactiver aussi le catalogue, les envois et l'ajout d'articles côté serveur ; aucune donnée financière passée n'est effacée. Non appliquée.

### Mise à jour du 29/11/2026 — Notifications et Explorer « Pour toi »

| Bloc | Statut | Preuve | Reste à faire |
|---|---|---|---|
| Rappel de notifications désactivées | Préparé localement | Infobox localisée sur l'écran Notifications ; demande système puis ouverture des réglages si nécessaire | Vérifier sur Android après installation |
| Explorer > Pour toi | En cours | Listes reliées aux RPC Supabase ; profils à complimenter en liste verticale ; « Près de toi » compare les villes sans tenir compte de la casse/accents ; fiche profil en fondu/zoom doux ; enregistrement des visites attendu avant le rechargement ; le bloc Visiteurs Premium reste visible même sans visite | Build et affichage sur téléphone à faire ; migrations précédentes du projet distant à confirmer |
| Nouveaux membres et système | Préparé localement | Badge « Vient de s'inscrire », durée réglable par `app_config.new_member_badge_days` (7 jours par défaut) ; carte Boost et annonces via les réglages publicitaires existants | Campagnes et durée réelles dépendent de la configuration serveur |

| APK réelle installée sur le téléphone | Vérifié | Version 0.1.17+20 compilée avec `env.staging.json` (projet Supabase `wocgmmwwopzrgleeevof`), installée par ADB et démarrée | Projet documenté comme préproduction ; la réinitialisation des interactions reste à exécuter |
| Barre système et actions du compte | Préparé dans l'APK 0.1.17+20 | Navigation Android masquée sur l'accueil et pendant le chargement d'une session existante ; réaffichée sur connexion/inscription | Contrôle visuel manuel à effectuer sur le téléphone |
| Migrations 0072-0085 | Confirmées par le propriétaire | Requête SQL de vérification renvoie `true` pour les quatre paquets | Pas de vérification indépendante depuis cette session |
| Préférences et routage des notifications (0087) | Préparé localement | Réglages push par type, vérifiés côté Edge, compteur non lu pour badge Android, destinations internes des notifications | Migration 0087 à appliquer, fonction Edge à déployer, APK à compiler et notification réelle à vérifier |
| Remise à zéro des interactions de 620000001 et 620000002 | Non exécutée | Script transactionnel préparé : conserve les comptes et l'historique financier, efface likes, swipes, visites, matchs et messages | À lancer après connexion au SQL Editor du projet de préproduction |

### Mise à jour du 29/11/2026 — Modération des photos, Communauté et annonces

| Bloc | Migration / code | État | Reste à faire |
|---|---|---|---|
| Communauté non vide de catégories | 0088 | Active la Communauté de préproduction et initialise les 8 espaces de discussion ; aucun faux post n'est créé | Appliquer la migration ; les publications apparaîtront quand les membres publieront |
| Validation des photos par l'équipe | 0089 | Nouveaux envois forcés en attente ; anciennes photos repassées en attente ; file de revue dans Réglages, avec approbation/refus côté serveur et motif/audit | Appliquer la migration puis valider les photos avant leur retour dans les profils |
| Annonces Événements et Mariage | 0090 | Emplacements directs et AdMob connectés à `my_ad_settings` ; paramètres serveur : événements tous les 6 éléments, Mariage après 10 profils passés | Appliquer la migration et créer/activer des campagnes dans la régie ; sans campagne ou identifiant AdMob, aucune annonce ne s'affiche |

### Correctif du 29/11/2026 - Explorer / Pour toi

| Bloc | Changement | Vérification / reste |
|---|---|---|
| Envoyer un compliment | Au plus 5 profils issus du fil de découverte admissible ; lignes compactes avec photo carrée ; bouton et confirmation libellés « Envoyer » | APK 0.1.21+24 à compiler et installer ; l'envoi reste soumis aux critères et à la validation serveur |
| Près de toi | RPC `discovery_feed_nearby` cherche dans la même commune tout en conservant les filtres réciproques, les préférences Premium et les exclusions de sécurité | Migration 0091 à appliquer au projet lié ; avant cela l'application utilise un repli sur le fil limité |
| Likes reçus | Photos des profils en carrés ; identités affichées selon la règle Premium existante | Vérifier les likes avec un compte qui en a réellement reçu ; l'absence de likes ne crée pas de profils fictifs |
| Visites et Communauté vides | État vide avec action de réessai ; historique enregistré quand une fiche est consultée ; aucune visite ni publication fictive | L'historique dépend des RPC 0080/0084, des réglages de discrétion et des profils encore publiquement visibles ; les catégories Communauté nécessitent 0088 |
| Largeur Explorer / Événements | Blocs étendus au bord de l'écran ; titres gardent une marge de lecture | Inclus dans l'APK 0.1.21+24 |

### Correctif urgent — likes, intentions et visibilité des profils

| Bloc | Changement | Vérification / reste |
|---|---|---|
| Likes reçus | Le chargement du compteur ne masque plus les erreurs derrière une ancienne valeur locale ; la migration 0092 empêche la création de nouveaux likes depuis un compte qui ne serait pas visible au destinataire | Appliquer `mise_a_jour_0092_0092.sql` ; les likes existants restent soumis à la règle de visibilité et de blocage |
| Intentions de mariage | La sauvegarde vérifie qu'une ligne du profil a bien été modifiée ; le rafraîchissement de session ne transforme plus une sauvegarde réussie en erreur affichée | La migration 0086 doit être présente sur Supabase ; APK 0.1.22+25 à compiler |
| Avantages de la vérification | Écran de validation : explique visibilité auprès de profils compatibles, réception de likes, badge et revue des photos ; rappelle que l'identité des likes reçus dépend de Premium | Validation réelle du compte 620000002 non exécutée : examen des photos et accès modérateur nécessaires |
| Diagnostic 620000001 / 620000002 | Script SQL en lecture seule expose compatibilité des filtres, visibilité, interactions antérieures et likes réellement affichables | À exécuter dans SQL Editor du projet de préproduction ; la ville identique seule ne garantit pas l'éligibilité |

### Ajout — selfie en direct et validation du profil

| Bloc | Changement | État / reste |
|---|---|---|
| Selfie de vérification | Capture uniquement par caméra avant dans l'application ; cercle de cadrage, détection locale d'un visage, consigne aléatoire de clignement ou mouvement de tête ; aucune image de caméra en direct n'est envoyée | APK 0.1.24+27 compilée et installée sur Android ; parcours selfie à vérifier manuellement sur téléphone ; cette présence basique ne remplace pas une solution anti-usurpation certifiée ; revue manuelle maintenue (B2) |
| Notification de validation | À la transition du statut vers `approved`, notification dans l'historique et push « Profil vérifié » ; nouvelle préférence de notification et ouverture de l'écran de vérification au toucher | Migration 0093 à appliquer au Supabase lié ; fonction `push-dispatch` à redéployer pour émettre la notification système |
| Validation du compte 620000002 | Aucune approbation automatique ni validation sans examen des photos | Non exécutée : une personne autorisée doit examiner les photos et statuer dans l'outil d'administration |

### Correctif sécurité, communauté et écrans d'accueil — 29/11/2026

| Bloc | Changement / critère d'acceptation | État / reste |
|---|---|---|
| Sessions et appareils | Le membre consulte ses sessions Supabase, identifie le fabricant/modèle lisible et peut révoquer les autres sessions. À l'ouverture de cet écran, le téléphone demande une position ponctuelle ; ZAYA conserve uniquement la ville, jamais les coordonnées, et ne suit pas la position en arrière-plan. Le service de géocodage de la plateforme peut traiter brièvement la position. Les sessions anciennes sont signalées comme telles tant que l'appareil ne s'est pas enregistré. | Migration 0096 préparée ; à appliquer sur le projet lié. Le GPS et le géocodage dépendent des autorisations et services disponibles sur le téléphone. |
| Communauté | Le fil montre les catégories actives, les publications réellement présentes, et un état vide avec action quand les membres n'ont pas encore publié. Aucune publication fictive n'est ajoutée. | Pour les catégories seules, appliquer `mise_a_jour_0088_0088.sql`. Le bundle 0088–0090 comprend aussi la remise en attente des photos existantes (0089). |
| Documents juridiques | CGU, confidentialité et règles communautaires ont chacun une proposition française structurée, les informations inconnues restent en champs à compléter, le statut v0 est visible dans l'écran. | Migration 0095 préparée ; les textes doivent être complétés et relus juridiquement avant toute publication définitive. |
| Démarrage | Logo Zaya agrandi sur l'accueil et le chargement ; « Powered by Nexa Group » apparaît au bas du chargement avec la barre de navigation Android masquée. | APK 0.1.26+30 compilé, installé et lancé sur Android ; version 30 confirmée dans le gestionnaire de paquets. |
| Intentions et sections Explorer | Titre raccourci en « Projet mariage », carte légèrement plus haute, libellé inclusif « Prêt(e)s » ; cartes de profils et rangée des likes reçus raccourcies. | APK 0.1.26+30 installée ; tailles variables selon l'écran, vérification visuelle détaillée restante. |
| Selfie de vérification | Cadrage caméra avec proportions conservées, aperçu non étiré, boutons Reprendre / Utiliser ce selfie contrastés, instruction blanche sur fond sombre. L'envoi distingue consentement, dépôt du fichier, réseau et enregistrement de la demande ; les erreurs Storage affichent leur code et sa cause probable. | APK 0.1.26+30 installée. Les journaux Storage du 29/11/2026 ont identifié un appel interdit à cfg_bool depuis une autre policy Storage. Migration 0098 appliquée ; essai complet du selfie à refaire sur le téléphone. |
| Migration photos | Fichier généré séparément `mise_a_jour_0089_0089.sql`; les photos existantes passent en attente, les nouvelles restent modérées avant publication. | À exécuter seulement si cette remise en revue est souhaitée ; le fichier 0088 seul active uniquement les espaces Communauté. |
| Appareils et ville | `mise_a_jour_0096_0096.sql` crée l'enregistrement privé modèle/ville par session, purge les lignes de sessions expirées au prochain enregistrement et remplace l'agent Dart/IP par des informations lisibles. | En attente d'application sur Supabase ; la ville ne sera renseignée pour une session qu'après ouverture de l'écran Appareils sur ce téléphone et accord GPS. |
| Dépôt des selfies | `mise_a_jour_0097_0097.sql` assure l'existence du bucket privé `verification`, n'autorise que l'envoi JPEG par un membre connecté dans son propre dossier et impose une limite de 10 Mio. | Bucket et policy confirmés sur le projet lié le 29/11/2026 ; la policy était correcte mais une autre policy provoquait le 403. |
| Correctif 403 Storage | mise_a_jour_0098_0098.sql déplace la lecture de chat_media_enabled dans la fonction serveur déjà autorisée et limite l’évaluation de la policy au bucket chat-media. L’accès direct à cfg_bool reste interdit aux membres. | Migration appliquée sur le projet lié le 29/11/2026 via Supabase CLI. Le dépôt réel du selfie reste à confirmer par un nouvel essai dans l’application. |

### Contrôle obligatoire à l'inscription et aperçu temporaire — 29/11/2026

| Bloc | Changement | État / reste |
|---|---|---|
| Contrôle de présence | L'inscription exige le contrôle caméra local et un consentement explicite ; aucune photo/vidéo/mesure biométrique n'est envoyée. Le test n'affirme pas l'identité civile ni une résistance certifiée aux faux visages. | Migration 0099 appliquée à `zaya-production` ; vérification distante : colonne et RPC présentes. |
| Revue des photos | Le membre reçoit un aperçu en lecture seule ; ses photos restent invisibles aux autres jusqu'à l'approbation. Les likes, fleurs, messages, publications, médias et réservations sont refusés côté serveur jusqu'à la validation complète. | 11 triggers de garde confirmés sur Supabase ; aucun ancien profil approuvé sans horodatage de présence. |
| Fin du délai d'une heure | À la fin de l'aperçu d'une heure, l'accès reste en lecture seule jusqu'à décision de la modération. | Le verrou serveur reste actif après l'heure ; le compte n'est jamais marqué « vérifié » automatiquement. |
| APK réelle | Release 0.1.27+31 configurée sur Supabase, compilée, installée et lancée sur le téléphone connecté. | Vérifié par ADB ; signature debug du projet, usage direct sur ce téléphone. Tests automatisés non exécutés ; essai manuel caméra/photo encore à faire. |
| Analyse Flutter | `flutter analyze` lancé ; aucune erreur ni avertissement, mais l'outil signale 95 remarques de niveau info préexistantes. La compilation release passe. | Les tests Flutter n'ont pas été exécutés. |

### Retrait de Communauté, Zaya Destiny/Magic et console admin — 29/11/2026

| Bloc | Changement | État / reste |
|---|---|---|
| Communauté | L’onglet et ses anciens liens de notification ouvrent Destiny ; l’accès membre est désactivé par `community_enabled = false` et les RPC de publication/lecture sont révoquées. L’historique est conservé. | Migration 0100 appliquée et vérifiée sur `zaya-production`; aucune publication ni donnée historique n’a été effacée. |
| Zaya Destiny | Remplace Communauté dans la navigation. Recommandations issues du fil éligible Supabase, limitées à cinq profils ; filtres explicites (commune, projet de mariage à court terme, intérêts) et raisons lisibles, sans critères sensibles. | Branché au RPC `destiny_recommendations`; poids et limite réglables dans la console admin. |
| Magic | Le membre peut saisir une demande ou utiliser la dictée du système après avoir appuyé sur le micro. ZAYA ne stocke aucun enregistrement vocal. | `speech_to_text` intégré ; le fonctionnement dépend du service de reconnaissance vocale configuré sur le téléphone. |
| Console admin | Projet web authentifié par SMS, avec revue photo, événements gratuits et promos, notifications système, drapeaux Destiny/Magic/Fleurs et poids de recommandation. Les droits sont vérifiés par les RPC Supabase. | `npm run build` réussi avec URL Supabase et clé publishable ; la console s’exécute localement. Aucun hébergement public n’a été configuré. Paiements événementiels et Boost restent désactivés tant que leurs règles et prestataires ne sont pas choisis. |
| APK 0.1.28+32 | Release connectée au projet Supabase via `SUPABASE_URL` et `SUPABASE_PUBLISHABLE_KEY`, puis installée et ouverte sur le téléphone `RFCT202S9PT`. | Vérification du nom/code de version par ADB ; tests automatisés non exécutés. |
| Vérifications | `flutter build apk --release` et `npm run build` réussis. `flutter analyze` n’a signalé aucune erreur Dart après correction, mais présente encore des remarques de niveau info. | Parcours visuels et tests Flutter non exécutés. |

### Console admin : recherche, modération groupée, tableau de bord et assistant — 29/11/2026

| Bloc | Changement | État / reste |
|---|---|---|
| Compte 620000002 | Recherché par le numéro dans Supabase : compte « Mari », profil actif, vérification en attente, 3 photos en attente et aucune photo approuvée. La migration 0102 ajoute la recherche par numéro sans renvoyer le numéro en clair. | Migration 0102 appliquée sur le projet Supabase lié ; lecture seule distante confirme les 3 photos en attente. La recherche côté interface est à publier avec la console web. |
| Revue photo | Liste groupée par membre, filtre par nom / numéro / ID, cases individuelles ou par membre, approbation et refus groupés atomiques ; chaque photo garde son audit serveur et un refus exige un motif. | Test ciblé de recherche, droits membre/modérateur, validation groupée et atomicité réussi dans PGlite. |
| Tableau de bord | Interface violet/verre dépoli inspirée de la maquette, logo ZAYA blanc, indicateurs agrégés (inscriptions, matches, visites, modération, événements, notifications et campagnes) ; aucun graphique de religion ou d’origine. | `npm run build` réussi avant l’ajout du RPC métriques 0103 ; à reconstruire après application de 0103. Aucun hébergement public n’est configuré. |
| Assistant ZAYA | Edge Function réservée aux rôles admin ; analyse des indicateurs agrégés, rédaction de brouillons promo / notification, données personnelles filtrées et validation humaine obligatoire. | Code local préparé. Réglages de fournisseur et budget à confirmer (C31). Aucun secret IA fourni : aucun appel ni coût tant que `OPENAI_API_KEY` et `OPENAI_MODEL` ne sont pas définis dans les secrets Edge Supabase. |
| Vérification SQL | Les deux nouveaux tests admin dédiés passent. | `npm test` complet reste en échec sur les tests historiques avant les tests suivants, notamment les préconditions PROFILE_NOT_READY ; cette suite doit être réparée séparément. |


### Administration du code de connexion ? 29/11/2026

| Bloc | Changement | Etat / reste |
|---|---|---|
| Changement impose du PIN | L'administrateur peut obliger un membre actif a choisir un nouveau code a sa prochaine connexion. Le PIN reste secret ; l'action exige un motif, controle le role cote serveur et est inscrite au journal d'audit. Le membre doit encore connaitre son code actuel ; en cas d'oubli, la recuperation reste le parcours SMS OTP defini en D18. | Migration 0104 et bouton console prepares. Deploiement Supabase et verifications a confirmer. |

### Paiement des billets Djomy sandbox — 30/11/2026

| Bloc | Changement / critère d'acceptation | État / reste |
|---|---|---|
| Démarrage du paiement | Un membre éligible crée une commande serveur ; tarif, promo, places et profil sont revérifiés côté serveur. Le téléphone ouvre le portail Djomy sandbox. | Migration 0112 et fonctions Edge préparées. Aucune clé marchande n'est présente dans le dépôt ou l'APK. |
| Confirmation du billet | Seul un webhook Djomy authentifié par HMAC, avec référence, statut, montant et devise conformes, peut marquer le billet payé. Les doublons sont idempotents et les échecs libèrent les places. | À configurer sur Supabase/Djomy et à valider avec une transaction sandbox. |
| Activation des achats | Activation limitée à Djomy sandbox et aux billets d'événements. Le endpoint est codé en sandbox; aucun parcours Premium/Boost ni URL Djomy live n'est activé. | L'utilisateur confirme que le compte est en démo. À déployer sur le projet Supabase relié; aucun vrai paiement ne doit être possible via ce code. |
| Vérifications | Analyse Flutter, compilation APK, déploiement des migrations/fonctions et test bout en bout sur sandbox. | Non vérifié à ce stade. |

### Paiement Djomy sandbox sécurisé et mis en ligne — 01/12/2026

| Bloc | Changement / critère d'acceptation | État |
|---|---|---|
| Liaison de transaction | Un billet n'est payé que si la transaction Djomy est celle créée par le serveur pour cette commande (enregistrée de serveur à serveur, une seule par commande). Une autre transaction, même réussie, est refusée. | Vérifié (tests `npm run test:djomy`, 24/24). |
| Double confirmation | Le webhook signé (HMAC `v1:` sur le corps brut, comparaison à temps constant, corps ≤ 64 Ko) ne suffit plus : un `payment.success` n'est accepté qu'après relecture du statut chez Djomy (`GET /v1/payments/{id}/status`). Montant payé ≥ total et devise GNF exigés. | Règles SQL vérifiées par tests ; échange réel avec Djomy **non vérifié** (attend les identifiants sandbox). |
| Vérification à la demande | Au retour du portail ou par « Vérifier le paiement », le serveur relit Djomy avec la transaction liée (jamais une valeur du téléphone). Propriétaire seul, 1 vérification / 5 s, 60 max par commande. Le billet est confirmé même si le webhook n'arrive pas. | Vérifié par tests et par appel réel avec un compte d'essai (référence invalide 400, inconnue 409). |
| Expiration et paiement tardif | Une commande en attente garde ses places `event_payment_pending_minutes` (30) puis expire. Payée après expiration : reprise s'il reste des places, sinon anomalie « remboursement à traiter ». | Vérifié (tests). |
| Anti-abus | `event_payment_max_pending_per_user` (3), `event_payment_max_orders_per_hour` (10), un seul code promo en attente par membre et par événement, créations sérialisées par membre. Interrupteur général `event_ticket_payments_enabled`. | Vérifié (tests). |
| Journal | `event_payment_verifications` append-only ; anomalies (montant, devise, transaction, paiement après annulation) lisibles par super_admin / admin / finance via `admin_event_payment_anomalies`. | Vérifié (tests). L'écran de console n'existe pas encore. |
| Mise en ligne | Migrations 0112 + 0117 appliquées sur `wocgmmwwopzrgleeevof` (fichier `deploy/mise_a_jour_0112_0117.sql`, essayé deux fois sur une base simulée). Fonctions `djomy-event-payment` (JWT exigé), `djomy-webhook` et `djomy-return` (sans JWT, signature/texte seul) déployées. Événement « Essai paiement Djomy (sandbox) » publié (10 000 GNF, 50 places, 31/12/2026). | Vérifié par lecture distante et appels réels (webhook et achat répondent 503 tant que les secrets manquent). |
| Application | Fiche d'achat : le bouton « Appliquer » du code promo recevait du thème une largeur infinie et faisait échouer la mise en page de la fiche (bug antérieur) — corrigé. Mention « Mode essai Djomy (sandbox) », messages d'erreur traduits (FR/EN), vérification serveur au retour du portail, statut « expiré » géré. | Vérifié par capture d'aperçu (test widget local) et `flutter analyze` sans erreur. Parcours réel sur téléphone **non vérifié**. |
| Clés sandbox | Secrets `DJOMY_CLIENT_ID` / `DJOMY_CLIENT_SECRET` posés sur Supabase le 01/12/2026 (fournis par le propriétaire, jamais dans Git ni dans l'APK). Appel direct à la sandbox : authentification 200 (jeton valable 1 h), paiement portail créé (numéro payeur `00224…` accepté, `redirectUrl` sur `sandbox.djomy.africa`), statut lu (`status`, `paidAmount`, `currency` = GNF, `merchantPaymentReference`). Chaîne complète via la fonction en ligne avec 224620000001 : commande créée, transaction liée, statut relu chez Djomy (CREATED). | Vérifié. |
| Reste à faire | Paiement sandbox mené jusqu'au bout (compte 620000002, commande ZE-9C8A89B20D7A422F) ; déclarer le webhook `…/functions/v1/djomy-webhook` dans l'espace Djomy ; régénérer le secret Djomy avant toute production (il a transité par la conversation). Premium/Boost restent fermés. | En cours. |

### Achat Premium par Djomy sandbox — 02/12/2026

Demande du propriétaire (« active les boutons payer », confirmé par « ok » pour Premium). Le Boost reste fermé : aucun effet de visibilité n’existe encore côté serveur et sa durée n’est pas décidée (C27).

| Bloc | Changement / critère d’acceptation | État |
|---|---|---|
| Serveur (0119) | Commande calculée depuis `premium_plans` (prix et durée), transaction Djomy liée une seule fois (`transactions.provider_ref`), Premium accordé seulement si Djomy confirme SUCCESS pour cette transaction, montant ≥ prix, devise GNF. Socle existant réutilisé : `transactions` + `transaction_events`, `premium_grants` (source purchase) + `premium_events`. Un Premium actif est prolongé à partir de sa fin ; remboursement signé = période révoquée ; expiration 30 min ; mêmes limites anti-abus. Interrupteur `premium_payments_enabled`. | Vérifié (tests `npm run test:djomy`, 32/32). Appliqué sur `wocgmmwwopzrgleeevof`. |
| Fonctions | `djomy-premium-payment` (achat + vérification, JWT exigé) ; le webhook oriente les références `ZP-` vers Premium et `ZE-` vers les billets ; page de retour commune. | Déployées. Appel réel avec 224620000002 : formule inconnue refusée (409), paiement Djomy créé (portail sandbox), statut relu (en attente). |
| Application | Bouton « Continuer » de l’écran Premium : lance le paiement Djomy, vérifie au retour (bouton « Vérifier le paiement »), recharge le profil et affiche la confirmation. Mention « mode essai ». En démo ou interrupteur coupé : explication inchangée. | `flutter analyze` sans erreur. Parcours réel sur téléphone **non vérifié**. |

### Achat Boost par Djomy sandbox — 02/12/2026

Demande du propriétaire (« active le bouton boost aussi, paiement par essai sandbox »), transmise par la session design.

| Bloc | Changement / critère d’acceptation | État |
|---|---|---|
| Serveur (0122) | Prix lu dans `app_config.boost_offer_price_gnf`, durée `boost_duration_minutes` (**60 min, PROVISOIRE**, C27) figée sur la commande ; Boost (`profile_boosts`) activé seulement après confirmation Djomy de la transaction liée (montant ≥ prix, GNF) ; un Boost en cours est prolongé ; remboursement = Boost révoqué ; profil non publiable refusé ; interrupteur `boost_payments_enabled`. Les fonctions de paiement Premium servent aussi au Boost (références `ZB-`). | Vérifié (tests `npm run test:djomy`, 37/37). Appliqué sur `wocgmmwwopzrgleeevof`. |
| Effet | `discovery_feed` et `discovery_feed_nearby` trient les profils boostés en premier ; toutes les conditions (filtres réciproques, blocages, incognito, historique) sont reprises à l’identique de 0052 / 0091 (seul l’ORDER BY change). Version en ligne vérifiée identique avant remplacement (empreinte md5). | Vérifié (tests : boosté en tête, blocage plus fort que le Boost). |
| Application | Fenêtre Boost : bouton turquoise « Payer X FG » (profil vérifié), mention mode essai, « Vérifier le paiement » au retour du portail, confirmation dans la fenêtre. Interrupteur coupé ou démo : « Compris » et bandeau inchangés. | `flutter analyze` sans erreur. Appel réel : commande Boost créée (portail sandbox), statut relu. Parcours téléphone **non vérifié**. |

### Crédits par Djomy sandbox et données de test Djomy — 02/12/2026

Décisions du propriétaire (02/12/2026) : packs 1 crédit = 5 000 GNF ; 5 crédits = 22 500 GNF (mis en avant, prix barré 25 000) ; 10 crédits = 40 000 GNF (prix barré 50 000) ; un Boost coûte 1 crédit ; crédits réservés au Boost pour l’instant. Écran « Rechargez vos crédits » fait par la session design.

| Bloc | Changement / critère d’acceptation | État |
|---|---|---|
| Serveur (0124) | Packs administrables `credit_packs` ; registre append-only `credit_ledger` (solde = somme) ; `credit_store()` (contrat partagé avec l’écran) ; achat `ZC-` par le même circuit Djomy protégé (crédits figés sur la commande, ajoutés seulement après confirmation Djomy, une seule fois) ; `spend_credits('boost')` sous verrou, sans découvert ; remboursement = crédits retirés ; `profile_boosts.source` = purchase ou credits. | Vérifié (tests `npm run test:djomy`, 42/42). Appliqué sur `wocgmmwwopzrgleeevof` ; appel réel : boutique (3 packs), dépense sans crédit refusée, achat pack créé chez Djomy. |
| Application (données) | `creditStore()`, `startCreditPayment(pack)`, `spendCredits('boost')`, `activeBoostEndsAt()` (indicateur « Boost actif »). | `flutter analyze` sans erreur. Écran : session design. |
| Données de test Djomy | Fournies par le support Djomy : carte 2303779999000275 (succès), 2303779999000408 (succès avec 3DS) ; PayCard 537417414 / OTP 0000 et Soutra 622356781 / PIN 1111 (≤ 10 000 GNF) ; **Orange Money échoue toujours en sandbox**. Les vrais numéros MTN et vraies cartes échouent aussi en sandbox. | Paiement réussi de bout en bout **non encore vérifié**. |
| Webhook | Signature réelle Djomy `v2:` (ou `v1:`) + HMAC-SHA256 du corps avec le secret marchand : acceptée en ligne. Notification carte avec référence opérateur : la transaction liée à la commande est relue chez Djomy. | Vérifié en ligne (journaux : signatures valides, échecs appliqués). |

### Sonneries ZAYA ? 30/11/2026

| Bloc | Changement | V?rification / reste |
|---|---|---|
| Sons fournis | Les 6 WAV `zaya_call`, `zaya_like`, `zaya_match`, `zaya_message`, `zaya_send`, `zaya_visit` sont embarqu?s ; ils sont courts (0,38 ? 1,95 s), PCM 48 kHz / 16 bits st?r?o. | Ressources Android et asset Flutter pr?sents. |
| Notifications Android | Canaux distincts avec son personnalis? : appel, like/fleur, match, message, visite ; le canal de repli reprend le son message. Le signal d'appel est accept? par le client natif s'il est ?mis. | Compilation/analyse en cours ; essai sonore r?el non v?rifi?. Les notifications d'appel entrantes ne sont pas ?mises par le backend actuel. |
| Sons en cours d'utilisation | Retour sonore `zaya_send` apr?s l'envoi r?ussi d'un message, d'un m?dia, d'une note vocale, d'un autocollant ou d'une position ; `zaya_call` au lancement d'un appel. | D?pend du volume/mode silencieux et des r?glages Android. |
| Confidentialit? | Les notifications restent priv?es sur l'?cran verrouill? ; l'utilisateur peut r?gler s?par?ment le son de chaque canal dans Android. | Les canaux Android ont de nouveaux identifiants pour appliquer les sons malgr? les anciens canaux d?j? cr??s. |

### Lot Explorer et avantages Premium — 01/12/2026

- Critères : les rubriques de Pour toi sont alignées sur la même marge ; profils récemment vus et nouveaux membres ouvrent leur profil ; les nouveaux membres portent leur badge ; les recommandations de compliments restent limitées aux profils déjà aimés ; les profils disponibles gardent leur cadenas pour les comptes non Premium ; les likes reçus restent dans Messages / Nouveaux matchs.
- Page Premium : groupes de cartes pour personnaliser la recherche, gagner en visibilité et consulter les visites ; chaque carte ouvre l'écran correspondant ; le comparatif reste replié ; aucun tarif ni achat n'est inventé.
- Design : hiérarchie et cartes illustrées inspirées de conventions mobiles générales, avec les couleurs, textes et icônes ZAYA.
- Vérifié : APK release 0.1.33+37 compilé, installé et lancé sur le téléphone connecté (ADB).
- Non vérifié : tests automatisés et parcours visuels manuels.

### Correctifs Pour toi : chargement, défilement et orientation — 01/12/2026

- Critères : l’application reste en portrait ; les titres des rubriques sont réduits ; le fil Pour toi défile verticalement et garde sa position ; les rubriques de profils n’apparaissent que si elles ont des résultats ; la liste des profils consultés est rechargée au retour dans Explorer et les visites depuis Mariage sont enregistrées sans interrompre la navigation.
- Vérifié : APK release 0.1.34+38 compilé, installé et lancé sur le téléphone connecté (ADB).
- Non vérifié : parcours visuel manuel et tests automatisés ; aucun test n’a été lancé.

### Visites de profil et notifications Android — 01/12/2026

- Cause des visites : la fonction `my_profile_visitors` comparait l’énumération `verification_status` à `verified`, valeur inexistante ; la valeur correcte est `approved`.
- Vérifié côté Supabase : migration 0115 appliquée au projet lié `wocgmmwwopzrgleeevof` ; la définition distante ne contient plus `verified` et contient `approved`.
- Interface : le détail de l’erreur des visites est affiché avec un code serveur éventuel ; le bouton de nouvelle tentative attend la fin du chargement.
- Notifications : retrait des sons personnalisés ZAYA en lecture et à l’envoi ; canaux Android de haute priorité avec le son système par défaut et de nouveaux identifiants pour remplacer les anciens canaux enregistrés.
- Push backend : fonction `push-dispatch` redéployée sur Supabase, version 11 active ; notifications de compliments incluses.
- Vérifié : APK release 0.1.35+39 compilé, installé et lancé sur le téléphone connecté (ADB) ; permission de notification autorisée et canaux Android v2 créés en importance haute avec le son système.
- Non vérifié : livraison réelle d’une notification push et apparition visuelle de la bannière ; tests automatisés non lancés.

### Diagnostic des notifications push — 01/12/2026

- Cause serveur vérifiée dans les journaux Supabase : les webhooks atteignent `push-dispatch`, mais l'envoi s'arrête en erreur 502 car `FIREBASE_SERVICE_ACCOUNT_JSON` ne contient pas `client_email`, `private_key` et `project_id`. Le `google-services.json` Android ne permet pas d'envoyer des push serveur.
- La base a bien le trigger de push et le Vault contient les deux noms de configuration attendus. Quatre jetons existent globalement, mais le compte identifié dans la dernière connexion Android consultée n'a pas de jeton enregistré.
- Correctif local : resynchronisation FCM à chaque ouverture de session et reprise de l'application ; validation du compte de service plus explicite ; un jeton n'est supprimé que quand FCM confirme `UNREGISTERED`.
- ~~Reste bloquant : fournir le fichier JSON du compte de service Firebase Admin…~~ **Résolu le 02/12/2026** : le secret Edge `FIREBASE_SERVICE_ACCOUNT_JSON` contient la bonne clé du projet `zaya-55b84`. Vérifié le 08/12/2026 (FCM accepte les envois). Voir `ERREURS_CONNUES.md` §1. Ne jamais mettre la clé privée dans le chat ni dans Git.
- Vérifié : fonction Supabase `push-dispatch` version 12 active ; APK `0.1.36+40` compilée, installée et ouverte sur le téléphone ; permission Android autorisée ; quatre jetons Android inscrits dans la base, dont un actualisé dans les dix minutes après le lancement.
- Non vérifié / bloqué : réception réelle, bannière sur écran verrouillé et son, car le secret de compte de service est encore invalide. Aucun test automatisé n'a été lancé.

### Notifications avec photo et appels entrants (0118) — 01/12/2026

| Bloc | Changement | Vérification / reste |
|---|---|---|
| Cause « ni fenêtre ni son » (diagnostic d'avant le 02/12) | À l'origine, le secret contenait le `google-services.json` au lieu de la clé du compte de service (503). | **Résolu** : la bonne clé a été posée le 02/12/2026. Vérifié le 08/12/2026 : FCM accepte les envois (`{"sent":N}`). Si rien n'apparaît sur le téléphone, la cause est côté appareil (autorisation, son du canal, jeton à réenregistrer), pas la clé — voir `ERREURS_CONNUES.md` §1. |
| Centre de notifications | Rond à gauche de chaque ligne : photo principale de la personne avec un petit badge du type (match, message, compliment, appel ; visite pour un membre Premium), sinon pictogramme du type sur un rond coloré. Les likes restent anonymes. | Vérifié : tests SQL (0118) et widget, capture d'aperçu. |
| Annonces ZAYA | `my_notifications` renvoie de nouveau les annonces de l'équipe (retirées par erreur par 0105 : le fil officiel ZAYA était vide). | Vérifié en ligne (3 annonces revenues pour le compte d'essai). |
| Alerte Android | Photo ronde de la personne (lien signé 10 min joint par `push-dispatch`) ou pictogramme du type sur rond rose ; titres pour visite et Premium ; `android.app.Person` protégé pour Android 7-8. | Compilation à confirmer avec l'APK ; affichage réel sur le téléphone **non vérifié** (la clé Firebase, elle, fonctionne depuis le 02/12 — voir `ERREURS_CONNUES.md` §1). |
| Appels entrants | Table `call_invites` et fonctions `start_call`, `call_details`, `answer_call`, `end_call` (match actif, deux profils vérifiés, blocage, `calls_enabled`, fréquence `calls_per_10_minutes`, sonnerie `call_ring_seconds`). Push « call » : alerte plein écran, sonnerie du téléphone en boucle, boutons Répondre / Refuser ; « call_update » arrête la sonnerie. Écran d'appel entrant dans l'application ; l'appelant voit « Ça sonne… », « Appel refusé », « Pas de réponse ». Appel manqué ou reçu inscrit dans le centre de notifications. | Vérifié : 12 tests SQL, tests widget, migration appliquée en ligne, `push-dispatch` v13 déployée. |
| Activation des appels (02/12/2026) | Projet LiveKit Cloud créé par le propriétaire ; `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` posés dans les secrets Supabase (clé validée auprès de LiveKit par un appel `ListRooms`), `calls_enabled = true` (0113 appliquée), `livekit-token` déployée et lisant les clés (répond « non autorisé » à un visiteur anonyme au lieu de « non configuré »). Refus depuis l'alerte quand l'application est fermée : transmis au serveur à la prochaine ouverture. | Vérifié côté serveur. Appel réel entre deux téléphones **non vérifié** ; la sonnerie application fermée reste à essayer sur appareil (le secret Firebase est valide — voir `ERREURS_CONNUES.md` §1). |

### Continuité et déblocage des appels (0125) — préparation locale

| Bloc | Changement | Vérification / reste |
|---|---|---|
| Déblocage | Chaque personne doit avoir envoyé 2 messages non retirés ; valeur publique `calls_unlock_messages_per_member`, réglable (1–20). L'interface annonce « Les appels audio et vidéo sont maintenant disponibles. » pendant 8 secondes puis masque le bandeau ; le déblocage reste actif. `start_call` applique la même règle côté serveur. | Test SQL local : verrouillage à 0, 1 et 2 messages par personne. Minuterie UI modifiée localement, pas encore testée. Migration 0125 non appliquée en préproduction. |
| Jeton LiveKit | Le jeton exige l'identifiant d'une invitation active, l'appartenance au match, deux profils vérifiés, l'activation des appels et le seuil d'échanges ; seul le destinataire après acceptation peut rejoindre. | Fonction SQL de contrôle et test local ; `livekit-token` modifiée localement, pas redéployée. |
| Appel vidéo | Bouton caméra disponible pendant l'audio ; l'activation caméra est volontaire et le serveur conserve le mode vidéo dans l'historique de l'appel. | Test SQL local de la mise à niveau audio→vidéo ; essai caméra réel non fait. |
| Fil de discussion | Les appels terminés, manqués, refusés et annulés apparaissent comme événements de conversation, avec type, résultat, heure et durée si elle est connue. | Realtime et RLS préparés par 0125 ; vérification sur téléphone à faire. |
| PiP et interruption téléphonique | Mini-fenêtre in-app, PiP Android lors de la réduction ou du passage à l'accueil ; focus audio système : pistes micro/caméra suspendues pendant l'interruption puis restauration de leur état précédent. | Code Flutter/Android local ; compilation native et essais PiP / appel cellulaire réel non vérifiés. Aucune permission de lecture de l'état téléphonique n'est demandée. |
| Faible réseau | `adaptiveStream` et `dynacast` LiveKit conservés ; l'état de reconnexion est affiché et le SDK reprend le transport quand le réseau revient. | Pas de bascule explicite de codec configurée ; qualité, débit adaptatif et reprise doivent être éprouvés sur plusieurs réseaux et téléphones. |
| Notification entrante | L'application Android a déjà l'alerte plein écran avec boutons Répondre/Refuser ; le serveur contrôle la durée de sonnerie et arrête l'alerte sur `call_update`. | Push réel bloqué tant que `FIREBASE_SERVICE_ACCOUNT_JSON` contient la mauvaise clé ; aucun secret n'a été changé. |

### Anniversaires, médias et position (0126) — préparation locale

| Bloc | Changement | Vérification / reste |
|---|---|---|
| Médias de conversation | Photos/vidéos visibles immédiatement après contrôles serveur ; le badge de vérification du profil ne bloque pas l'envoi dans un match actif. Signalement et blocage restent disponibles. | Tests PGlite dédiés réussis ; essai réel de stockage et de livraison sur deux téléphones non fait. |
| Anniversaires | Partage désactivé par défaut, visible seulement par les matchs actifs ; notification quotidienne générique et vœu prérempli ouvrant la conversation. | Tests PGlite dédiés réussis ; notification push à essayer sur appareil (clé Firebase valide — voir `ERREURS_CONNUES.md` §1). |

### Stabilisation mobile et APK connectée — 03/12/2026

- Interface : seules les langues française et anglaise sont proposées ; le suivi du téléphone reste actif par défaut. La version technique affichée est alignée sur `pubspec.yaml`.
- Explorer : le fil « Pour toi » garde son état et son contrôleur de défilement dédiés ; les trois widgets morts ont été retirés. Les tampons textuels « J’AIME » et « PASSER » n’apparaissent plus pendant un swipe ; les gestes et boutons restent actifs.
- APK : release 0.1.37+41 compilée sans mode démo, installée puis lancée sur `SM S906U1`. Elle utilise la configuration locale ignorée `env.staging.json` et pointe donc vers le projet Supabase de préproduction. APK universelle : 146,1 Mo.
- Signature : la configuration Android de release utilise encore la clé debug ; cette APK installable sur le téléphone n’est pas signée pour une publication Play Store.
- Vérifié : build release ; installation et lancement ; version Android 0.1.37 / code 41 ; `l10n_settings_test.dart` (11 tests) ; tests appels/conversations (9 tests) ; analyse ciblée l10n/Pour toi sans diagnostic.
- Non vérifié : parcours visuel de swipe sur un compte réel, livraison réelle des médias et appels sur deux téléphones. Les tests de parcours existants échouent avant d’atteindre ces écrans car ils cherchent l’ancien libellé « Créer mon profil » ; la suite SQL complète compte 207 réussites et 10 échecs préexistants.
- Supabase : migrations 0125–0127 et fonctions modifiées restent locales. Aucun `db push` ni déploiement n’a été effectué ; l’historique distant doit être réconcilié avant application.
| Position en messagerie | Action mobile retirée ; RPC serveur révoquée et désactivée. Les anciens messages restent lisibles. | Test PGlite de révocation réussi ; comportement sur téléphone non vérifié. |
| Suite de tests | Les nouveaux tests 0126 passent au sein de `npm test`. | La suite globale échoue encore sur des tests préexistants indépendants ; ne pas considérer l'ensemble SQL comme validé. |

### Correctifs mobiles demandés — 03/12/2026

- Loader : la bande de navigation Android retrouve son fond normal après la transition de sortie.
- Messagerie : les photos s'affichent dans la bulle, les vidéos s'ouvrent dans le lecteur externe ; l'aperçu utilise « Photo » ou « Vidéo », jamais le nom de fichier, et aucun message de succès intrusif n'est ajouté.
- Foyer : composeur réorganisé avec aperçu des médias et actions photo/vidéo ; nom, initiale et badge vérifié conditionnellement, sans photo d'auteur (C15).
- Informations personnelles : chargement et affichage de l'e-mail privé de `profile_contact_details`; l'authentification reste numéro de téléphone + PIN à quatre chiffres (A3/D16).
- Vérifié : `dart analyze` sans diagnostic pour le composeur ; tests `l10n_settings_test.dart` et `models_test.dart` réussis (28 tests).
- Non vérifié : test de conversation bloqué avant son scénario par l'ancien libellé d'inscription « Créer mon profil » ; affichage sur appareil, médias réels et lecture de l'e-mail en préproduction. L'asset `assets/destiny/` manque déjà au worktree ; aucun déploiement Supabase n'a été effectué.

### Filtres, inscription et chargement simplifié — 07/12/2026

- Filtres de découverte : ouverture immédiate depuis le cache local propre au compte, puis chargement parallèle des préférences et des villes depuis Supabase. Les dernières données disponibles restent consultables hors connexion ; leur modification n'est pas synchronisée avant le retour du réseau.
- Chargement de retour dans l'application : écran réduit à un indicateur circulaire centré.
- Inscription : vérification du numéro avant l'envoi du code OTP ; les numéros déjà liés à un compte sont rejetés. E-mail privé normalisé et unique côté base, avec fonction serveur dédiée. La migration 0140 et son fichier d'installation sont préparés, mais pas appliqués : les RPC doivent être installées avant que le nouveau parcours puisse fonctionner en ligne.
- Hors connexion : le cache des filtres est ajouté. Une synchronisation hors ligne générale des publications, médias, profil et actions n'est pas réalisée.
- Vérifié : génération du fichier SQL `mise_a_jour_0140_0140.sql` ; lecture statique des modifications uniquement.
- Non vérifié : compilation Flutter, analyse/tests, inscription réelle, performances sur appareil, fonctionnement hors ligne global. Aucun APK de production n'a été construit ou installé. La configuration `env.production.json`, le projet Supabase de production et une signature Android de publication ne sont pas disponibles ; la release Android utilise encore la clé debug.

### Foyer, nouvelle publication et notifications — 07/12/2026

- Foyer : le composeur reprend une présentation blanche et épurée avec avatar rond, nom, grande zone de saisie et barre d’actions média par icônes. Les choix de communauté, tags et types de publication restent absents ; le flux et ses contrôles serveur existants sont conservés.
- Notifications : les réglages incluent maintenant Compliments et Appels en français et en anglais. La migration 0141 accepte les préférences de ces deux types, ajoute leur activation par défaut et garde les anciennes versions clientes compatibles.
- Vérifié : lecture statique des changements et `git diff --check` sans erreur de contenu.
- Non vérifié : les tests Flutter/analyse sont restés bloqués pendant leur démarrage dans cet environnement ; la migration 0141 n’a pas été appliquée car `npx` ne répondait pas. L’envoi FCM réel reste à tester sur appareil ; **la clé Firebase est valide** (vérifié le 08/12/2026, FCM accepte les envois — voir `ERREURS_CONNUES.md` §1), donc cette vérification n’est plus bloquée par la configuration.

### Visibilité des membres du Foyer et comparatif Premium — 07/12/2026

- Diagnostic production en lecture seule : le Foyer est activé et `community_feed` est accessible. Trois profils sont actifs, deux ont une photo approuvée, mais le fil ne contient qu’une publication d’un seul auteur. La rangée circulaire était construite uniquement à partir des auteurs de publications contenant un média : les autres membres ne pouvaient donc pas apparaître.
- Correctif préparé : RPC `foyer_members` qui renvoie seulement les profils découvrables avec une photo approuvée publique, en appliquant blocage et incognito ; les cercles affichent ces membres et ouvrent leur profil lorsqu’ils n’ont pas de publication média. Migration 0142 et paquet SQL généré. Son application au projet production est en attente d’une autorisation explicite pour cette nouvelle migration.
- Premium : le tableau « Comparer les avantages » est affiché directement, sans liste déroulante.
- Vérifié : 24 tests ciblés modèles/notifications passent ; `node --check` et `git diff --check` passent.
- Non vérifié : la livraison de la nouvelle APK et le comportement du RPC 0142 en ligne attendent la fin du build et l’autorisation de migration, respectivement.
- Mise à jour après autorisation : migration 0142 appliquée à `zaya-production` ; RPC `foyer_members(integer)` présente et exécutable par `authenticated`. Vérification agrégée : Foyer activé, deux profils actifs avec photo approuvée publique. Le téléphone s’est déconnecté avant le redémarrage distant de l’application ; rouvrir l’app pour recharger le Foyer.

### Sondages, limites après match et visites de profil — 08/12/2026

- Foyer : création de sondages à choix unique, jusqu’à six réponses; le membre peut changer son vote avant la clôture. Les lectures et votes vérifient la visibilité du post côté serveur.
- Mariage : retrait du titre « Mariage ». Le bouton de retour au swipe et la sélection de plusieurs photos étaient déjà présents.
- Compliments : la fonction serveur refuse désormais un compliment si un match actif existe entre les deux membres.
- Visites : chaque ouverture de profil enregistre une visite séparée; chaque visite déclenche sa propre notification, même si le visiteur vient de consulter ce profil.
- Livrables : migrations 0143–0145 et paquet `mise_a_jour_0143_0145.sql` généré.
- Vérifié : migrations 0143–0145 appliquées par la suite PGlite; suite complète 208 réussis, 12 échecs déjà présents dans les scénarios Premium, publicités, permissions e-mail et autres (aucun échec spécifique aux migrations 0143–0145). Le paquet SQL et le fichier d’installation sont générés. `node --check` et `git diff --check` passent.
- Non vérifié : analyse/formatage Flutter (les commandes Dart n'ont rien affiché et sont restées bloquées au démarrage); test sur téléphone et déploiement production non faits.

### Foyer public et transitions stables — 08/12/2026

- Foyer : `community_feed` (0138) charge déjà le fil global, sans filtrage par groupe suivi; la publication garde les contrôles de sécurité et de modération serveur.
- Animations : les transitions de page n'entraînent plus les écrans latéralement; elles utilisent un fondu court. Les fiches profil n'ajoutent plus de mise à l'échelle par-dessus le Hero.
- Vérification : changements statiques seulement; analyse Flutter et vérification sur téléphone non faites.
- Réinitialisation des comptes : non exécutée. Le projet ne contient qu'une clé Supabase publique; l'outil CLI n'a pas pu s'installer depuis le registre npm. Il manque un accès Auth Admin/service_role pour identifier et conserver l'admin et supprimer les autres comptes.

### Publications anonymes et retrait des stories — 08/12/2026

- Foyer : option de publication anonyme, identité masquée par la fonction serveur `post_query`, y compris l'identifiant et le badge. L'auteur garde l'accès à modifier/supprimer son post. Fonctionne aussi avec les sondages.
- Interface : stories retirées du haut du Foyer; le fil public et le composeur restent.
- Vérifié : test SQL d'anonymat (nom, badge, identifiant) réussi; suite entière 209 réussis / 12 échecs préexistants. Build APK en cours; push GitHub et application distante des migrations en attente.

### Livraison du Foyer anonyme — 08/12/2026

- APK release 0.1.38+42 compilée avec la configuration Supabase de préproduction. Signature debug, pour installation de test seulement.
- Commit `a2c7689` et numéro de version `0cfa2a1` poussés sur `origin/lot/verification-preview`.
- Le paquet SQL 0143–0146 n’a pas été appliqué à `wocgmmwwopzrgleeevof` : la revue automatique a bloqué l’écriture, car le projet cible s’appelle `zaya-production` et l’autorisation de cette cible exacte n’était pas établie.
- Les migrations 0143–0146 sont vérifiées dans PGlite; suite complète : 209 réussis, 12 échecs sur des scénarios existants sans rapport avec cette fonctionnalité.

### Swipes Premium, historique Explorer et animations — 08/12/2026

- Swipes : migration 0147 rend les swipes Premium illimités côté serveur, tout en conservant leur journal pour l'historique. L'écran de profil affiche « ∞ »; les comptes gratuits gardent leur quota.
- Explorer : l'historique assemble maintenant les swipes et les profils consultés, même quand la première source répond avec une liste vide.
- Compliment et emojis : l'action utilise une icône étoile scintillante; les stickers déjà acceptés par le serveur ont de nouveaux mouvements.
- Notifications : les catégories existantes couvrent messages, matchs, likes, visites, Premium, vérification, anniversaires, compliments et appels. Les notifications engageantes restent sous les préférences actuelles des membres.
- À faire : anniversaire sur le profil actuellement affiché dans Mariage. Le serveur actuel ne signale les dates qu'entre matchs opt-in; il faut une fonction de vœu distincte et un chemin de notification contrôlé.
- Vérifié : `git diff --check`. `flutter analyze` et `dart format` n'ont pas rendu de résultat et ont été interrompus après attente; migrations non appliquées au serveur distant, APK non reconstruite.

### Accesso account e limite dei swipes — 08/12/2026

- Mariage: bouton de retour replace entre Passer (X) et Aimer.
- Quota Gratuit: fenêtre modale fermable avec Premium, publicité récompensée si disponible, ou attente du renouvellement après huit heures. La fermeture ne débloque pas les swipes; chaque tentative refusée rouvre la fenêtre. Le passage attend désormais l'acceptation du serveur avant de retirer la carte.
- Comptes: la session est fermée pour les statuts suspendu, banni ou supprimé; contrôle à la reprise et toutes les minutes. La migration 0148 refuse aussi la connexion PIN pour ces statuts.
- Suppression des comptes hors admin: non effectuée; absence d'accès Auth Admin/service_role pour lister les comptes et identifier l'admin à préserver. L'écriture sur `zaya-production` avait été bloquée par la revue automatique.
- Vérifié: génération du paquet SQL 0147-0148 et `git diff --check`. Analyse Flutter, tests, migration distante, compilation et installation APK non vérifiés.
