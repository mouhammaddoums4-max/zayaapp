// Page de retour du portail Djomy (déployée sans vérification JWT : le navigateur du membre l'ouvre directement).
// Purement informative : elle ne lit ni n'écrit rien en base. Seuls le webhook signé ou la vérification serveur
// auprès de Djomy confirment un billet ; les paramètres de l'adresse ne sont jamais crus.
// Supabase sert les réponses des fonctions en text/plain sur son domaine : le message est donc du texte simple.
const headers = {
  'Content-Type': 'text/plain; charset=utf-8',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
};

Deno.serve((req) => {
  if (req.method !== 'GET') return new Response('Method not allowed', { status: 405 });
  const url = new URL(req.url);
  const rawReference = url.searchParams.get('reference') ?? '';
  const reference = /^Z[EPBC]-[0-9A-F]{16}$/.test(rawReference) ? rawReference : 'indisponible';
  const status = (url.searchParams.get('status') ?? '').toUpperCase();
  const state = status === 'SUCCESS'
    ? 'Djomy a terminé son étape de paiement. ZAYA vérifie maintenant la confirmation sécurisée avant de valider votre achat.'
    : 'Le paiement n’est pas encore confirmé.';
  const body = [
    'ZAYA — Retour de paiement',
    'Mode essai (sandbox) : aucun vrai paiement.',
    '',
    state,
    '',
    `Référence : ${reference}`,
    '',
    'Fermez cette page et revenez dans l’application ZAYA :',
    'votre achat est validé dès que Djomy l’a confirmé (bouton « Vérifier le paiement »).',
    '',
  ].join('\n');
  return new Response(body, { headers });
});
