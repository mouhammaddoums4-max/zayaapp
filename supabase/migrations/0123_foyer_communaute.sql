-- 0123 : la Communauté revient dans l'application, comme onglet « Foyer » (demande du propriétaire, 02/12/2026 :
-- « Foyer sera un espace communauté » où les membres publient conseils et idées autour du mariage, commentent,
-- interagissent et partagent).
--
-- Annule uniquement la partie « retrait » de 0100 : l'interrupteur community_enabled repasse à vrai et les membres
-- connectés (rôle authenticated, jamais anon) retrouvent l'exécution des fonctions publiques de la communauté.
-- Les règles restent celles du serveur, inchangées : profil vérifié pour publier ou commenter
-- (community_post_requires_verification), quotas (community_posts_per_day…), filtres de coordonnées et de liens,
-- sanctions, signalements et modération. L'historique a été conservé par 0100.

begin;

update public.app_config
set value = 'true'::jsonb,
    description = 'Communauté ouverte dans l’onglet Foyer (0123)'
where key = 'community_enabled';

grant execute on function public.list_communities() to authenticated;
grant execute on function public.join_community(uuid) to authenticated;
grant execute on function public.leave_community(uuid) to authenticated;
grant execute on function public.set_community_notifications(uuid, public.community_notif_level) to authenticated;
grant execute on function public.community_feed(uuid, timestamptz, integer) to authenticated;
grant execute on function public.community_post(uuid) to authenticated;
grant execute on function public.saved_community_posts(timestamptz, integer) to authenticated;
grant execute on function public.post_comments(uuid) to authenticated;
grant execute on function public.create_post(uuid, public.post_kind, text) to authenticated;
grant execute on function public.edit_post(uuid, text) to authenticated;
grant execute on function public.delete_post(uuid) to authenticated;
grant execute on function public.set_post_comments(uuid, boolean) to authenticated;
grant execute on function public.react_to_post(uuid, boolean) to authenticated;
grant execute on function public.save_post(uuid, boolean) to authenticated;
grant execute on function public.hide_post(uuid) to authenticated;
grant execute on function public.add_comment(uuid, text) to authenticated;
grant execute on function public.edit_comment(uuid, text) to authenticated;
grant execute on function public.delete_comment(uuid) to authenticated;
grant execute on function public.report_post(uuid, text, text) to authenticated;
grant execute on function public.report_comment(uuid, text, text) to authenticated;

commit;
