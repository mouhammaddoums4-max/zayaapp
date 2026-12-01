# Console web ZAYA

Console Vite/TypeScript connectée directement à Supabase avec une clé **publishable** et l’authentification e-mail/mot de passe. Elle ne contient aucune clé service_role.

## Lancer localement

1. Copier `.env.example` vers `.env.local`.
2. Renseigner `VITE_SUPABASE_URL` et `VITE_SUPABASE_PUBLISHABLE_KEY`.
3. Dans ce dossier, exécuter `npm install`, puis `npm run dev`.
4. Ouvrir l’adresse locale indiquée par Vite et se connecter avec un compte admin déjà provisionné dans Supabase Auth, dont l’e-mail est confirmé. Le rôle approprié doit aussi exister dans `staff_roles`. La console ne propose aucune inscription ; provisionner un compte admin est une opération réservée à l’équipe habilitée.

La construction statique se fait avec `npm run build` et produit `dist/`. Aucun hébergement public n’est configuré par ce dépôt.

## Fonctions disponibles

- Revue des photos en attente et approbation/refus avec motif ; les photos privées sont ouvertes via des URL signées à courte durée.
- Publication d’événements gratuits, codes promotionnels et annulation.
- Publication et archivage de notifications système générales.
- Réglages admin de Destiny, Magic, compléments Fleur et poids explicables.
- Tableau de bord visuel avec indicateurs agrégés, recherche des membres par nom, numéro ou identifiant, et file de photos regroupée par membre avec validation multiple.
- Assistant IA ZAYA pour l’analyse et la préparation de brouillons de campagnes / notifications. Il ne publie rien et n’obtient pas accès aux photos, messages, coordonnées ou données sensibles.
- La Communauté est désactivée et son historique reste conservé.
- La vente payante de billets et les achats Boost restent bloqués tant qu’un prestataire, les montants et les règles commerciales n’ont pas été configurés.

Les appels privilégiés sont des RPC Supabase qui contrôlent le rôle serveur. Les contrôles de l’interface ne remplacent jamais les règles de la base.

## Assistant IA

L’Edge Function admin-assistant vérifie la session et le rôle côté Supabase, puis utilise uniquement les compteurs agrégés du tableau de bord. La clé du fournisseur ne doit jamais être placée dans le navigateur ni dans Git. L’assistant reste inactif tant que les secrets OPENAI_API_KEY et OPENAI_MODEL ne sont pas configurés dans les secrets Edge Functions. Leur configuration active les appels facturables du fournisseur ; le modèle et le budget doivent être choisis par le propriétaire. Sans ces secrets, aucun texte n’est envoyé à un fournisseur d’IA.
