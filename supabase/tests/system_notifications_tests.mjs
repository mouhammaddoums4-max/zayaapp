// Notifications générales publiées par les admins ; les membres ont un état de lecture privé.
export async function systemNotificationsTests({ test, assert, as, rpc, fails, U }) {
  console.log('\nNotifications système administrées (0083)');

  await test('seuls les admins peuvent publier ; l’annonce est générale et initialement non lue', async () => {
    assert((await rpc(U.admin, 'can_manage_system_notifications')) === true);
    assert((await rpc(U.aicha, 'can_manage_system_notifications')) === false);
    await fails(
      rpc(U.aicha, 'admin_publish_system_notification', ['promotion', 'Offre', 'Réduction disponible']),
      /FORBIDDEN/,
    );
    const before = await rpc(U.aicha, 'unread_notifications_count');
    const id = await rpc(U.admin, 'admin_publish_system_notification', [
      'promotion',
      'Offre ZAYA',
      'Une réduction est disponible dans l’application.',
      'https://zaya.example/offre',
    ]);
    const aicha = await rpc(U.aicha, 'my_notifications', [200]);
    const item = aicha.find((n) => n.id === id && n.system === true);
    assert(item && item.kind === 'promotion' && item.title === 'Offre ZAYA', JSON.stringify(item));
    assert(item.read === false && item.target_url === 'https://zaya.example/offre');
    assert((await rpc(U.aicha, 'unread_notifications_count')) === before + 1);
    const moussa = await rpc(U.moussa, 'my_notifications', [200]);
    assert(moussa.some((n) => n.id === id && n.system), 'l’annonce n’est pas visible par un autre membre');
  });

  await test('le membre marque ses annonces lues ; un autre membre garde son état indépendant', async () => {
    const item = (await rpc(U.aicha, 'my_notifications', [200])).find((n) => n.system && n.kind === 'promotion');
    assert(item && item.read === false, 'promotion de test absente ou déjà lue');
    const count = await rpc(U.aicha, 'unread_notifications_count');
    assert((await rpc(U.aicha, 'mark_notification_read', [item.id, true])) === true);
    const aicha = (await rpc(U.aicha, 'my_notifications', [200])).find((n) => n.id === item.id);
    const moussa = (await rpc(U.moussa, 'my_notifications', [200])).find((n) => n.id === item.id);
    assert(aicha.read === true && moussa.read === false, 'état de lecture partagé entre membres');
    assert((await rpc(U.aicha, 'unread_notifications_count')) === count - 1);
    await fails(
      as(U.aicha, `insert into system_notifications (kind, title, body, created_by) values ('announcement', 'Test', 'Test', $1)`, [U.aicha]),
      /row-level security|permission denied/i,
    );
  });

  await test('tout marquer lu couvre aussi les notifications administratives', async () => {
    const before = await rpc(U.aicha, 'unread_notifications_count');
    await rpc(U.admin, 'admin_publish_system_notification', ['maintenance', 'Maintenance', 'Une opération est prévue.']);
    assert((await rpc(U.aicha, 'unread_notifications_count')) === before + 1);
    await rpc(U.aicha, 'mark_notifications_read');
    assert((await rpc(U.aicha, 'unread_notifications_count')) === 0);
    const rows = await rpc(U.aicha, 'my_notifications', [200]);
    assert(rows.filter((n) => n.system).every((n) => n.read), 'une notification admin reste non lue');
    const archivedId = await rpc(U.admin, 'admin_publish_system_notification', ['announcement', 'À retirer', 'Annonce de test.']);
    await fails(rpc(U.aicha, 'admin_archive_system_notification', [archivedId]), /FORBIDDEN/);
    assert((await rpc(U.admin, 'admin_archive_system_notification', [archivedId])) === true);
    assert(!(await rpc(U.aicha, 'my_notifications', [200])).some((n) => n.id === archivedId), 'annonce archivée visible');
  });
}
