// Tests de la migration 0121 : e-mail facultatif, effacement réel des comptes supprimés, décès signalé.
// Appelé par run.mjs avec ses outils (base PGlite déjà migrée et peuplée, membres fictifs U, U.admin, U.modo).

/** @param {{db: any, test: Function, assert: Function, as: Function, rpc: Function, fails: Function, U: Record<string, string>, seedMember: Function}} t */
export async function donneesCompteTests({ db, test, assert, as, rpc, fails, U, seedMember }) {
  console.log('\nDonnées du compte : e-mail, effacement réel, décès (0121)');

  const X = '00000000-0000-0000-0000-0000000121a1'; // membre qui demande la suppression
  const Y = '00000000-0000-0000-0000-0000000121b2'; // son match
  const D = '00000000-0000-0000-0000-0000000121d4'; // membre dont le décès est signalé
  await seedMember(X, 'Mariam', 'femme', '1995-04-04', 'muslim');
  await seedMember(Y, 'Ibrahima', 'homme', '1993-03-03', 'muslim');
  await seedMember(D, 'Kadiatou', 'femme', '1990-02-02', null);

  await test('e-mail facultatif : normalisé, modifiable, effaçable, refusé s’il est invalide', async () => {
    assert((await rpc(X, 'set_my_email', ['  Mariam.Diallo@Exemple.COM '])) === 'mariam.diallo@exemple.com');
    assert((await rpc(X, 'my_contact_email')) === 'mariam.diallo@exemple.com');
    await fails(rpc(X, 'set_my_email', ['pas-un-email']), /INVALID_EMAIL/);
    await fails(rpc(X, 'set_my_email', ['a@b']), /INVALID_EMAIL/);
    assert((await rpc(X, 'set_my_email', [''])) === null, 'une chaîne vide efface l’e-mail');
    assert((await rpc(X, 'my_contact_email')) === null);
    await rpc(X, 'set_my_email', ['mariam@exemple.com']);
    await fails(as(null, `select set_my_email('x@exemple.com')`), /permission denied/i);
  });

  await test('e-mail privé : lisible par le seul membre, jamais écrit directement, présent dans l’export', async () => {
    assert((await as(Y, `select * from member_contacts`)).rows.length === 0, 'un autre membre lit l’e-mail');
    assert((await as(X, `select email from member_contacts`)).rows[0].email === 'mariam@exemple.com');
    await fails(as(X, `insert into member_contacts (user_id, email) values ($1, 'z@exemple.com')`, [Y]),
      /row-level security|permission/i);
    const touched = await as(X, `update member_contacts set email = 'pirate@exemple.com' returning user_id`).catch(() => ({ rows: [] }));
    assert(touched.rows.length === 0, 'écriture directe acceptée');
    const data = await rpc(X, 'export_my_data');
    assert(data.contact_email === 'mariam@exemple.com' && data.profile.display_name === 'Mariam', JSON.stringify(data.contact_email));
    assert(!JSON.stringify(data).includes(Y), 'l’export contient l’identifiant d’un autre membre');
  });

  await test('effacement réel : données personnelles effacées, historiques conservés, numéro libéré, tracé', async () => {
    // Activité de X : like réciproque (match), message, photo floutée, confession, e-mail.
    await rpc(X, 'send_like', [Y]);
    const m = await rpc(Y, 'send_like', [X]);
    assert(m.status === 'matched', JSON.stringify(m));
    await rpc(X, 'send_message', [m.match_id, 'Bonjour Ibrahima']);
    const swipesAvant = (await db.query(`select count(*)::int as n from swipe_events where user_id = $1`, [X])).rows[0].n;
    assert(swipesAvant > 0, 'jeu de test : X doit avoir un historique de swipes');

    const r = await rpc(X, 'request_account_deletion');
    assert(r.status === 'scheduled');
    // Rien n'est effacé avant la date prévue.
    assert((await db.query(`select purge_due_account_deletions(50) as n`)).rows[0].n === 0, 'effacement avant la date');
    await db.query(`update account_deletion_requests set scheduled_for = now() - interval '1 minute' where user_id = $1`, [X]);
    assert((await db.query(`select purge_due_account_deletions(50) as n`)).rows[0].n === 1);

    const p = (await db.query(`select display_name, status::text as status, birth_date, bio, city_id, gender,
      presence_checked_at, verification_status::text as v from profiles where id = $1`, [X])).rows[0];
    assert(p.display_name === 'Compte supprimé' && p.status === 'deleted' && p.v === 'not_requested', JSON.stringify(p));
    assert(p.birth_date === null && p.bio === null && p.city_id === null && p.gender === null && p.presence_checked_at === null,
      `données personnelles restantes : ${JSON.stringify(p)}`);
    for (const [table, col] of [['profile_sensitive', 'user_id'], ['profile_photos', 'user_id'], ['member_contacts', 'user_id'],
      ['interests', 'from_user'], ['interests', 'to_user'], ['matches', 'user_a'], ['matches', 'user_b'],
      ['messages', 'sender_id'], ['discovery_preferences', 'user_id']]) {
      const n = (await db.query(`select count(*)::int as n from ${table} where ${col} = $1`, [X])).rows[0].n;
      assert(n === 0, `${table}.${col} : ${n} ligne(s) restante(s)`);
    }
    const auth = (await db.query(`select phone, email from auth.users where id = $1`, [X])).rows[0];
    assert(auth.phone === null && auth.email === null, 'numéro ou e-mail encore attaché au compte de connexion');
    const swipesApres = (await db.query(`select count(*)::int as n from swipe_events where user_id = $1`, [X])).rows[0].n;
    assert(swipesApres === swipesAvant, 'un historique append-only a été modifié');
    const files = (await db.query(`select bucket, path from private.storage_purge_queue where user_id = $1 order by path`, [X])).rows;
    assert(files.some((f) => f.bucket === 'profile-photos' && f.path === `${X}/p0.jpg`), JSON.stringify(files));
    const req = (await db.query(`select purged_at, purge_report from account_deletion_requests where user_id = $1`, [X])).rows[0];
    assert(req.purged_at && JSON.stringify(req.purge_report.errors) === '{}', `erreurs : ${JSON.stringify(req.purge_report)}`);
    const audit = await db.query(`select count(*)::int as n from audit_log where action = 'account.purged' and entity_id = $1`, [X]);
    assert(audit.rows[0].n === 1, 'effacement non tracé');
    // Le match de X n'a plus de conversation ni de trace de X.
    assert((await as(Y, `select * from my_matches()`)).rows.length === 0, 'le match effacé reste visible');
    // Rejouer ne fait rien ; l'annulation est impossible.
    assert((await db.query(`select purge_due_account_deletions(50) as n`)).rows[0].n === 0);
    await fails(as(X, `select cancel_account_deletion()`), /NO_DELETION_REQUEST/);
  });

  await test('file des fichiers : lue et soldée par la seule clé de service', async () => {
    await fails(as(U.aicha, `select * from storage_purge_batch(10)`), /permission denied/i);
    await fails(as(U.admin, `select purge_due_account_deletions(10)`), /permission denied/i);
    const batch = (await db.query(`select * from storage_purge_batch(500)`)).rows;
    assert(batch.length > 0, 'la file des fichiers est vide');
    await db.query(`select storage_purge_done($1::bigint[])`, [batch.map((b) => b.id)]);
    const left = (await db.query(`select count(*)::int as n from private.storage_purge_queue where done_at is null`)).rows[0].n;
    assert(left === 0, `${left} fichier(s) non soldé(s)`);
    assert((await as(U.aicha, `select count(*)::int as n from private.storage_purge_queue`).catch(() => null)) === null,
      'la file est lisible par un membre');
  });

  await test('décès : signalé par un membre, vérifié et clôturé par l’équipe seulement, motif obligatoire', async () => {
    const report = await rpc(U.aicha, 'report_user', [D, 'profile', 'deceased', 'Je suis sa cousine ; décès le 20/11.']);
    assert(report, 'signalement non créé');
    await fails(as(U.aicha, `select admin_close_deceased_account($1, 'décès')`, [D]), /FORBIDDEN/);
    await fails(as(U.modo, `select admin_close_deceased_account($1, '')`, [D]), /REASON_REQUIRED/);
    const when = await rpc(U.modo, 'admin_close_deceased_account', [D, 'Acte de décès vérifié']);
    assert(new Date(when) > new Date(Date.now() + 20 * 86400000), `effacement prévu trop tôt : ${when}`);
    const p = (await db.query(`select status::text as s from profiles where id = $1`, [D])).rows[0].s;
    assert(p === 'suspended', p);
    const req = (await db.query(`select reason from account_deletion_requests where user_id = $1`, [D])).rows[0];
    assert(req.reason === 'deceased', JSON.stringify(req));
    const rep = (await db.query(`select status::text as s from reports where id = $1`, [report])).rows[0].s;
    assert(rep === 'resolved', `signalement : ${rep}`);
    assert(!(await as(U.moussa, `select * from discovery_feed(50)`)).rows.some((x) => x.display_name === 'Kadiatou'),
      'le compte clôturé reste proposé');
    // La personne (ou quelqu'un qui a son téléphone) ne peut pas annuler la clôture.
    await fails(as(D, `select cancel_account_deletion()`), /NO_DELETION_REQUEST/);
    await fails(as(D, `update profiles set status = 'active' where id = $1`, [D]), /STATUS_CHANGE_NOT_ALLOWED/);
    const audit = await db.query(`select actor from audit_log where action = 'account.deceased_closed' and entity_id = $1`, [D]);
    assert(audit.rows.length === 1 && audit.rows[0].actor === U.modo);
  });

  await test('décès signalé par erreur : seul un administrateur rouvre le compte, avec un motif', async () => {
    await fails(as(U.modo, `select admin_reopen_deceased_account($1, 'erreur')`, [D]), /FORBIDDEN/);
    await fails(as(U.admin, `select admin_reopen_deceased_account($1, '')`, [D]), /REASON_REQUIRED/);
    await as(U.admin, `select admin_reopen_deceased_account($1, 'La personne a contacté l’assistance')`, [D]);
    const p = (await db.query(`select status::text as s from profiles where id = $1`, [D])).rows[0].s;
    assert(p === 'active', p);
    assert((await db.query(`select count(*)::int as n from account_deletion_requests where user_id = $1`, [D])).rows[0].n === 0);
  });
}
