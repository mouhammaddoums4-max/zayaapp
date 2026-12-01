-- Active les appels audio et vidéo via le fournisseur LiveKit déjà configuré en secrets Edge.
-- L'autorisation des deux participants et du match actif reste vérifiée par livekit-token.
insert into public.app_config (key, value, description, is_public)
values ('calls_enabled', 'true'::jsonb, 'Autoriser les appels audio/vidéo sécurisés via LiveKit', true)
on conflict (key) do update set value = excluded.value, is_public = excluded.is_public;
