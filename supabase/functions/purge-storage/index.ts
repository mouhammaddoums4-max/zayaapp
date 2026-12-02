// ZAYA — fonction Edge « purge-storage » : efface les fichiers (photos, versions floutées, selfies) des comptes
// effacés par la migration 0121. La base ne peut pas supprimer elle-même un fichier : purge_account() les met en file
// (private.storage_purge_queue), cette fonction les retire du stockage par l'API Storage, puis solde la file.
//
// Qui peut l'appeler (POST {}) — elle se déploie avec --no-verify-jwt et vérifie elle-même l'appelant :
//   • la tâche planifiée storage_purge_tick() (0121, pg_cron + pg_net), en-tête x-zaya-cron = secret BLUR_CRON_TOKEN
//     (même jeton interne que la tâche de floutage) ;
//   • l'équipe technique avec la clé service_role.
// Aucun membre ne peut l'appeler. La clé service_role reste sur le serveur.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const LOT = 100;

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
const message = (e: unknown) => (e instanceof Error ? e.message : String(e));

/** Comparaison en temps constant (un jeton ne se devine pas caractère par caractère). */
function egal(a: string, b: string): boolean {
  if (a.length === 0 || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

type Fichier = { id: number; bucket: string; path: string };

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json(405, { error: 'Méthode POST attendue' });
  const cleService = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const jeton = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  const autorise = egal(req.headers.get('x-zaya-cron') ?? '', Deno.env.get('BLUR_CRON_TOKEN') ?? '') ||
    egal(jeton, cleService);
  if (!autorise) return json(401, { error: 'Appel réservé au serveur' });

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, cleService, { auth: { persistSession: false } });
  const { data, error } = await admin.rpc('storage_purge_batch', { p_limit: LOT });
  if (error) return json(500, { error: error.message });
  const fichiers = (data ?? []) as Fichier[];

  // Un appel par bucket ; un fichier déjà absent n'est pas une erreur (l'API le signale simplement comme non trouvé).
  const parBucket = new Map<string, Fichier[]>();
  for (const f of fichiers) parBucket.set(f.bucket, [...(parBucket.get(f.bucket) ?? []), f]);
  let effaces = 0;
  const erreurs: string[] = [];
  for (const [bucket, liste] of parBucket) {
    const ids = liste.map((f) => f.id);
    try {
      const { error: e } = await admin.storage.from(bucket).remove(liste.map((f) => f.path));
      if (e) throw e;
      await admin.rpc('storage_purge_done', { p_ids: ids, p_error: null });
      effaces += liste.length;
    } catch (e) {
      erreurs.push(`${bucket} : ${message(e)}`);
      await admin.rpc('storage_purge_done', { p_ids: ids, p_error: message(e).slice(0, 500) });
    }
  }
  return json(erreurs.length ? 207 : 200, { traites: fichiers.length, effaces, erreurs });
});
