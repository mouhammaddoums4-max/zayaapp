# Design system ZAYA (application Rencontre)

## Référence de marque
Logo fourni par le propriétaire : symbole blanc sur fond rose-corail pour les surfaces colorées ; déclinaison en forme de cœur rose avec symbole blanc sur fond clair.
Fichiers : `mobile/flutter_app/assets/brand/zaya_logo.png` et `mobile/flutter_app/assets/brand/zaya_logo_color.png`.

L'interface est **originale** : elle reprend des conventions génériques d'applications mobiles (barre d'onglets inférieure, cartes à glisser avec boutons alternatifs, parcours par étapes avec barre de progression), sans reproduire les écrans, textes, icônes ou couleurs d'un concurrent (cahier des charges §3).

## Couleurs

| Token | Valeur | Usage |
|---|---|---|
| `brand` | `#F23B78` | Actions principales et like |
| `brandDark` | `#D72B63` | État pressé |
| `brandSoft` | `#FCEAF0` | Fonds doux et puces sélectionnées |
| `gradientStart` → `gradientEnd` | `#FA3976` → `#F36D5D` | Dégradé rose-corail ZAYA |
| `ink` | `#111114` | Texte principal et bulles envoyées |
| `muted` | `#6B6B74` | Texte secondaire (contraste AA sur blanc) |
| `line` | `#EAEAEE` | Bordures |
| `surface` / `bg` | `#FFFFFF` / `#FFFFFF` | Cartes et fond |
| `verified` | `#1D7FE0` | Badge bleu « Profil vérifié » (§22.8) |
| `premium` | `#C8962E` | Badge Premium (or) — distinct du badge vérifié (§41) |
| `danger` | `#B42318` | Message bloqué, signalement (rouge sombre, distinct du rose de marque) |
| `success` | `#12805C` | Confirmations |

## Typographie
- Titres : **Sora** (600–700), proche des formes rondes du logotype. Corps : **Inter** (400–600).
- Échelle : 32 / 24 / 20 / 17 / 15 / 13 / 11.

## Espacements et formes
- Grille de 4 : 4, 8, 12, 16, 20, 24, 32, 40.
- Rayons : 14 (champs, boutons), 20 (cartes), 28 (carte de découverte), pilule pour les puces.
- Cibles tactiles ≥ 48 × 48 dp.

## Navigation principale (5 onglets, décision C16)
1. **Découvrir** — cartes de profils (glisser ou boutons ✕ / ♥).
2. **Explorer** — intérêts reçus en tête (compteur gratuit, liste Premium), puis sélections thématiques.
3. **Messages** — nouveaux matchs, conversations, bouclier de sécurité.
4. **Communauté** — fil « Pour vous » et communautés thématiques ; publier ou commenter exige un profil vérifié.
5. **Profil** — mon profil, vérification, centre de confidentialité, abonnements, paiements.

Pastilles : intérêts reçus sur Explorer, messages non lus sur Messages. Détail des écrans :
[CARTE_ECRANS.md](CARTE_ECRANS.md).

## Mouvement
- Durées : 150 ms (micro), 250 ms (transitions), 600 ms max (animation de match).
- `MediaQuery.disableAnimations` respecté : animations réduites à 0.
- Aucune animation ne bloque l'interaction.
