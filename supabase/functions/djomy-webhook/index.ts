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

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

async function validSignature(rawBody: string, header: string | null): Promise<boolean> {
  const match = /^v1:([0-9a-f]{64})$/i.exec((header ?? '').trim());
  if (!match) return false;
  const expected = await hmacSha256Hex(DJOMY_CLIENT_SECRET, rawBody);
  return constantTimeEqual(expected, match[1].toLowerCase());
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY || !djomyConfigured()) return json({ error: 'webhook_not_configured' }, 503);
  const declaredLength = Number(req.headers.get('content-length') ?? '0');
  if (declaredLength > MAX_BODY_BYTES) return json({ error: 'payload_too_large' }, 413);
  const rawBody = await req.text();
  if (rawBody.length > MAX_BODY_BYTES) return json({ error: 'payload_too_large' }, 413);
  if (!(await validSignature(rawBody, req.headers.get('x-webhook-signature')))) {
    return json({ error: 'invalid_signature' }, 401);
  }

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
  const reference = str(payment, 'merchantPaymentReference', 'merchantReference');
  const transactionId = str(payment, 'transactionId');
  if (!transactionId || !/^[A-Za-z0-9-]{8,80}$/.test(transactionId)) return json({ error: 'missing_transaction' }, 400);
  let providerStatus = (str(payment, 'status') ?? '').toUpperCase();
  let paidAmount = int(payment, 'paidAmount', 'amount');
  let currency = str(payment, 'currency');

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

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await admin.rpc('djomy_settle_event_payment', {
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
