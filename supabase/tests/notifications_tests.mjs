// Tests de la migration 0072 : historique des notifications (alimenté par les signaux, regroupé, lu, privé).
// Appelé par run.mjs avec ses outils (base PGlite déjà migrée et peuplée, membres fictifs U).

/** @param {{db: any, test: Function, assert: Function, as: Function, rpc: Function, fails: Function, U: Record<string, string>}} t */
export async function notificationsTests({ db, test, assert, as, rpc, fails, U }) {
  console.log('\nHistorique des notifications (0072)');

  const signal = (user, kind) => db.query(`insert into member_signals (user_id, kind) values ($1, $2)`, [user, kind]);
  await db.query(`delete from member_notifications`);

  await test('les signaux utiles alimentent l’historique ; les signaux techniques non', async () => {
    await signal(U.aicha, 'like');
    await signal(U.aicha, 'photo');
    await signal(U.aicha, 'profile');
    await signal(U.aicha, 'wallet');
    const list = await rpc(U.aicha, 'my_notifications', [20]);
    assert(list.length === 1 && list[0].kind === 'like' && list[0].read === false, JSON.stringify(list));
  });

  await test('regroupement : trois messages non lus forment une seule ligne « 3 » ; compteur de non-lus', async () => {
    await signal(U.aicha, 'message');
    await signal(U.aicha, 'message');
    await signal(U.aicha, 'message');
    const list = await rpc(U.aicha, 'my_notifications', [20]);
    const msg = list.find((n) => n.kind === 'message');
    assert(list.length === 2 && msg.count === 3, JSON.stringify(list));
    assert(list[0].kind === 'message', 'le plus récent d’abord');
    const unread = await rpc(U.aicha, 'unread_notifications_count');
    assert(unread === 4, `non lus : ${unread}`);
  });

  await test('marquer comme lu ; un nouveau message après lecture ouvre une nouvelle ligne', async () => {
    const n = await rpc(U.aicha, 'mark_notifications_read');
    assert(n === 2, `lignes marquées : ${n}`);
    assert((await rpc(U.aicha, 'unread_notifications_count')) === 0);
    await signal(U.aicha, 'message');
    const list = await rpc(U.aicha, 'my_notifications', [20]);
    assert(list.length === 3 && list[0].kind === 'message' && list[0].count === 1 && !list[0].read,
      JSON.stringify(list));
  });

  await test('privé : chacun ne voit que son historique, aucune écriture directe', async () => {
    const other = await rpc(U.moussa, 'my_notifications', [20]);
    assert(other.length === 0, 'rien chez un autre membre');
    const direct = await as(U.moussa, `select count(*)::int as n from member_notifications`);
    assert(direct.rows[0].n === 0, 'lecture directe limitée à soi');
    await fails(as(U.aicha, `insert into member_notifications (user_id, kind) values ($1, 'like')`, [U.aicha]),
      /permission denied/i);
    await fails(as(null, `select my_notifications(10)`), /permission denied/i);
  });

  await test('ménage : les notifications plus anciennes que la durée réglée disparaissent', async () => {
    await db.query(`update member_notifications set updated_at = now() - interval '90 days' where user_id = $1`, [U.aicha]);
    await signal(U.aicha, 'visit');
    const list = await rpc(U.aicha, 'my_notifications', [20]);
    assert(list.length === 1 && list[0].kind === 'visit', JSON.stringify(list));
  });
}
