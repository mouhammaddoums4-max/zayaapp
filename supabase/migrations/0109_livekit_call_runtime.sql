-- Configure l'activation serveur des appels. Ils restent désactivés tant que les frais d'usage
-- et les paramètres opérationnels ne sont pas validés par le propriétaire.
insert into public.app_config (key, value, description, is_public)
values ('calls_enabled', 'false'::jsonb, 'Autoriser les appels audio/vidéo sécurisés via LiveKit', true)
on conflict (key) do nothing;
