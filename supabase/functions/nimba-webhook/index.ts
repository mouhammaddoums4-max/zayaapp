// ZAYA — Webhook Nimba SMS : accusés de livraison (et éventuelles réponses) envoyés par Nimba.
//
// Adresse à coller dans le tableau de bord Nimba (Développeurs > Webhook) :
//   https://<ref>.supabase.co/functions/v1/nimba-webhook?token=<NIMBA_WEBHOOK_TOKEN>
// Nimba ne documente pas de signature : l'appel est authentifié par ce jeton secret, comparé en temps constant.
// Le format exact du contenu n'est pas documenté publiquement (03/12/2026) : chaque notification est gardée telle
// quelle (sms_delivery_events, append-only), les numéros de téléphone étant remplacés par leur empreinte SHA-256,
// et l'état (« delivered », « failed »…) est reporté sur le SMS correspondant (sms_log) grâce à son identifiant.
//
// Secrets : NIMBA_WEBHOOK_TOKEN (48 caractères aléatoires au moins, jamais dans Git) ; SUPABASE_URL et
// SUPABASE_SERVICE_ROLE_KEY sont fournis par la plateforme.
// Déploiement : `supabase functions deploy nimba-webhook --no-verify-jwt` (appelée par Nimba, sans jeton Supabase).
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const TOKEN = Deno.env.get('NIMBA_WEBHOOK_TOKEN') ?? '';

function egal(a: string, b: string): boolean {
  if (a.length === 0 || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const reponse = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Numéro de téléphone guinéen ou international (avec ou sans « + », 8 à 15 chiffres). */
const PHONE = /^\+?\d{8,15}$/;

/** Même forme que send-sms-hook : « +224… » (un numéro local à 9 chiffres reçoit l'indicatif de la Guinée). */
function normalisePhone(value: string): string {
  const digits = value.replace(/[^\d]/g, '');
  return `+${digits.length === 9 ? `224${digits}` : digits}`;
}

/** Copie du contenu où chaque numéro de téléphone est remplacé par « sha256:<empreinte> ». */
async function masquer(value: unknown): Promise<unknown> {
  if (typeof value === 'string') {
    const v = value.trim();
    return PHONE.test(v.replace(/[\s.-]/g, '')) ? `sha256:${await sha256(normalisePhone(v))}` : value;
  }
  if (typeof value === 'number' && Number.isInteger(value) && PHONE.test(String(value))) {
    return `sha256:${await sha256(normalisePhone(String(value)))}`;
  }
  if (Array.isArray(value)) return Promise.all(value.map(masquer));
  if (value && typeof value === 'object') {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) out[k] = await masquer(v);
    return out;
  }
  return value;
}

/** Premier champ texte présent parmi des noms possibles, à la racine ou dans « data » / « message ». */
function champ(obj: Record<string, unknown>, noms: string[]): string | null {
  for (const source of [obj, obj.data, obj.message]) {
    if (!source || typeof source !== 'object') continue;
    for (const n of noms) {
      const v = (source as Record<string, unknown>)[n];
      if (typeof v === 'string' && v.trim()) return v.trim();
      if (typeof v === 'number') return String(v);
    }
  }
  return null;
}

async function lireContenu(req: Request): Promise<unknown> {
  const type = req.headers.get('content-type') ?? '';
  const texte = await req.text();
  if (type.includes('application/x-www-form-urlencoded')) return Object.fromEntries(new URLSearchParams(texte));
  try {
    return JSON.parse(texte);
  } catch {
    return { brut: texte.slice(0, 4000) };
  }
}

Deno.serve(async (req) => {
  if (TOKEN.length < 32) return reponse(503, { error: 'not_configured' });
  const url = new URL(req.url);
  const jeton = url.searchParams.get('token') ?? req.headers.get('x-zaya-token') ?? '';
  if (!egal(jeton, TOKEN)) return reponse(401, { error: 'unauthorized' });
  // Vérification de l'adresse par Nimba ou par un navigateur.
  if (req.method === 'GET' || req.method === 'HEAD') return reponse(200, { ok: true });
  if (req.method !== 'POST') return reponse(405, { error: 'method_not_allowed' });

  const contenu = await lireContenu(req);
  const evenements = (Array.isArray(contenu) ? contenu : [contenu]).slice(0, 100);
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  let enregistres = 0;
  let relies = 0;
  for (const ev of evenements) {
    const obj = (ev && typeof ev === 'object' ? ev : { valeur: ev }) as Record<string, unknown>;
    const ref = champ(obj, ['messageid', 'message_id', 'messageId', 'id', 'sid']);
    const statut = champ(obj, ['status', 'state', 'delivery_status', 'statut', 'event']);
    const { data, error } = await admin.rpc('sms_record_delivery', {
      p_provider_ref: ref,
      p_status: statut,
      p_payload: await masquer(obj),
    });
    if (error) return reponse(500, { error: 'storage_failed' }); // Nimba pourra renvoyer la notification
    enregistres++;
    relies += Number(data ?? 0);
  }
  return reponse(200, { received: enregistres, linked: relies });
});
