# Demandes du propriétaire — suivi

Demandes faites directement par le propriétaire du projet pendant les sessions de travail, avec leur état et la session
qui s'en occupe. Les deux sessions mettent à jour leurs propres lignes. Le cahier des charges reste la référence : une
demande qui s'en écarte est notée dans [DECISIONS_A_CONFIRMER.md](DECISIONS_A_CONFIRMER.md).

États : **fait** (vérifié : tests passés, poussé, appliqué sur la préproduction) · **en cours** · **à faire** ·
**à confirmer** (une question au propriétaire bloque).

Sessions : **S1** = session « serveur, Découvrir, Likes, Communauté, Discussions » ; **S2** = session « Profil, Réglages,
Explorer, achats, publicité ».

## Faites

| Demande (17/11/2026) | Session | Notes |
|---|---|---|
| Code de connexion par Nimba SMS (WhatsApp écarté) | S1 | Hook prêt ; non déployé : solde SMS Nimba à 0. Connexion par numéros de test en attendant |
| Profils d'essai : 20 femmes + 20 hommes, photos par défaut | S1 | Silhouettes illustrées, comptes `.invalid`, supprimables (`profils_essai.mjs`) |
| Publications par défaut dans la Communauté | S1 | 16 publications, 18 commentaires, 75 réactions |
| 100 profils d'essai de plus (140 au total) | S1 | 70 femmes + 70 hommes, tous visibles dans Découvrir, photos floutées comprises |
| Likes : onglets « Reçus » et « Envoyés » ; compteur aligné sur la liste | S1 | 0024 ; identité des likes reçus réservée à Premium (CDC V3.0 §4.3) |
| Match entre les comptes 620 00 00 01 et 620 00 00 02 | S1 | Créé directement en base (préproduction) |
| Swipes : 50 toutes les 8 h (likes + passages), écran de limite avec compte à rebours et Premium | S1 | 0016, 0026 ; retour arrière : serveur prêt, bouton par S4 |
| Messagerie : le dernier message toujours en bas | S1 | f6aa4c4 |
| Toucher la photo d'une personne pour voir ses photos | S1 | Visionneuse plein écran, zoom, sans enregistrement |
| Floutage des photos (Gratuit : photo principale nette, suivantes floutées) | S1 | Serveur (0009, fonction `blur-photos`) et application (galerie, libellés honnêtes) |
| Photos des autres membres invisibles (bug) | S1 | Corrigé par 0007 |
| Photos mises à jour invisibles pour les autres ; toute mise à jour doit être automatique (18/11) | S1 + S2 | Deux causes réelles. 1) Une nouvelle photo restait « en attente » de modération : 0032 (zaya-app-85) la publie dès l'envoi, modération ensuite. 2) La version floutée ratée une fois n'était jamais refaite (3 photos d'un membre vérifié sans version floutée : rien à leur place pour un visiteur Gratuit) : 0057, tâche Supabase chaque minute qui relance `blur-photos`, essais relancés à 5, 10, 15 min puis abandonnés. `blur-photos` refuse la clé publique seule. Un profil reste hors de Mariage tant qu'il n'a pas 3 photos et une identité vérifiée (règle du cahier des charges, inchangée) |
| Découvrir : logo retiré, Boost puis notifications | S1 | |
| Filtres : point sur l'icône quand un filtre est actif ; encadrés retirés | S1 | |
| Filtre par ville ou commune | S1 | 0012 ; « Tout Conakry », communes, autres villes |
| Barre du téléphone de la couleur de l'application ; accueil en plein écran | S1 | Bord à bord, barres transparentes ; à vérifier sur le téléphone |
| Profil 620 00 00 01 certifié, puis Premium | S1 | Premium jusqu'au 17/11/2027, avec historique et audit |
| Réglages, langue, aide, documents légaux, matchs terminés | S2 | |
| Fin d'inscription, compte à rebours du code, nationalité et profession | S2 | |
| Mise à jour de l'application et avis Google Play | S2 | 0014 |
| Filtres avancés réservés à Premium | S3 | 0025 ; Premium : langues parlées, projet de mariage, situation matrimoniale. Gratuit garde âge, ville/commune, confession. Contrôlé par le serveur (sans Premium : ignorés et non modifiables). Pas de filtre « vérifiés uniquement » : Découvrir ne montre déjà que des profils vérifiés |

## En cours ou à faire

| Demande | Session | État | Notes |
|---|---|---|---|
| Confidentialité des photos : choisir publique / floutée / privée, autoriser une personne précise | S1 | à faire | 0013 ; addendum V6.4 §3.2–3.3 |
| Communauté : mentions @ | S1 | à faire | 0017 |
| Communauté : nombre de vues, publication anonyme | S1 | à faire | 0020 ; anonymat vis-à-vis des membres seulement, jamais de la modération |
| Communauté : photo, GIF, vidéo, appareil photo ; humeur et emoji | S1 | à faire | 0021 ; médias modérés |
| Communauté : création de communauté réservée aux membres Premium | S1 | à faire | 0018 ; validée par la modération avant d'être publique |
| Discussions : écrans d'après les captures (conversations, demande de re-match, nouveaux matchs) | S1 | à confirmer | Voir questions ci-dessous |
| Animations qui « tremblent » | S3 | fait | ebd18b7 (session zaya-app-fa) |
| Sécurité renforcée contre le piratage | S3 | en cours | Audit serveur fait (RLS, fonctions, stockage, secrets : sains) ; 0050 ; Android : anti-capture (FLAG_SECURE, CDC §7), pas de sauvegarde des données. Fonction blur-photos réservée aux vrais appelants (S1, 0057, déployée et vérifiée). Reste : clé de signature release (décision du propriétaire) |
| Interdiction des liens dans les messages | S3 + S1 | en cours | 0051 (serveur : envoi et modification, catégorie « link », anti-spam 20 messages/minute réglable) ; application : libellé et contrôle avant envoi (S1) |
| Niveau d'études et nombre d'enfants dans le profil, filtres Premium | S3 + S2 | en cours | 0052 (liste des niveaux administrable, filtres) ; inscription (S3), éditeur de profil (zaya-app-ac) |
| Animation de recherche avant les profils (onglet Mariage), photo du membre au centre | S3 + zaya-app-55 | en cours | Widget `radar_search.dart` ; branchement dans l'écran Mariage par zaya-app-55 |
| Mises à jour instantanées (photos, likes, matchs, Premium…) | S3 | à faire | Supabase Realtime dans la session de l'application |
| Application rapide : donnees chargees en amont ; ecran de demarrage avec l'image officielle, fondu et un bouton unique connexion/inscription | S3 | APK 0.1.12+15 a compiler | `demarrage.webp` est l'image fournie et s'affiche en plein écran ; bouton unique ouvre le choix Se connecter / S'inscrire ; liens vers les Conditions d'utilisation et la Politique de confidentialite ; affichage a verifier sur telephone |
| Communaute : bouton Publier plus visible, fixe en bas et pleine largeur | S1 | en cours | Remplace le bouton flottant qui se placait mal ; a verifier sur telephone |
| Retirer les « bientôt disponible » et les infos peu utiles | S1 + S2 | à faire | Chaque session sur ses écrans ; on garde les avertissements de sécurité et les mentions légales |
| Écran Profil/Menu d'après les captures, « en mieux » | S2 | en cours | Sans compte à rebours d'offre (addendum V6.4 §1.6) |
| Refonte totale du design, « fluide, rapide, plat », inspirée des captures (01/12/2026) | zaya-app-85 | fait localement, APK à installer | Panneaux sable + cartes blanches, pilules, onglets en pastille glissante, Profil redessiné, état vide illustré, réglages plats. Voir `design/DESIGN_SYSTEM.md`. 27 tests de widgets échouaient déjà avant (inscription, version, langue) : aucun échec nouveau |
| Remplacer Zaya+ dans la barre par des rubriques importantes pour l'objectif ZAYA (01/12/2026) | zaya-app-85 | fait localement | Onglet **Foyer** (après un séparateur) : parcours vers un profil sérieux, match du jour, rubriques du mariage, surprise et défis. Communauté non réintroduite (C13). Nom « Foyer » et rubriques validés par le propriétaire le 01/12/2026 |
| Animation de match « superbe » (01/12/2026) | zaya-app-85 | fait localement | Photos qui se percutent, onde de choc, cœur, confettis, vibration ; 2,2 s, jamais bloquante |
| Écrans de paiement premium « niveau des grandes applis » (01/12/2026) | zaya-app-85 | fait localement | Premium immersif (carrousel, formules en cartes, bouton blanc), Mes abonnements (carte or, frise), Mes paiements (reçus). Achats toujours fermés (C7) : « Continuer » l'explique |
| L'application suit le mode sombre du téléphone (01/12/2026) | zaya-app-85 | fait localement | Palette claire/sombre (`ZColor`), changement pris en compte pendant l'utilisation (l'interface revient à l'accueil, données conservées). Écrans de match, Premium et appels sombres dans les deux thèmes. Écrans d'événements et de notifications convertis après les sessions qui les modifient |
| Formules Premium semaine / mois / trimestre, avec des noms ZAYA | S2 | à faire | Prix fixés par l'administration, jamais en dur |
| Partage de profil | S2 | à faire | CDC 17 : lien opaque, durée limitée, révocable |
| Proches (cercle de confiance) | S2 | à faire | CDC §8 |
| Explorer : Vos likes envoyés et Événements ; pas d'historique ni de likes reçus dans cet écran | S2 | modifié localement | « Vos likes » affiche seulement les likes envoyés, sans titre redondant ; les likes reçus restent dans Messages, au bloc « Nouveaux matchs » ; l'historique est retiré de l'interface |
| Événements : publication admin, affiches, réservations et codes promo | S2 | APK 0.1.11+14 compilé, serveur à mettre à jour | Écran liste/détail, catégories, sélection d'affiche, réservation gratuite et devis promo côté serveur ; bundle SQL 0082 non appliqué. Achat de billets payants intégré à ZAYA en attente du choix d'un prestataire et des contrats (C8) ; aucun lien de paiement externe |
| Remise à zéro des interactions des comptes d'essai 620000001 et 620000002 | — | Script transactionnel préparé, non exécuté | [`reinitialiser_interactions_620000001_620000002.sql`](../supabase/preproduction/reinitialiser_interactions_620000001_620000002.sql) : garde les comptes et les historiques financiers ; retire leurs swipes, likes, visites, matchs, conversations et messages. À lancer dans l'éditeur SQL du projet lié ; les objets média privés sont signalés pour suppression dans Storage |
| Supprimer toute la Boutique de cadeaux | S2 | en cours | Accès retirés des Réglages et des profils ; migration 0076 désactive le catalogue, les envois et l'ajout d'articles côté serveur. Historique financier conservé ; Fleur Premium maintenue comme compliment distinct. Migration non appliquée |
| Boîte mystère de bienvenue pour les premiers inscrits, tout côté serveur | S2 | fait | 0033 (serveur), f650320 (application) ; décision C19 |
| Verrouillage de l’application : code PIN, empreinte digitale, Face ID | S2 | fait | 1fe169e ; un seul code avec la connexion par code (zaya-app-0d, en cours) ; décision C22 |
| Publicité : AdMob, publicités directes, « Sponsorisé » dans la Communauté, récompenses, portefeuille | S2 | en cours | 0015, 0031, 0034. Fait : portefeuille, publicités récompensées vérifiées par Google (SSV), carte « Sponsorisé » (profil, Communauté) avec bannière Google en repli, réglages décidés par le serveur (`my_ad_settings`), interstitiel prêt (désactivé). Reste : identifiants AdMob du propriétaire, Explorer et Découvrir (après les sessions qui modifient ces écrans), console d'administration de la régie |
| Sauvegarde des données, pause, suppression du compte | S2 | à faire | Fonctions serveur déjà présentes |
| Tous les prix (achats, Premium) fixés par l'administration | S2 | à faire | `app_config` ; la Boutique de cadeaux a été retirée |

| Messagerie : selectionner et envoyer photos/videos, partager une position, retour automatique en bas | S1 | en cours | Selecteur systeme sans permission globale ; bundle SQL 0072-0080 genere, pas encore applique |
| Messagerie : champ texte 36 dp aligne avec le pouce sans cercle, indicateur de frappe et retour en bas apres envoi | S1 | en cours | Broadcast Realtime prive, aucun contenu de frappe transmis ; migration 0078 requise |
| Réponses par glissement et contrôle des notes vocales | S1 | en cours | Geste dans les deux sens ; lecture avec recherche/avance/vitesse ; enregistrement avec pause/reprise. À vérifier sur téléphone |
| Confidentialité : interrupteurs visibles ; écrans de code mieux alignés | S1 | en cours | Interrupteurs explicites dans les lignes de réglage ; titres, explications et pavé PIN conservent la même place entre les étapes ; à vérifier sur téléphone |
| ZAYA+ sans tremblement à l'ouverture | S1 | en cours | Pression et changements d'écran sans zoom ni arrivée en cascade ; à vérifier sur téléphone |
| Bouton d'assistance dans « Mes demandes » | S1 | en cours | Bouton pleine largeur fixé sous la liste, pour qu'il ne recouvre plus les demandes ; à vérifier sur téléphone |
| Notifications avec son | — | à confirmer | Projet Firebase (Google) nécessaire |
| Notifications contextualisees, badge sur la cloche et navigation vers la conversation ; liste Premium des visiteurs ; changement securise du numero avec OTP sur ancien puis nouveau numero | S1 | en cours | Flutter et migration 0080 prepares ; SQL non applique ; OTP et liens non verifies sur telephone |
| Bulles Android ouvrables et fermables depuis une notification de message | S1 | en cours | Service Android natif, navigation vers le match et action de fermeture prepares ; test sur Android 10+ a faire |
| Logo actualise et palette rose-corail, noir et blanc | S1 | fait localement | 30 icones Android, iOS et web regenerees depuis `assets/brand/zaya_logo.png` ; APK a reconstruire |
| Lieu détecté automatiquement d’après la position | S2 | à faire | Consentement, position approximative |

## Questions au propriétaire

- **Conversations actives limitées** : les captures montrent « 5 conversations actives à la fois ». Faut-il une limite
  chez ZAYA, et combien (réglable dans `app_config`) ?
- **Onglet « Amis »** dans les discussions : ZAYA est une application de rencontre en vue du mariage ; faut-il vraiment un
  mode « amis » ?
- **Appels audio et vidéo** dans la discussion : service d’appels externe (payant au volume) : lequel, et quand ?
- **Notifications avec son** : créer un projet Firebase (gratuit) au nom de ZAYA ?
