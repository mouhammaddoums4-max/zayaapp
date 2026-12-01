function htmlEscape(value: string): string {
  return value.replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[character] ?? character);
}

Deno.serve((req) => {
  if (req.method !== 'GET') return new Response('Method not allowed', { status: 405 });
  const url = new URL(req.url);
  const reference = htmlEscape((url.searchParams.get('reference') ?? '').slice(0, 40));
  const status = htmlEscape((url.searchParams.get('status') ?? '').slice(0, 30));
  const stateText = status.toUpperCase() === 'SUCCESS'
    ? 'Djomy a terminé son étape de paiement. ZAYA vérifiera la confirmation sécurisée avant de valider le billet.'
    : 'Le paiement n’est pas confirmé. Revenez dans ZAYA pour vérifier son état.';
  const body = `<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Retour paiement ZAYA</title><style>body{font-family:system-ui,sans-serif;background:#fff7fa;color:#18131a;display:grid;place-items:center;min-height:100vh;margin:0;padding:24px;box-sizing:border-box}.card{max-width:520px;background:white;border-radius:24px;padding:32px;box-shadow:0 12px 40px #33203320}h1{color:#fe3c72}.ref{font-family:monospace;color:#555}</style><main class="card"><h1>ZAYA</h1><h2>Retour de paiement</h2><p>${stateText}</p><p class="ref">Référence : ${reference || 'indisponible'}</p><p>Fermez cette page et revenez dans l’application. Seul le webhook signé de Djomy confirme un billet.</p></main></html>`;
  return new Response(body, { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' } });
});
