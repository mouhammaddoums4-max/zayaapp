# Design system ZAYA (application Rencontre)

## Référence de marque
Logo fourni par le propriétaire : symbole blanc sur fond rose-corail pour les surfaces colorées ; déclinaison en forme de cœur rose avec symbole blanc sur fond clair.
Fichiers : `mobile/flutter_app/assets/brand/zaya_logo.png` et `mobile/flutter_app/assets/brand/zaya_logo_color.png`.

L'interface est **originale** : elle reprend des conventions génériques d'applications mobiles (barre d'onglets inférieure, cartes à glisser avec boutons alternatifs, parcours par étapes avec barre de progression, panneaux qui regroupent des cartes, écran d'offre avec formules en cartes), sans reproduire les écrans, textes, icônes ou couleurs d'un concurrent (cahier des charges §3).

## Refonte plate du 01/12/2026 (demande du propriétaire)
« Fluide, rapide, plat », animations soignées, animation de match « superbe », mode sombre qui suit le téléphone.
- **Plat** : pas d'ombre ni de bordure sur les cartes ; la hiérarchie vient d'aplats. Les sections sont des
  **panneaux sable** (`ZPanel`) qui regroupent des **cartes blanches** ; les illustrations sont des aplats doux
  (`ZIllustratedCard`, `ZFlatIllustration`) ; les actions secondaires sont des **pilules** colorées (`ZPill`).
- **Onglets** : pastille qui glisse d'un onglet à l'autre (barre du bas et `TabBar` de toute l'application).
- **Premium** : écran immersif prune et or (carrousel d'avantages, formules en cartes, bouton blanc « Continuer »),
  reflet (`ZShine`) et étincelles (`ZSparkles`) qui s'arrêtent après quelques passages. Aucun prix barré, aucun
  compte à rebours ; « Meilleur prix » est calculé sur les tarifs publiés.
- Composants dans `lib/core/widgets.dart`, effets dans `lib/core/motion.dart`, tokens dans `lib/core/theme.dart`.

## Couleurs
Toutes les couleurs neutres ont une valeur claire et une valeur sombre (`ZColor.pair`) ; le choix se fait au dessin
selon le réglage du téléphone (`ZColor.dark`). Un aplat clair écrit `ZColor(0xFF……)` s'assombrit tout seul (même
teinte). Les couleurs de marque ne changent pas.

| Token | Clair | Sombre | Usage |
|---|---|---|---|
| `brand` | `#F23B78` | identique | Bouton principal, envoi, pastilles de nouveauté, « J'aime » |
| `brandSoft` | `#FCEAF0` | `#3A1F2A` | Fonds doux |
| `gradientStart` → `gradientEnd` | `#FA3976` → `#F36D5D` | identique | Dégradé rose-corail ZAYA |
| `ink` | `#111114` | `#F3F3F6` | Texte principal |
| `muted` | `#6B6B74` | `#A3A3AD` | Texte secondaire |
| `line` | `#EAEAEE` | `#2B2B33` | Traits |
| `bg` / `surface` | `#FFFFFF` / `#FFFFFF` | `#111115` / `#1C1C22` | Fond des pages / cartes et feuilles |
| `inverse` / `onInverse` | `#111114` / `#FFFFFF` | `#F3F3F6` / `#111114` | Élément plein (pastille d'onglet, puce forte) et son contenu |
| `sand` / `sandDeep` | `#F5F1EA` / `#EDE6DB` | `#19181A` / `#2A2724` | Panneaux de section |
| `blush`, `blushSoft`, `mint`, `sky`, `lilac`, `peach`, `lemon` | aplats pastel | aplats sombres de même teinte | Illustrations, tuiles de rubrique |
| `teal` | `#0FB69A` | identique | Boost |
| `indigo` | `#45457E` | `#7C7CD6` | Visites, fleurs |
| `gold` / `goldGradient` | `#A27F1C` / `#8E6E14 → #B8922E` | `#D9B24A` / identique | Premium |
| `verified` | `#1D7FE0` | identique | Badge bleu « Profil vérifié » (§22.8) |
| `danger` | `#D92D20` | `#FF6B5E` | Message bloqué, signalement |
| `success` | `#12805C` | `#3CC891` | Confirmations |

Règle : jamais `Colors.white` comme **fond** (utiliser `ZColors.surface` ou `ZColors.bg`) ; le blanc reste pour le
texte et les icônes posés sur une photo ou un aplat de marque. Un élément « plein » foncé utilise `inverse` /
`onInverse`, sinon il deviendrait illisible en mode sombre. Écrans volontairement sombres dans les deux thèmes :
match, Premium, appels.

## Typographie
- Titres : **Sora** (600–700), proche des formes rondes du logotype. Corps : **Inter** (400–700).
- Seules ces graisses sont embarquées (`assets/google_fonts`) : pas de 800.
- Échelle : 32 / 24 / 20 / 17 / 15 / 13 / 11. Titre d'en-tête : Sora 20 sur **tous** les écrans (`zScreenTitle`,
  02/12/2026) ; la barre du haut est fixe et ne change ni de couleur ni d'ombre au défilement.

## Espacements et formes
- Grille de 4 : 4, 8, 12, 16, 20, 24, 32, 40.
- Rayons : 14 (champs, puces), 20–22 (cartes), 26 (panneaux), 28 (carte de découverte), pilule pour les boutons.
- Cibles tactiles ≥ 48 × 48 dp.

## Navigation principale (02/12/2026)
**Mariage · Explorer · Affinités · Profil │ Foyer** — Foyer, séparé par un trait fin, est l'espace communauté.
Messages et Notifications sont des icônes en haut de chaque onglet, chacune avec son compteur (composant ZTopActions).
1. **Mariage** — cartes de profils (boutons ✕ / ♥), filtres en fenêtre du bas (Afficher, Tranche d'âge, Lieu,
   Confession, « Plus d'options » Premium ; pas de niveau d'études).
2. **Explorer** — « Pour toi » (dont le match du jour, puis « Chaque jour » : surprise et défis), Événements,
   Historique des likes envoyés.
3. **Affinités** — question du jour, « Mieux se connaître » et Pulse, carrousel des profils compatibles (fondu
   progressif sur les bords), connexions.
4. **Profil** — en-tête (complétude, petit rond blanc au cœur ZAYA), raccourcis, « Votre parcours » tant qu'il
   reste des étapes, offre, swipes, Boost et visites, projet de mariage, préférences, compte.
5. **Foyer** — la communauté : publications (conseils, idées et projets de mariage, questions), commentaires,
   réactions, enregistrements, cartes publicitaires ; toucher un auteur ouvre sa fiche (Passer, Compliment,
   Aimer). Règles et modération du serveur (C13–C15).

Une fiche de profil déjà en match n'affiche plus Aimer / Passer / Compliment, mais « Envoyer un message ».

Pastilles : likes reçus sur Explorer, messages non lus sur Messages. Détail des écrans :
[CARTE_ECRANS.md](CARTE_ECRANS.md).

## Mouvement
- Durées : 150 ms (micro), 240–360 ms (transitions, pastille d'onglet), 2,2 s pour la célébration de match.
- Célébration de match : les deux photos arrivent en tournoyant et se percutent (vibration), onde de choc, cœur qui
  éclot, gerbe de confettis et de cœurs au premier plan, puis titre, texte et boutons. Fermeture possible à tout
  moment.
- Reflets et étincelles : quelques passages puis arrêt (pas de boucle permanente).
- `MediaQuery.disableAnimations` respecté : tout s'affiche directement.
- Aucune animation ne bloque l'interaction.
