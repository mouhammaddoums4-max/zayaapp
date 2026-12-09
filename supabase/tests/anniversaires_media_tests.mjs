/** @param {{db: any, test: Function, assert: Function, as: Function, rpc: Function, fails: Function, seedMember: Function}} t */
export async function anniversairesMediaTests({ db, test, assert, as, rpc, fails, seedMember }) {
  console.log('\nAnniversaires et médias immédiats (0126)');

  const A = '00000000-0000-0000-0000-0000000126a1';
  const B = '00000000-0000-0000-0000-0000000126b2';
  const C = '00000000-0000-0000-0000-0000000126c3';
  await seedMember(A, 'Aminata', 'femme', '1995-02-02', null);
  await seedMember(B, 'Boubacar', 'homme', '1991-03-03', null);
  await seedMember(C, 'Camara', 'homme', '1990-04-04', null);
  const matchId = (await db.query(
    `insert into matches (user_a, user_b) values ($1, $2) returning id`,
    [A, B],
  )).rows[0].id;

  await test('les photos du chat sont livrées immédiatement sans vérification de profil', async () => {
    await db.query(`update profiles set verification_status = 'pending' where id = $1`, [A]);
    const path = `${matchId}/${A}/123456.jpg`;
    await db.query(
      `insert into storage.objects (bucket_id, name, owner_id, metadata)
       values ('chat-media', $1, $2, $3::jsonb)`,
      [path, A, JSON.stringify({ size: 2048, mimetype: 'image/jpeg' })],
    );
    const result = await rpc(A, 'submit_chat_media', [matchId, path, 'photo.jpg', 'image/jpeg']);
    assert(result.status === 'sent' && result.message_id, JSON.stringify(result));
    const message = (await db.query(`select message_kind, media_path, sender_id from messages where id = $1`,
      [result.message_id])).rows[0];
    assert(message.message_kind === 'media' && message.media_path === path && message.sender_id === A,
      JSON.stringify(message));
    assert((await db.query(`select count(*)::int as n from chat_media_submissions where storage_path = $1`, [path]))
      .rows[0].n === 0, 'le média attend encore une revue');
    await db.query(`update profiles set verification_status = 'approved' where id = $1`, [A]);
  });

  await test('les photos d’un envoi groupé partagent une bulle et respectent le plafond configurable', async () => {
    const groupId = '00000000-0000-0000-0000-0000000137a1';
    await db.query(`update app_config set value = '2'::jsonb where key = 'chat_media_max_files'`);
    const messages = [];
    for (const [index, path] of ['234567.jpg', '345678.jpg'].entries()) {
      const storagePath = `${matchId}/${A}/${path}`;
      await db.query(
        `insert into storage.objects (bucket_id, name, owner_id, metadata)
         values ('chat-media', $1, $2, $3::jsonb)`,
        [storagePath, A, JSON.stringify({ size: 2048, mimetype: 'image/jpeg' })],
      );
      const result = await rpc(A, 'submit_chat_media', [
        matchId,
        storagePath,
        `photo-${index}.jpg`,
        'image/jpeg',
        groupId,
      ]);
      assert(result.status === 'sent', JSON.stringify(result));
      messages.push(result.message_id);
    }
    const group = await db.query(
      `select count(*)::int as n, count(distinct media_group_id)::int as groups
       from messages where id = any($1::uuid[]) and media_group_id = $2`,
      [messages, groupId],
    );
    assert(group.rows[0].n === 2 && group.rows[0].groups === 1, JSON.stringify(group.rows[0]));

    const overflowPath = `${matchId}/${A}/456789.jpg`;
    await db.query(
      `insert into storage.objects (bucket_id, name, owner_id, metadata)
       values ('chat-media', $1, $2, $3::jsonb)`,
      [overflowPath, A, JSON.stringify({ size: 2048, mimetype: 'image/jpeg' })],
    );
    await fails(
      rpc(A, 'submit_chat_media', [matchId, overflowPath, 'photo-overflow.jpg', 'image/jpeg', groupId]),
      /MEDIA_GROUP_LIMIT/,
    );
  });

  await test('le partage de position est désactivé côté serveur et son RPC inaccessible', async () => {
    assert((await db.query(`select value = 'false'::jsonb as disabled from app_config
      where key = 'chat_location_enabled'`)).rows[0].disabled);
    await fails(rpc(A, 'send_chat_location', [matchId, 9.5, -13.7]), /permission denied/i);
  });

  await test('les anniversaires sont partagés par défaut (opt-out), réservés aux matchs actifs et sans année exposée', async () => {
    // Décision du propriétaire (0150, point 1) : le partage de la date d'anniversaire est activé par défaut.
    assert((await rpc(A, 'my_birthday_sharing', []) ) === true, 'le partage doit être activé par défaut');
    await db.query(`update profiles set birth_date = current_date - interval '30 years',
      birthday_sharing_enabled = true where id = $1`, [A]);
    const birthdays = (await as(B, 'select * from my_birthday_matches()')).rows;
    assert(birthdays.length === 1 && birthdays[0].match_id === matchId && birthdays[0].display_name === 'Aminata',
      JSON.stringify(birthdays));
    assert(!('birth_date' in birthdays[0]), 'la date de naissance exacte est exposée');
    assert((await as(C, 'select * from my_birthday_matches()')).rows.length === 0,
      'un tiers voit un anniversaire sans match');
  });

  await test('une notification générique est créée une fois par jour et ouvre le match, sans exposer de nom', async () => {
    assert((await db.query(`select public.birthday_notifications_tick(current_date) as sent`)).rows[0].sent === 1);
    assert((await db.query(`select public.birthday_notifications_tick(current_date) as sent`)).rows[0].sent === 0,
      'la tâche quotidienne a créé un doublon');
    const line = (await rpc(B, 'my_notifications', [50])).find((item) => item.kind === 'birthday');
    assert(line && line.entity_id === matchId && line.source_name == null, JSON.stringify(line));
    assert((await rpc(B, 'my_notification_preferences', [])).categories.birthday === true,
      'les notifications d’anniversaire devraient être activées par défaut');
    const saved = await rpc(B, 'save_my_notification_preferences', [
      true,
      { message: true, match: true, like: true, visit: true, premium: true, verification: true, birthday: false },
    ]);
    assert(saved.categories.birthday === false, JSON.stringify(saved));
  });

  await test('désactiver le partage retire le membre de la rubrique anniversaire', async () => {
    await as(A, 'select set_my_birthday_sharing(false)');
    assert((await as(B, 'select * from my_birthday_matches()')).rows.length === 0);
  });
}
