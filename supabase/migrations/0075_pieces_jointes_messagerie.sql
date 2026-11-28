-- Pièces jointes privées pour les matchs : stockage privé, limites serveur et examen humain avant livraison.
insert into public.app_config (key, value, description, is_public) values
  ('chat_media_enabled', 'true', 'Autoriser le dépôt de pièces jointes dans les conversations', true),
  ('chat_media_max_size_bytes', '10485760', 'Taille maximale d’une pièce jointe de messagerie (octets)', true),
  ('chat_media_review_required', 'true', 'Exiger la validation d’un modérateur avant livraison des pièces jointes', true)
on conflict (key) do nothing;

alter table public.messages
  add column media_mime_type text,
  add column media_file_name text;

alter table public.messages drop constraint messages_kind_check;
alter table public.messages add constraint messages_kind_check
  check (message_kind in ('text', 'voice', 'sticker', 'media'));
alter table public.messages drop constraint messages_media_payload_check;
alter table public.messages add constraint messages_media_payload_check check (
  (message_kind = 'text' and media_path is null and media_duration_seconds is null
    and sticker_id is null and media_mime_type is null and media_file_name is null)
  or (message_kind = 'voice' and media_path is not null and media_duration_seconds between 1 and 60
    and sticker_id is null and media_mime_type is null and media_file_name is null)
  or (message_kind = 'sticker' and media_path is null and media_duration_seconds is null
    and sticker_id in ('heart_bounce', 'laugh_shake', 'kiss_pulse', 'hug_squeeze',
      'party_spin', 'prayer_bounce', 'rose_sway', 'fire_flicker')
    and media_mime_type is null and media_file_name is null)
  or (message_kind = 'media' and media_path is not null and media_duration_seconds is null
    and sticker_id is null and media_mime_type is not null and media_file_name is not null
    and char_length(media_file_name) between 1 and 180)
);

create table public.chat_media_submissions (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  storage_path text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 180),
  mime_type text not null,
  size_bytes bigint not null check (size_bytes > 0),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  submitted_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references public.profiles(id),
  decision_reason text,
  message_id uuid references public.messages(id),
  check ((status = 'pending' and decided_at is null and decided_by is null and message_id is null)
      or (status <> 'pending' and decided_at is not null and decided_by is not null)),
  check (decision_reason is null or char_length(decision_reason) <= 500)
);
create index chat_media_review_queue_idx on public.chat_media_submissions(submitted_at)
  where status = 'pending';

create table public.chat_media_reviews (
  id bigint generated always as identity primary key,
  submission_id uuid not null references public.chat_media_submissions(id),
  moderator_id uuid not null references public.profiles(id),
  decision text not null check (decision in ('approved', 'rejected')),
  reason text,
  created_at timestamptz not null default now()
);

alter table public.chat_media_submissions enable row level security;
alter table public.chat_media_reviews enable row level security;
create policy chat_media_submissions_read_owner_staff on public.chat_media_submissions
  for select to authenticated using (
    sender_id = auth.uid() or auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[])
  );
create policy chat_media_reviews_read_staff on public.chat_media_reviews
  for select to authenticated using (auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[]));
revoke all on public.chat_media_submissions, public.chat_media_reviews from anon, authenticated;
grant select on public.chat_media_submissions, public.chat_media_reviews to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-media', 'chat-media', false, 10485760, array[
  'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
  'video/mp4', 'video/quicktime', 'application/pdf', 'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'text/plain'
])
on conflict (id) do update set public = false, file_size_limit = 10485760, allowed_mime_types = excluded.allowed_mime_types;

create function public.can_upload_chat_media() returns boolean
language sql stable security definer set search_path = public as $$
  select (select count(*) from storage.objects o
          where o.bucket_id = 'chat-media' and o.owner_id = auth.uid()::text
            and o.created_at > now() - interval '1 minute') < cfg_int('message_rate_per_minute', 20);
$$;
revoke execute on function public.can_upload_chat_media() from public, anon;
grant execute on function public.can_upload_chat_media() to authenticated;

create policy chat_media_upload_match_member on storage.objects
  for insert to authenticated with check (
    bucket_id = 'chat-media' and cardinality(storage.foldername(name)) = 2
    and (storage.foldername(name))[2] = auth.uid()::text
    and exists (
      select 1 from public.matches m where m.id::text = (storage.foldername(name))[1]
        and auth.uid() in (m.user_a, m.user_b) and m.ended_at is null
        and not public.blocked_between(m.user_a, m.user_b)
    )
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.status = 'active')
    and public.cfg_bool('chat_media_enabled', false)
    and public.can_upload_chat_media()
  );

create policy chat_media_read_submission_or_message on storage.objects
  for select to authenticated using (
    bucket_id = 'chat-media' and (
      exists (select 1 from public.chat_media_submissions s
        where s.storage_path = storage.objects.name and s.status = 'pending'
          and (s.sender_id = auth.uid()
            or public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[])))
      or exists (select 1 from public.messages msg join public.matches m on m.id = msg.match_id
        where msg.media_path = storage.objects.name and msg.message_kind = 'media' and msg.unsent_at is null
          and auth.uid() in (m.user_a, m.user_b) and not public.blocked_between(m.user_a, m.user_b)
          and not exists (select 1 from public.message_hidden h where h.message_id = msg.id and h.user_id = auth.uid()))
      )
    )
  );
create policy chat_media_delete_owner on storage.objects
  for delete to authenticated using (bucket_id = 'chat-media' and (storage.foldername(name))[2] = auth.uid()::text);

create function public.submit_chat_media(p_match uuid, p_storage_path text, p_file_name text, p_mime_type text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match public.matches;
  v_size bigint;
  v_submission uuid;
  v_max_size bigint := least(cfg_int('chat_media_max_size_bytes', 10485760), 10485760);
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('chat_media_enabled', false) then raise exception 'MEDIA_DISABLED'; end if;
  if not cfg_bool('chat_media_review_required', true) then raise exception 'MEDIA_REVIEW_REQUIRED'; end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 180
    or p_file_name ~ '[/\\]' then raise exception 'INVALID_MEDIA_NAME'; end if;
  if p_mime_type not in (
    'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
    'video/mp4', 'video/quicktime', 'application/pdf', 'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'text/plain'
  ) then raise exception 'INVALID_MEDIA_TYPE'; end if;
  select * into v_match from public.matches where id = p_match and v_me in (user_a, user_b);
  if not found or v_match.ended_at is not null or blocked_between(v_match.user_a, v_match.user_b) then
    raise exception 'MATCH_ENDED';
  end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not conversation_slot_available(v_me, p_match) then
    return jsonb_build_object('status', 'active_limit', 'limit', active_conversations_limit(v_me));
  end if;
  if (select count(*) from public.messages where sender_id = v_me and created_at > now() - interval '1 minute')
       + (select count(*) from public.chat_media_submissions where sender_id = v_me and submitted_at > now() - interval '1 minute')
     >= cfg_int('message_rate_per_minute', 20) then raise exception 'MESSAGE_RATE_LIMITED'; end if;
  if p_storage_path is null or p_storage_path !~ ('^' || p_match::text || '/' || v_me::text || '/[0-9]+\.[a-z0-9]{1,8}$') then
    raise exception 'INVALID_MEDIA_PATH';
  end if;
  select coalesce((o.metadata->>'size')::bigint, 0) into v_size from storage.objects o
    where o.bucket_id = 'chat-media' and o.name = p_storage_path and o.owner_id = v_me::text
      and o.metadata->>'mimetype' = p_mime_type;
  if not found or v_size < 1 or v_size > v_max_size then raise exception 'INVALID_MEDIA_FILE'; end if;

  insert into public.chat_media_submissions(match_id, sender_id, storage_path, file_name, mime_type, size_bytes)
    values (p_match, v_me, p_storage_path, btrim(p_file_name), p_mime_type, v_size)
    returning id into v_submission;
  return jsonb_build_object('status', 'pending_review', 'submission_id', v_submission);
end;
$$;
revoke execute on function public.submit_chat_media(uuid, text, text, text) from public, anon;
grant execute on function public.submit_chat_media(uuid, text, text, text) to authenticated;

create function public.admin_chat_media_queue()
returns table (submission_id uuid, match_id uuid, sender_id uuid, file_name text, mime_type text,
               size_bytes bigint, storage_path text, submitted_at timestamptz)
language sql stable security definer set search_path = public as $$
  select s.id, s.match_id, s.sender_id, s.file_name, s.mime_type, s.size_bytes, s.storage_path, s.submitted_at
  from public.chat_media_submissions s
  where s.status = 'pending'
    and auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[])
  order by s.submitted_at;
$$;

create function public.admin_decide_chat_media(p_submission uuid, p_decision text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_row public.chat_media_submissions;
  v_message uuid;
begin
  if not auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[]) then raise exception 'FORBIDDEN'; end if;
  if p_decision not in ('approved', 'rejected') then raise exception 'INVALID_DECISION'; end if;
  if p_decision = 'rejected' and coalesce(btrim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  select * into v_row from public.chat_media_submissions where id = p_submission for update;
  if not found or v_row.status <> 'pending' then raise exception 'SUBMISSION_NOT_PENDING'; end if;
  if p_decision = 'approved' then
    if not exists (select 1 from public.matches m where m.id = v_row.match_id and m.ended_at is null
      and not blocked_between(m.user_a, m.user_b)) then raise exception 'MATCH_ENDED'; end if;
    insert into public.messages(match_id, sender_id, body, message_kind, media_path, media_mime_type, media_file_name)
      values (v_row.match_id, v_row.sender_id,
        case when v_row.mime_type like 'image/%' then 'Photo'
             when v_row.mime_type like 'video/%' then 'Vidéo'
             else 'Fichier : ' || v_row.file_name end,
        'media', v_row.storage_path, v_row.mime_type, v_row.file_name)
      returning id into v_message;
  end if;
  update public.chat_media_submissions set status = p_decision, decided_at = now(), decided_by = auth.uid(),
      decision_reason = nullif(btrim(p_reason), ''), message_id = v_message
    where id = p_submission;
  insert into public.chat_media_reviews(submission_id, moderator_id, decision, reason)
    values (p_submission, auth.uid(), p_decision, nullif(btrim(p_reason), ''));
  perform write_audit('chat_media.' || p_decision, 'chat_media_submissions', p_submission::text,
    jsonb_build_object('status', v_row.status), jsonb_build_object('status', p_decision), p_reason);
  return jsonb_build_object('status', p_decision, 'message_id', v_message);
end;
$$;
revoke execute on function public.admin_chat_media_queue() from public, anon;
revoke execute on function public.admin_decide_chat_media(uuid, text, text) from public, anon;
grant execute on function public.admin_chat_media_queue() to authenticated;
grant execute on function public.admin_decide_chat_media(uuid, text, text) to authenticated;
