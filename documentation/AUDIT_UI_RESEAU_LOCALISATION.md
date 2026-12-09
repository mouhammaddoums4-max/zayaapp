# Audit : stabilité UI, réseau/hors-ligne, cache images, localisation GPS

Document de transmission (propriétaire → développement). Il distingue **fait / vérifié**, **à faire**
et **spéc à implémenter**. Rien n'est marqué « terminé » sans analyse ou test réel (voir AGENTS.md).

Dernière mise à jour : 2026-12-09. Branche : `lot/verification-preview`.

---

## 1. Déconnexion automatique quand internet tombe — CORRIGÉ (à tester sur appareil)

**Cause trouvée.** Dans `lib/app.dart`, `Session._loadMe()` mettait `me = null` sur **toute** exception, y
compris une simple coupure réseau. L'écran racine (`_RootGate`) renvoyait alors vers l'accueil/connexion
(`WelcomeScreen`) alors que la session locale Supabase était toujours valide → l'utilisateur semblait déconnecté.

**Correctif livré** (`lib/app.dart`) :
- Nouveau champ `Session.offline`. En cas d'échec de chargement **avec session locale présente**
  (`repo.isSignedIn`), on **ne déconnecte pas** : on garde le profil déjà connu et on passe `offline = true`.
- Nouvel écran `_OfflineReconnectScreen` (au lieu de `WelcomeScreen`) au démarrage hors ligne : garde la
  session, réessaie toutes les 6 s et à chaque retour au premier plan, et bascule seul vers l'accueil au
  retour du réseau. Bouton « Réessayer » + « Se déconnecter » explicite.
- Bandeau `_OfflineBanner` non bloquant (flottant en haut, **ne décale pas** le contenu) quand le profil est
  déjà chargé mais le réseau coupé ; disparaît au retour du réseau.
- Journalisation : `debugPrint('[réseau] …')` sur le basculement hors ligne.

**Déjà en place** : `supabase_repository.signOut()` utilise `SignOutScope.local` ; Supabase persiste déjà la
session d'auth localement jusqu'à expiration normale.

**Reste à faire (amélioration)** :
- Mettre en cache le **profil** (`MyProfile` → JSON dans `SharedPreferences`) pour afficher l'app complète en
  cold-start hors ligne, au lieu de l'écran de reconnexion. Aujourd'hui, sans réseau au tout premier lancement,
  on montre l'écran de reconnexion (la session est gardée, mais le fil n'est pas affichable sans données).
- Optionnel : ajouter `connectivity_plus` pour réagir instantanément au retour réseau (actuellement : essais
  périodiques + reprise au premier plan, suffisant et sans dépendance nouvelle).

**Critères d'acceptation** : couper le wifi/données en usage → l'utilisateur **reste** dans l'app, bandeau
hors ligne visible, aucune redirection vers la connexion ; au retour réseau, resynchronisation automatique.

---

## 2. Chargement des images de profil — DÉJÀ SOLIDE (une amélioration possible)

`lib/core/image_cache.dart` fait déjà l'essentiel de ce qui est demandé :
- **Cache disque** (`cached_network_image` + `flutter_cache_manager`), cache privé purgé à la déconnexion.
- **Placeholder léger** derrière chaque image (`ColoredBox(ZColors.line)`) qui **réserve la place** →
  pas de décalage quand l'image arrive.
- **Décodage à la taille d'affichage** (`zayaResizeImageForBox`) → mémoire maîtrisée sur téléphones modestes.
- **Apparition en fondu** (`frameBuilder` + `AnimatedOpacity`), `gaplessPlayback` → pas de clignotement.
- Préchauffage des photos proches du fil au lancement (`Session._warmPhotos`), sans bloquer l'accueil.

**Reste à faire (amélioration)** :
- Priorité aux éléments **visibles** : précharger d'abord les cartes à l'écran (fenêtre du `PageView`/liste),
  puis les suivantes. Aujourd'hui `_warmPhotos` précharge par lots sans priorité stricte au viewport.
- Vérifier que **tous** les appelants d'images passent une taille fixe (`width`/`height` ou un parent à
  taille contrainte) pour garantir zéro reflow (voir §3).

---

## 3. Stabilité UI (layout shift / jank) — AUDIT + RÈGLES

Symptômes rapportés : éléments qui tremblent, se déplacent puis reviennent à l'ouverture des écrans.

**Déjà traité à la source** :
- Décalage au sortir du démarrage : `_RootGateState` attend la stabilisation des marges système avant
  d'afficher l'écran suivant (anti-décalage documenté dans le code).
- Splash animé stable (`ZayaSplash`) remplaçant le spinner nu ; positions déterministes.

**Causes de décalage à chasser (règles pour tous les écrans)** :
1. **Images sans taille réservée** → toujours fournir une taille ou un `AspectRatio`/parent contraint
   (utiliser `ZayaNetworkImage` qui réserve déjà la place ; éviter `Image.network` nu).
2. **Contenu asynchrone qui pousse la mise en page** (texte/compteur qui apparaît) → réserver la hauteur
   (placeholder/skeleton de même hauteur), ne pas passer de 0 à N lignes.
3. **`FadeSlideIn`** (glissement d'entrée) : garder `index` petit et cohérent ; ne pas l'empiler sur des
   éléments dont la taille change encore (sinon « tremble puis revient »).
4. **Rebuilds inutiles** : isoler les `AnimatedBuilder`/`ValueListenableBuilder` au plus près du widget animé
   (déjà le cas pour le bandeau système `zNavBand`).
5. **Barre système / clavier** : lire les marges via `MediaQuery` et ne pas animer la taille d'un conteneur
   en même temps qu'un changement de `viewInsets`.
6. **Interrupteurs / Switch** : utiliser `Switch.adaptive`/`SwitchListTile.adaptive` et piloter l'état par
   `setState` sur la valeur réelle (pas d'état local désynchronisé du modèle) pour éviter le « saut » visuel.

**Méthode recommandée** : activer l'overlay de performance (`flutter run --profile`), repérer les écrans qui
dépassent 16 ms/frame, et corriger par écran (constraints, `const`, `RepaintBoundary` sur les zones animées).

---

## 4. Localisation GPS & personnes à proximité — SPÉC À IMPLÉMENTER

Dépendances déjà présentes : `geolocator`, `geocoding`. Permissions Android déjà déclarées
(`ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`).

**Déjà livré (inscription)** : à l'étape « Où habitez-vous ? », bouton « Utiliser ma position » qui
géocode la position réelle en ville + pays et présélectionne la ville du référentiel et la nationalité.
Seule la ville choisie est visible ; la position exacte n'est pas envoyée au serveur à cette étape.

**À implémenter (proximité)** :
1. **Position réelle** : `Geolocator.getCurrentPosition(LocationSettings(accuracy: high))` quand la
   localisation est activée et autorisée (pas d'approximation IP).
2. **Mise à jour au déplacement** : `Geolocator.getPositionStream(LocationSettings(distanceFilter: 500))`
   (ex. actualiser au-delà de ~500 m), à une fréquence raisonnable, en envoyant au serveur une position
   **arrondie** (jamais les coordonnées exactes).
3. **Stockage serveur** : coordonnées de l'utilisateur dans une table protégée par RLS ; **le calcul de
   distance se fait côté serveur** (fonction `security definer`), qui ne renvoie qu'une **distance en km**
   (arrondie : 2, 5, 10, 20 km), jamais la latitude/longitude d'autrui. (Règle AGENTS : confidentialité.)
4. **« Personnes à proximité »** : tri/filtre par distance réelle renvoyée par le serveur.
5. **États & messages clairs** :
   - Localisation désactivée → inviter à l'activer (message clair), lien vers les réglages.
   - Autorisation refusée (`deniedForever`) → expliquer comment l'activer dans les paramètres du téléphone
     (`Geolocator.openAppSettings()`).
6. **Hors ligne** : conserver la **dernière position connue** (`Geolocator.getLastKnownPosition()` +
   cache local) et actualiser au retour du réseau.

**Migrations SQL nécessaires** (à créer, numérotées) : colonne/position géographique + fonction de distance
`security definer` (`set search_path = public`). Ne jamais exposer les coordonnées exactes.

---

## 5. Autres demandes UI

- **Inscription simple et rapide — FAIT.** Les étapes facultatives affichent déjà « Passer cette étape » ;
  ajout d'un raccourci **« Compléter plus tard »** (sur les étapes facultatives) qui saute directement à la
  vérification du téléphone. Le reste du profil se complète après l'inscription.
  Fichier : `lib/features/onboarding/onboarding_flow.dart`.
- **Centres d'intérêt avec icônes — FAIT.** Helper `interestIcon()` (`core/widgets.dart`) : petite icône par
  intérêt, cohérente. Utilisé à la sélection (édition de profil, puces avec icône toujours visible) et à
  l'affichage sur les profils (`ZTag(icon:)`).
- **Profils « likes » reçus (non-premium) — CONTRAINTE SERVEUR.** La demande « mettre le profil en arrière-plan
  plutôt que flouté » ne s'applique pas tel quel : pour un compte gratuit, le serveur **n'envoie jamais**
  la photo ni le nom (confidentialité, règle AGENTS). L'app affiche donc une vignette « Profil masqué »
  (pas un vrai profil flouté). Montrer un vrai profil atténué exigerait d'envoyer les données aux comptes
  gratuits → à décider avec le propriétaire (impact confidentialité). Aucun changement fait.
- **Espace achat Premium** : refonte de la présentation (comparatif, hiérarchie, appels à l'action) — à faire.

---

## Récapitulatif livré dans ce lot (vérifié : `flutter analyze` sans erreur)

- Foyer : cartes de publication arrondies + ombre + séparateur ; carte de sondage repensée (barres %
  animées, choix en tête, vote coché, durée restante) ; compositeur de sondage (suppression de choix, durée).
- Anniversaires : effet de fête (confettis `core/confetti.dart`), en-tête festif, médaillon gâteau.
- Démarrage : splash de marque animé `ZayaSplash` (remplace le spinner nu).
- Inscription : localisation réelle (ville + pays) via GPS.
- Réseau : plus de déconnexion automatique hors ligne ; écran de reconnexion + bandeau non bloquant + resync.
