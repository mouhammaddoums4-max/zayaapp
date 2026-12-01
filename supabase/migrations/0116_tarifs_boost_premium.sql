-- Tarifs décidés par la propriétaire le 01/12/2026.
-- Calcul Premium : mois = 30 jours, semaine = 1/4 du tarif mensuel, trimestre = 3 mois.
-- Les offres sont publiées ; les achats restent fermés tant qu'un parcours de paiement dédié
-- Premium/Boost n'a pas été configuré. Le paiement Djomy actuel est limité aux billets d'événement.

with plan_updates as (
  update public.premium_plans
     set price_gnf = case code
         when 'week' then 6250
         when 'month' then 25000
         when 'quarter' then 75000
         else price_gnf
       end,
         active = true,
         updated_at = now()
   where code in ('week', 'month', 'quarter')
  returning code
), config_updates as (
  insert into public.app_config (key, value, description, is_public)
  values
    ('boost_offer_price_gnf', '5000'::jsonb, 'Prix affiché de l’offre Boost, en GNF.', true),
    ('boost_offer_enabled', 'true'::jsonb, 'Affiche l’offre Boost dans l’application.', true),
    ('premium_offers_enabled', 'true'::jsonb, 'Affiche les formules Premium et leurs tarifs.', true)
  on conflict (key) do update
    set value = excluded.value,
        description = excluded.description,
        is_public = excluded.is_public,
        updated_at = now()
  returning key
)
select (select count(*) from plan_updates) as premium_plans_updated,
       (select count(*) from config_updates) as public_prices_updated;
