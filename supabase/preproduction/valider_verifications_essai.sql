-- ZAYA — outil de PRÉPRODUCTION : valider les demandes de vérification héritées des comptes d'essai.
--
-- Depuis les migrations 0089 et 0099, ce script n'est plus le moyen normal de valider un compte :
--   * l'application actuelle confirme la présence par un contrôle caméra local (complete_presence_check) et ne crée
--     plus de demande de vérification ;
--   * un profil n'est validé qu'après l'examen de ses photos par une personne, dans la console d'administration
--     (web/admin, rubrique « Revue photo »). Ce script n'approuve jamais de photo.
-- Il sert seulement à solder les demandes en attente créées par d'anciennes versions de l'application, pour les
-- numéros listés ci-dessous. En production : ne pas utiliser ce script.
--
-- Usage : Supabase → SQL Editor → New query → coller ce fichier → adapter la liste des numéros → Run.
-- Effets : le premier numéro de la liste devient modérateur ; les demandes en attente des numéros listés sont
-- validées en son nom et tracées dans le journal d'audit. Relancer le script ne fait rien de plus.

do $$
declare
  -- ↓ Numéros des comptes d'essai : indicatif compris, sans « + » ni espace. Le premier sert de modérateur.
  v_numeros constant text[] := array['224620000001', '224620000002'];
  v_moderateur uuid;
  v_demande record;
begin
  select u.id into v_moderateur from auth.users u
  where regexp_replace(coalesce(u.phone, ''), '\D', '', 'g') = v_numeros[1];
  if v_moderateur is null then
    raise exception 'Aucun compte avec le numéro % : connectez-vous d''abord une fois dans l''application.', v_numeros[1];
  end if;
  insert into staff_roles (user_id, role) values (v_moderateur, 'moderator') on conflict do nothing;

  -- Agir au nom du modérateur, comme le ferait la console (auth.uid() lit ce réglage).
  perform set_config('request.jwt.claim.sub', v_moderateur::text, true);
  for v_demande in
    select r.id from verification_requests r join auth.users u on u.id = r.user_id
    where r.status = 'pending' and regexp_replace(coalesce(u.phone, ''), '\D', '', 'g') = any (v_numeros)
    order by r.created_at
  loop
    perform admin_decide_verification(v_demande.id, 'approved', 'Compte d''essai validé en préproduction');
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $$;

-- Résultat affiché : tous les comptes et l'état de leur vérification.
select u.phone as numero,
       p.display_name as prenom,
       coalesce(p.verification_status::text, 'profil non créé') as verification,
       exists (select 1 from staff_roles s where s.user_id = u.id) as equipe_zaya
from auth.users u
left join profiles p on p.id = u.id
order by u.phone;
