import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const DJOMY_CLIENT_SECRET = Deno.env.get('DJOMY_CLIENT_SECRET') ?? '';

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

function constantTimeEqual(left: string, right: string): boolean {
  if (left.length !== right.length) return false;
  let difference = 0;
  for (let index = 0; index < left.length; index++) difference |= left.charCodeAt(index) ^ right.charCodeAt(index);
  return difference === 0;
}

async function verifySignature(rawBody: string, header: string | null): Promise<boolean> {
  const match = /^v1:([0-9a-f]{64})$/i.exec(header ?? '');
  if (!match || DJOMY_CLIENT_SECRET.length < 16) return false;
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(DJOMY_CLIENT_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const digest = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(rawBody)));
  const expected = Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
  return constantTimeEqual(expected.toLowerCase(), match[1].toLowerCase());
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY || DJOMY_CLIENT_SECRET.length < 16) {
    return json({ error: 'webhook_not_configured' }, 503);
  }
  const rawBody = await req.text();
  if (!(await verifySignature(rawBody, req.headers.get('x-webhook-signature')))) {
    return json({ error: 'invalid_signature' }, 401);
  }

  let payload: Record<string, unknown>;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return json({ error: 'invalid_payload' }, 400);
  }
  const eventId = typeof payload.eventId === 'string' ? payload.eventId : '';
  const eventType = typeof payload.eventType === 'string' ? payload.eventType : '';
  if (!/^[0-9a-f-]{36}$/i.test(eventId) || !eventType.startsWith('payment.')) {
    return json({ error: 'invalid_event' }, 400);
  }

  const envelope = payload.data && typeof payload.data === 'object' ? payload.data as Record<string, unknown> : {};
  const payment = envelope.payment && typeof envelope.payment === 'object'
    ? envelope.payment as Record<string, unknown>
    : envelope;
  const reference = typeof payment.merchantPaymentReference === 'string'
    ? payment.merchantPaymentReference
    : typeof payment.merchantReference === 'string' ? payment.merchantReference : '';
  const transactionId = typeof payment.transactionId === 'string' ? payment.transactionId : null;
  const providerStatus = typeof payment.status === 'string' ? payment.status.toUpperCase() : null;
  const rawAmount = payment.paidAmount ?? payment.amount;
  const amount = rawAmount === undefined || rawAmount === null ? null : Number(rawAmount);
  const paidAmount = amount !== null && Number.isSafeInteger(amount) ? amount : null;
  const currency = typeof payment.currency === 'string' ? payment.currency : null;
  if (!reference) return json({ error: 'missing_payment_reference' }, 400);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await admin.rpc('djomy_apply_event_payment_webhook', {
    p_event_id: eventId,
    p_event_type: eventType,
    p_reference: reference,
    p_transaction_id: transactionId,
    p_provider_status: providerStatus,
    p_paid_amount: paidAmount,
    p_currency: currency,
  });
  if (error) return json({ error: 'webhook_processing_failed' }, 500);
  return json({ received: true, ...data });
});
