-- Premier SUPER_ADMIN ZAYA.
-- Prerequis : creer puis confirmer l'utilisateur dans Supabase Dashboard > Authentication > Users.
-- Executer ensuite ce script une seule fois dans SQL Editor du bon projet.
-- Aucun mot de passe ni secret n'est stocke dans ce fichier.

do $bootstrap$
declare
  v_user uuid;
begin
  if exists (select 1 from public.staff_roles where role = 'super_admin') then
    raise exception 'SUPER_ADMIN_ALREADY_EXISTS';
  end if;

  select id into v_user
  from auth.users
  where id = 'c0d9e920-0b64-4cd3-ae36-20e963d97fa7'::uuid
    and lower(email) = lower('admin@zaya-app.com')
    and email_confirmed_at is not null;

  if v_user is null then
    raise exception 'AUTH_USER_NOT_FOUND_OR_EMAIL_NOT_CONFIRMED';
  end if;

  insert into public.staff_roles(user_id, role)
  values (v_user, 'super_admin');

  insert into public.audit_log(actor, action, entity, entity_id, reason)
  values (null, 'staff.initial_super_admin_bootstrap', 'staff_roles', v_user::text,
          'Premier SUPER_ADMIN provisionne par le proprietaire du projet dans SQL Editor');
end
$bootstrap$;

select s.user_id, u.email, s.role, s.created_at
from public.staff_roles s
join auth.users u on u.id = s.user_id
where s.role = 'super_admin' and lower(u.email) = lower('admin@zaya-app.com');
