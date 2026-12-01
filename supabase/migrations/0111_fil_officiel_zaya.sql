-- Fil officiel dans la messagerie : les annonces publiées sont aussi lisibles comme des messages ZAYA.
-- L'entrée système de bienvenue est le seul message sans auteur admin.
alter table public.system_notifications alter column created_by drop not null;

create unique index if not exists system_notifications_zaya_welcome_uniq
  on public.system_notifications (title)
  where created_by is null and kind = 'announcement';

insert into public.system_notifications (kind, title, body, target_url, starts_at, status, created_by)
values (
  'announcement',
  'Bienvenue sur ZAYA / Welcome to ZAYA',
  $welcome$Bienvenue dans ZAYA 💗
Votre espace est prêt. Complétez votre profil et découvrez des personnes qui souhaitent construire une relation sérieuse. Les actualités et informations de l’équipe ZAYA apparaîtront ici.

Welcome to ZAYA 💗
Your space is ready. Complete your profile and discover people looking for a serious relationship. ZAYA team news and updates will appear here.$welcome$,
  null,
  now(),
  'published',
  null
)
on conflict do nothing;
