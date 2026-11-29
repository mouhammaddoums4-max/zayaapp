-- ZAYA — MISE À JOUR : migration 0095 (propositions de documents juridiques v0).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.legal_documents') is null then raise exception 'Le schema principal ZAYA doit d''abord etre applique.'; end if;
end $zaya$;

-- ═════════════════════════════ 0095_documents_legaux_propositions.sql
do $zaya$
begin
  if (select count(*) from public.legal_documents where version = 'v0-proposition-2026-11' and lang = 'fr') >= 3 then
    raise notice '0095_documents_legaux_propositions : déjà présente, ignorée';
  else
    execute $m0095$
-- Propositions de documents juridiques. Les textes sont volontairement des brouillons v0 à faire relire.
-- Les champs entre crochets sont à compléter par le propriétaire et un juriste avant publication définitive.

insert into public.legal_documents(kind, version, lang, content)
values
('tos', 'v0-proposition-2026-11', 'fr', $terms$
DOCUMENT DE TRAVAIL — PROPOSITION À RELIRE AVANT PUBLICATION
Conditions d’utilisation de ZAYA — version provisoire, novembre 2026

ÉDITEUR À IDENTIFIER
ZAYA est un service édité par [nom légal de l’éditeur], [forme/statut juridique], établi à [adresse légale], Guinée. Contact : [adresse e-mail ou formulaire de contact]. Ces renseignements doivent être complétés avant toute mise en service publique.

1. Objet et accès
ZAYA aide des adultes à faire connaissance en vue d’une relation sérieuse et, s’ils le souhaitent, du mariage. Le service est réservé aux personnes âgées d’au moins 18 ans. L’inscription nécessite un numéro de téléphone vérifié. Chaque membre doit fournir des renseignements sincères, protéger ses codes de connexion et ne créer qu’un compte personnel.

2. Profil et interactions
Le membre choisit les informations de profil qu’il complète et celles qu’il partage. Les profils, likes, visites, compliments, matchs et messages sont soumis aux critères de visibilité, aux réglages de confidentialité et aux règles de sécurité expliquées dans l’application. Une compatibilité ou un match ne garantit ni la véracité d’une identité, ni une rencontre, ni une relation. Les membres restent responsables de leurs décisions et de leurs échanges hors application.

3. Photos et vérification
Les photos de profil peuvent être soumises à une revue par l’équipe de modération avant affichage. Une demande de vérification peut inclure un selfie capturé dans l’application ; le contrôle de présence local ne constitue pas une garantie absolue contre la fraude. Un badge confirme uniquement les contrôles effectivement réalisés et ne garantit pas les intentions ou le comportement d’un membre.

4. Comportements interdits
Sont interdits notamment : usurpation d’identité, faux âge, harcèlement, menaces, discours haineux, nudité ou contenu sexuel non sollicité, exploitation, fraude, demandes d’argent, partage de coordonnées d’autrui sans accord, contournement d’un blocage, contenu illégal ou atteinte aux droits d’un tiers. Les règles détaillées de la Communauté complètent cette liste.

5. Modération et recours
ZAYA peut masquer un contenu, limiter une fonction, suspendre ou fermer un compte lorsqu’un signalement ou un contrôle établit un risque ou une violation. Les mesures doivent être proportionnées et les membres peuvent demander un réexamen par [canal de recours à confirmer]. Les délais de réponse et la capacité de modération restent à définir par l’éditeur ; aucune disponibilité permanente n’est promise dans cette proposition.

6. Fonctions payantes et événements
Les fonctions payantes, prix, taxes, renouvellements, annulations et remboursements doivent être présentés avant toute commande et validés par l’éditeur. Aucun prix ou moyen de paiement n’est fixé par ce brouillon. Les événements peuvent comporter des réservations gratuites ou payantes ; les ventes payantes ne doivent être activées qu’après définition du prestataire, du vendeur, des frais et des règles de remboursement.

7. Contenus des membres et propriété intellectuelle
Le membre conserve les droits qu’il détient sur ses contenus. Il autorise ZAYA, pour la durée nécessaire au fonctionnement du service, à héberger, traiter et afficher ces contenus selon ses choix de visibilité. Il garantit disposer des droits et accords nécessaires. La marque, le logiciel et les éléments de ZAYA appartiennent à leurs titulaires et ne peuvent être réutilisés sans autorisation.

8. Disponibilité et responsabilité
L’éditeur met en œuvre des mesures raisonnables de sécurité et de continuité, sans garantir un service ininterrompu ni l’absence totale d’erreur. Les limites de responsabilité, la loi applicable et le règlement des litiges doivent être rédigés par un juriste selon le statut de l’éditeur et les pays effectivement desservis.

9. Compte et contact
Le membre peut demander la désactivation ou la suppression de son compte depuis les réglages, sous réserve des obligations légales de conservation qui devront être précisées dans la politique de confidentialité. Contact et recours : [coordonnées officielles à compléter].

À COMPLÉTER AVANT VALIDATION : identité et adresse de l’éditeur, loi/juridiction, contact, voies de recours, règles de paiement, durées et procédures de suppression. Ce texte est une proposition éditoriale, pas un avis juridique ni une version définitive.
$terms$),
('privacy', 'v0-proposition-2026-11', 'fr', $privacy$
DOCUMENT DE TRAVAIL — PROPOSITION À RELIRE AVANT PUBLICATION
Politique de confidentialité de ZAYA — version provisoire, novembre 2026

RESPONSABLE DU TRAITEMENT À IDENTIFIER
[Nom légal de l’éditeur], [adresse], [contact confidentialité / protection des données]. Ces informations et les coordonnées de l’autorité compétente doivent être complétées avant publication.

1. Données susceptibles d’être traitées
Selon les fonctions utilisées, ZAYA peut traiter : numéro et état de vérification du compte ; nom affiché, date de naissance, ville, préférences, biographie et autres éléments de profil ; photos et selfie transmis pour une revue manuelle ; likes, matchs, visites, compliments, conversations et pièces jointes ; réservations d’événements ; demandes d’assistance et signalements ; préférences de notifications ; informations techniques de session telles que l’heure, le type d’application et l’adresse IP de connexion.

Les informations sensibles éventuellement fournies (par exemple confession ou origine) sont facultatives, conservées séparément et ne doivent être utilisées que selon le choix explicite du membre pour les fonctions qu’il demande. Elles ne sont pas utilisées pour personnaliser des publicités. ZAYA ne crée pas, dans le parcours actuel, de gabarit biométrique de reconnaissance faciale : le traitement local du flux caméra sert au cadrage et au contrôle de présence ; le selfie final envoyé est examiné manuellement. Le détail de conservation de cette image doit être fixé par l’éditeur.

2. Finalités proposées
Les données servent à créer et protéger le compte, afficher les profils selon les préférences et règles de visibilité, permettre les likes, matchs et messages, modérer les contenus et photos, répondre aux demandes, fournir les fonctions souscrites, gérer les réservations, sécuriser les sessions, prévenir la fraude et respecter les obligations légales. Les notifications système peuvent annoncer une activité du compte ou une information publiée par l’administration.

3. Localisation et connexions
La ville déclarée dans le profil peut servir à présenter des personnes proches selon les réglages. Lorsque l’autorisation de localisation du téléphone est demandée, l’application doit expliquer son usage avant la demande système. ZAYA n’affiche pas la position GPS précise d’un membre dans son profil. L’écran de sécurité peut montrer la date d’activité, l’agent logiciel et l’adresse IP de ses propres sessions ; l’adresse IP ne donne pas toujours une ville fiable. Aucun suivi GPS en arrière-plan n’est prévu par cette proposition.

4. Destinataires et prestataires
Les données sont accessibles aux seules personnes habilitées de l’éditeur et aux prestataires nécessaires à l’hébergement, l’authentification, l’envoi de notifications et au fonctionnement choisi par le membre, selon leurs contrats et paramètres. Les photos ou messages transmis à la modération peuvent être consultés par les modérateurs autorisés. La liste réelle des prestataires, leurs pays d’hébergement et les éventuels transferts internationaux doivent être ajoutés avant publication.

5. Publicité
Les annonces ne doivent pas utiliser les données sensibles du profil. La configuration actuelle vise des annonces non personnalisées. Si une personnalisation est envisagée, elle exige une revue juridique et le recueil préalable des choix nécessaires.

6. Conservation
Les durées par catégorie (compte, messages, signalements, selfie de vérification, paiements, journaux de sécurité et sauvegardes) restent à fixer selon la finalité et les obligations applicables. À compléter avant publication : durée ou critère de suppression pour chaque catégorie, procédure de purge des sauvegardes et traitement des comptes supprimés. Ce brouillon ne fixe aucune durée arbitraire.

7. Choix et droits
Les réglages de profil et de confidentialité permettent de contrôler certaines informations visibles. Selon la loi applicable, le membre peut demander l’accès, la correction, la suppression, la limitation ou la portabilité de ses données, retirer un consentement lorsque le traitement repose dessus, et déposer une réclamation auprès de l’autorité compétente. Les demandes sont adressées à [contact à compléter]. Les conséquences du retrait d’une donnée nécessaire à une fonction doivent être expliquées clairement.

8. Sécurité et mineurs
ZAYA met en œuvre des mesures techniques et organisationnelles raisonnables : contrôle d’accès, règles serveur, protection des sessions et revue des contenus. Aucun système n’est infaillible. Le service est réservé aux personnes de 18 ans et plus ; un compte de mineur signalé doit être examiné et traité selon une procédure à formaliser.

À COMPLÉTER AVANT VALIDATION : responsable légal, contact, prestataires et transferts, bases juridiques, durées, autorité compétente, procédure d’exercice des droits et traitement des incidents. Ce texte est une proposition, pas une politique définitive ni un avis juridique.
$privacy$),
('community', 'v0-proposition-2026-11', 'fr', $community$
DOCUMENT DE TRAVAIL — PROPOSITION À RELIRE AVANT PUBLICATION
Règles de la Communauté ZAYA — version provisoire, novembre 2026

La Communauté sert à partager des conseils et expériences utiles autour des relations, du mariage, de la famille et de la vie quotidienne. Elle n’est pas une messagerie privée ni un espace de recherche de partenaire. Les règles suivantes s’appliquent aux publications, commentaires, réponses, photos et vidéos.

1. Respect et sécurité
Échangez avec respect. Sont interdits : insultes ciblées, intimidation, menaces, harcèlement répété, discrimination, divulgation de données personnelles, diffusion d’une conversation privée sans accord, chantage, sollicitation d’argent, fraude ou incitation à une rencontre dangereuse.

2. Contenus refusés
Ne publiez pas de nudité, contenu sexuel explicite, violence graphique, exploitation ou contenu mettant un mineur en danger. Les photos et vidéos de Communauté peuvent être contrôlées par la modération. N’utilisez que des images et vidéos dont vous détenez les droits et pour lesquelles les personnes reconnaissables ont accepté la publication. Les contenus manifestement illégaux peuvent être retirés et signalés selon les obligations applicables.

3. Conseils et désaccords
Présentez vos expériences comme personnelles, sans prétendre remplacer un professionnel de santé, un avocat ou un conseiller religieux. Les désaccords sont permis s’ils restent respectueux. Les réponses sous commentaires doivent rester liées à la discussion et ne pas servir à contourner un blocage.

4. Modération
Les membres peuvent signaler ou masquer un contenu. La modération peut retirer une publication, limiter temporairement une action ou transmettre le cas à l’équipe compétente. Les sanctions doivent tenir compte du contexte et des règles applicables ; un recours peut être adressé à [canal de recours à compléter]. Les délais d’examen restent à préciser selon les moyens disponibles.

5. Conseils de rencontre
Ne publiez pas votre numéro, adresse personnelle, pièce d’identité, coordonnées de paiement ou position en direct dans un fil public. Pour une première rencontre, privilégiez un lieu public, prévenez une personne de confiance et gardez le contrôle de votre transport et de vos effets personnels.

6. Données et visibilité
Votre nom de profil et les éléments explicitement affichés peuvent être visibles par les membres autorisés. La visibilité dépend des réglages du compte et des règles du service. Signaler une publication ne la rend pas invisible à son auteur tant que la modération ne l’a pas traitée ; utilisez aussi la fonction masquer ou bloquer si nécessaire.

À COMPLÉTER AVANT VALIDATION : équipe responsable, canal de recours, procédure de signalement urgente, délais réalistes, politique de conservation des preuves et règles locales applicables. Ce texte est une proposition à faire relire et ne constitue pas encore le règlement définitif.
$community$)
on conflict (kind, version, lang) do nothing;
$m0095$;
    raise notice '0095_documents_legaux_propositions : appliquée';
  end if;
end $zaya$;

commit;
