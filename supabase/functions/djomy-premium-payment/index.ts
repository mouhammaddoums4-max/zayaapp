// Achat Premium par Djomy (SANDBOX uniquement, voir ../_shared/djomy.ts).
// POST { plan_code }                        → commande calculée par le serveur (premium_plans) puis paiement Djomy.
// POST { action: 'verify', reference }      → le serveur relit le statut chez Djomy et accorde Premium si payé.
// Le téléphone ne fournit jamais ni montant, ni durée, ni transaction, ni statut.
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

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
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
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });

  // ───────────── Vérification à la demande (retour du portail, bouton « Vérifier »)
  if (request.action === 'verify') {
    const reference = typeof request.reference === 'string' ? request.reference : '';
    if (!/^Z[PBCA]-[0-9A-F]{16}$/.test(reference)) return json({ error: 'invalid_request' }, 400);
    const { data: check, error: checkError } = await admin.rpc('djomy_begin_premium_check', {
      p_user: user.id,
      p_reference: reference,
    });
    if (checkError || !check) {
      const code = sqlCode(checkError?.message, 'payment_check_failed');
      return json({ error: code }, code === 'PAYMENT_CHECK_TOO_SOON' ? 429 : 409);
    }
    const state = check as { reference: string; status: string; checkable: boolean; transaction_id: string | null };
    if (!state.checkable || !state.transaction_id || !djomyConfigured()) {
      return json({ reference: state.reference, status: state.status });
    }
    try {
      const remote = await djomyPaymentStatus(await djomyAuthenticate(), state.transaction_id);
      if (remote.merchantReference && remote.merchantReference !== state.reference) {
        throw new DjomyError('djomy_reference_mismatch');
      }
      const { data: settled, error: settleError } = await admin.rpc('djomy_settle_premium_payment', {
        p_reference: state.reference,
        p_transaction_id: state.transaction_id,
        p_provider_status: remote.status,
        p_paid_amount: remote.paidAmount,
        p_currency: remote.currency,
        p_source: 'member_check',
      });
      if (settleError || !settled) return json({ reference: state.reference, status: state.status });
      return json({ reference: state.reference, status: (settled as { status?: string }).status ?? state.status });
    } catch {
      return json({ reference: state.reference, status: state.status, provider_unavailable: true });
    }
  }

  // ───────────── Démarrage d'un achat Premium ({ plan_code }), Boost ({ product: 'boost' }),
  //               crédits ({ product: 'credits', pack_code }) ou accès complet ({ product: 'access' }, 0131)
  if (!djomyConfigured()) return json({ error: 'payment_not_configured' }, 503);
  const isBoost = request.product === 'boost';
  const isCredits = request.product === 'credits';
  const isAccess = request.product === 'access';
  const planCode = typeof request.plan_code === 'string' ? request.plan_code : '';
  const packCode = typeof request.pack_code === 'string' ? request.pack_code : '';
  if (isCredits && !/^[a-z0-9_]{2,30}$/.test(packCode)) return json({ error: 'invalid_request' }, 400);
  if (!isBoost && !isCredits && !isAccess && !/^[a-z_]{2,30}$/.test(planCode)) return json({ error: 'invalid_request' }, 400);
  if (!user.phone_confirmed_at) return json({ error: 'verified_phone_required' }, 400);
  const payerNumber = djomyPayerNumber(user.phone);
  if (!payerNumber) return json({ error: 'verified_phone_required' }, 400);

  const { data: orderData, error: orderError } = isAccess
    ? await admin.rpc('djomy_create_access_order', { p_user: user.id })
    : isBoost
    ? await admin.rpc('djomy_create_boost_order', { p_user: user.id })
    : isCredits
    ? await admin.rpc('djomy_create_credit_order', { p_user: user.id, p_pack: packCode })
    : await admin.rpc('djomy_create_premium_order', { p_user: user.id, p_plan: planCode });
  if (orderError || !orderData) {
    const code = sqlCode(orderError?.message, 'order_creation_failed');
    return json({ error: code }, code === 'EVENT_PAYMENT_RATE_LIMITED' || code === 'EVENT_PAYMENT_TOO_MANY_PENDING' ? 429 : 409);
  }
  const order = orderData as {
    reference: string;
    plan_code?: string;
    duration_days?: number;
    duration_minutes?: number;
    pack_code?: string;
    credits?: number;
    total_gnf: number;
    expires_at: string;
  };
  const record = (status: 'ready' | 'failed' | 'unknown', extra: Record<string, unknown> = {}) =>
    admin.rpc('djomy_record_premium_attempt', { p_reference: order.reference, p_status: status, ...extra });

  try {
    const gateway = await djomyCreateGatewayPayment(await djomyAuthenticate(), {
      amount: order.total_gnf,
      payerNumber,
      description: isAccess
        ? 'ZAYA acces complet'
        : isBoost
        ? `ZAYA Boost ${order.duration_minutes} min`
        : isCredits
        ? `ZAYA ${order.credits} credits`
        : `ZAYA Premium ${order.duration_days} jours`,
      merchantPaymentReference: order.reference,
      returnUrl: `${SUPABASE_URL}/functions/v1/djomy-return?reference=${encodeURIComponent(order.reference)}`,
      metadata: isAccess
        ? { order_reference: order.reference, product: 'access' }
        : isBoost
        ? { order_reference: order.reference, product: 'boost' }
        : isCredits
        ? { order_reference: order.reference, product: 'credits', pack_code: order.pack_code ?? '' }
        : { order_reference: order.reference, product: 'premium', plan_code: order.plan_code ?? '' },
    });
    if (!gateway.redirectUrl || !gateway.transactionId) {
      await record('unknown', {
        p_error_code: gateway.redirectUrl ? 'transaction_id_missing' : `checkout_url_rejected:${gateway.rawHost ?? 'none'}`,
      });
      return json({ error: 'payment_checkout_unavailable', reference: order.reference }, 502);
    }
    const { error: attemptError } = await record('ready', { p_transaction_id: gateway.transactionId });
    if (attemptError) return json({ error: 'payment_checkout_unavailable', reference: order.reference }, 502);
    return json({
      checkout_url: gateway.redirectUrl,
      reference: order.reference,
      plan_code: order.plan_code ?? null,
      duration_days: order.duration_days ?? null,
      duration_minutes: order.duration_minutes ?? null,
      pack_code: order.pack_code ?? null,
      credits: order.credits ?? null,
      expires_at: order.expires_at,
    });
  } catch (error) {
    const code = error instanceof DjomyError ? error.code : 'provider_error';
    const uncertain = error instanceof DjomyError && error.uncertain;
    await record(uncertain ? 'unknown' : 'failed', { p_error_code: code });
    return json({ error: uncertain ? 'payment_status_unknown' : 'payment_provider_unavailable', reference: order.reference }, 502);
  }
});
