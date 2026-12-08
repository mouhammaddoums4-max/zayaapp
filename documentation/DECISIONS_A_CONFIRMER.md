# Décisions à confirmer par le propriétaire du projet

Tant qu'une décision n'est pas confirmée, elle reste **configurable** (`app_config` ou catalogue administrable) ou est signalée comme **bloquante**. Valeurs actuellement utilisées = valeurs provisoires.

## Bloquantes avant ouverture publique

| # | Décision | Valeur provisoire dans le code | Où la changer |
|---|---|---|---|
| B1 | Nom légal de l'éditeur, statut juridique, textes CGU / confidentialité / règles communautaires | Documents `v0-draft` | `legal_documents` |
| B2 | Prestataire de vérification selfie / identité + politique de conservation biométrique | Badge « Profil vérifié » après contrôle caméra local avec consentement explicite ; aucune mesure faciale n’est envoyée. Le badge ne vérifie pas l’identité civile et n’est pas anti-usurpation certifié. Les photos sont visibles dès l’envoi et peuvent être modérées après publication. | `presence_checked_at` + `profile_photos.moderation` |
| B3 | Code OTP par **Nimba SMS** (confirmé le 17/11/2026, WhatsApp écarté). Compte fourni, expéditeur « Pinal Group » accepté. Reste : crédit SMS (solde 0 le 17/11), coût unitaire réel et plafond mensuel | `sms_monthly_budget_gnf = 0` (envoi bloqué tant que non défini) | `app_config` + secrets `NIMBA_*` ([INSTALLATION_SUPABASE.md](INSTALLATION_SUPABASE.md) §4) |
| B4 | Budget et capacité de modération (délais critique < 2 h…) | SLA du cahier des charges | `app_config.report_sla_hours` |
| B5 | Projet Supabase staging / production (création = engagement) | Projet `wocgmmwwopzrgleeevof` fourni le 17/11/2026, utilisé comme **préproduction** ; production non créée | [INSTALLATION_SUPABASE.md](INSTALLATION_SUPABASE.md) |
| B6 | Chiffrement de la messagerie (choix confirme le 28/11/2026) | Priorite a la moderation serveur et au filtrage des messages ; pas de chiffrement de bout en bout, car le serveur doit pouvoir bloquer les contenus interdits et appliquer les sanctions | Architecture ZAYA |

## Configurables (non bloquantes)

| # | Décision | Valeur provisoire |
|---|---|---|
| C1 | Catégories de genre du profil | `femme`, `homme` |
| C2 | Liste des confessions et libellés | 5 valeurs du §4.1 |
| C3 | Catalogue ethnies par pays (relu localement) | Guinée : 6 groupes cités au §23.2 + « autre » |
| C4 | Quota de likes gratuits / jour et heure de renouvellement | 20 / 00:00 UTC |
| C5 | Nombre minimum de photos | 1 (`min_profile_photos`) |
| C6 | Durée d'édition / annulation d'un message | 15 min |
| C7 | Prix Premium (7 / 30 / 90 jours) et Boost | Prix confirmés et publiés par migration 0116 le 01/12/2026 : Premium 7 jours = 6 250 GNF (1/4 de 25 000), 30 jours = 25 000 GNF, 90 jours = 75 000 GNF ; Boost = 5 000 GNF. Achats Premium/Boost toujours fermés jusqu'à la mise en place d'un parcours de paiement serveur dédié ; la durée du Boost reste à confirmer. |
| C8 | Moyens de paiement actifs par pays | Aucun actif |
| C9 | Numéro WhatsApp officiel du support | Vide → bouton masqué |
| C10 | Pays ouverts | Guinée uniquement |
| C11 | Liste des termes interdits (filtre messagerie) | Liste minimale de démonstration, à compléter par les modérateurs |
| C12 | Visibilité Gratuit des photos (floutage) | Photo principale nette, photos suivantes floutées pour un visiteur Gratuit (`free_clear_photos = 1`) ; Premium : photos publiques nettes ; une photo « floutée » par sa propriétaire reste floutée pour tous. Flou fabriqué côté serveur (migration 0009, fonction `blur-photos`) |
| C13 | Communauté | Retirée le 29/11/2026 (0100), **rouverte le 02/12/2026** comme onglet « Foyer » à la demande du propriétaire (`community_enabled = true`, droits des membres connectés rétablis, migration 0123). Les membres peuvent dire ce qu’ils cherchent ; coordonnées et liens restent refusés, les échanges privés commencent après un match. **À confirmer** : aligner le texte des règles communautaires juridiques (`legal_documents`, 0095), qui interdit encore « la recherche de partenaire ». |
| C14 | Conditions pour publier dans la Communauté | Profil vérifié exigé (`community_post_requires_verification`), 5 publications / 24 h, 20 commentaires / heure ; coordonnées (numéro, e-mail, lien de messagerie) refusées |
| C15 | Identité affichée dans la Communauté | Nom de profil, initiale et badge vérifié ; aucune photo, pour ne pas contourner les règles de visibilité des photos. Pseudonyme : à décider (CDC V2.3 §2.6) |
| C16 | Navigation (02/12/2026) | Mariage · Explorer · Affinités · Profil │ Foyer (communauté) ; Messages et Notifications en icônes en haut. Les anciennes rubriques du Foyer sont réparties dans Profil, Explorer et Affinités. |
| C17 | Annonces Google personnalisées | Non personnalisées (`ads_admob_non_personalized = true`) : aucun profilage publicitaire ; des annonces personnalisées exigeraient un recueil de consentement (formulaire Google UMP) et une revue juridique, données sensibles exclues |
| C18 | Rythme des publicités | Une carte publicitaire toutes les 6 publications de la Communauté, toutes les 8 cartes d'Explorer, toutes les 6 cartes d'Événements et après 10 profils passés dans Mariage (`ads_event_every`, `ads_marriage_every_passed`) ; interstitiel Google désactivé (`ads_interstitial_every_swipes = 0`), au plus un toutes les 10 minutes s'il est activé ; jamais dans les messages (0034, 0090) |
| C19 | Boîte mystère de bienvenue (tirage aléatoire) | Offerte aux 1 000 premiers membres, gratuite, chances réelles affichées, une ouverture par compte, aucun achat lié (0033). À faire valider par un juriste avant le lancement public (jeux de hasard, publicité des lots) |
| C20 | Validation des photos de profil | À la demande du propriétaire : `photo_auto_publish = true`, visibilité immédiate à l’envoi et modération après publication ; décision configurable et possibilité de retrait par la modération (0127 local, non déployée) |
| C21 | Boutique de cadeaux | À la demande du propriétaire (28/11), la Boutique entière est supprimée : aucun cadeau ni compliment de Boutique ne peut être listé, envoyé ou ajouté au catalogue (`shop_enabled = false`, 0076). Les événements et reçus historiques sont conservés. La Fleur Premium reste un compliment distinct de la Boutique : texte personnel filtré côté serveur, limite `flowers_per_day` (0073). |
| C22 | Verrouillage de l'application | Code à 4 chiffres, empreinte ou visage, délai au choix (immédiat, 1 min, 5 min) ; un seul code avec la future connexion par code (zaya-app-0d) ; après 5 erreurs, attente de 30 s qui double jusqu'à 15 min |

## ZAYA 2.0 et demandes du 25/11/2026 (valeurs provisoires, toutes dans `app_config`)

Chaque valeur ci-dessous a été choisie par défaut pour que la fonction soit testable ; aucune récompense n'est
promise tant que son montant n'est pas fixé (montant 0 = rien n'est crédité ni annoncé).

| # | Décision | Valeur par défaut | Où |
|---|---|---|---|
| D1 | Interrupteurs des fonctions ZAYA 2.0 | Toutes activées en préproduction (`feature_*_enabled`) ; coupure immédiate côté serveur | 0067 |
| D2 | Messages consécutifs sans réponse | 8 (`max_unanswered_messages`) ; au-delà, refus UNANSWERED_LIMIT | 0067 |
| D3 | Avertissement anti-arnaque | Mobile Money, coordonnées bancaires, investissement, demande d'argent : message transmis avec avertissement aux deux personnes, événement gardé pour la modération (pas de blocage) | 0067 |
| D4 | Score de confiance minimal pour être recommandé | 30 / 100 (`trust_min_for_recommendations`), jamais affiché | 0067 |
| D5 | Photos identiques sur deux comptes | Distance ≤ 6 (`photo_hash_max_distance`) ; signalement à la modération, aucune sanction automatique. L'empreinte doit être calculée par la fonction Edge des photos (à brancher) | 0067 |
| D6 | Pulse : taille minimale d'un groupe statistique | 20 personnes (`pulse_min_group`) | 0068 |
| D7 | Pulse : durée d'apparition d'un nouveau membre | 14 jours, seulement avec son accord (désactivé par défaut) | 0068 |
| D8 | Parrainage : récompense, délai, plafond | 0 swipe (rien n'est promis), 7 jours d'activité du filleul vérifié, 10 par mois puis revue manuelle | 0068 |
| D9 | Domaine des liens d'invitation | Vide : seul le code est partagé (`referral_link_base`) | 0068 |
| D10 | Surprise quotidienne : lots et chances | Une question (100 %) ; lot « swipes » prévu mais inactif, montant 0 | 0069 |
| D11 | Défis : récompenses et plafonds | Montants 0 ; plafonds 3 par jour, 10 par semaine, 6 par appareil et par jour | 0069 |
| D12 | Questions « Mieux se connaître » | 8 questions de départ (famille et enfants marquées sensibles), visibilité « moi seul » par défaut | 0069 |
| D13 | Fleur Premium : nombre par jour | 3 (`flowers_per_day`) ; la destinataire voit l'expéditeur, même sans Premium | 0070 |
| D14 | « Supprimer une conversation » | Pour moi seulement : l'historique disparaît de mon côté, le match reste ; un nouveau message la fait réapparaître | 0070 |
| D15 | Présence et dernière connexion | Le point vert apparaît dans les 5 dernières minutes ; l'heure relative de dernière connexion est visible seulement entre matchs actifs si les deux membres ont activé « Afficher mon activité » | 0070, 0085 |
| D16 | Connexion par code à 4 chiffres | Numéro vérifié par SMS une seule fois (inscription), puis numéro + code ; 5 erreurs → blocage 15 min ; 30 essais par heure et par adresse IP | 0071 |
| D17 | Code par défaut des comptes existants | 6236, changement obligatoire à la première connexion — **préproduction seulement** (`supabase/preproduction/codes_par_defaut.sql`) : un code connu de tous permet d'ouvrir un compte tant que son titulaire ne l'a pas changé | script |
| D18 | Code oublié | **Décision du propriétaire (08/12/2026) : réinitialisation par E-MAIL, plus par SMS** (le solde SMS Nimba est à 0, B3). Un lien/code est envoyé à l'e-mail du profil (`profile_contact_details`, migration 0129). **Bloquant** : aucun prestataire d'envoi d'e-mail n'est configuré (Nimba ne fait que du SMS) — à choisir et à poser en secret Edge avant activation. Mise en œuvre à coordonner avec la session qui gère l'inscription et l'e-mail (onboarding, `pin-login`). Ancienne valeur (abandonnée) : SMS valable 5 min, `sms_otp_exp = 300` | 0071 + 0129 + fonction Edge e-mail à créer |
| D19 | Numéro inconnu à la connexion | L'application propose de créer un profil ; l'existence d'un numéro est donc révélée (choix du propriétaire), freiné par 30 vérifications / 10 min par adresse IP | 0071 |
| C23 | Localisation pour lancer la recherche et distance affichée | Décision du propriétaire : le service de localisation du téléphone doit être activé avant de charger Découvrir, sans lecture ni stockage des coordonnées précises. La recherche reste fondée sur la ville du profil. Dans Mariage, la distance affichée est une estimation entre centres de villes/communes, arrondie à 5 km et à vol d'oiseau ; aucune position GPS n'est utilisée. | Mobile, migration aucune |
| C27 | Événements, réservations et billets | Djomy est choisi pour éprouver les billets payants en sandbox uniquement. ZAYA crée le billet après webhook signé et contrôle du montant/devise ; le navigateur ouvre le portail Djomy sandbox. Aucun paiement live n'est activé ; les achats Premium (0119), Boost (0122) et crédits (0124 : packs 1/5/10 crédits à 5 000/22 500/40 000 GNF, 1 crédit = 1 Boost, confirmés par le propriétaire) sont ouverts en sandbox seulement (02/12/2026). Durée du Boost PROVISOIRE : 60 min dans `app_config.boost_duration_minutes`, à confirmer. Les tarifs Premium/Boost sont confirmés ; frais marchands, durée du Boost et règles de remboursement restent à confirmer avant une mise en production des paiements. Un billet n'est confirmé qu'après relecture du statut chez Djomy pour la transaction liée à la commande ; durée de réservation (30 min) et limites anti-abus sont réglables dans `app_config`. | 0082 ; 0112 + 0117 en ligne (01/12/2026), secrets sandbox à poser par le propriétaire |
| C24 | Position dans une conversation | L’envoi est ponctuel, déclenché volontairement, précédé d’une confirmation claire ; les coordonnées restent uniquement dans le message privé entre les deux membres et ne servent ni au profil ni à la recherche. Aucun suivi en arrière-plan. | 0077 |

| C25 | Moderation des messages et infractions consecutives | Les termes graves et phrases de menace sont filtres cote serveur ; trois tentatives bloquees consecutives sans message conforme entre elles entrainent un bannissement serveur. Seuil configurable par `message_violation_ban_after` (defaut 3). La tentative est journalisee sans conserver le texte bloque. | 0079 |
| C26 | Changement du numero de telephone | Le membre confirme d'abord l'ancien numero par OTP, puis le nouveau numero par OTP avant la mise a jour. | Auth Supabase + Flutter |
| C28 | Durée du badge « Vient de s’inscrire » | 7 jours par défaut, réglable entre 1 et 30 jours par app_config.new_member_badge_days | Migration 0084 |
| C29 | Ville sur l’écran des appareils connectés | À l’ouverture de cet écran, demander une position ponctuelle au premier plan ; afficher et conserver uniquement la ville de la session courante. Écarter immédiatement latitude/longitude, ne pas suivre en arrière-plan. Chaque appareil doit ouvrir cet écran une fois pour renseigner ses détails. | 0096 + Flutter |
| C30 | Classement Destiny | Classement explicable limité à des préférences visibles, commune, projet de mariage renseigné, intérêts et langues communs. Aucun score fondé sur la confession, l’ethnie, la biométrie ou une inférence sensible ; les poids sont modifiables par l’administration. Valeurs par défaut provisoires dans `app_config.destiny_weights`. | Migration 0100 + console admin |
| C31 | Assistant IA de la console web | Fournisseur/modèle et budget d’usage à confirmer par le propriétaire. L’intégration est désactivée tant que `OPENAI_API_KEY` et `OPENAI_MODEL` ne sont pas définis comme secrets Edge ; aucune requête fournisseur ni dépense ne se produit sans cette configuration. Les brouillons restent à valider par un administrateur. | Secrets Supabase Edge, fonction `admin-assistant` |
| C32 | Déblocage des appels après échanges | 2 messages non retirés envoyés par chacun, valeur provisoire modifiable dans `app_config.calls_unlock_messages_per_member` (bornée de 1 à 20) ; le contrôle est côté serveur et le mobile affiche le déblocage. | Migration 0125 |
| C33 | Synthèse vocale / assistant IA vocal dans l'application mobile | **Décision du propriétaire (08/12/2026) : AUCUNE synthèse vocale IA.** L'écran Destiny (entrée vocale `speech_to_text`, voix `flutter_tts`, orbe 3D `model_viewer_plus`) est retiré de l'application ; ces dépendances et `assets/destiny/` sont supprimés. Ne pas réintroduire de synthèse ou de reconnaissance vocale sans accord explicite. (L'assistant IA de la console web d'administration, C31, est un sujet distinct, textuel.) | Flutter (`features/destiny` retiré), `pubspec.yaml` |
| C33 | Photos et vidéos du Foyer (03/12/2026) | Publiées sans examen préalable, comme les photos de profil depuis 0125 ; signalement et retrait par la modération ; 4 médias par publication, vidéo de 60 s et fichier de 15 Mo au plus ; jamais de photo d’auteur dans le fil (C15) ; vidéo ouverte dans le lecteur du téléphone (pas encore de lecteur intégré). Réglables dans `app_config` (`community_media_enabled`, `community_post_media_max`, `community_video_max_seconds`). **À confirmer** : examen préalable des vidéos ou non. | Migration 0135 |
