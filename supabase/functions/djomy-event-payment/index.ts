// Paiement des billets d'événement par Djomy (SANDBOX uniquement, voir ../_shared/djomy.ts).
// POST { event_id, quantity, promo_code? }          → crée la commande serveur puis le paiement Djomy (portail).
// POST { action: 'verify', reference }             → le serveur relit le statut chez Djomy et règle la commande.
// Le téléphone ne fournit jamais ni montant, ni transaction, ni statut : tout est recalculé ou relu côté serveur.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import {
  djomyAuthenticate,
  djomyConfigured,
  djomyCreateGatewayPayment,
  DjomyError,
  djomyPayerNumber,
  djomyPaymentStatus,
} from '../_shared/djomy.ts';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
const MAX_BODY_BYTES = 4096;

const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' };

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers });
}

function sqlCode(message: string | undefined, fallback: string): string {
  return message?.match(/[A-Z][A-Z0-9_]{3,}/)?.[0] ?? fallback;
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY || !ANON_KEY) return json({ error: 'payment_not_configured' }, 503);

  const authorization = req.headers.get('authorization');
  if (!authorization?.startsWith('Bearer ')) return json({ error: 'authentication_required' }, 401);
  const userClient = createClient(SUPABASE_URL, ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: authorization } },
  });
  const { data: userResult, error: userError } = await userClient.auth.getUser();
  const user = userResult?.user;
  if (userError || !user) return json({ error: 'authentication_required' }, 401);

  const raw = await req.text();
  if (raw.length > MAX_BODY_BYTES) return json({ error: 'invalid_request' }, 413);
  let request: Record<string, unknown>;
  try {
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
    request = parsed;
  } catch {
    return json({ error: 'invalid_request' }, 400);
  }

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // ───────────── Vérification à la demande du membre (retour du portail Djomy, bouton « Vérifier »)
  if (request.action === 'verify') {
    const reference = typeof request.reference === 'string' ? request.reference : '';
    if (!/^ZE-[0-9A-F]{16}$/.test(reference)) return json({ error: 'invalid_request' }, 400);
    const { data: check, error: checkError } = await admin.rpc('djomy_begin_member_payment_check', {
      p_user: user.id,
      p_reference: reference,
    });
    if (checkError || !check) {
      const code = sqlCode(checkError?.message, 'payment_check_failed');
      return json({ error: code }, code === 'PAYMENT_CHECK_TOO_SOON' ? 429 : 409);
    }
    const state = check as { reference: string; quantity: number; status: string; checkable: boolean; transaction_id: string | null };
    if (!state.checkable || !state.transaction_id || !djomyConfigured()) {
      return json({ reference: state.reference, quantity: state.quantity, status: state.status });
    }
    try {
      const session = await djomyAuthenticate();
      const remote = await djomyPaymentStatus(session, state.transaction_id);
      if (remote.merchantReference && remote.merchantReference !== state.reference) {
        throw new DjomyError('djomy_reference_mismatch');
      }
      const { data: settled, error: settleError } = await admin.rpc('djomy_settle_event_payment', {
        p_reference: state.reference,
        p_transaction_id: state.transaction_id,
        p_provider_status: remote.status,
        p_paid_amount: remote.paidAmount,
        p_currency: remote.currency,
        p_source: 'member_check',
      });
      if (settleError || !settled) return json({ reference: state.reference, quantity: state.quantity, status: state.status });
      const result = settled as { status: string };
      return json({ reference: state.reference, quantity: state.quantity, status: result.status ?? state.status });
    } catch {
      // Djomy injoignable : le statut connu reste valable, le membre pourra réessayer.
      return json({ reference: state.reference, quantity: state.quantity, status: state.status, provider_unavailable: true });
    }
  }

  // ───────────── Démarrage d'un paiement
  if (!djomyConfigured()) return json({ error: 'payment_not_configured' }, 503);
  const eventId = typeof request.event_id === 'string' ? request.event_id : '';
  const quantity = Number(request.quantity);
  const promoCode = typeof request.promo_code === 'string' ? request.promo_code.trim().slice(0, 32) : null;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(eventId) ||
      !Number.isInteger(quantity) || quantity < 1 || quantity > 8) {
    return json({ error: 'invalid_request' }, 400);
  }
  if (!user.phone_confirmed_at) return json({ error: 'verified_phone_required' }, 400);
  const payerNumber = djomyPayerNumber(user.phone);
  if (!payerNumber) return json({ error: 'verified_phone_required' }, 400);

  const { data: orderData, error: orderError } = await admin.rpc('djomy_create_event_payment_order', {
    p_user: user.id,
    p_event: eventId,
    p_quantity: quantity,
    p_promo_code: promoCode,
  });
  if (orderError || !orderData) {
    const code = sqlCode(orderError?.message, 'order_creation_failed');
    return json({ error: code }, code === 'EVENT_PAYMENT_RATE_LIMITED' || code === 'EVENT_PAYMENT_TOO_MANY_PENDING' ? 429 : 409);
  }
  const order = orderData as { reference: string; quantity: number; total_gnf: number; expires_at: string };

  const record = (status: 'ready' | 'failed' | 'unknown', extra: Record<string, unknown> = {}) =>
    admin.rpc('djomy_record_event_payment_attempt', { p_reference: order.reference, p_status: status, ...extra });

  try {
    const session = await djomyAuthenticate();
    const gateway = await djomyCreateGatewayPayment(session, {
      amount: order.total_gnf,
      payerNumber,
      description: 'Billet evenement ZAYA',
      merchantPaymentReference: order.reference,
      returnUrl: `${SUPABASE_URL}/functions/v1/djomy-return?reference=${encodeURIComponent(order.reference)}`,
      metadata: { order_reference: order.reference, event_id: eventId },
    });
    if (!gateway.redirectUrl || !gateway.transactionId) {
      await record('unknown', {
        p_transaction_id: gateway.transactionId,
        p_error_code: gateway.redirectUrl ? 'transaction_id_missing' : `checkout_url_rejected:${gateway.rawHost ?? 'none'}`,
      });
      return json({ error: 'payment_checkout_unavailable', reference: order.reference }, 502);
    }
    const { error: attemptError } = await record('ready', {
      p_transaction_id: gateway.transactionId,
      p_checkout_url: gateway.redirectUrl,
    });
    if (attemptError) return json({ error: 'payment_checkout_unavailable', reference: order.reference }, 502);
    return json({
      checkout_url: gateway.redirectUrl,
      reference: order.reference,
      quantity: order.quantity,
      expires_at: order.expires_at,
    });
  } catch (error) {
    const code = error instanceof DjomyError ? error.code : 'provider_error';
    const uncertain = error instanceof DjomyError && error.uncertain;
    // Incertain : Djomy a peut-être créé le paiement ; la commande reste en attente puis expire.
    await record(uncertain ? 'unknown' : 'failed', { p_error_code: code });
    return json({ error: uncertain ? 'payment_status_unknown' : 'payment_provider_unavailable', reference: order.reference }, 502);
  }
});
