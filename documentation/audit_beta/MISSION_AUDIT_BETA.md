# Mission : audit complet, correction et préparation de ZAYA au test bêta

Mission donnée par le propriétaire le 09/12/2026 et transmise à toutes les sessions Claude par zaya-app-95.
Le texte de la mission (sections 1 à 10) est recopié tel quel plus bas. Avant, voici **la répartition du
travail entre les sessions** et **les règles communes**, pour que deux sessions ne modifient jamais les mêmes
fichiers en même temps.

---

## Répartition entre les sessions

| Session | Domaine | Sections | Rapport (fichier à elle seule) | Migrations réservées |
|---|---|---|---|---|
| **zaya-app-d5** | Supabase et sécurité : Auth, tables, RLS, fonctions `security definer`, stockage des photos, temps réel, sessions, protection des données (un membre ne lit jamais les données privées d'un autre) | 4, partie sécurité de 8 et 9 | `documentation/audit_beta/BACKEND_SECURITE.md` | 0160 à 0169 |
| **zaya-app-90** | Interface Flutter : tous les écrans, boutons, formulaires, navigation et retour, écrans qui tremblent ou se décalent, débordements, tailles d'écran, animations, images, chargements sans fin, connexion lente ou coupée, fuites mémoire côté écrans (contrôleurs, abonnements, minuteries) | 1, 2, 5, 10 C | `documentation/audit_beta/INTERFACE_PERFORMANCE.md` | 0190 à 0199 |
| **zaya-app-ba** (après sa tâche en cours) | Scénarios métier à plusieurs comptes : inscription, connexion, profil, photos, vérification, découverte et proximité, likes et quota gratuit, matchs, Premium, compliments et cadeaux, Foyer, affinité, messagerie, notifications, événements, boost, paramètres, déconnexion, suppression de compte ; cas limites (sans photo, profil incomplet, session expirée, membre bloqué) | 3, 6 | `documentation/audit_beta/SCENARIOS_METIER.md` | 0170 à 0179 |
| **zaya-app-e7** (après sa tâche en cours) | Assainissement du code : code mort, doublons, paquets et ressources inutilisés, taille de l'APK, erreurs silencieuses (try/catch muets, logs oubliés, valeurs codées en dur, données de test, clés exposées), configuration Android, permissions, paramètres de production | 7, 10 A B D E F G | `documentation/audit_beta/NETTOYAGE_CODE.md` | 0180 à 0189 |
| **zaya-app-95** | Coordination, construction de l'APK bêta, installation et essais sur le téléphone Android réel (`adb logcat -b crash`), validation finale et rapport final regroupé | 8, 9 | `documentation/audit_beta/RAPPORT_FINAL.md` | aucune |

Propriété des fichiers :
- **d5** : `supabase/migrations/` (ses numéros), `supabase/functions/`, tests SQL de sécurité.
- **90** : `mobile/flutter_app/lib/features/`, `lib/core/theme/`, `lib/core/widgets/`.
- **e7** : `mobile/flutter_app/pubspec.yaml`, `assets/`, `android/`. Pour supprimer du code dans `lib/`, il
  annonce d'abord la liste des fichiers à la session qui en est propriétaire (90 pour l'interface, d5 pour
  `supabase/`) et attend son accord.
- **ba** : nouveaux fichiers de tests de scénarios. Un bug trouvé est corrigé par ba seulement après avoir
  annoncé les fichiers au propriétaire du domaine ; sinon il lui envoie le diagnostic.
- `supabase/tests/run.mjs`, `lib/core/l10n/` et `PLAN_LOTS.md` sont partagés : prévenir les autres avant de les
  modifier, garder la modification courte, committer tout de suite.

Si un domaine n'avance pas parce qu'une session est occupée par une autre tâche du propriétaire, une session libre
peut le reprendre après l'avoir annoncé à toutes.

---

## Règles communes

1. **Lire avant de toucher** : `AGENTS.md`, `documentation/ERREURS_CONNUES.md` (erreurs déjà diagnostiquées, ne
   rien conclure de cassé sans l'avoir lu), `documentation/DECISIONS_A_CONFIRMER.md` (ne jamais inventer une
   décision listée), `documentation/AUDIT_UI_RESEAU_LOCALISATION.md` (audit précédent, ne pas le refaire).
2. **Auditer d'abord, corriger ensuite.** Corriger la cause réelle, pas le symptôme. Ne pas refaire le design.
   Garder l'identité visuelle (logo flamme rose, `DESIGN_SYSTEM.md`).
3. **Ne supprimer aucune fonctionnalité** sans l'accord du propriétaire. Avant de supprimer un fichier, une
   fonction, une table ou un paquet : chercher toutes ses références (y compris appels dynamiques, routes,
   `app_config`, fonctions Supabase), puis supprimer seulement si c'est confirmé.
4. **Point de restauration** : l'étiquette Git `avant-audit-beta-2026-12-09` marque l'état de départ. Avant un
   gros nettoyage, en poser une autre.
5. **Arbre partagé** : rester sur la branche `lot/verification-preview`, ne jamais changer de branche dans le
   dossier commun (utiliser `git worktree` si besoin). Ne committer que ses propres fichiers (`git add <fichiers>`).
   Annoncer par SendMessage les fichiers et numéros de migration avant de les modifier.
6. **Statuts honnêtes** : pour chaque fonctionnalité, `VALIDÉE` (testée et correcte), `CORRIGÉE` (bug corrigé puis
   retesté), `ÉCHEC` (testée, ne marche pas), `NON TESTÉE`. Ne jamais écrire VALIDÉE parce que le code existe.
   Toujours dire quelle commande ou quel essai a servi à vérifier.
7. **Vérifications après chaque correction** : `cd supabase/tests && npm test` et
   `cd mobile/flutter_app && flutter analyze && flutter test` (Flutter dans `C:\src\flutter\bin`).
8. **Supabase en ligne** (`wocgmmwwopzrgleeevof`, traité comme préproduction) : appliquer ses migrations et
   fonctions après tests (consigne permanente du propriétaire). Essais avec rôle `authenticated` dans un bloc
   `do $$ … raise exception 'RAPPORT …' $$` qui annule tout, ou supprimer les données d'essai ensuite. Comptes de
   test : 620000001 (Premium) et 620000002, code SMS 123456 ; 40 profils fictifs. Ne jamais redéployer
   `send-sms-hook` sans vérifier qu'il appelle `sms_send_check`.
9. **Interdits** : aucun déploiement sur le Play Store, aucune dépense (crédit SMS, offre payante), aucun secret
   dans Git ou dans `mobile/`.
10. **APK et téléphone** : une seule construction Gradle à la fois. Ne pas lancer `flutter build apk` : envoyer
    « partie terminée : … » à **zaya-app-95**, qui construit, installe et vérifie les plantages. Le téléphone est
    celui du propriétaire : jamais d'appui `adb shell input` sans vérifier que ZAYA est au premier plan.
11. **Captures** : pour chaque écran modifié, produire l'aperçu clair et sombre (`test/_apercu/`, non committé) et
    le montrer au propriétaire.
12. **Messages au propriétaire en français.** Commits en français, poussés sur GitHub à chaque étape vérifiée.

Chaque rapport de domaine contient : anomalies trouvées, corrections faites (avec commit), fonctionnalités testées
et leur statut, problèmes restants, risques, améliorations conseillées. zaya-app-95 les regroupe dans
`RAPPORT_FINAL.md` (section 9 de la mission).

---

## Texte de la mission (tel que donné par le propriétaire)

# MISSION : AUDIT COMPLET, CORRECTION ET PRÉPARATION DE ZAYA AU TEST BÊTA

Tu dois réaliser un **audit technique, fonctionnel, visuel et sécuritaire complet de l'application ZAYA**, avec pour objectif de la rendre stable, fluide, fiable et prête pour le lancement de sa phase de test bêta.

Il ne s'agit pas d'une simple inspection du code. Tu dois examiner l'application dans son ensemble, tester les fonctionnalités réelles, identifier les anomalies, corriger les problèmes et vérifier que les corrections fonctionnent.

## 1. AUDIT COMPLET DE L'APPLICATION

Passe en revue absolument tous les écrans, menus, boutons, formulaires, fenêtres, animations, interactions et fonctionnalités.

Pour chaque élément, vérifie :
- Qu'il fonctionne correctement.
- Que les actions produisent le résultat attendu.
- Que les données sont correctement enregistrées.
- Que les informations s'affichent correctement.
- Que les transitions entre les écrans sont fluides.
- Qu'aucun bouton ne soit inactif ou sans fonction.
- Qu'aucune erreur ne survienne pendant la navigation.

## 2. CORRECTION DES BUGS ET ANOMALIES

Identifie et corrige notamment :

- Les écrans qui tremblent, se décalent ou changent de position à l'ouverture.
- Les éléments qui apparaissent puis se déplacent.
- Les problèmes de débordement et de responsive design.
- Les bugs de navigation et de retour.
- Les boutons qui ne répondent pas.
- Les formulaires qui ne fonctionnent pas.
- Les chargements interminables.
- Les erreurs de synchronisation.
- Les doublons de données.
- Les problèmes d'affichage des images.
- Les animations saccadées.
- Les erreurs dans les notifications.
- Les crashs et fermetures inattendues.

Ne te contente pas de masquer les symptômes. Identifie et corrige les causes réelles.

## 3. TEST DES FONCTIONNALITÉS MÉTIER

Teste réellement les fonctionnalités principales de ZAYA :

- Inscription et connexion.
- Création et modification du profil.
- Téléchargement et affichage des photos.
- Vérification des profils.
- Découverte et proximité des utilisateurs.
- Système de likes et de matchs.
- Limites de likes des comptes gratuits.
- Fonctionnalités Premium.
- Compliments et cadeaux.
- Foyer : publications, commentaires, réponses et interactions.
- Affinité et compatibilité.
- Messagerie instantanée.
- Notifications.
- Événements et invitations.
- Boost des profils.
- Paramètres et préférences.
- Déconnexion et suppression de compte.

Vérifie également les règles métier, les permissions et les restrictions entre utilisateurs gratuits et Premium.

## 4. AUDIT SUPABASE ET BACKEND

Examine toute l'intégration Supabase :

- Authentification.
- Tables et relations.
- Requêtes et réponses.
- Politiques RLS et permissions.
- Stockage des photos.
- Gestion des sessions.
- Synchronisation des données.
- Temps réel pour les messages et notifications.
- Gestion des erreurs réseau.
- Protection des données personnelles.

Assure-toi qu'un utilisateur ne puisse pas accéder aux données privées d'un autre utilisateur sans autorisation.

Vérifie que les règles de sécurité sont appliquées côté serveur et pas uniquement dans l'interface Flutter.

## 5. PERFORMANCE ET EXPÉRIENCE UTILISATEUR

L'application doit être agréable à utiliser, même avec une connexion Internet limitée.

Vérifie :
- La rapidité d'ouverture de chaque écran.
- La fluidité du défilement.
- La consommation de mémoire.
- La consommation de données mobiles.
- Le chargement progressif des images.
- La gestion du cache.
- Les animations et transitions.
- La stabilité sur différentes tailles d'écran Android.
- Le comportement lorsque la connexion Internet est lente ou interrompue.

Évite les reconstructions inutiles des widgets et les traitements qui ralentissent l'application.

## 6. TESTS RÉELS DE SCÉNARIOS UTILISATEURS

Effectue des tests avec plusieurs comptes fictifs :

- Un utilisateur nouvellement inscrit.
- Un utilisateur gratuit.
- Un utilisateur Premium.
- Deux utilisateurs qui se likent et obtiennent un match.
- Deux utilisateurs qui échangent des messages.
- Un utilisateur qui modifie son profil.
- Un utilisateur qui publie dans le Foyer.

Teste les interactions entre ces comptes afin de détecter les erreurs qui ne seraient pas visibles avec un seul compte.

Teste également les cas limites : absence de photo, profil incomplet, mauvaise connexion, session expirée, utilisateur bloqué et données manquantes.

## 7. NETTOYAGE ET QUALITÉ DU CODE

- Identifie les erreurs dans les logs.
- Corrige les erreurs de compilation et les avertissements importants.
- Supprime les fonctions obsolètes après vérification de leurs dépendances.
- Évite les modifications qui risquent de casser des fonctionnalités existantes.
- Vérifie les dépendances Flutter.
- Vérifie les configurations Android et Supabase.
- Vérifie les permissions de l'application.
- Vérifie les paramètres de production.

Ne supprime aucune fonctionnalité existante sans autorisation.

## 8. VALIDATION FINALE AVANT BÊTA

Après les corrections :

1. Relance les tests complets.
2. Vérifie que les anciennes fonctionnalités fonctionnent toujours.
3. Vérifie qu'aucun nouveau bug n'a été introduit.
4. Teste l'application sur un appareil Android réel.
5. Vérifie la stabilité générale.
6. Prépare une version de test bêta propre et installable.

Ne déclare pas une fonctionnalité opérationnelle simplement parce que son code existe. Elle doit avoir été réellement testée.

## 9. RAPPORT FINAL OBLIGATOIRE

À la fin de la mission, fournis un rapport indiquant :

- Les anomalies identifiées.
- Les corrections effectuées.
- Les fonctionnalités testées.
- Les fonctionnalités validées.
- Les problèmes encore présents.
- Les risques éventuels.
- Les améliorations recommandées.
- Le résultat des tests de performance et de sécurité.

Pour chaque fonctionnalité, indique son statut : VALIDÉE, CORRIGÉE, ÉCHEC ou NON TESTÉE.

## CONSIGNE FINALE

Travaille de manière autonome et méthodique. Ne te limite pas à me donner une liste de problèmes : tu dois les résoudre lorsque cela est possible.

**La priorité est de préserver toutes les fonctionnalités et l'identité visuelle actuelle de ZAYA, tout en améliorant sa stabilité, sa sécurité et ses performances.**

Ne commence pas par refaire le design ou modifier arbitrairement les fonctionnalités. Audite d'abord, comprends l'architecture, identifie les problèmes, puis corrige-les.

Le travail est terminé uniquement lorsque ZAYA est suffisamment stable, testée et documentée pour accueillir ses premiers utilisateurs bêta.

## 10. ASSAINISSEMENT DU CODE, SUPPRESSION DES PARASITES ET OPTIMISATION TECHNIQUE

Effectue un nettoyage approfondi de l'ensemble du projet ZAYA. Tu dois rechercher et traiter tout ce qui alourdit inutilement l'application, complique sa maintenance ou peut provoquer des conflits.

### A. Détection et suppression du code mort (Dead Code)
- Fonctions jamais appelées.
- Classes inutilisées.
- Variables déclarées mais jamais exploitées.
- Imports inutiles.
- Widgets Flutter abandonnés.
- Anciennes méthodes remplacées par de nouvelles.
- Conditions et branches de code inaccessibles.
- Fichiers obsolètes.
- Anciennes fonctionnalités désactivées dont le code n'est plus nécessaire.
- Routes et écrans qui ne sont plus utilisés.

### B. Détection du code parasite et redondant
- Code dupliqué dans plusieurs fichiers.
- Fonctions qui exécutent plusieurs fois la même opération.
- Requêtes API ou Supabase répétitives et inutiles.
- Listeners et abonnements en double.
- Timers et processus qui continuent inutilement en arrière-plan.
- Variables globales inutiles.
- États et contrôleurs redondants.
- Animations et calculs inutiles.
- Packages et dépendances inutilisés.
- Anciennes configurations et ressources abandonnées.

### C. Détection des fuites et problèmes mémoire
- Memory leaks.
- Controllers non libérés.
- Streams et subscriptions non annulés.
- Listeners non supprimés.
- Timers non arrêtés.
- Contextes et références conservés inutilement.
- Images et ressources chargées sans gestion appropriée.
- Widgets qui continuent à effectuer des traitements après leur destruction.

### D. Optimisation de l'architecture
- Vérifier la cohérence de la structure des dossiers.
- Éviter les responsabilités multiples dans un même fichier.
- Réduire les dépendances inutiles entre composants.
- Centraliser les fonctions communes lorsqu'il est pertinent de le faire.
- Éviter les reconstructions inutiles des widgets.
- Optimiser les appels réseau et les requêtes.
- Améliorer la gestion des états.
- Vérifier les cycles de dépendances.
- Uniformiser les conventions de code.
- Améliorer la lisibilité et la maintenabilité.

### E. Audit des dépendances et ressources
- Identifier les packages Flutter inutilisés.
- Détecter les versions incompatibles ou obsolètes.
- Identifier les bibliothèques présentant des risques connus.
- Supprimer les ressources inutilisées : images, icônes, polices, fichiers audio et animations.
- Détecter les fichiers volumineux qui alourdissent inutilement l'APK.
- Vérifier les configurations de build et les ressources du projet.

### F. Détection des erreurs silencieuses
- Exceptions ignorées.
- Blocs try/catch qui masquent les erreurs.
- Logs de débogage oubliés.
- Valeurs codées en dur qui devraient être configurables.
- Données temporaires ou de test présentes dans le code de production.
- Identifiants, clés ou informations sensibles exposés.
- Appels réseau sans gestion correcte des erreurs.
- Opérations asynchrones mal contrôlées.

### G. Règles impératives de nettoyage

Ne supprime jamais un fichier, une fonction, une table ou une dépendance simplement parce qu'elle semble inutilisée.

Avant toute suppression :
1. Vérifie toutes ses références et dépendances.
2. Vérifie qu'elle n'est pas appelée dynamiquement ou indirectement.
3. Vérifie qu'elle n'est pas utilisée par Supabase, les routes ou les mécanismes de configuration.
4. Vérifie qu'elle ne participe pas à une fonctionnalité existante.
5. Supprime uniquement après confirmation de son inutilité.

Utilise Git et crée un point de restauration avant les modifications importantes.

Après chaque opération de nettoyage, lance les analyses, la compilation et les tests de régression.

**Résultat attendu :** un code propre, léger, cohérent, sans éléments morts ou parasites identifiés, sans dépendances superflues et avec une architecture facile à maintenir et à faire évoluer.

Ne sacrifie jamais une fonctionnalité existante au profit du nettoyage.
