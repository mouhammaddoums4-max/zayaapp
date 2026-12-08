// Webhook Djomy (SANDBOX). Déployé sans vérification JWT Supabase : l'authenticité repose sur la signature
// X-Webhook-Signature: v1:<hex(HMAC-SHA256(clé = client secret, message = corps brut))>.
// Défense en profondeur : même signé, un « payment.success » n'est accepté qu'après relecture du statut chez Djomy
// pour la transaction liée à la commande ; la base vérifie ensuite transaction, montant, devise et état de la commande.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import {
  constantTimeEqual,
  DJOMY_CLIENT_SECRET,
  djomyAuthenticate,
  djomyConfigured,
  djomyPaymentStatus,
  hmacSha256Hex,
  int,
  sha256Hex,
  str,
} from '../_shared/djomy.ts';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const MAX_BODY_BYTES = 65536;
// Secret de signature propre au webhook, si l'espace Djomy en fournit un (secret Edge, jamais dans Git).
const WEBHOOK_SECRET = Deno.env.get('DJOMY_WEBHOOK_SECRET') ?? '';

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

const SIGNATURE_HEADERS = ['x-webhook-signature', 'x-djomy-signature', 'x-signature', 'signature'];

function hexToBase64(hexValue: string): string {
  const bytes = new Uint8Array(hexValue.match(/../g)!.map((pair) => parseInt(pair, 16)));
  return btoa(String.fromCharCode(...bytes));
}

const matches = (expectedHex: string, presented: string) =>
  constantTimeEqual(expectedHex, presented.toLowerCase()) || constantTimeEqual(hexToBase64(expectedHex), presented);

/** Seule une HMAC-SHA256 calculée avec un secret (secret de webhook, sinon secret marchand) sur TOUT le contenu
 *  signé est acceptée : corps brut, ou corps précédé de l'horodatage. On tolère son écriture (hexadécimal ou base64)
 *  et un préfixe de version (« v1: », « v2: », « sha256= »…), ce qui ne change pas la sécurité. */
async function checkSignature(rawBody: string, headers: Headers): Promise<{ ok: boolean; diagnostic: string }> {
  const headerName = SIGNATURE_HEADERS.find((name) => headers.get(name));
  const value = (headerName ? headers.get(headerName) ?? '' : '').trim();
  const presented = value.replace(/^(v\d{1,2}[:=]|sha256[:=])/i, '');
  let timestamp = '';
  try {
    const parsed = JSON.parse(rawBody);
    if (parsed && typeof parsed.timestamp === 'string') timestamp = parsed.timestamp;
  } catch {
    // Corps illisible : seule la forme brute est essayée.
  }
  const messages: Array<[string, string]> = [['corps', rawBody]];
  if (timestamp) messages.push(['horodatage.corps', `${timestamp}.${rawBody}`], ['horodatage+corps', `${timestamp}${rawBody}`]);
  let matched = 'aucune';
  search: for (const [keyLabel, key] of [['webhook', WEBHOOK_SECRET], ['client', DJOMY_CLIENT_SECRET]] as const) {
    if (!key || key.length < 16 || !presented) continue;
    for (const [messageLabel, message] of messages) {
      if (matches(await hmacSha256Hex(key, message), presented)) {
        matched = `${keyLabel}/${messageLabel}`;
        break search;
      }
    }
  }
  const ok = matched !== 'aucune';
  // Diagnostic sans aucune valeur secrète : en-tête, préfixe de version, forme et longueur de la signature reçue.
  const shape = /^[0-9a-f]+$/i.test(presented) ? 'hex' : /^[A-Za-z0-9+/=_-]+$/.test(presented) ? 'base64?' : 'autre';
  const prefix = value.slice(0, value.length - presented.length) || 'aucun';
  const firstChars = ok ? '' : ` debut=${value.slice(0, 3).replace(/[0-9a-f]/gi, (c) => (/\d/.test(c) ? c : 'x'))}`;
  const names = [...headers.keys()].filter((name) => !/^(cf-|x-forwarded|x-real-ip|accept|connection|host|content-length|user-agent|baggage|sb-|traceparent)/.test(name));
  const diagnostic = `entete=${headerName ?? 'absent'} prefixe=${prefix}${firstChars} forme=${shape} longueur=${presented.length} ` +
    `cle=${matched} horodatage=${timestamp ? 'present' : 'absent'} secret_webhook=${WEBHOOK_SECRET ? 'present' : 'absent'} ` +
    `entetes_recus=${names.join(',')}`;
  return { ok, diagnostic };
}

/** Transaction Djomy liée à la commande par le serveur au moment de sa création (jamais une valeur du webhook). */
// deno-lint-ignore no-explicit-any
async function boundTransaction(admin: any, reference: string): Promise<string | null> {
  try {
    if (/^Z[PBCA]-[0-9A-F]{16}$/.test(reference)) {
      const { data } = await admin.from('transactions').select('provider_ref').eq('reference', reference).maybeSingle();
      return typeof data?.provider_ref === 'string' ? data.provider_ref : null;
    }
    if (/^ZE-[0-9A-F]{16}$/.test(reference)) {
      const { data: order } = await admin.from('event_orders').select('id').eq('reference', reference).maybeSingle();
      if (!order?.id) return null;
      const { data } = await admin.from('event_payment_attempts').select('provider_transaction_id')
        .eq('order_id', order.id).eq('status', 'ready').maybeSingle();
      return typeof data?.provider_transaction_id === 'string' ? data.provider_transaction_id : null;
    }
  } catch {
    // Lecture impossible : on garde l'identifiant du webhook, contrôlé ensuite par la base.
  }
  return null;
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY || !djomyConfigured()) return json({ error: 'webhook_not_configured' }, 503);
  const declaredLength = Number(req.headers.get('content-length') ?? '0');
  if (declaredLength > MAX_BODY_BYTES) return json({ error: 'payload_too_large' }, 413);
  const rawBody = await req.text();
  if (rawBody.length > MAX_BODY_BYTES) return json({ error: 'payload_too_large' }, 413);
  const signature = await checkSignature(rawBody, req.headers);
  if (!signature.ok) {
    console.warn(`djomy-webhook signature refusée : ${signature.diagnostic}`);
    return json({ error: 'invalid_signature' }, 401);
  }
  console.log(`djomy-webhook signature valide : ${signature.diagnostic}`);

  let payload: Record<string, unknown>;
  try {
    const parsed = JSON.parse(rawBody);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
    payload = parsed;
  } catch {
    return json({ error: 'invalid_payload' }, 400);
  }
  const eventType = typeof payload.eventType === 'string' ? payload.eventType.trim().toLowerCase() : '';
  if (!/^payment\.[a-z_]{2,30}$/.test(eventType)) return json({ received: true, ignored: true });
  // Identifiant d'événement Djomy, ou empreinte du corps signé : un même envoi rejoué n'est appliqué qu'une fois.
  const rawEventId = typeof payload.eventId === 'string' ? payload.eventId.trim() : '';
  const eventId = /^[A-Za-z0-9_.:-]{1,128}$/.test(rawEventId) ? rawEventId : `sha256:${await sha256Hex(rawBody)}`;

  // Webhook v2 : data.payment ; v1 : data.
  const envelope = payload.data && typeof payload.data === 'object' ? payload.data as Record<string, unknown> : {};
  const payment = envelope.payment && typeof envelope.payment === 'object'
    ? envelope.payment as Record<string, unknown>
    : envelope;
  let reference = str(payment, 'merchantPaymentReference', 'merchantReference');
  const payloadTransaction = str(payment, 'transactionId');
  if (!payloadTransaction || !/^[A-Za-z0-9-]{8,80}$/.test(payloadTransaction)) return json({ error: 'missing_transaction' }, 400);
  let providerStatus = (str(payment, 'status') ?? '').toUpperCase();
  let paidAmount = int(payment, 'paidAmount', 'amount');
  let currency = str(payment, 'currency');

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  // Pour une carte, Djomy peut envoyer la référence de l'opérateur au lieu de son identifiant de transaction.
  // On s'appuie alors sur la transaction liée à la commande par le serveur, dont le statut est relu chez Djomy.
  const bound = reference ? await boundTransaction(admin, reference) : null;
  const transactionId = bound ?? payloadTransaction;

  // Les événements décisifs sont confirmés auprès de l'API Djomy (le remboursement n'a pas de statut API dédié).
  if (['payment.success', 'payment.failed', 'payment.cancelled', 'payment.timeout'].includes(eventType)) {
    try {
      const remote = await djomyPaymentStatus(await djomyAuthenticate(), transactionId);
      if (remote.merchantReference && reference && remote.merchantReference !== reference) {
        return json({ error: 'reference_mismatch' }, 409);
      }
      if (eventType === 'payment.success' && !['SUCCESS', 'FAILED', 'CANCELLED'].includes(remote.status)) {
        // L'API ne confirme pas encore : ne rien enregistrer, pour que le renvoi de Djomy soit traité plus tard.
        return json({ error: 'payment_not_final_yet' }, 503);
      }
      reference = reference ?? remote.merchantReference;
      providerStatus = remote.status;
      paidAmount = remote.paidAmount ?? paidAmount;
      currency = remote.currency ?? currency;
    } catch {
      if (eventType === 'payment.success') {
        // Sans confirmation de l'API, rien n'est validé : Djomy pourra renvoyer l'événement,
        // et le membre peut aussi déclencher la vérification depuis l'application.
        return json({ error: 'provider_unavailable' }, 503);
      }
      // Un échec signé peut être appliqué sans relecture : il ne fait que libérer des places.
    }
  }

  // Billets : références ZE-… ; Premium ZP-…, Boost ZB-… et crédits ZC-… (chaque fonction ne règle que ses propres commandes).
  const settleFunction = /^Z[PBCA]-/.test(reference ?? '') ? 'djomy_settle_premium_payment' : 'djomy_settle_event_payment';
  const { data, error } = await admin.rpc(settleFunction, {
    p_reference: reference,
    p_transaction_id: transactionId,
    p_provider_status: providerStatus,
    p_paid_amount: paidAmount,
    p_currency: currency,
    p_source: 'webhook',
    p_event_id: eventId,
    p_event_type: eventType,
  });
  if (error) return json({ error: 'webhook_processing_failed' }, 500);
  const result = (data ?? {}) as { accepted?: boolean; duplicate?: boolean };
  return json({ received: true, accepted: result.accepted ?? false, duplicate: result.duplicate ?? false });
});
