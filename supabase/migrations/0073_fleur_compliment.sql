-- Compliment personnalisé avec une Fleur Premium (demande du propriétaire, 28/11/2026).
-- Le texte est filtré côté serveur avant tout like et n'est jamais conservé lorsqu'il est refusé.

alter table public.interests add column flower_note text;
alter table public.interests add constraint interests_flower_note_check check (
  flower_note is null or (is_flower and char_length(btrim(flower_note)) between 1 and 160)
);
insert into public.app_config (key, value, description, is_public) values
  ('flower_compliments_enabled', 'true', 'Autoriser un compliment personnel avec une Fleur Premium', true)
on conflict (key) do nothing;

alter table public.message_violations drop constraint message_violations_context_check;
alter table public.message_violations add constraint message_violations_context_check
  check (context in ('message', 'post', 'comment', 'flower'));

drop function public.send_flower(uuid);
create function public.send_flower(p_target uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_note text := btrim(coalesce(p_note, ''));
  v_result jsonb;
  v_category text;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('flowers_enabled', false) then raise exception 'FEATURE_DISABLED'; end if;
  if not is_premium(v_me) then raise exception 'PREMIUM_REQUIRED'; end if;
  if v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from profiles where id = v_me and status = 'active' and account_type = 'candidate') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not is_discoverable(p_target) or blocked_between(v_me, p_target) then raise exception 'TARGET_UNAVAILABLE'; end if;
  if char_length(v_note) not between 1 and 160 then raise exception 'INVALID_FLOWER_NOTE'; end if;
  if exists (select 1 from interests where from_user = v_me and to_user = p_target and is_flower) then
    return jsonb_build_object('status', 'already_sent');
  end if;

  -- Les tentatives refusées comptent aussi dans le plafond pour limiter les essais de contournement.
  if (
    select count(*) from interests
    where from_user = v_me and is_flower and flower_at >= date_trunc('day', now())
  ) + (
    select count(*) from message_violations
    where user_id = v_me and context = 'flower' and created_at >= date_trunc('day', now())
  ) >= cfg_int('flowers_per_day', 3) then
    raise exception 'FLOWER_LIMIT';
  end if;

  v_category := message_violation_category(v_note);
  if v_category is null and contains_link(v_note) then v_category := 'link'; end if;
  if v_category is null and contains_contact_details(v_note) then v_category := 'contact_details'; end if;
  if v_category is null and scam_category(v_note) is not null then v_category := 'money_request'; end if;
  if v_category is not null then
    insert into message_violations (user_id, category, context) values (v_me, v_category, 'flower');
    return jsonb_build_object('status', 'blocked', 'category', v_category);
  end if;

  -- Le like, le quota, l'éligibilité et le match restent décidés par la fonction serveur existante.
  v_result := send_like(p_target);
  if v_result ->> 'status' not in ('liked', 'matched', 'already_liked') then return v_result; end if;

  update interests
  set is_flower = true, flower_at = now(), flower_note = v_note
  where from_user = v_me and to_user = p_target;
  return v_result || jsonb_build_object('flower', true);
end;
$$;
revoke execute on function public.send_flower(uuid, text) from public, anon;
grant execute on function public.send_flower(uuid, text) to authenticated;

drop function public.received_flowers();
create function public.received_flowers()
returns table (interest_id uuid, user_id uuid, display_name text, age int, city text, photo_path text,
               sent_at timestamptz, flower_note text)
language sql stable security definer set search_path = public as $$
  select i.id, p.id, p.display_name, age_of(p.birth_date), ci.name,
         (select ph.storage_path from profile_photos ph
           where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
           order by ph.position limit 1),
         i.flower_at, i.flower_note
  from interests i
  join profiles p on p.id = i.from_user
  left join cities ci on ci.id = p.city_id
  where i.to_user = auth.uid() and i.is_flower and i.status in ('pending', 'accepted')
    and p.status = 'active'
    and (i.status = 'accepted' or is_discoverable(p.id))
    and not blocked_between(i.from_user, i.to_user)
  order by i.flower_at desc;
$$;
revoke execute on function public.received_flowers() from public, anon;
grant execute on function public.received_flowers() to authenticated;
