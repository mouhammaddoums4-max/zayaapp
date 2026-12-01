export async function adminConsoleTests({ db, test, assert, as, rpc, fails, U }) {
  const reportId = '00000000-0000-0000-0000-000000000101';

  await test('membres et modérateurs ne consultent pas le personnel ni n’attribuent de rôles', async () => {
    await fails(rpc(U.aicha, 'admin_list_staff'), /FORBIDDEN/);
    await fails(rpc(U.modo, 'admin_list_staff'), /FORBIDDEN/);
    await fails(rpc(U.modo, 'admin_set_staff_role', [U.paul, 'support', true, 'test refusé']), /FORBIDDEN/);
    await fails(rpc(U.aicha, 'admin_set_staff_role', [U.paul, 'admin', true, 'test refusé']), /FORBIDDEN/);
    await fails(rpc(U.admin, 'admin_set_staff_role', [U.admin, 'admin', true, 'auto-attribution']), /CANNOT_CHANGE_OWN_ROLE/);
    await fails(rpc(U.admin, 'admin_set_staff_role', [U.paul, 'super_admin', true, 'promotion']), /ROLE_NOT_MANAGEABLE/);
  });

  await test('SUPER_ADMIN attribue et retire les rôles avec journalisation', async () => {
    await rpc(U.admin, 'admin_set_staff_role', [U.paul, 'support', true, 'prise en charge support']);
    const staff = await rpc(U.admin, 'admin_list_staff');
    assert(staff.some((row) => row.user_id === U.paul && row.role === 'support'));
    assert(Array.isArray(await rpc(U.paul, 'admin_list_users', [null, null, 10, 0])));
    await rpc(U.admin, 'admin_set_staff_role', [U.paul, 'support', false, 'fin de mission']);
    await fails(rpc(U.paul, 'admin_list_users', [null, null, 10, 0]), /FORBIDDEN/);
    const audited = await db.query(`select count(*)::int as n from audit_log
      where entity = 'staff_roles' and entity_id = $1 and action in ('staff.role_granted', 'staff.role_revoked')`, [U.paul]);
    assert(audited.rows[0].n === 2, `événements de rôle : ${audited.rows[0].n}`);
  });

  await test('la gestion des membres applique les rôles, les motifs et conserve les sanctions', async () => {
    await fails(rpc(U.modo, 'admin_list_users', [null, null, 10, 0]), /FORBIDDEN/);
    await fails(rpc(U.modo, 'admin_set_profile_status', [U.paul, 'banned', 'refus attendu']), /FORBIDDEN/);
    await fails(rpc(U.admin, 'admin_set_profile_status', [U.paul, 'banned', '']), /REASON_REQUIRED/);
    await rpc(U.admin, 'admin_set_profile_status', [U.paul, 'suspended', 'revue sécurité test']);
    assert((await db.query(`select status::text as status from profiles where id = $1`, [U.paul])).rows[0].status === 'suspended');
    await rpc(U.admin, 'admin_set_profile_status', [U.paul, 'active', 'fin de revue test']);
    assert((await db.query(`select count(*)::int as n from sanctions where user_id = $1 and kind = 'suspension'`, [U.paul])).rows[0].n === 1);
    assert((await rpc(U.admin, 'admin_list_users', ['Paul', 'active', 10, 0])).some((row) => row.id === U.paul));
  });

  await test('la file de signalements est réservée au staff et chaque décision est auditée', async () => {
    await db.query(`insert into reports (id, reporter, reported_user, context, reason)
      values ($1, $2, $3, 'profile', 'test de modération')`, [reportId, U.aicha, U.paul]);
    await fails(rpc(U.aicha, 'admin_list_reports', ['open', 20]), /FORBIDDEN/);
    assert((await rpc(U.modo, 'admin_list_reports', ['open', 20])).some((row) => row.id === reportId));
    await rpc(U.modo, 'admin_update_report', [reportId, 'resolved', 'Examen terminé pour test']);
    assert((await db.query(`select status::text as status from reports where id = $1`, [reportId])).rows[0].status === 'resolved');
    await fails(rpc(U.modo, 'admin_update_report', [reportId, 'dismissed', '']), /RESOLUTION_REQUIRED/);
  });

  await test('an admin can require a user to change their PIN without seeing it, and the action is audited', async () => {
    await db.query(`insert into private.member_pins (user_id, salt, pin_hash, must_change) values ($1, 'test-salt', 'test-hash', false) on conflict (user_id) do update set must_change = false, failed_attempts = 2, locked_until = now()`, [U.paul]);
    await fails(rpc(U.modo, 'admin_require_pin_change', [U.paul, 'support request']), /FORBIDDEN/);
    await fails(rpc(U.admin, 'admin_require_pin_change', [U.paul, '']), /REASON_REQUIRED/);
    await fails(rpc(U.admin, 'admin_require_pin_change', [U.admin, 'support']), /INVALID_TARGET/);
    await rpc(U.admin, 'admin_require_pin_change', [U.paul, 'account security request']);
    const pin = (await db.query(`select must_change, failed_attempts, locked_until from private.member_pins where user_id = $1`, [U.paul])).rows[0];
    assert(pin.must_change === true && pin.failed_attempts === 0 && pin.locked_until === null,
      'user must change their PIN and temporary lock is cleared');
    const audit = (await db.query(`select count(*)::int as n from audit_log
      where action = 'member.pin_change_required' and entity_id = $1`, [U.paul])).rows[0].n;
    assert(audit === 1, `admin decision must be audited, found: ${audit}`);
  });

  await test('finance seule peut consulter les paiements, sans opération de modification', async () => {
    await fails(rpc(U.modo, 'admin_payment_overview'), /FORBIDDEN/);
    await fails(rpc(U.aicha, 'admin_list_transactions', [null, 10, 0]), /FORBIDDEN/);
    await rpc(U.admin, 'admin_set_staff_role', [U.modo, 'finance', true, 'accès finance test']);
    assert(Array.isArray(await rpc(U.modo, 'admin_list_transactions', [null, 10, 0])));
    assert((await rpc(U.modo, 'admin_payment_overview')).count_total >= 0);
    await rpc(U.admin, 'admin_set_staff_role', [U.modo, 'finance', false, 'fin accès finance test']);
    await fails(rpc(U.modo, 'admin_list_transactions', [null, 10, 0]), /FORBIDDEN/);
  });

  await test('audit en lecture seule et permissions minimales pour un membre', async () => {
    await fails(rpc(U.modo, 'admin_list_audit', [20, null]), /FORBIDDEN/);
    const rows = await rpc(U.admin, 'admin_list_audit', [20, null]);
    assert(rows.some((row) => row.action === 'report.reviewed'));
    const before = (await db.query(`select count(*)::int as n from audit_log`)).rows[0].n;
    await db.transaction(async (tx) => {
      await tx.query(`select set_config('request.jwt.claim.sub', $1, true)`, [U.admin]);
      await tx.exec('set local role authenticated');
      await tx.exec('delete from audit_log');
    });
    const after = (await db.query(`select count(*)::int as n from audit_log`)).rows[0].n;
    assert(before === after, 'un administrateur ne peut pas effacer l’audit');
    const flags = await rpc(U.aicha, 'admin_permissions');
    assert(flags.users === false && flags.staff === false && flags.payments === false);
  });

  await test('recherche des membres par téléphone et revue atomique des photos groupées', async () => {
    const photos = (await db.query(
      "select id from profile_photos where user_id = $1 order by position limit 3", [U.paul],
    )).rows.map((row) => row.id);
    assert(photos.length === 3, 'les trois photos de test doivent exister');
    const oldPhone = (await db.query("select phone from auth.users where id = $1", [U.paul])).rows[0].phone;
    const missingPhoto = 'ffffffff-ffff-4fff-8fff-ffffffffffff';
    const setPhotoModeration = (status) => db.transaction(async (tx) => {
      await tx.query("select set_config('zaya.internal', '1', true)");
      await tx.query("update profile_photos set moderation = $1 where id = any($2::uuid[])", [status, photos]);
    });
    try {
      await db.query("update auth.users set phone = '224620000002' where id = $1", [U.paul]);
      await setPhotoModeration('pending');

      const users = await rpc(U.admin, 'admin_list_users', ['620000002', null, 100, 0]);
      assert(users.some((row) => row.id === U.paul), 'la recherche par numéro doit retrouver le compte');
      assert(!Object.hasOwn(users.find((row) => row.id === U.paul), 'phone'), 'le numéro complet ne doit pas être renvoyé');
      await fails(as(U.aicha, 'select * from admin_photo_review_groups($1, $2)', ['620000002', 200]), /FORBIDDEN/);
      await fails(rpc(U.aicha, 'admin_moderate_photos', [photos, 'approved', null]), /FORBIDDEN/);

      const groups = (await as(U.modo, 'select * from admin_photo_review_groups($1, $2)', ['620000002', 200])).rows;
      const group = groups.find((row) => row.user_id === U.paul);
      assert(group && group.pending_count === 3, 'les photos en attente doivent être groupées sous le compte');
      assert(group.phone_hint.endsWith('002'), 'le numéro présenté dans la file doit rester masqué');

      assert(await rpc(U.modo, 'admin_moderate_photos', [photos, 'approved', null]) === 3,
        'la décision groupée doit renvoyer le nombre de photos validées');
      const approved = (await db.query(
        "select count(*)::int as n from profile_photos where id = any($1::uuid[]) and moderation = 'approved'", [photos],
      )).rows[0].n;
      assert(approved === 3, 'les trois décisions doivent être appliquées ensemble');

      await setPhotoModeration('pending');
      await fails(rpc(U.modo, 'admin_moderate_photos', [[photos[0], missingPhoto], 'approved', null]), /PHOTO_NOT_PENDING/);
      const unchanged = (await db.query("select moderation::text as status from profile_photos where id = $1", [photos[0]])).rows[0].status;
      assert(unchanged === 'pending', 'une sélection invalide ne doit valider aucune photo');
    } finally {
      await setPhotoModeration('approved');
      await db.query("update auth.users set phone = $1 where id = $2", [oldPhone, U.paul]);
    }
  });

  await test('le tableau de bord ne fournit que des statistiques agrégées aux administrateurs', async () => {
    await fails(rpc(U.modo, 'admin_dashboard_snapshot'), /FORBIDDEN/);
    const snapshot = await rpc(U.admin, 'admin_dashboard_snapshot');
    assert(snapshot.users.total >= 4 && snapshot.users.active >= 4, 'les compteurs de membres sont présents');
    assert(snapshot.matches.active >= 0 && snapshot.views_7d >= 0, 'les indicateurs d’activité sont non négatifs');
    assert(snapshot.activity.length === 7, 'sept jours d’activité sont fournis');
    const serialized = JSON.stringify(snapshot).toLowerCase();
    assert(!serialized.includes('phone') && !serialized.includes('email')
      && !serialized.includes('confession') && !serialized.includes('ethnic'),
    'aucun numéro, e-mail ni critère sensible ne doit figurer dans les statistiques');
  });
}
