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

console.log('\nAchat Premium (0119)');
const premiumOrder = (user, plan) => svc('djomy_create_premium_order', [user, plan]);
const bindPremium = (reference, tx) =>
  service(`select public.djomy_record_premium_attempt($1, 'ready', $2, null)`, [reference, tx]);
const settlePremium = (reference, tx, status, amount, currency, source = 'webhook', eventId = null, eventType = null) =>
  svc('djomy_settle_premium_payment', [reference, tx, status, amount, currency, source,
    source === 'webhook' ? (eventId ?? `evt-p-${Math.random().toString(16).slice(2)}`) : null,
    source === 'webhook' ? (eventType ?? 'payment.success') : null]);
const premiumNow = async (user) => (await db.query(`select is_premium($1) as p`, [user])).rows[0].p;
const grants = async (user) => (await db.query(
  `select status, starts_at, ends_at, transaction_id from premium_grants where user_id = $1 order by starts_at`, [user])).rows;
const P = { fatou: U.fatou };
let P1;
await test('un membre ne peut ni créer, ni lier, ni régler un achat Premium lui-même', async () => {
  await fails(member(U.fatou, `select djomy_create_premium_order($1, 'month')`, [U.fatou]), /permission denied/);
  await fails(member(U.fatou, `select djomy_record_premium_attempt('ZP-0000000000000000', 'ready', 'tx-x-000001', null)`), /permission denied/);
  await fails(member(U.fatou, `select djomy_settle_premium_payment('ZP-0000000000000000', 'tx', 'SUCCESS', 1, 'GNF', 'member_check')`), /permission denied/);
  await fails(member(U.fatou, `insert into transactions (reference, user_id, service, amount, method, provider, idempotency_key)
                               values ('X', $1, 'premium', 1, 'm', 'p', 'k')`, [U.fatou]), /permission denied|row-level/);
});
await test('le prix et la durée viennent de premium_plans, pas du téléphone', async () => {
  P1 = await premiumOrder(P.fatou, 'month');
  assert(P1.total_gnf === 25000 && P1.duration_days === 30 && /^ZP-[0-9A-F]{16}$/.test(P1.reference), JSON.stringify(P1));
  const t = await db.query(`select status, amount::int as amount, service, order_ref from transactions where reference = $1`, [P1.reference]);
  assert(t.rows[0].status === 'pending' && t.rows[0].amount === 25000 && t.rows[0].service === 'premium');
  await fails(premiumOrder(P.fatou, 'gratuit'), /PREMIUM_PLAN_NOT_FOUND/);
});
await test('Premium non accordé sans transaction liée, avec une autre transaction ou un montant insuffisant', async () => {
  assert((await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 25000, 'GNF')).reason === 'transaction_not_bound');
  await bindPremium(P1.reference, 'tx-p1-000000001');
  await fails(bindPremium(P1.reference, 'tx-p1-000000002'), /TRANSACTION_ALREADY_BOUND/);
  assert((await settlePremium(P1.reference, 'tx-autre-p-00001', 'SUCCESS', 25000, 'GNF')).reason === 'transaction_mismatch');
  assert((await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 6250, 'GNF')).reason === 'amount_mismatch');
  assert((await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 25000, 'XOF')).reason === 'currency_mismatch');
  assert((await premiumNow(P.fatou)) === false, 'toujours pas Premium');
});
await test('paiement confirmé : Premium accordé 30 jours, une seule fois', async () => {
  const r = await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 25000, 'GNF', 'webhook', 'evt-prem-1');
  assert(r.status === 'paid' && r.accepted === true, JSON.stringify(r));
  assert((await premiumNow(P.fatou)) === true);
  assert((await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 25000, 'GNF', 'webhook', 'evt-prem-1')).duplicate === true);
  assert((await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 25000, 'GNF', 'member_check')).reason === 'already_paid');
  const g = await grants(P.fatou);
  assert(g.length === 1, `une seule attribution (${g.length})`);
  const days = (new Date(g[0].ends_at) - new Date(g[0].starts_at)) / 86400000;
  assert(Math.round(days) === 30, `durée ${days}`);
  const tx = await db.query(`select status from transactions where reference = $1`, [P1.reference]);
  assert(tx.rows[0].status === 'confirmed');
  const ev = await db.query(`select count(*)::int as n from premium_events e join transactions t on t.id = e.transaction_id
                             where t.reference = $1 and e.action = 'granted'`, [P1.reference]);
  assert(ev.rows[0].n === 1, 'historique Premium');
});
await test('un second achat prolonge Premium à partir de la fin du premier', async () => {
  const p2 = await premiumOrder(P.fatou, 'week');
  await bindPremium(p2.reference, 'tx-p2-000000001');
  assert((await settlePremium(p2.reference, 'tx-p2-000000001', 'SUCCESS', 6250, 'GNF', 'member_check')).status === 'paid');
  const g = await grants(P.fatou);
  assert(g.length === 2 && new Date(g[1].starts_at).getTime() === new Date(g[0].ends_at).getTime(), JSON.stringify(g));
});
await test('remboursement signé : la période achetée est révoquée', async () => {
  const r = await settlePremium(P1.reference, 'tx-p1-000000001', 'SUCCESS', 25000, 'GNF', 'webhook', 'evt-prem-refund', 'payment.refunded');
  assert(r.status === 'refunded', JSON.stringify(r));
  const g = await grants(P.fatou);
  assert(g.find((row) => row.status === 'revoked'), 'attribution révoquée');
});
await test('échec, expiration et paiement tardif', async () => {
  const f = await premiumOrder(U.moussa, 'week');
  await bindPremium(f.reference, 'tx-pf-000000001');
  assert((await settlePremium(f.reference, 'tx-pf-000000001', 'FAILED', null, null, 'webhook', 'evt-pf', 'payment.failed')).status === 'failed');
  const e = await premiumOrder(U.moussa, 'week');
  await bindPremium(e.reference, 'tx-pe-000000001');
  await db.query(`update transactions set created_at = now() - interval '2 hours' where reference = $1`, [e.reference]);
  const vu = await member(U.moussa, `select my_premium_payment_status($1) as r`, [e.reference]);
  assert(vu.rows[0].r.status === 'expired', JSON.stringify(vu.rows[0].r));
  await premiumOrder(U.moussa, 'week'); // déclenche l'expiration
  const st = await db.query(`select status, failure_reason from transactions where reference = $1`, [e.reference]);
  assert(st.rows[0].status === 'failed' && st.rows[0].failure_reason === 'payment_expired', JSON.stringify(st.rows[0]));
  const late = await settlePremium(e.reference, 'tx-pe-000000001', 'SUCCESS', 6250, 'GNF', 'member_check');
  assert(late.status === 'paid' && late.reason === 'paid_after_expiry', JSON.stringify(late));
  assert((await premiumNow(U.moussa)) === true);
});
await test('vérification : propriétaire seul, fréquence limitée ; interrupteur général', async () => {
  const o = await premiumOrder(U.aicha, 'week');
  await bindPremium(o.reference, 'tx-pc-000000001');
  await fails(svc('djomy_begin_premium_check', [U.moussa, o.reference]), /PREMIUM_ORDER_NOT_FOUND/);
  const c = await svc('djomy_begin_premium_check', [U.aicha, o.reference]);
  assert(c.checkable === true && c.transaction_id === 'tx-pc-000000001' && c.status === 'pending_payment', JSON.stringify(c));
  await fails(svc('djomy_begin_premium_check', [U.aicha, o.reference]), /PAYMENT_CHECK_TOO_SOON/);
  await fails(member(U.moussa, `select my_premium_payment_status($1)`, [o.reference]), /PREMIUM_ORDER_NOT_FOUND/);
  await setConfig('premium_payments_enabled', false);
  await fails(premiumOrder(U.aicha, 'week'), /PREMIUM_PAYMENT_NOT_CONFIGURED/);
  await setConfig('premium_payments_enabled', true);
});

console.log('\nAchat Boost (0122)');
const boostOrder = (user) => svc('djomy_create_boost_order', [user]);
const boosted = async (user) => (await db.query(`select is_boosted($1) as b`, [user])).rows[0].b;
let B1;
await test('un membre ne peut ni créer ni s’accorder un Boost lui-même', async () => {
  await fails(member(U.aicha, `select djomy_create_boost_order($1)`, [U.aicha]), /permission denied/);
  await fails(member(U.aicha, `select is_boosted($1)`, [U.aicha]), /permission denied/);
  await fails(member(U.aicha, `insert into profile_boosts (user_id, transaction_id, starts_at, ends_at)
                               values ($1, gen_random_uuid(), now(), now() + interval '1 hour')`, [U.aicha]), /permission denied/);
});
await test('prix lu dans app_config et durée figée sur la commande', async () => {
  B1 = await boostOrder(U.aicha);
  assert(B1.total_gnf === 5000 && B1.duration_minutes === 60 && /^ZB-[0-9A-F]{16}$/.test(B1.reference), JSON.stringify(B1));
  const t = await db.query(`select service, amount::int as amount, order_ref from transactions where reference = $1`, [B1.reference]);
  assert(t.rows[0].service === 'boost' && t.rows[0].amount === 5000 && t.rows[0].order_ref === 'boost:60', JSON.stringify(t.rows[0]));
});
await test('Boost activé seulement après confirmation Djomy de la bonne transaction', async () => {
  assert((await settlePremium(B1.reference, 'tx-b1-000000001', 'SUCCESS', 5000, 'GNF')).reason === 'transaction_not_bound');
  await bindPremium(B1.reference, 'tx-b1-000000001');
  assert((await settlePremium(B1.reference, 'tx-b1-000000001', 'SUCCESS', 4000, 'GNF')).reason === 'amount_mismatch');
  assert((await boosted(U.aicha)) === false);
  // La durée de la commande reste celle de l'achat, même si le réglage change ensuite.
  await setConfig('boost_duration_minutes', 30);
  const r = await settlePremium(B1.reference, 'tx-b1-000000001', 'SUCCESS', 5000, 'GNF', 'webhook', 'evt-boost-1');
  assert(r.status === 'paid', JSON.stringify(r));
  assert((await boosted(U.aicha)) === true);
  const b = await db.query(`select extract(epoch from ends_at - starts_at)::int as s from profile_boosts where user_id = $1`, [U.aicha]);
  assert(b.rows.length === 1 && b.rows[0].s === 3600, JSON.stringify(b.rows));
  assert((await settlePremium(B1.reference, 'tx-b1-000000001', 'SUCCESS', 5000, 'GNF', 'webhook', 'evt-boost-1')).duplicate === true);
  await setConfig('boost_duration_minutes', 60);
});
await test('un profil boosté passe en tête de Découvrir, sans contourner les filtres', async () => {
  // Moussa (homme) voit Aïcha et Fatou ; Aïcha boostée passe devant même si Fatou est plus récemment active.
  await db.query(`update profiles set last_active_at = now() where id = $1`, [U.fatou]);
  await db.query(`update profiles set last_active_at = now() - interval '3 days' where id = $1`, [U.aicha]);
  const feed = await member(U.moussa, `select id from discovery_feed(50)`);
  const ids = feed.rows.map((row) => row.id);
  assert(ids.indexOf(U.aicha) === 0, `Aïcha devrait être en tête : ${JSON.stringify(ids)}`);
  // Un blocage reste plus fort que le Boost.
  await db.query(`insert into blocks (blocker, blocked) values ($1, $2)`, [U.aicha, U.moussa]);
  const after = await member(U.moussa, `select id from discovery_feed(50)`);
  assert(!after.rows.some((row) => row.id === U.aicha), 'un profil qui m’a bloqué n’apparaît jamais, même boosté');
  await db.query(`delete from blocks where blocker = $1 and blocked = $2`, [U.aicha, U.moussa]);
});
await test('Boost : profil non publiable refusé, interrupteur, statut et remboursement', async () => {
  await fails(boostOrder(U.admin), /PROFILE_NOT_READY/);
  await setConfig('boost_payments_enabled', false);
  await fails(boostOrder(U.moussa), /BOOST_PAYMENT_NOT_CONFIGURED/);
  await setConfig('boost_payments_enabled', true);
  const st = await member(U.aicha, `select my_boost_status() as r`);
  assert(st.rows[0].r.active === true && st.rows[0].r.ends_at, JSON.stringify(st.rows[0].r));
  const refund = await settlePremium(B1.reference, 'tx-b1-000000001', 'SUCCESS', 5000, 'GNF', 'webhook', 'evt-boost-refund', 'payment.refunded');
  assert(refund.status === 'refunded' && (await boosted(U.aicha)) === false, JSON.stringify(refund));
});

console.log('\nCrédits (0124)');
const creditOrder = (user, pack) => svc('djomy_create_credit_order', [user, pack]);
const balance = async (user) => (await member(user, `select credit_store() as r`)).rows[0].r.balance;
let C1;
await test('boutique : packs administrables, solde et coût du Boost', async () => {
  const s = (await member(U.moussa, `select credit_store() as r`)).rows[0].r;
  assert(s.enabled === true && s.balance === 0, JSON.stringify(s));
  assert(s.packs.length === 3 && s.packs[1].code === 'pack_5' && s.packs[1].featured === true
    && s.packs[1].credits === 5 && s.packs[1].price_gnf === 22500 && s.packs[1].compare_at_gnf === 25000, JSON.stringify(s.packs));
  assert(s.uses[0].code === 'boost' && s.uses[0].cost === 1, JSON.stringify(s.uses));
  await fails(member(null, `select credit_store()`), /permission denied/);
});
await test('un membre ne peut ni créer une commande ni s’ajouter des crédits', async () => {
  await fails(member(U.moussa, `select djomy_create_credit_order($1, 'pack_1')`, [U.moussa]), /permission denied/);
  await fails(member(U.moussa, `insert into credit_ledger (user_id, delta, reason) values ($1, 100, 'admin')`, [U.moussa]), /permission denied/);
  await fails(member(U.moussa, `select credit_balance($1)`, [U.moussa]), /permission denied/);
});
await test('crédits portés au registre seulement après confirmation Djomy, une seule fois', async () => {
  C1 = await creditOrder(U.moussa, 'pack_5');
  assert(C1.credits === 5 && C1.total_gnf === 22500 && /^ZC-[0-9A-F]{16}$/.test(C1.reference), JSON.stringify(C1));
  await fails(creditOrder(U.moussa, 'pack_inconnu'), /CREDIT_PACK_NOT_FOUND/);
  await bindPremium(C1.reference, 'tx-c1-000000001');
  assert((await settlePremium(C1.reference, 'tx-c1-000000001', 'SUCCESS', 5000, 'GNF')).reason === 'amount_mismatch');
  assert((await balance(U.moussa)) === 0);
  assert((await settlePremium(C1.reference, 'tx-c1-000000001', 'SUCCESS', 22500, 'GNF', 'webhook', 'evt-cred-1')).status === 'paid');
  assert((await balance(U.moussa)) === 5);
  assert((await settlePremium(C1.reference, 'tx-c1-000000001', 'SUCCESS', 22500, 'GNF', 'member_check')).reason === 'already_paid');
  assert((await balance(U.moussa)) === 5, 'pas de double crédit');
  await fails(db.query(`update credit_ledger set delta = 500`), /.+/);
});
await test('dépenser 1 crédit lance un Boost ; sans crédit, refus', async () => {
  const r = (await member(U.moussa, `select spend_credits('boost') as r`)).rows[0].r;
  assert(r.balance === 4 && r.boost_ends_at, JSON.stringify(r));
  assert((await boosted(U.moussa)) === true);
  await fails(member(U.moussa, `select spend_credits('fleur')`), /CREDIT_USE_UNKNOWN/);
  await fails(member(U.fatou, `select spend_credits('boost')`), /CREDIT_INSUFFICIENT/);
});
await test('remboursement : les crédits achetés sont retirés', async () => {
  const r = await settlePremium(C1.reference, 'tx-c1-000000001', 'SUCCESS', 22500, 'GNF', 'webhook', 'evt-cred-refund', 'payment.refunded');
  assert(r.status === 'refunded', JSON.stringify(r));
  const n = await db.query(`select coalesce(sum(delta), 0)::int as s from credit_ledger where user_id = $1`, [U.moussa]);
  assert(n.rows[0].s === -1, `solde réel ${n.rows[0].s} (5 achetés, 1 dépensé, 5 remboursés)`);
  assert((await balance(U.moussa)) === 0, 'le solde affiché ne descend pas sous zéro');
  await fails(member(U.moussa, `select spend_credits('boost')`), /CREDIT_INSUFFICIENT/);
});

console.log(`\n${passed} réussis, ${failed} échoués`);
process.exit(failed ? 1 : 0);
