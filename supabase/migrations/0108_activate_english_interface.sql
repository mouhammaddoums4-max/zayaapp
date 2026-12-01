-- Active l'interface anglaise sans retirer les autres langues configurées.
insert into public.app_config (key, value, description, is_public)
values ('active_languages', '["fr", "en"]'::jsonb, 'Langues disponibles dans l''application', true)
on conflict (key) do nothing;

update public.app_config config
set value = (
  select jsonb_agg(to_jsonb(language) order by language)
  from (
    select distinct item as language
    from jsonb_array_elements_text(
      case when jsonb_typeof(config.value) = 'array' then config.value else '[]'::jsonb end
    ) as existing(item)
    union all select 'fr'
    union all select 'en'
  ) enabled
)
where config.key = 'active_languages';
