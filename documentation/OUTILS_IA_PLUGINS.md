# Plugins Claude Code installés sur la machine (2026-12-08)

> Note d'outillage, pas une fonctionnalité ZAYA. Concerne toutes les sessions Claude Code
> qui tournent sur cette machine (dossier `~/.claude`).

Le propriétaire a demandé d'installer deux marketplaces de plugins Claude Code
« pour économiser des jetons ». Installés tels quels, à sa demande explicite, après l'avoir
prévenu des limites ci-dessous.

## Ce qui a été fait

1. **`uv` / `uvx` installés** (installateur officiel Astral) dans
   `C:\Users\Mme Diallo\.local\bin`, ajouté au PATH utilisateur. Nécessaire à graphify
   (Python n'était pas réellement installé, seulement le raccourci Microsoft Store).
2. **`~/.claude/settings.json`** complété (le reste inchangé) :
   - `extraKnownMarketplaces` : `graphify` (github `Graphify-Labs/graphify`) et
     `obsidian-skills` (github `obsidianmd/obsidian-skills`).
   - `enabledPlugins` : `graphify@graphify` et `obsidian@obsidian-skills`.
3. Paquet PyPI `graphifyy==0.9.128` pré-téléchargé en cache (vérifié : `graphify 0.9.128`).

## À savoir (important)

- **Effet au prochain démarrage de session seulement.** Les sessions déjà ouvertes ne
  chargent pas les plugins tant qu'elles ne sont pas relancées.
- **graphify ajoute des hooks** qui lancent `uvx … graphify hook-guard …` à **chaque**
  `Read`, `Grep`, `Glob`, `Bash` et à chaque compactage, **dans toutes les sessions**.
  Sur cette machine partagée, cela peut **ralentir** chaque appel d'outil (sous-processus
  `uvx`, délai jusqu'à 10 s). C'est le comportement « tel quel » demandé.
- **graphify** interroge un graphe du code au lieu de lire/grep : utile surtout pour explorer
  un gros code inconnu. L'intérêt pour notre flux (fichiers connus, build d'APK) est limité.
- **obsidian-skills** concerne l'appli de notes Obsidian : **sans rapport avec ZAYA**, aucun
  gain de jetons. Installé uniquement parce que le propriétaire l'a demandé.
- Ces plugins **ne touchent pas** le code ZAYA, le dépôt, ni Supabase.

## Revenir en arrière

Dans `~/.claude/settings.json`, mettre les deux entrées de `enabledPlugins` à `false`
(ou retirer `extraKnownMarketplaces` + `enabledPlugins`), puis relancer les sessions.
Pour désactiver vite les hooks de tous les plugins sans rien retirer : `"disableAllHooks": true`.
