create table public.profile_contact_details (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  email text not null,
  created_at timestamptz not null default now(),
  constraint profile_contact_details_email_check check (
    char_length(email) between 3 and 254
    and email = lower(btrim(email))
    and email ~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
  )
);

alter table public.profile_contact_details enable row level security;

create policy profile_contact_details_own on public.profile_contact_details
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

revoke all on public.profile_contact_details from public, anon;
grant select, insert, update, delete on public.profile_contact_details to authenticated;

alter function public.export_my_data() rename to export_my_data_without_contact;

create function public.export_my_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return public.export_my_data_without_contact() || jsonb_build_object(
    'contact_email', (select email from public.profile_contact_details where user_id = auth.uid())
  );
end;
$$;

revoke execute on function public.export_my_data_without_contact() from public, anon, authenticated;
revoke execute on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
