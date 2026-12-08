// ZAYA — Supabase Auth « Send SMS Hook » → Nimba SMS.
// Supabase Auth génère le code OTP et appelle cette fonction ; la clé Nimba ne quitte jamais le serveur.
//
// Secrets requis (supabase secrets set …) :
//   SEND_SMS_HOOK_SECRET  secret du hook (format « v1,whsec_… »), le même que celui déclaré dans Auth > Hooks
//   NIMBA_SERVICE_ID, NIMBA_SECRET
//   NIMBA_SENDER          nom d'expéditeur validé chez Nimba (statut « accepted ») : « Pinal Group » (03/12/2026)
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (fournis par la plateforme)
//
// La décision d'envoyer est prise par la base (migration 0149, sms_send_check) : plafond mensuel en nombre de SMS
// (sms_monthly_max_count) et/ou en GNF (sms_monthly_budget_gnf), puis 3 codes par numéro et par 15 minutes.
// Aucun numéro en clair n'est enregistré : seulement son empreinte SHA-256.
// Déploiement : `supabase functions deploy send-sms-hook --no-verify-jwt` (appelée par Supabase Auth, signée).
import { Webhook } from 'https://esm.sh/standardwebhooks@1.0.0';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const NIMBA_URL = 'https://api.nimbasms.com/v1/messages'; // sans slash final

type HookEvent = {
  user: { phone?: string; phone_change?: string };
  sms: { otp: string; sms_type?: string; phone?: string };
};

async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function hookError(status: number, message: string): Response {
  return new Response(JSON.stringify({ error: { http_code: status, message } }), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

/** Numéro destinataire : celui de l'événement, ou le nouveau numéro lors d'un changement de numéro. */
function targetPhone(event: HookEvent): string {
  const raw = event.sms?.phone ||
    (event.sms?.sms_type === 'phone_change' ? event.user?.phone_change : '') ||
    event.user?.phone || '';
  const digits = raw.replace(/[^\d]/g, '');
  return digits ? `+${digits}` : '';
}

Deno.serve(async (req) => {
  const payload = await req.text();
  const secret = (Deno.env.get('SEND_SMS_HOOK_SECRET') ?? '').replace('v1,whsec_', '');
  let event: HookEvent;
  try {
    event = new Webhook(secret).verify(payload, Object.fromEntries(req.headers)) as HookEvent;
  } catch {
    return hookError(401, 'Signature du hook invalide');
  }

  const phone = targetPhone(event);
  if (!phone || !event.sms?.otp) return hookError(400, 'Numéro ou code manquant');

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const phoneHash = await sha256(phone);

  const { data: decision, error: checkError } = await admin.rpc('sms_send_check', { p_phone_hash: phoneHash });
  if (checkError) return hookError(500, 'Envoi de SMS temporairement indisponible');
  if (decision === 'rate_limited') return hookError(429, 'Trop de tentatives. Réessayez dans quelques minutes.');
  if (decision !== 'ok') return hookError(429, 'Envoi de SMS temporairement indisponible');

  const serviceId = Deno.env.get('NIMBA_SERVICE_ID');
  const nimbaSecret = Deno.env.get('NIMBA_SECRET');
  const sender = Deno.env.get('NIMBA_SENDER');
  if (!serviceId || !nimbaSecret || !sender) {
    await admin.from('sms_log').insert({ phone_hash: phoneHash, status: 'error_config' });
    return hookError(500, 'Envoi de SMS temporairement indisponible');
  }

  let ok = false;
  let httpStatus = 0;
  let ref: string | null = null;
  try {
    const res = await fetch(NIMBA_URL, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${btoa(`${serviceId}:${nimbaSecret}`)}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        to: [phone.replace('+', '')],
        sender_name: sender,
        message: `ZAYA : votre code de vérification est ${event.sms.otp}. Ne le communiquez à personne.`,
      }),
      signal: AbortSignal.timeout(4000), // Supabase Auth attend 5 secondes au plus
    });
    httpStatus = res.status;
    ok = res.ok;
    const body = await res.json().catch(() => ({}));
    ref = typeof body?.messageid === 'string' ? body.messageid : null;
  } catch {
    httpStatus = 504;
  }
  await admin.rpc('sms_send_result', {
    p_phone_hash: phoneHash,
    p_ok: ok,
    p_http_status: httpStatus,
    p_provider_ref: ref,
  });
  if (!ok) return hookError(502, "Le SMS n'a pas pu être envoyé");
  return new Response(JSON.stringify({}), { status: 200, headers: { 'Content-Type': 'application/json' } });
});
