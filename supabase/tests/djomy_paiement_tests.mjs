// Tests autonomes du paiement des billets Djomy (sandbox) : migrations 0112 + 0117.
// Usage : node djomy_paiement_tests.mjs   (ou npm run test:djomy)
// Ils prouvent les règles serveur (droits, liaison de transaction, montants, expiration, limites, journal),
// pas l'échange réel avec Djomy : celui-ci se vérifie sur la sandbox.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const db = new PGlite();

await db.exec(`
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key, email text unique, email_confirmed_at timestamptz, phone text, phone_confirmed_at timestamptz);
  create table auth.sessions (
    id uuid primary key default gen_random_uuid(), user_id uuid not null,
    created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
    refreshed_at timestamptz, user_agent text, ip inet, not_after timestamptz
  );
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create function auth.jwt() returns jsonb language sql stable as $$
    select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
  grant usage on schema auth to anon, authenticated;
  create schema vault;
  create table vault.decrypted_secrets (name text, decrypted_secret text);
  create schema storage;
  create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner_id text, created_at timestamptz default now(), metadata jsonb);
  alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as $$
    select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
  create schema realtime;
  create table realtime.messages (extension text, topic text, payload jsonb);
  create function realtime.topic() returns text language sql stable as $$
    select current_setting('realtime.topic', true) $$;
`);
const migrationsDir = join(here, '..', 'migrations');
for (const f of readdirSync(migrationsDir).filter((name) => name.endsWith('.sql')).sort()) {
  await db.exec(readFileSync(join(migrationsDir, f), 'utf8'));
}
await db.exec(readFileSync(join(here, '..', 'seed', 'seed.sql'), 'utf8'));
console.log('migrations et seed appliqués\n');

let passed = 0;
let failed = 0;
async function test(name, fn) {
  try {
    await fn();
    passed++;
    console.log(`  ✓ ${name}`);
  } catch (e) {
    failed++;
    console.log(`  ✗ ${name}\n      ${e.message}`);
  }
}
function assert(cond, msg) {
  if (!cond) throw new Error(msg || 'assertion échouée');
}
async function fails(promise, pattern) {
  try {
    await promise;
  } catch (e) {
    assert(!pattern || pattern.test(e.message), `erreur inattendue : ${e.message}`);
    return;
  }
  throw new Error(`aurait dû échouer (${pattern})`);
}
async function asRole(role, userId, sql, params = []) {
  return db.transaction(async (tx) => {
    await tx.query(`select set_config('request.jwt.claim.sub', $1, true)`, [userId ?? '']);
    await tx.exec(`set local role ${role}`);
    return tx.query(sql, params);
  });
}
const member = (userId, sql, params) => asRole(userId ? 'authenticated' : 'anon', userId, sql, params);
const service = (sql, params) => asRole('service_role', null, sql, params);
async function svc(fn, args) {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return (await service(`select public.${fn}(${ph}) as r`, args)).rows[0].r;
}
const createOrder = (user, event, qty, promo = null) =>
  svc('djomy_create_event_payment_order', [user, event, qty, promo]);
const bind = (reference, tx) =>
  service(`select public.djomy_record_event_payment_attempt($1, 'ready', $2, $3, null)`,
    [reference, tx, `https://sandbox-portal.djomy.africa/pay/${tx}`]);
const settle = (reference, tx, status, amount, currency, source = 'webhook', eventId = null, eventType = null) =>
  svc('djomy_settle_event_payment', [reference, tx, status, amount, currency, source,
    source === 'webhook' ? (eventId ?? `evt-${Math.random().toString(16).slice(2)}`) : null,
    source === 'webhook' ? (eventType ?? 'payment.success') : null]);
async function statusOf(reference) {
  const r = await db.query(`select e.status, e.source from event_order_events e join event_orders o on o.id = e.order_id
                             where o.reference = $1 order by e.id desc limit 1`, [reference]);
  return r.rows[0];
}
async function reserved(event) {
  return (await db.query(`select reserved_count from zaya_events where id = $1`, [event])).rows[0].reserved_count;
}
async function setConfig(key, value) {
  await db.query(`update app_config set value = $2::jsonb where key = $1`, [key, JSON.stringify(value)]);
}
async function backdate(reference, interval) {
  await db.exec(`alter table event_orders disable trigger event_orders_append_only`);
  await db.query(`update event_orders set created_at = now() - $2::interval where reference = $1`, [reference, interval]);
  await db.exec(`alter table event_orders enable trigger event_orders_append_only`);
}

const U = {
  aicha: '00000000-0000-0000-0000-00000000000a',
  moussa: '00000000-0000-0000-0000-00000000000b',
  fatou: '00000000-0000-0000-0000-00000000000c',
  admin: '00000000-0000-0000-0000-0000000000ad',
};
async function seedMember(id, name, gender) {
  await db.query(`insert into auth.users (id, phone, phone_confirmed_at) values ($1, $2, now())`, [id, '2246' + id.slice(-8)]);
  await db.query(
    `insert into profiles (id, display_name, birth_date, gender, seeking_gender, country_code, city_id, status,
                           is_phone_verified, verification_status, presence_checked_at)
     values ($1, $2, '1995-01-01', $3, $4, 'GN', (select id from cities limit 1), 'active', true, 'approved', now())`,
    [id, name, gender, gender === 'femme' ? 'homme' : 'femme'],
  );
  // Les photos sont mises en attente de modération (0089) : insertion en mode interne, comme une validation admin.
  await db.transaction(async (tx) => {
    await tx.query(`select set_config('zaya.internal', '1', true)`);
    for (let i = 0; i < 3; i++) {
      await tx.query(`insert into profile_photos (user_id, storage_path, position, moderation) values ($1, $2, $3, 'approved')`,
        [id, `${id}/p${i}.jpg`, i]);
    }
  });
}
await db.query(`insert into auth.users (id, email, email_confirmed_at) values ($1, 'admin@zaya.test', now())`, [U.admin]);
await db.query(`insert into profiles (id, display_name, birth_date, gender, seeking_gender, country_code, city_id)
                values ($1, 'Admin', '1990-01-01', 'homme', 'femme', 'GN', (select id from cities limit 1))`, [U.admin]);
await db.query(`insert into staff_roles (user_id, role) values ($1, 'super_admin')`, [U.admin]);
await seedMember(U.aicha, 'Aïcha', 'femme');
await seedMember(U.moussa, 'Moussa', 'homme');
await seedMember(U.fatou, 'Fatou', 'femme');

async function newEvent({ price = 10000, capacity = 10, promo = null, percent = null, limit = null } = {}) {
  const r = await db.query(
    `insert into zaya_events (title, description, city, country_code, starts_at, ticket_price_gnf, capacity,
                              promo_code, promo_percent, promo_limit, status, created_by, updated_by)
     values ('Essai Djomy', 'Événement de test', 'Conakry', 'GN', now() + interval '10 days', $1, $2, $3, $4, $5,
             'published', $6, $6) returning id`,
    [price, capacity, promo, percent, limit, U.admin]);
  return r.rows[0].id;
}

console.log('Préparation');
await test('les profils d’essai sont publiables (condition pour acheter un billet)', async () => {
  const r = await db.query(`select bool_and(is_discoverable(id)) as ok from profiles where id = any($1::uuid[])`,
    [[U.aicha, U.moussa, U.fatou]]);
  if (r.rows[0].ok !== true) {
    const detail = await db.query(`select p.account_type, p.status, p.verification_status, p.presence_checked_at is not null as presence,
      approved_photo_count(p.id) as photos, (select count(*)::int from profile_photos f where f.user_id = p.id) as toutes
      from profiles p where p.id = $1`, [U.aicha]);
    throw new Error(`profils non publiables : ${JSON.stringify(detail.rows[0])}`);
  }
});

console.log('\nDroits d’accès');
const E1 = await newEvent({ capacity: 10 });
await test('un membre ne peut appeler aucune fonction de paiement réservée au serveur', async () => {
  await fails(member(U.aicha, `select djomy_create_event_payment_order($1, $2, 1, null)`, [U.aicha, E1]), /permission denied/);
  await fails(member(U.aicha, `select djomy_settle_event_payment('ZE-0000000000000000', 'tx', 'SUCCESS', 1, 'GNF', 'member_check')`), /permission denied/);
  await fails(member(U.aicha, `select djomy_begin_member_payment_check($1, 'ZE-0000000000000000')`, [U.aicha]), /permission denied/);
  await fails(member(U.aicha, `select djomy_record_event_payment_attempt('ZE-0000000000000000', 'ready', 'tx', 'https://x.djomy.africa', null)`), /permission denied/);
  await fails(member(U.aicha, `select djomy_expire_stale_event_orders($1)`, [E1]), /permission denied/);
  await fails(member(null, `select my_event_payment_status('ZE-0000000000000000')`), /permission denied/);
});
await test('les tables de paiement sont invisibles et non modifiables par les membres', async () => {
  for (const table of ['event_orders', 'event_order_events', 'event_payment_attempts', 'event_payment_webhook_events',
    'event_payment_verifications']) {
    await fails(member(U.aicha, `select * from ${table}`), /permission denied/);
  }
});
await test('l’ancienne fonction qui croyait le seul contenu du webhook n’existe plus', async () => {
  const r = await db.query(`select count(*)::int as n from pg_proc where proname = 'djomy_apply_event_payment_webhook'`);
  assert(r.rows[0].n === 0);
});

console.log('\nCommande et confirmation');
let O1;
await test('la commande est calculée par le serveur et réserve les places', async () => {
  O1 = await createOrder(U.aicha, E1, 2);
  assert(O1.total_gnf === 20000 && O1.currency === 'GNF' && /^ZE-[0-9A-F]{16}$/.test(O1.reference), JSON.stringify(O1));
  assert(O1.expires_at, 'échéance renvoyée');
  assert((await reserved(E1)) === 2);
  assert((await statusOf(O1.reference)).status === 'pending_payment');
});
await test('sans transaction liée, un succès Djomy ne valide rien', async () => {
  const r = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'GNF');
  assert(r.accepted === false && r.reason === 'transaction_not_bound', JSON.stringify(r));
  assert((await statusOf(O1.reference)).status === 'pending_payment');
});
await test('une seule transaction « prête » par commande', async () => {
  await bind(O1.reference, 'tx-o1-0000000001');
  await fails(bind(O1.reference, 'tx-o1-0000000002'), /duplicate|unique/);
});
await test('une autre transaction (même réussie) ne paie pas cette commande', async () => {
  const r = await settle(O1.reference, 'tx-autre-000000001', 'SUCCESS', 20000, 'GNF');
  assert(r.accepted === false && r.reason === 'transaction_mismatch', JSON.stringify(r));
});
await test('montant insuffisant ou devise différente : refusé et journalisé', async () => {
  const a = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 1000, 'GNF');
  assert(a.reason === 'amount_mismatch', JSON.stringify(a));
  const c = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'XOF');
  assert(c.reason === 'currency_mismatch', JSON.stringify(c));
  assert((await statusOf(O1.reference)).status === 'pending_payment');
});
await test('un statut non final (PENDING) ne change rien', async () => {
  const r = await settle(O1.reference, 'tx-o1-0000000001', 'PENDING', null, null, 'member_check');
  assert(r.accepted === true && r.status === 'pending_payment', JSON.stringify(r));
});
await test('succès confirmé avec la bonne transaction : billet payé, une seule fois', async () => {
  const r = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'GNF', 'webhook', 'evt-paid-1');
  assert(r.accepted === true && r.status === 'paid', JSON.stringify(r));
  const again = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'GNF', 'webhook', 'evt-paid-1');
  assert(again.duplicate === true, 'le même événement rejoué est ignoré');
  const other = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'GNF', 'member_check');
  assert(other.reason === 'already_paid');
  const n = await db.query(`select count(*)::int as n from event_order_events e join event_orders o on o.id = e.order_id
                             where o.reference = $1 and e.status = 'paid'`, [O1.reference]);
  assert(n.rows[0].n === 1, 'un seul statut payé');
  assert((await reserved(E1)) === 2);
});
await test('un échec signé après paiement ne retire pas le billet', async () => {
  const r = await settle(O1.reference, 'tx-o1-0000000001', 'FAILED', null, null, 'webhook', 'evt-late-fail', 'payment.failed');
  assert(r.status === 'paid', JSON.stringify(r));
});
await test('remboursement signé : statut remboursé et places libérées', async () => {
  // Un remboursement n'est pas accepté par une simple vérification membre, seulement par un webhook signé.
  const viaCheck = await settle(O1.reference, 'tx-o1-0000000001', 'REFUNDED', 20000, 'GNF', 'member_check');
  assert(viaCheck.status === 'paid', JSON.stringify(viaCheck));
  // Le statut du paiement peut rester SUCCESS dans l'événement de remboursement : l'événement signé prime.
  const refund = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'GNF', 'webhook', 'evt-refund-1', 'payment.refunded');
  assert(refund.status === 'refunded', JSON.stringify(refund));
  assert((await reserved(E1)) === 0);
  const twice = await settle(O1.reference, 'tx-o1-0000000001', 'SUCCESS', 20000, 'GNF', 'webhook', 'evt-refund-2', 'payment.refunded');
  assert(twice.reason === 'order_not_paid' && (await reserved(E1)) === 0, 'pas de double libération');
});
await test('paiement échoué : places libérées', async () => {
  const o = await createOrder(U.moussa, E1, 3);
  await bind(o.reference, 'tx-fail-000000001');
  assert((await reserved(E1)) === 3);
  const r = await settle(o.reference, 'tx-fail-000000001', 'FAILED', null, null, 'webhook', 'evt-fail-1', 'payment.failed');
  assert(r.status === 'failed', JSON.stringify(r));
  assert((await reserved(E1)) === 0);
});
await test('commande inconnue : refusée et tracée', async () => {
  const r = await settle('ZE-FFFFFFFFFFFFFFFF', 'tx-inconnue-00001', 'SUCCESS', 10000, 'GNF');
  assert(r.accepted === false && r.reason === 'unknown_order');
});

console.log('\nExpiration et paiement tardif');
const E2 = await newEvent({ capacity: 2 });
await test('une commande en attente trop ancienne expire et libère ses places', async () => {
  const o = await createOrder(U.aicha, E2, 2);
  await bind(o.reference, 'tx-exp-0000000001');
  await backdate(o.reference, '2 hours');
  const statut = await member(U.aicha, `select my_event_payment_status($1) as r`, [o.reference]);
  assert(statut.rows[0].r.status === 'expired', 'le membre voit l’expiration');
  const o2 = await createOrder(U.moussa, E2, 2); // déclenche l'expiration sous verrou
  assert((await statusOf(o.reference)).source === 'payment_expired');
  await bind(o2.reference, 'tx-exp-0000000002');
  // Payé tardivement alors que les places ont été reprises : remboursement à traiter, pas de surréservation.
  const late = await settle(o.reference, 'tx-exp-0000000001', 'SUCCESS', 20000, 'GNF');
  assert(late.accepted === false && late.reason === 'paid_after_expiry_needs_refund', JSON.stringify(late));
  assert((await reserved(E2)) === 2);
  // Le second paiement échoue, des places se libèrent… puis un paiement tardif est repris.
  await settle(o2.reference, 'tx-exp-0000000002', 'CANCELLED', null, null, 'webhook', 'evt-cancel', 'payment.cancelled');
  assert((await statusOf(o2.reference)).status === 'cancelled');
  const relance = await settle(o.reference, 'tx-exp-0000000001', 'SUCCESS', 20000, 'GNF', 'member_check');
  assert(relance.status === 'paid' && relance.reason === 'paid_after_expiry', JSON.stringify(relance));
  assert((await reserved(E2)) === 2);
});

console.log('\nLimites anti-abus');
const E3 = await newEvent({ capacity: 100, promo: 'ZAYA10', percent: 10, limit: 5 });
await test('au plus 3 commandes en attente par membre', async () => {
  for (let i = 0; i < 3; i++) await createOrder(U.fatou, E3, 1);
  await fails(createOrder(U.fatou, E3, 1), /EVENT_PAYMENT_TOO_MANY_PENDING/);
});
await test('au plus N commandes par heure (réglable)', async () => {
  await setConfig('event_payment_max_orders_per_hour', 1);
  await fails(createOrder(U.moussa, E3, 1), /EVENT_PAYMENT_RATE_LIMITED/); // Moussa a déjà 2 commandes cette heure
  await setConfig('event_payment_max_orders_per_hour', 10);
});
await test('quantité, événement et pays contrôlés par le serveur', async () => {
  await fails(createOrder(U.aicha, E3, 9), /INVALID_EVENT_QUANTITY/);
  await fails(createOrder(U.aicha, E3, 0), /INVALID_EVENT_QUANTITY/);
  await fails(createOrder(U.aicha, '00000000-0000-0000-0000-000000000999', 1), /EVENT_NOT_FOUND/);
  const free = await newEvent({ price: 0 });
  await fails(createOrder(U.aicha, free, 1), /EVENT_PAYMENT_NOT_REQUIRED/);
});
await test('un seul code promo en attente par membre et par événement', async () => {
  const a = await createOrder(U.aicha, E3, 1, 'zaya10');
  assert(a.total_gnf === 9000, JSON.stringify(a));
  const b = await createOrder(U.aicha, E3, 1, 'ZAYA10');
  assert(b.total_gnf === 10000, 'la seconde commande ne bénéficie pas de la promo');
  await bind(a.reference, 'tx-promo-00000001');
  const r = await settle(a.reference, 'tx-promo-00000001', 'SUCCESS', 9000, 'GNF');
  assert(r.status === 'paid');
  const red = await db.query(`select count(*)::int as n from event_promo_redemptions where user_id = $1`, [U.aicha]);
  assert(red.rows[0].n === 1);
});
await test('interrupteur général : paiement fermé si désactivé', async () => {
  await setConfig('event_ticket_payments_enabled', false);
  await fails(createOrder(U.moussa, E1, 1), /EVENT_PAYMENT_NOT_CONFIGURED/);
  await setConfig('event_ticket_payments_enabled', true);
});

console.log('\nVérification à la demande du membre');
await test('seul le propriétaire peut vérifier sa commande, à fréquence limitée', async () => {
  const o = await createOrder(U.moussa, E1, 1);
  await bind(o.reference, 'tx-check-00000001');
  await fails(svc('djomy_begin_member_payment_check', [U.aicha, o.reference]), /EVENT_ORDER_NOT_FOUND/);
  const c = await svc('djomy_begin_member_payment_check', [U.moussa, o.reference]);
  assert(c.checkable === true && c.transaction_id === 'tx-check-00000001', JSON.stringify(c));
  await fails(svc('djomy_begin_member_payment_check', [U.moussa, o.reference]), /PAYMENT_CHECK_TOO_SOON/);
  await fails(member(U.aicha, `select my_event_payment_status($1)`, [o.reference]), /EVENT_ORDER_NOT_FOUND/);
  const s = await member(U.moussa, `select my_event_payment_status($1) as r`, [o.reference]);
  assert(s.rows[0].r.status === 'pending_payment');
});

console.log('\nJournal et anomalies');
await test('les décisions sont journalisées en append-only', async () => {
  const n = await db.query(`select count(*)::int as n from event_payment_verifications`);
  assert(n.rows[0].n > 10, 'journal rempli');
  await fails(db.query(`update event_payment_verifications set outcome = 'paid'`), /.+/);
  await fails(db.query(`delete from event_payment_verifications`), /.+/);
  await fails(db.query(`update event_payment_webhook_events set accepted = true`), /.+/);
});
await test('les anomalies sont visibles par l’administration, pas par les membres', async () => {
  await fails(member(U.aicha, `select admin_event_payment_anomalies(50)`), /FORBIDDEN/);
  const r = await member(U.admin, `select admin_event_payment_anomalies(50) as r`);
  const reasons = new Set(r.rows[0].r.map((row) => row.reason));
  for (const reason of ['amount_mismatch', 'currency_mismatch', 'transaction_mismatch', 'paid_after_expiry_needs_refund']) {
    assert(reasons.has(reason), `anomalie absente : ${reason}`);
  }
});

console.log(`\n${passed} réussis, ${failed} échoués`);
process.exit(failed ? 1 : 0);
