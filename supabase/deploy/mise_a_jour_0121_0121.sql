-- ZAYA — MISE À JOUR : migration 0121 (e-mail facultatif, effacement réel des comptes supprimés, décès).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.account_deletion_requests') is null or to_regprocedure('public.export_my_data()') is null then raise exception 'Le socle ZAYA (suppression de compte et export) doit d''abord être installé.'; end if;
  if to_regprocedure('public.export_my_data_0008()') is not null and to_regclass('public.member_contacts') is null then raise exception 'État inattendu : export_my_data_0008 existe déjà sans la table member_contacts.'; end if;
end $zaya$;

-- ═════════════════════════════ 0121_donnees_compte_email_deces.sql
do $zaya$
begin
  if to_regclass('public.member_contacts') is not null and to_regprocedure('public.purge_due_account_deletions(integer)') is not null and to_regprocedure('public.admin_close_deceased_account(uuid,text)') is not null then
    raise notice '0121_donnees_compte_email_deces : déjà présente, ignorée';
  else
    execute $m0121$
-- 0121 : données du compte (demandes du propriétaire du 01/12/2026).
--
-- 1. E-mail facultatif, saisi à l'inscription ou dans les Réglages. La connexion reste uniquement par numéro + code :
--    l'e-mail sert aux notifications et aux autres communications. Table privée, lisible par le seul membre.
-- 2. Effacement réel à la fin du délai de suppression. Un DELETE du profil est impossible : il emporterait en cascade
--    des historiques append-only (portefeuille, récompenses, swipes) ou serait bloqué par les commandes et
--    transactions. Le compte est donc ANONYMISÉ : toutes les données personnelles sont effacées, la ligne du profil
--    reste comme coquille anonyme pour les historiques financiers et Premium (jamais modifiés). Les fichiers
--    (photos, selfies, médias) sont mis en file et effacés par la fonction Edge purge-storage.
-- 3. Décès : un membre le signale depuis le profil (motif « deceased » du signalement existant) ; l'équipe vérifie,
--    puis clôture le compte, qui est effacé à l'issue d'un délai réglable (contestation possible auprès de l'équipe).

-- ───────────── 1. E-mail de contact
create table public.member_contacts (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  email text check (email is null or (char_length(email) between 6 and 254
                                      and email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')),
  email_verified_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.member_contacts enable row level security;
create policy member_contacts_select_own on public.member_contacts
  for select to authenticated using (user_id = auth.uid());
revoke all on public.member_contacts from anon;
revoke insert, update, delete on public.member_contacts from authenticated;
grant select on public.member_contacts to authenticated;

create function public.set_my_email(p_email text) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.profiles where id = v_me and status <> 'deleted') then
    raise exception 'PROFILE_NOT_FOUND';
  end if;
  if v_email is not null and (char_length(v_email) not between 6 and 254
                              or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$') then
    raise exception 'INVALID_EMAIL';
  end if;
  insert into public.member_contacts (user_id, email)
    values (v_me, v_email)
  on conflict (user_id) do update
    set email = excluded.email,
        email_verified_at = case when member_contacts.email is distinct from excluded.email then null
                                 else member_contacts.email_verified_at end,
        updated_at = now();
  return v_email;
end;
$$;

create function public.my_contact_email() returns text
language sql stable security definer set search_path = public as $$
  select c.email from public.member_contacts c where c.user_id = auth.uid();
$$;

revoke execute on function public.set_my_email(text), public.my_contact_email() from public, anon;
grant execute on function public.set_my_email(text), public.my_contact_email() to authenticated;

-- L'export des données comprend l'e-mail.
alter function public.export_my_data() rename to export_my_data_0008;
create function public.export_my_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return public.export_my_data_0008()
    || jsonb_build_object('contact_email', public.my_contact_email(), 'exported_at', now());
end;
$$;
revoke execute on function public.export_my_data_0008() from public, anon, authenticated;
revoke execute on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;

-- ───────────── 2. Effacement réel des comptes
alter table public.account_deletion_requests
  add column reason text not null default 'member_request' check (reason in ('member_request', 'deceased')),
  add column requested_by uuid,
  add column purged_at timestamptz,
  add column purge_report jsonb;

insert into public.app_config (key, value, description, is_public)
values ('deceased_account_purge_days', '30'::jsonb,
        'Délai entre la clôture d’un compte pour décès et son effacement (contestation possible)', false)
on conflict (key) do nothing;

create schema if not exists private;
create table private.storage_purge_queue (
  id bigserial primary key,
  bucket text not null,
  path text not null,
  user_id uuid not null,
  queued_at timestamptz not null default now(),
  attempts int not null default 0,
  last_error text,
  done_at timestamptz,
  unique (bucket, path)
);
revoke all on private.storage_purge_queue from public, anon, authenticated;
revoke all on sequence private.storage_purge_queue_id_seq from public, anon, authenticated;

-- Une demande de suppression pour décès ne s'annule pas depuis l'application ; un compte effacé non plus.
create or replace function public.cancel_account_deletion() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_req public.account_deletion_requests;
begin
  delete from public.account_deletion_requests
   where user_id = auth.uid() and purged_at is null and reason = 'member_request'
  returning * into v_req;
  if not found then raise exception 'NO_DELETION_REQUEST'; end if;
  if v_req.previous_status in ('active', 'paused') then
    perform set_config('zaya.internal', '1', true);
    update public.profiles set status = v_req.previous_status where id = auth.uid() and status = 'hidden';
    perform set_config('zaya.internal', '0', true);
  end if;
end;
$$;

-- Efface les données personnelles d'un compte. Interne : appelée par purge_due_account_deletions().
-- Tables jamais touchées : historiques append-only (déclencheur forbid_change) et tables de la liste « garder ».
create function public.purge_account(p_user uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_keep constant text[] := array[
    'public.profiles', 'public.account_deletion_requests', 'public.consents', 'public.premium_grants',
    'public.premium_events', 'public.transactions', 'public.transaction_events', 'public.reports',
    'public.sanctions', 'public.audit_log', 'public.wallets', 'public.member_wallets'];
  v_fk record;
  v_col record;
  v_sets text[] := '{}';
  v_done text[] := '{}';
  v_errors jsonb := '{}'::jsonb;
  v_files int := 0;
  v_n int;
begin
  if not exists (select 1 from public.profiles where id = p_user) then raise exception 'PROFILE_NOT_FOUND'; end if;
  perform set_config('zaya.internal', '1', true);

  -- Fichiers à effacer par la fonction Edge purge-storage (dossier du membre, photos, versions floutées, selfies).
  with files(bucket, path) as (
    select o.bucket_id, o.name from storage.objects o where (storage.foldername(o.name))[1] = p_user::text
    union select 'profile-photos', ph.storage_path from public.profile_photos ph
           where ph.user_id = p_user and ph.storage_path is not null
    union select 'profile-photos-blur', ph.blur_path from public.profile_photos ph
           where ph.user_id = p_user and ph.blur_path is not null
    union select 'verification', r.selfie_path from public.verification_requests r
           where r.user_id = p_user and r.selfie_path is not null
  ), queued as (
    insert into private.storage_purge_queue (bucket, path, user_id)
      select f.bucket, f.path, p_user from files f where f.bucket is not null
      on conflict (bucket, path) do nothing
    returning 1
  )
  select count(*)::int into v_files from queued;

  -- Lignes rattachées au membre par une clé étrangère « on delete cascade », sauf historiques et liste « garder ».
  -- Noms toujours qualifiés (schéma.table) : regclass::text omet « public. » et rendrait la liste « garder » inopérante.
  for v_fk in
    select format('%I.%I', n.nspname, cl.relname) as tbl, a.attname as col
      from pg_constraint c
      join pg_class cl on cl.oid = c.conrelid
      join pg_namespace n on n.oid = cl.relnamespace
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
     where c.contype = 'f' and c.confdeltype = 'c' and array_length(c.conkey, 1) = 1
       and c.confrelid in ('public.profiles'::regclass, 'auth.users'::regclass)
       and format('%I.%I', n.nspname, cl.relname) <> all (v_keep)
       and not exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
                        where t.tgrelid = c.conrelid and not t.tgisinternal
                          and (p.proname = 'forbid_change' or p.prosrc like '%APPEND_ONLY%'))
     order by 1, 2
  loop
    begin
      execute format('delete from %s where %I = $1', v_fk.tbl, v_fk.col) using p_user;
      get diagnostics v_n = row_count;
      if v_n > 0 then v_done := v_done || (v_fk.tbl || ':' || v_n); end if;
    exception when others then
      v_errors := v_errors || jsonb_build_object(v_fk.tbl, sqlerrm);
    end;
  end loop;

  -- Profil : chaque colonne revient à sa valeur par défaut (vide), sauf l'identité technique et l'état.
  for v_col in
    select column_name from information_schema.columns
     where table_schema = 'public' and table_name = 'profiles' and is_generated = 'NEVER'
       and column_name not in ('id', 'account_type', 'status', 'display_name', 'verification_status',
                               'is_phone_verified', 'created_at', 'updated_at', 'last_active_at')
  loop
    v_sets := v_sets || format('%I = default', v_col.column_name);
  end loop;
  execute format('update public.profiles set %s, display_name = %L, status = %L, verification_status = %L,
                  is_phone_verified = false where id = $1',
                 array_to_string(v_sets, ', '), 'Compte supprimé', 'deleted', 'not_requested')
    using p_user;

  -- Compte de connexion : numéro et e-mail retirés (le numéro redevient libre), accès coupé.
  begin
    execute 'update auth.users set phone = null, email = null where id = $1' using p_user;
    if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users'
               and column_name = 'phone_confirmed_at') then
      execute 'update auth.users set phone_confirmed_at = null where id = $1' using p_user;
    end if;
    if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users'
               and column_name = 'raw_user_meta_data') then
      execute $q$update auth.users set raw_user_meta_data = '{}'::jsonb where id = $1$q$ using p_user;
    end if;
    if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users'
               and column_name = 'banned_until') then
      execute $q$update auth.users set banned_until = 'infinity' where id = $1$q$ using p_user;
    end if;
  exception when others then
    v_errors := v_errors || jsonb_build_object('auth.users', sqlerrm);
  end;

  perform set_config('zaya.internal', '0', true);
  perform public.write_audit('account.purged', 'profiles', p_user::text, null,
    jsonb_build_object('reason', p_reason, 'files_queued', v_files, 'tables', to_jsonb(v_done),
                       'errors', v_errors), null);
  return jsonb_build_object('files_queued', v_files, 'tables', to_jsonb(v_done), 'errors', v_errors);
end;
$$;

-- Tâche quotidienne : efface les comptes dont le délai est écoulé.
create function public.purge_due_account_deletions(p_limit int default 50) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_req record;
  v_report jsonb;
  v_count int := 0;
begin
  for v_req in
    select r.user_id, r.reason from public.account_deletion_requests r
     where r.scheduled_for <= now() and r.purged_at is null
     order by r.scheduled_for
     limit greatest(1, least(coalesce(p_limit, 50), 500))
     for update skip locked
  loop
    v_report := public.purge_account(v_req.user_id, v_req.reason);
    update public.account_deletion_requests
       set purged_at = now(), purge_report = v_report
     where user_id = v_req.user_id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- File des fichiers à effacer, lue par la fonction Edge purge-storage (clé de service).
create function public.storage_purge_batch(p_limit int default 100)
returns table (id bigint, bucket text, path text)
language sql security definer set search_path = public, private as $$
  update private.storage_purge_queue q set attempts = q.attempts + 1
   where q.id in (select x.id from private.storage_purge_queue x
                   where x.done_at is null and x.attempts < 5
                   order by x.id limit greatest(1, least(coalesce(p_limit, 100), 500)))
  returning q.id, q.bucket, q.path;
$$;

create function public.storage_purge_done(p_ids bigint[], p_error text default null) returns void
language sql security definer set search_path = public, private as $$
  update private.storage_purge_queue
     set done_at = case when p_error is null then now() else done_at end,
         last_error = p_error
   where id = any(p_ids);
$$;

-- Appel planifié de la fonction Edge (même jeton interne que la tâche de floutage : zaya_blur_token).
create function public.storage_purge_tick() returns int
language plpgsql security definer set search_path = public, private as $$
declare
  v_url text;
  v_token text;
begin
  if not exists (select 1 from private.storage_purge_queue where done_at is null and attempts < 5) then return 0; end if;
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'net' and p.proname = 'http_post')
     or to_regclass('vault.decrypted_secrets') is null then
    return 0;
  end if;
  execute $q$select (select decrypted_secret from vault.decrypted_secrets where name = 'zaya_project_url'),
                    (select decrypted_secret from vault.decrypted_secrets where name = 'zaya_blur_token')$q$
    into v_url, v_token;
  if coalesce(v_url, '') = '' or coalesce(v_token, '') = '' then return 0; end if;
  execute $q$select net.http_post(url := $1, body := '{}'::jsonb,
                                  headers := jsonb_build_object('Content-Type', 'application/json', 'x-zaya-cron', $2),
                                  timeout_milliseconds := 30000)$q$
    using rtrim(v_url, '/') || '/functions/v1/purge-storage', v_token;
  return 1;
end;
$$;

revoke execute on function public.purge_account(uuid, text), public.purge_due_account_deletions(int),
  public.storage_purge_batch(int), public.storage_purge_done(bigint[], text), public.storage_purge_tick()
  from public, anon, authenticated;
grant execute on function public.purge_due_account_deletions(int), public.storage_purge_batch(int),
  public.storage_purge_done(bigint[], text) to service_role;

-- ───────────── 3. Décès signalé par un proche
create function public.admin_close_deceased_account(p_member uuid, p_reason text) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare
  v_profile public.profiles;
  v_when timestamptz := now() + make_interval(days => public.cfg_int('deceased_account_purge_days', 30));
begin
  if not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  select * into v_profile from public.profiles where id = p_member for update;
  if not found or v_profile.status = 'deleted' then raise exception 'PROFILE_NOT_FOUND'; end if;

  insert into public.account_deletion_requests (user_id, scheduled_for, previous_status, reason, requested_by)
    values (p_member, v_when, v_profile.status, 'deceased', auth.uid())
  on conflict (user_id) do update
    set scheduled_for = least(account_deletion_requests.scheduled_for, excluded.scheduled_for),
        reason = 'deceased', requested_by = excluded.requested_by;
  perform set_config('zaya.internal', '1', true);
  -- Suspendu : plus visible, plus de connexion utile, et le membre ne peut pas lever la mesure lui-même.
  update public.profiles set status = 'suspended' where id = p_member;
  update public.reports set status = 'resolved'
   where reported_user = p_member and reason = 'deceased' and status in ('open', 'in_review');
  perform set_config('zaya.internal', '0', true);
  perform public.write_audit('account.deceased_closed', 'profiles', p_member::text,
    jsonb_build_object('status', v_profile.status), jsonb_build_object('status', 'suspended', 'purge_at', v_when),
    p_reason);
  return v_when;
end;
$$;

-- Erreur de signalement : l'équipe rouvre le compte et annule l'effacement prévu.
create function public.admin_reopen_deceased_account(p_member uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_req public.account_deletion_requests;
begin
  if not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then raise exception 'FORBIDDEN'; end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  delete from public.account_deletion_requests
   where user_id = p_member and reason = 'deceased' and purged_at is null
  returning * into v_req;
  if not found then raise exception 'NO_DELETION_REQUEST'; end if;
  perform set_config('zaya.internal', '1', true);
  update public.profiles set status = case when v_req.previous_status in ('active', 'paused', 'hidden')
                                            then v_req.previous_status else 'active' end
   where id = p_member and status = 'suspended';
  perform set_config('zaya.internal', '0', true);
  perform public.write_audit('account.deceased_reopened', 'profiles', p_member::text, null, null, p_reason);
end;
$$;

revoke execute on function public.admin_close_deceased_account(uuid, text),
  public.admin_reopen_deceased_account(uuid, text) from public, anon;
grant execute on function public.admin_close_deceased_account(uuid, text),
  public.admin_reopen_deceased_account(uuid, text) to authenticated;

-- ───────────── Tâches planifiées (seulement là où pg_cron et pg_net existent)
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
    execute $q$select cron.schedule('zaya-effacement-comptes', '17 3 * * *',
                                    'select public.purge_due_account_deletions(200)')$q$;
    if exists (select 1 from pg_available_extensions where name = 'pg_net') then
      execute $q$select cron.schedule('zaya-effacement-fichiers', '*/10 * * * *', 'select public.storage_purge_tick()')$q$;
    end if;
  end if;
end $$;
$m0121$;
    raise notice '0121_donnees_compte_email_deces : appliquée';
  end if;
end $zaya$;

commit;
