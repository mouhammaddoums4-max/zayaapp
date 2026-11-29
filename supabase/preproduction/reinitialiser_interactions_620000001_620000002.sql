-- Réinitialisation demandée le 29/11/2026 pour les deux comptes d'essai.
-- Cible : projet Supabase lié « zaya-production », documenté comme préproduction.
-- À coller dans Supabase > SQL Editor. Le script conserve les comptes, profils, crédits et historiques financiers.
-- Il efface les likes, passages, swipes, matchs et messages de ces deux comptes avec tous leurs interlocuteurs.
-- Les signalements sont conservés et détachés des matchs supprimés. Exécution transactionnelle.

begin;

do $reset$
declare
  v_users uuid[];
  v_user_count int;
  v_match_ids uuid[];
  v_matches_deleted int := 0;
  v_interests_deleted int := 0;
  v_passes_deleted int := 0;
  v_swipes_deleted int := 0;
  v_messages_count int := 0;
  v_views_deleted int := 0;
  v_media_objects text[];
  v_submission_objects text[];
  v_has_media_reviews boolean := false;
begin
  select array_agg(u.id order by u.id), count(*)::int
    into v_users, v_user_count
  from auth.users u
  where right(regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g'), 9)
        in ('620000001', '620000002');

  if v_user_count <> 2 or cardinality(v_users) <> 2 then
    raise exception 'RESET_ABORTED: expected exactly two auth users for phone suffixes 620000001 and 620000002; found %',
      coalesce(v_user_count, 0);
  end if;
  if (select count(*) from public.profiles p where p.id = any(v_users)) <> 2 then
    raise exception 'RESET_ABORTED: both accounts must have an existing profile';
  end if;

  perform 1 from public.profiles p where p.id = any(v_users) for update;
  select coalesce(array_agg(m.id), '{}'::uuid[]) into v_match_ids
    from public.matches m
    where m.user_a = any(v_users) or m.user_b = any(v_users);

  select count(*)::int into v_messages_count
    from public.messages m where m.match_id = any(v_match_ids);

  select array_agg(distinct p.bucket_id || '/' || p.object_path)
    into v_media_objects
  from (
    select case when m.message_kind = 'voice' then 'chat-voice' else 'chat-media' end as bucket_id,
           m.media_path as object_path
    from public.messages m
    where m.match_id = any(v_match_ids) and m.media_path is not null
  ) p;

  -- Les comptes-rendus de modération sont conservés. Si une pièce jointe a déjà été examinée,
  -- on arrête avant toute suppression pour éviter de casser sa piste de contrôle.
  if to_regclass('public.chat_media_reviews') is not null
     and to_regclass('public.chat_media_submissions') is not null then
    execute $sql$
      select exists (
        select 1
        from public.chat_media_reviews r
        join public.chat_media_submissions s on s.id = r.submission_id
        where s.match_id = any($1)
      )
    $sql$ into v_has_media_reviews using v_match_ids;
    if v_has_media_reviews then
      raise exception 'RESET_ABORTED: a conversation attachment has a moderation review; preserve its audit record first';
    end if;
  end if;

  if to_regclass('public.chat_media_submissions') is not null then
    execute $sql$
      select array_agg(distinct 'chat-media/' || storage_path)
      from public.chat_media_submissions
      where match_id = any($1)
    $sql$ into v_submission_objects using v_match_ids;
    v_media_objects := coalesce(v_media_objects, '{}'::text[]) || coalesce(v_submission_objects, '{}'::text[]);
    execute 'delete from public.chat_media_submissions where match_id = any($1)'
      using v_match_ids;
  end if;

  if to_regclass('public.reports') is not null and cardinality(v_match_ids) > 0 then
    update public.reports set match_id = null where match_id = any(v_match_ids);
  end if;

  delete from public.interests i
    where i.from_user = any(v_users) or i.to_user = any(v_users);
  get diagnostics v_interests_deleted = row_count;

  delete from public.passes p
    where p.from_user = any(v_users) or p.to_user = any(v_users);
  get diagnostics v_passes_deleted = row_count;

  -- swipe_events est append-only en usage normal ; cette maintenance d'essai retire uniquement
  -- les entrées impliquant les deux comptes et remet leur période de swipe à zéro.
  alter table public.swipe_events disable trigger swipe_events_append_only;
  delete from public.swipe_events s
    where s.user_id = any(v_users) or s.target_id = any(v_users);
  get diagnostics v_swipes_deleted = row_count;
  alter table public.swipe_events enable trigger swipe_events_append_only;
  delete from public.swipe_periods sp where sp.user_id = any(v_users);

  -- L'activité de visite alimente les compteurs et la rubrique « Profils visités ».
  -- Effacer les deux sens remet les comptes à l'état neuf et retire leurs visites des statistiques d'autrui.
  delete from public.profile_views v
    where v.viewer = any(v_users) or v.viewed = any(v_users);
  get diagnostics v_views_deleted = row_count;

  -- La suppression du match supprime ses messages et leurs réactions/données de conversation en cascade.
  delete from public.matches m where m.id = any(v_match_ids);
  get diagnostics v_matches_deleted = row_count;

  if to_regclass('public.member_signals') is not null then
    execute 'delete from public.member_signals where user_id = any($1)' using v_users;
  end if;
  if to_regclass('public.member_notifications') is not null then
    execute 'delete from public.member_notifications where user_id = any($1) and kind in (''like'', ''match'', ''message'')'
      using v_users;
  end if;

  insert into public.audit_log (actor, action, entity, entity_id, new_value, reason)
  values (
    null,
    'test_interactions_reset',
    'profiles',
    array_to_string(v_users, ','),
    jsonb_build_object(
      'profiles_kept', 2,
      'matches_deleted', v_matches_deleted,
      'messages_deleted', v_messages_count,
      'profile_views_deleted', v_views_deleted,
      'interests_deleted', v_interests_deleted,
      'passes_deleted', v_passes_deleted,
      'swipe_events_deleted', v_swipes_deleted
    ),
    'Requested by the project owner: reset test-account interactions; preserve users and financial history.'
  );

  raise notice 'Reset complete: % matches, % messages, % likes, % passes, % swipe records and % profile views removed; profiles retained.',
    v_matches_deleted, v_messages_count, v_interests_deleted, v_passes_deleted, v_swipes_deleted, v_views_deleted;
  if coalesce(cardinality(v_media_objects), 0) > 0 then
    raise notice 'Remove these private Storage objects after the SQL transaction: %',
      array_to_string(v_media_objects, ', ');
  end if;
end;
$reset$;

commit;
