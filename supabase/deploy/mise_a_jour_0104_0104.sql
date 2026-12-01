-- ZAYA — MISE À JOUR : migration 0104 (changement obligatoire du code PIN a la prochaine connexion, avec audit admin).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('private.member_pins') is null or to_regprocedure('public.admin_permissions()') is null then raise exception 'La connexion par code 0071 et la securite admin 0101 doivent d''abord etre appliquees.'; end if;
end $zaya$;

-- ═════════════════════════════ 0104_admin_force_pin_change.sql
do $zaya$
begin
  if to_regprocedure('public.admin_require_pin_change(uuid,text)') is not null then
    raise notice '0104_admin_force_pin_change : déjà présente, ignorée';
  else
    execute $m0104$
-- Force un membre a choisir un nouveau code a sa prochaine connexion.
-- L'administrateur ne lit jamais le code et n'en choisit pas un a la place du membre.

create or replace function public.admin_require_pin_change(p_user uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_updated integer;
begin
  if auth.uid() is null
     or not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_user is null or p_user = auth.uid() then raise exception 'INVALID_TARGET'; end if;
  if coalesce(char_length(btrim(p_reason)), 0) not between 3 and 500 then
    raise exception 'REASON_REQUIRED';
  end if;
  if not exists (select 1 from auth.users where id = p_user) then
    raise exception 'USER_NOT_FOUND';
  end if;

  update private.member_pins
     set must_change = true,
         failed_attempts = 0,
         locked_until = null,
         updated_at = now()
   where user_id = p_user;
  get diagnostics v_updated = row_count;
  if v_updated = 0 then raise exception 'PIN_NOT_SET'; end if;

  perform public.write_audit(
    'member.pin_change_required', 'auth.users', p_user::text,
    null, jsonb_build_object('must_change', true), btrim(p_reason)
  );
end;
$$;

revoke execute on function public.admin_require_pin_change(uuid, text) from public, anon;
grant execute on function public.admin_require_pin_change(uuid, text) to authenticated;
$m0104$;
    raise notice '0104_admin_force_pin_change : appliquée';
  end if;
end $zaya$;

commit;
