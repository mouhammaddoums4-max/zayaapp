-- ZAYA — MISE À JOUR : migration 0141 (préférences de notifications Compliment et Appel).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.member_notification_preferences') is null or to_regprocedure('public.save_my_notification_preferences(boolean,jsonb)') is null then raise exception 'La migration 0087 (préférences de notifications) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0141_notification_preferences_all_events.sql
do $zaya$
begin
  if position('flower' in pg_get_functiondef('public.save_my_notification_preferences(boolean,jsonb)'::regprocedure)) > 0
    and position('call' in pg_get_functiondef('public.save_my_notification_preferences(boolean,jsonb)'::regprocedure)) > 0 then
    raise notice '0141_notification_preferences_all_events : déjà présente, ignorée';
  else
    execute $m0141$
-- Toutes les notifications push déjà émises par le serveur peuvent être réglées par le membre.

alter table public.member_notification_preferences
  alter column categories set default
    '{"message":true,"match":true,"like":true,"visit":true,"premium":true,"verification":true,"birthday":true,"flower":true,"call":true}'::jsonb;

update public.member_notification_preferences
set categories = jsonb_set(
  jsonb_set(categories, '{flower}', coalesce(categories -> 'flower', 'true'::jsonb)),
  '{call}',
  coalesce(categories -> 'call', 'true'::jsonb)
)
where not (categories ? 'flower') or not (categories ? 'call');

create or replace function public.save_my_notification_preferences(p_push_enabled boolean, p_categories jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_allowed text[] := array['message','match','like','visit','premium','verification','birthday','flower','call'];
  v_count int;
  v_invalid int;
  v_categories jsonb;
  v_preferences public.member_notification_preferences;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_push_enabled is null or jsonb_typeof(p_categories) <> 'object' then
    raise exception 'INVALID_NOTIFICATION_PREFERENCES';
  end if;
  select count(*), count(*) filter (where key <> all(v_allowed) or jsonb_typeof(value) <> 'boolean')
    into v_count, v_invalid from jsonb_each(p_categories);
  if v_count not in (7, cardinality(v_allowed)) or v_invalid <> 0
    or not (p_categories ?& array['message','match','like','visit','premium','verification','birthday']) then
    raise exception 'INVALID_NOTIFICATION_PREFERENCES';
  end if;
  v_categories := p_categories || jsonb_build_object(
    'flower', coalesce(p_categories -> 'flower', 'true'::jsonb),
    'call', coalesce(p_categories -> 'call', 'true'::jsonb)
  );
  insert into public.member_notification_preferences(user_id, push_enabled, categories, updated_at)
    values (v_me, p_push_enabled, v_categories, now())
    on conflict (user_id) do update set push_enabled = excluded.push_enabled,
      categories = excluded.categories, updated_at = excluded.updated_at;
  select * into v_preferences from public.member_notification_preferences where user_id = v_me;
  return jsonb_build_object('push_enabled', v_preferences.push_enabled, 'categories', v_preferences.categories);
end;
$$;

revoke execute on function public.save_my_notification_preferences(boolean, jsonb) from public, anon;
grant execute on function public.save_my_notification_preferences(boolean, jsonb) to authenticated;
$m0141$;
    raise notice '0141_notification_preferences_all_events : appliquée';
  end if;
end $zaya$;

commit;
