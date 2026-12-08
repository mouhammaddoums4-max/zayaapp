// Envoi des codes SMS par Nimba (0149) : plafond mensuel, limite par numéro, accusés de livraison append-only.
export async function smsNimbaTests({ db, test, assert, as, fails, U }) {
  console.log('\nSMS Nimba : plafonds et accusés de livraison (0149)');

  /** Exécute en tant que clé de service (fonctions Edge), comme le fait Supabase. */
  const service = (sql, params = []) =>
    db.transaction(async (tx) => {
      await tx.exec('set local role service_role');
      return tx.query(sql, params);
    });
  const check = async (hash) => (await service('select sms_send_check($1) as r', [hash])).rows[0].r;
  const result = (hash, ok, http, ref) =>
    service('select sms_send_result($1, $2, $3, $4)', [hash, ok, http, ref]);
  const setCfg = (key, value) =>
    db.query(`update app_config set value = $2::jsonb where key = $1`, [key, JSON.stringify(value)]);
  const hashA = 'a'.repeat(64);
  const hashB = 'b'.repeat(64);

  await test('membres et visiteurs ne peuvent ni décider un envoi ni écrire un accusé', async () => {
    await fails(as(U.aicha, `select sms_send_check($1)`, [hashA]), /permission denied/i);
    await fails(as(null, `select sms_send_check($1)`, [hashA]), /permission denied/i);
    await fails(as(U.aicha, `select sms_record_delivery('x', 'delivered', '{}'::jsonb)`), /permission denied/i);
    await fails(as(U.aicha, `select sms_send_result($1, true, 201, 'x')`, [hashA]), /permission denied/i);
    const ev = await as(U.aicha, `select count(*)::int as n from sms_delivery_events`);
    assert(ev.rows[0].n === 0, 'un membre lit les accusés de livraison');
  });

  await test('sans aucun plafond (nombre et GNF à 0), aucun SMS ne part', async () => {
    await setCfg('sms_monthly_max_count', 0);
    await setCfg('sms_monthly_budget_gnf', 0);
    assert((await check(hashA)) === 'blocked_budget');
    await setCfg('sms_monthly_max_count', 100);
    assert((await check(hashA)) === 'ok', 'le plafond de 100 SMS doit autoriser l’envoi');
  });

  await test('limite par numéro : 3 codes par 15 minutes, les refus ne prolongent pas le blocage', async () => {
    for (let i = 0; i < 3; i++) {
      assert((await check(hashA)) === 'ok', `envoi ${i + 1} refusé`);
      await result(hashA, true, 201, `ref-a-${i}`);
    }
    assert((await check(hashA)) === 'rate_limited');
    assert((await check(hashB)) === 'ok', 'un autre numéro ne doit pas être bloqué');
    const blocked = await db.query(`select count(*)::int as n from sms_log where phone_hash = $1 and status = 'blocked_rate'`, [hashA]);
    assert(blocked.rows[0].n === 1, 'le refus doit être consigné');
    assert((await check(hashA)) === 'rate_limited', 'un refus consigné ne doit pas compter comme un envoi');
  });

  await test('plafond mensuel en nombre puis en GNF', async () => {
    const sent = (await db.query(`select count(*)::int as n from sms_log where status = 'sent'
                                   and created_at >= date_trunc('month', now() at time zone 'utc') at time zone 'utc'`)).rows[0].n;
    await setCfg('sms_monthly_max_count', sent);
    assert((await check(hashB)) === 'blocked_budget', 'plafond en nombre atteint');
    await setCfg('sms_monthly_max_count', 0);
    await setCfg('sms_unit_cost_gnf', 150);
    await setCfg('sms_monthly_budget_gnf', 150);
    assert((await check(hashB)) === 'ok', 'aucun coût enregistré : le budget GNF autorise un SMS');
    await result(hashB, true, 201, 'ref-b-0');
    const cost = await db.query(`select cost_gnf::int as c from sms_log where provider_ref = 'ref-b-0'`);
    assert(cost.rows[0].c === 150, 'le coût unitaire est enregistré');
    assert((await check(hashB)) === 'blocked_budget', 'budget GNF épuisé');
    await setCfg('sms_unit_cost_gnf', 0);
    await setCfg('sms_monthly_budget_gnf', 0);
    await setCfg('sms_monthly_max_count', 100);
  });

  await test('un échec Nimba est consigné sans coût ni référence vide', async () => {
    await result(hashB, false, 402, '  ');
    const r = await db.query(`select status, cost_gnf::int as c, provider_ref from sms_log where status = 'error_402'`);
    assert(r.rows.length === 1 && r.rows[0].c === 0 && r.rows[0].provider_ref === null, JSON.stringify(r.rows));
  });

  await test('accusé de livraison : état reporté sur le SMS, historique non modifiable', async () => {
    const n = (await service(`select sms_record_delivery('ref-a-1', ' Delivered ', $1::jsonb) as r`,
      [JSON.stringify({ messageid: 'ref-a-1', status: 'Delivered', contact: 'hash:abc' })])).rows[0].r;
    assert(n === 1, `ligne sms_log non mise à jour (${n})`);
    const log = await db.query(`select delivery_status, delivery_updated_at from sms_log where provider_ref = 'ref-a-1'`);
    assert(log.rows[0].delivery_status === 'delivered' && log.rows[0].delivery_updated_at);
    const inconnu = (await service(`select sms_record_delivery(null, null, '{"autre":1}'::jsonb) as r`)).rows[0].r;
    assert(inconnu === 0, 'un accusé sans référence est seulement gardé');
    const ev = await db.query(`select count(*)::int as n from sms_delivery_events`);
    assert(ev.rows[0].n === 2);
    await fails(db.query(`delete from sms_delivery_events`), /APPEND_ONLY/);
    await fails(db.query(`update sms_delivery_events set status = 'failed'`), /APPEND_ONLY/);
  });

  await test('l’équipe technique lit les accusés, pas un membre', async () => {
    const admin = await as(U.admin, `select count(*)::int as n from sms_delivery_events`);
    assert(admin.rows[0].n === 2, `super_admin : ${admin.rows[0].n}`);
  });
}
