// Tests de la migration 0131 : inscription payante (10 000 GNF, une seule fois), contrôle côté serveur.
// Appelé par run.mjs avec ses outils (base PGlite déjà migrée et peuplée, membres fictifs U, U.admin, U.modo).

/** @param {{db: any, test: Function, assert: Function, as: Function, rpc: Function, fails: Function, U: Record<string, string>, seedMember: Function}} t */
export async function donneesAccesTests({ db, test, assert, as, rpc, fails, U, seedMember }) {
  console.log('\nInscription payante (0131)');

  const N = '00000000-0000-0000-0000-0000000131a1'; // nouveau membre, n'a pas payé
  const M = '00000000-0000-0000-0000-0000000131b2'; // membre déjà actif, cible des likes
  await seedMember(N, 'Nènè', 'femme', '1997-07-07', null);
  await seedMember(M, 'Mamadou', 'homme', '1993-03-03', null);
  const setCfg = (key, value) => db.query(`update app_config set value = $2::jsonb where key = $1`, [key, value]);
  const activer = () => setCfg('access_fee_enabled', 'true');
  const desactiver = () => setCfg('access_fee_enabled', 'false');

  // Fonctions de lecture enveloppées par 0131 : une redéfinition ultérieure qui oublierait le contrôle est détectée.
  const lectures = ['discovery_feed', 'discovery_feed_nearby', 'my_viewed_profiles', 'my_new_members',
    'received_interests', 'my_sent_interests', 'my_daily_match', 'pulse_feed', 'list_communities', 'community_feed',
    'community_post', 'post_comments', 'my_matches', 'my_conversation_slots', 'my_ended_matches'];

  await test('installée désactivée : tout le monde a l’accès, prix lu dans la configuration', async () => {
    const s = await rpc(N, 'my_access_status');
    assert(s.enabled === false && s.has_access === true && s.price_gnf === 10000 && s.currency === 'GNF', JSON.stringify(s));
    const pub = await as(null, `select value from app_config where key = 'access_fee_gnf'`);
    assert(Number(pub.rows[0].value) === 10000, 'le prix doit être public (affiché par l’application)');
  });

  await test('chaque fonction des onglets bloqués passe par le contrôle d’accès (aucune redéfinition oubliée)', async () => {
    for (const name of lectures) {
      const r = await db.query(`select count(*)::int as n,
          bool_and(position('require_full_access' in pg_get_functiondef(p.oid)) > 0) as garde
        from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname = $1`, [name]);
      assert(r.rows[0].n > 0, `${name} introuvable`);
      assert(r.rows[0].garde === true, `${name} n’appelle plus require_full_access : contrôle d’accès perdu`);
    }
    await fails(as(N, `select * from discovery_feed__acces(10)`), /permission denied/i);
  });

  await test('activée : sans paiement, Mariage, Explorer, Affinités, Foyer et messagerie sont refusés ; Profil reste ouvert',
    async () => {
      await activer();
      try {
        const s = await rpc(N, 'my_access_status');
        assert(s.enabled === true && s.has_access === false, JSON.stringify(s));
        for (const sql of [`select * from discovery_feed(10)`, `select * from my_matches()`, `select * from community_feed()`,
          `select * from list_communities()`, `select * from received_interests()`]) {
          await fails(as(N, sql), /ACCESS_FEE_REQUIRED/);
        }
        await fails(rpc(N, 'send_like', [M]), /ACCESS_FEE_REQUIRED/);
        await fails(as(N, `insert into interests (from_user, to_user) values ($1, $2)`, [N, M]),
          /ACCESS_FEE_REQUIRED|row-level security|permission/i);
        // Profil : ses données, son e-mail, l'état de son accès.
        assert((await rpc(N, 'get_profile', [N])).display_name === 'Nènè');
        await rpc(N, 'set_my_email', ['nene@exemple.com']);
        // Les autres membres, Premium compris, ne sont pas bloqués.
        assert((await rpc(U.aicha, 'my_access_status')).has_access === false, 'jeu de test : Aïcha n’a pas payé');
        const g = await rpc(U.admin, 'admin_grant_premium', [U.aicha, '2026-01-01T00:00:00Z', '2099-01-01T00:00:00Z', 'Test', 'test']);
        assert((await rpc(U.aicha, 'my_access_status')).has_access === true, 'Premium doit donner l’accès');
        await rpc(U.admin, 'admin_revoke_premium', [g, 'fin du test']);
        assert((await rpc(U.modo, 'my_access_status')).has_access === true, 'l’équipe n’est jamais bloquée');
      } finally {
        await desactiver();
      }
    });

  await test('paiement Djomy : commande ZA- au prix configuré, accès débloqué à la confirmation, idempotent', async () => {
    await activer();
    try {
      const o = (await db.query(`select djomy_create_access_order($1) as o`, [N])).rows[0].o;
      assert(/^ZA-[0-9A-F]{16}$/.test(o.reference) && Number(o.total_gnf) === 10000, JSON.stringify(o));
      await fails(as(N, `select djomy_create_access_order($1)`, [N]), /permission denied/i);
      await db.query(`select djomy_record_premium_attempt($1, 'ready', $2, null)`, [o.reference, 'tx-acces-000001']);
      // Montant insuffisant : refusé, accès toujours bloqué.
      const faux = (await db.query(`select djomy_settle_premium_payment($1, $2, 'SUCCESS', 5000, 'GNF', 'member_check') as r`,
        [o.reference, 'tx-acces-000001'])).rows[0].r;
      assert(faux.accepted === false && (await rpc(N, 'my_access_status')).has_access === false, JSON.stringify(faux));
      const ok = (await db.query(`select djomy_settle_premium_payment($1, $2, 'SUCCESS', 10000, 'GNF', 'member_check') as r`,
        [o.reference, 'tx-acces-000001'])).rows[0].r;
      assert(ok.status === 'paid', JSON.stringify(ok));
      assert((await rpc(N, 'my_access_status')).has_access === true, 'accès non débloqué après paiement');
      assert(Array.isArray((await as(N, `select * from discovery_feed(10)`)).rows), 'Mariage toujours bloqué');
      // Rejouer la confirmation ne crée pas de second déblocage.
      await db.query(`select djomy_settle_premium_payment($1, $2, 'SUCCESS', 10000, 'GNF', 'member_check')`,
        [o.reference, 'tx-acces-000001']);
      const n = (await db.query(`select count(*)::int as n from member_access_events where user_id = $1`, [N])).rows[0].n;
      assert(n === 1, `${n} déblocages`);
      await fails(db.query(`select djomy_create_access_order($1)`, [N]), /ACCESS_ALREADY_GRANTED/);
      await fails(db.query(`delete from member_access_events where user_id = $1`, [N]), /APPEND_ONLY/);
      // Remboursement (webhook signé) : l'accès est retiré par un nouvel événement.
      await db.query(`select djomy_settle_premium_payment($1, $2, 'SUCCESS', 10000, 'GNF', 'webhook', 'evt-acces-1',
        'payment.refunded')`, [o.reference, 'tx-acces-000001']);
      assert((await rpc(N, 'my_access_status')).has_access === false, 'accès conservé après remboursement');
      const actions = (await db.query(`select string_agg(action, ',' order by id) as a from member_access_events
                                       where user_id = $1`, [N])).rows[0].a;
      assert(actions === 'granted,revoked', actions);
    } finally {
      await desactiver();
    }
  });

  await test('accès offert ou retiré par un administrateur : motif obligatoire, tracé ; refusé aux membres', async () => {
    await activer();
    try {
      await fails(as(N, `select admin_set_full_access($1, true, 'moi')`, [N]), /FORBIDDEN/);
      await fails(as(U.modo, `select admin_set_full_access($1, true, 'geste')`, [N]), /FORBIDDEN/);
      await fails(as(U.admin, `select admin_set_full_access($1, true, '')`, [N]), /REASON_REQUIRED/);
      await as(U.admin, `select admin_set_full_access($1, true, 'Geste commercial')`, [N]);
      assert((await rpc(N, 'my_access_status')).has_access === true);
      await as(U.admin, `select admin_set_full_access($1, false, 'Litige')`, [N]);
      assert((await rpc(N, 'my_access_status')).has_access === false);
      const audit = await db.query(`select string_agg(action, ',' order by id) as a from audit_log
                                    where action like 'access.%' and entity_id = $1`, [N]);
      assert(audit.rows[0].a === 'access.granted,access.revoked', audit.rows[0].a);
    } finally {
      await desactiver();
    }
  });
}
