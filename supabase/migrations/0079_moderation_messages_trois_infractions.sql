-- Modération serveur : vocabulaire bloquant administrable et bannissement après 3 tentatives bloquées consécutives.
-- Les textes refusés ne sont jamais enregistrés ; seule la catégorie de violation est conservée.
insert into public.app_config (key, value, description, is_public) values
  ('message_violation_ban_after', '3', 'Tentatives de message bloquées consécutives avant bannissement', false)
on conflict (key) do nothing;

insert into public.moderation_terms (term, category, severity, lang) values
  ('penis', 'sexual_content', 3, 'fr'),
  ('pénis', 'sexual_content', 3, 'fr'),
  ('vagin', 'sexual_content', 3, 'fr'),
  ('vulve', 'sexual_content', 3, 'fr'),
  ('masturbation', 'sexual_content', 3, 'fr'),
  ('masturber', 'sexual_content', 3, 'fr'),
  ('fellation', 'sexual_content', 3, 'fr'),
  ('sperme', 'sexual_content', 3, 'fr'),
  ('éjaculation', 'sexual_content', 3, 'fr'),
  ('ejaculation', 'sexual_content', 3, 'fr'),
  ('pornographie', 'sexual_content', 3, 'fr'),
  ('porno', 'sexual_content', 3, 'fr'),
  ('bite', 'sexual_content', 3, 'fr'),
  ('sexe', 'sexual_content', 3, 'fr'),
  ('baiser', 'sexual_content', 3, 'fr'),
  ('baise', 'sexual_content', 3, 'fr'),
  ('enculer', 'sexual_content', 3, 'fr'),
  ('enculé', 'sexual_content', 3, 'fr'),
  ('sucer', 'sexual_content', 3, 'fr'),
  ('suce-moi', 'sexual_content', 3, 'fr'),
  ('pute', 'harassment', 3, 'fr'),
  ('salope', 'harassment', 3, 'fr'),
  ('connard', 'harassment', 3, 'fr'),
  ('connasse', 'harassment', 3, 'fr'),
  ('nique ta mère', 'harassment', 3, 'fr'),
  ('fils de pute', 'harassment', 3, 'fr'),
  ('je vais te frapper', 'threat', 3, 'fr'),
  ('je vais te retrouver', 'threat', 3, 'fr'),
  ('you are a slut', 'harassment', 3, 'en'),
  ('you are a whore', 'harassment', 3, 'en'),
  ('fuck you', 'harassment', 3, 'en'),
  ('i will hurt you', 'threat', 3, 'en'),
  ('i will kill you', 'threat', 3, 'en'),
  ('penis', 'sexual_content', 3, 'en'),
  ('vagina', 'sexual_content', 3, 'en'),
  ('masturbation', 'sexual_content', 3, 'en'),
  ('pornography', 'sexual_content', 3, 'en')
on conflict (term, lang) do nothing;

create table public.message_violation_streaks (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  consecutive_count integer not null default 0 check (consecutive_count >= 0),
  last_violation_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.message_violation_streaks enable row level security;
revoke all on public.message_violation_streaks from anon, authenticated;

-- `created_by IS NULL` désigne une sanction automatique émise par le serveur, jamais une action d'un membre.
alter table public.sanctions alter column created_by drop not null;
comment on column public.sanctions.created_by is 'Agent à l''origine de la sanction ; NULL = action automatique du serveur.';

create function public.apply_message_violation_streak() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_streak integer;
  v_threshold integer := greatest(cfg_int('message_violation_ban_after', 3), 1);
begin
  insert into public.message_violation_streaks(user_id, consecutive_count, last_violation_at, updated_at)
  values (new.user_id, 1, now(), now())
  on conflict (user_id) do update
    set consecutive_count = public.message_violation_streaks.consecutive_count + 1,
        last_violation_at = now(), updated_at = now()
  returning consecutive_count into v_streak;

  if v_streak >= v_threshold and not exists (
    select 1 from public.sanctions s
    where s.user_id = new.user_id and s.kind = 'ban' and s.appeal_status <> 'overturned'
  ) then
    insert into public.sanctions(user_id, kind, reason, starts_at, ends_at, created_by)
    values (new.user_id, 'ban', 'Trois violations consécutives du filtre de modération', now(), null, null);
    update public.profiles set status = 'banned' where id = new.user_id and status = 'active';
  end if;
  return new;
end;
$$;
revoke all on function public.apply_message_violation_streak() from public, anon, authenticated;

create trigger message_violation_streak_after_insert
  after insert on public.message_violations
  for each row execute function public.apply_message_violation_streak();

create function public.reset_message_violation_streak_after_send() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.message_violation_streaks(user_id, consecutive_count, last_violation_at, updated_at)
  values (new.sender_id, 0, null, now())
  on conflict (user_id) do update
    set consecutive_count = 0, last_violation_at = null, updated_at = now();
  return new;
end;
$$;
revoke all on function public.reset_message_violation_streak_after_send() from public, anon, authenticated;

create trigger message_violation_streak_reset_after_send
  after insert on public.messages
  for each row when (new.unsent_at is null)
  execute function public.reset_message_violation_streak_after_send();
