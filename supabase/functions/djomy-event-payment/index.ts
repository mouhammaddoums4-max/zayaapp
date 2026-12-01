import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
const DJOMY_CLIENT_ID = Deno.env.get('DJOMY_CLIENT_ID') ?? '';
const DJOMY_CLIENT_SECRET = Deno.env.get('DJOMY_CLIENT_SECRET') ?? '';
const DJOMY_API = 'https://sandbox-api.djomy.africa';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

async function apiKeyHeader(): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(DJOMY_CLIENT_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const digest = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(DJOMY_CLIENT_ID)));
  return `${DJOMY_CLIENT_ID}:${Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('')}`;
}

function findString(value: unknown, acceptedKeys: string[], depth = 0): string | null {
  if (!value || typeof value !== 'object' || depth > 4) return null;
  for (const [key, child] of Object.entries(value)) {
    if (acceptedKeys.includes(key) && typeof child === 'string' && child.trim()) return child.trim();
    const nested = findString(child, acceptedKeys, depth + 1);
    if (nested) return nested;
  }
  return null;
}

function safeCheckoutUrl(value: string | null): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    const allowedHost = url.hostname === 'djomy.africa' || url.hostname.endsWith('.djomy.africa');
    return url.protocol === 'https:' && allowedHost && !url.username && !url.password ? url.toString() : null;
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY || !ANON_KEY || !DJOMY_CLIENT_ID || DJOMY_CLIENT_SECRET.length < 16) {
    return json({ error: 'payment_not_configured' }, 503);
  }

  const authorization = req.headers.get('authorization');
  if (!authorization?.startsWith('Bearer ')) return json({ error: 'authentication_required' }, 401);
  const userClient = createClient(SUPABASE_URL, ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: authorization } },
  });
  const { data: userResult, error: userError } = await userClient.auth.getUser();
  const user = userResult.user;
  if (userError || !user) return json({ error: 'authentication_required' }, 401);

  let request: { event_id?: unknown; quantity?: unknown; promo_code?: unknown };
  try {
    request = await req.json();
  } catch {
    return json({ error: 'invalid_request' }, 400);
  }
  const eventId = typeof request.event_id === 'string' ? request.event_id : '';
  const quantity = Number(request.quantity);
  const promoCode = typeof request.promo_code === 'string' ? request.promo_code.trim().slice(0, 32) : null;
  if (!/^[0-9a-f-]{36}$/i.test(eventId) || !Number.isInteger(quantity) || quantity < 1 || quantity > 8) {
    return json({ error: 'invalid_request' }, 400);
  }
  const payerNumber = user.phone ?? '';
  if (!/^(?:\+|00)\d{8,15}$/.test(payerNumber)) return json({ error: 'verified_phone_required' }, 400);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: orderData, error: orderError } = await admin.rpc('djomy_create_event_payment_order', {
    p_user: user.id,
    p_event: eventId,
    p_quantity: quantity,
    p_promo_code: promoCode,
  });
  if (orderError || !orderData) {
    const reason = orderError?.message?.match(/[A-Z][A-Z0-9_]{3,}/)?.[0] ?? 'order_creation_failed';
    return json({ error: reason }, 409);
  }
  const order = orderData as {
    order_id: string;
    reference: string;
    quantity: number;
    total_gnf: number;
    country_code: string;
    currency: string;
  };

  let providerResponse: Response;
  let providerData: unknown;
  try {
    const xApiKey = await apiKeyHeader();
    const authResponse = await fetch(`${DJOMY_API}/v1/auth`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-API-KEY': xApiKey },
      body: JSON.stringify({}),
    });
    const authData = await authResponse.json().catch(() => ({}));
    const token = findString(authData, ['accessToken', 'access_token', 'token']);
    if (!authResponse.ok || !token) {
      await admin.rpc('djomy_record_event_payment_attempt', {
        p_reference: order.reference,
        p_status: 'failed',
        p_error_code: 'djomy_auth_failed',
      });
      return json({ error: 'payment_provider_unavailable' }, 502);
    }

    const returnUrl = `${SUPABASE_URL}/functions/v1/djomy-return?reference=${encodeURIComponent(order.reference)}`;
    providerResponse = await fetch(`${DJOMY_API}/v1/payments/gateway`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-API-KEY': xApiKey,
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        amount: order.total_gnf,
        countryCode: 'GN',
        payerNumber,
        description: 'Billet événement ZAYA',
        merchantPaymentReference: order.reference,
        returnUrl,
        cancelUrl: returnUrl,
        metadata: { order_reference: order.reference, event_id: eventId },
      }),
    });
    providerData = await providerResponse.json().catch(() => ({}));
  } catch {
    // Une interruption réseau peut survenir après création chez Djomy : garder l'ordre en attente.
    await admin.rpc('djomy_record_event_payment_attempt', {
      p_reference: order.reference,
      p_status: 'unknown',
      p_error_code: 'provider_network_uncertain',
    });
    return json({ error: 'payment_status_unknown', reference: order.reference }, 502);
  }

  if (!providerResponse.ok) {
    await admin.rpc('djomy_record_event_payment_attempt', {
      p_reference: order.reference,
      p_status: 'failed',
      p_error_code: `djomy_http_${providerResponse.status}`,
    });
    return json({ error: 'payment_provider_rejected' }, 502);
  }

  const checkoutUrl = safeCheckoutUrl(findString(providerData, ['paymentUrl', 'payment_url', 'redirectUrl', 'redirect_url', 'url']));
  const transactionId = findString(providerData, ['transactionId', 'transaction_id', 'reference']);
  if (!checkoutUrl) {
    await admin.rpc('djomy_record_event_payment_attempt', {
      p_reference: order.reference,
      p_status: 'unknown',
      p_transaction_id: transactionId,
      p_error_code: 'checkout_url_missing',
    });
    return json({ error: 'payment_checkout_unavailable', reference: order.reference }, 502);
  }

  const { error: attemptError } = await admin.rpc('djomy_record_event_payment_attempt', {
    p_reference: order.reference,
    p_status: 'ready',
    p_transaction_id: transactionId,
    p_checkout_url: checkoutUrl,
  });
  if (attemptError) return json({ error: 'payment_checkout_unavailable', reference: order.reference }, 502);

  return json({ checkout_url: checkoutUrl, reference: order.reference, quantity: order.quantity });
});
