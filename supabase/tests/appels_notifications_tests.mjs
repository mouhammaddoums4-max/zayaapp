// Tests de la migration 0118 : photos dans le centre de notifications, retour des annonces ZAYA et appels entrants.
// Appelé par run.mjs avec ses outils (base PGlite déjà migrée et peuplée). Membres créés ici, sans toucher aux autres.

/** @param {{db: any, test: Function, assert: Function, as: Function, rpc: Function, fails: Function, seedMember: Function}} t */
export async function appelsNotificationsTests({ db, test, assert, as, rpc, fails, seedMember }) {
  console.log('\nNotifications avec photo et appels entrants (0118)');

  const A = '00000000-0000-0000-0000-0000000118a1'; // appelante
  const B = '00000000-0000-0000-0000-0000000118b2'; // appelé
  const X = '00000000-0000-0000-0000-0000000118c3'; // tiers sans match
  await seedMember(A, 'Awa', 'femme', '1997-02-02', null);
  await seedMember(B, 'Bakary', 'homme', '1993-03-03', null);
  await seedMember(X, 'Xavier', 'homme', '1991-04-04', null);
  // Les photos de test sont publiques et approuvées, quelle que soit la règle de modération du moment.
  await db.transaction(async (tx) => {
    await tx.query(`select set_config('zaya.internal', '1', true)`);
    await tx.query(`update profile_photos set moderation = 'approved', visibility = 'public' where user_id in ($1, $2, $3)`,
      [A, B, X]);
  });
  await db.query(`insert into matches (user_a, user_b) values ($1, $2)`, [A, B]);
  const matchId = (await db.query(`select id from matches where user_a = $1 and user_b = $2`, [A, B])).rows[0].id;
  await db.query(`insert into app_config (key, value) values ('calls_enabled', 'true'::jsonb)
                  on conflict (key) do update set value = excluded.value`);
  const mainPhoto = (user) => `${user}/p0.jpg`;
  const signals = async (user, kind) =>
    (await db.query(`select count(*)::int as n from member_signals where user_id = $1 and kind = $2`, [user, kind])).rows[0].n;

  await test('un match affiche le nom et la photo ronde de la personne ; un like reste anonyme', async () => {
    await db.query(`insert into member_signals (user_id, kind) values ($1, 'like')`, [B]);
    const list = await rpc(B, 'my_notifications', [50]);
    const match = list.find((n) => n.kind === 'match' && n.entity_id === matchId);
    assert(match && match.source_name === 'Awa' && match.source_photo_path === mainPhoto(A), JSON.stringify(match));
    const like = list.find((n) => n.kind === 'like');
    assert(like && like.source_name == null && like.source_photo_path == null, JSON.stringify(like));
  });

  await test('appel refusé côté serveur : tiers sans match, appels désactivés, profil non vérifié', async () => {
    await fails(rpc(X, 'start_call', [matchId, true]), /ACTIVE_MATCH_REQUIRED/);
    await fails(rpc(null, 'start_call', [matchId, true]), /permission denied/i);
    await db.query(`update app_config set value = 'false'::jsonb where key = 'calls_enabled'`);
    await fails(rpc(A, 'start_call', [matchId, true]), /CALLS_DISABLED/);
    await db.query(`update app_config set value = 'true'::jsonb where key = 'calls_enabled'`);
    await db.query(`update profiles set verification_status = 'pending' where id = $1`, [B]);
    await fails(rpc(A, 'start_call', [matchId, true]), /VERIFIED_MATCH_REQUIRED/);
    await db.query(`update profiles set verification_status = 'approved' where id = $1`, [B]);
  });

  await test('les appels restent verrouillés tant que chaque membre n’a pas échangé le nombre requis de messages', async () => {
    await db.query(`insert into app_config (key, value) values ('calls_unlock_messages_per_member', '2'::jsonb)
                    on conflict (key) do update set value = excluded.value`);
    const addMessage = (user, body) => db.transaction(async (tx) => {
      await tx.query(`select set_config('zaya.internal', '1', true)`);
      await tx.query(`insert into messages (match_id, sender_id, body) values ($1, $2, $3)`, [matchId, user, body]);
    });
    await fails(rpc(A, 'start_call', [matchId, false]), /CALL_NOT_UNLOCKED/);
    await addMessage(A, 'Bonjour Bakary');
    await addMessage(A, 'Comment se passe ta journée ?');
    await fails(rpc(A, 'start_call', [matchId, false]), /CALL_NOT_UNLOCKED/);
    await addMessage(B, 'Bonjour Awa');
    await fails(rpc(A, 'start_call', [matchId, false]), /CALL_NOT_UNLOCKED/);
    await addMessage(B, 'Ma journée se passe bien');
  });

  let callId;
  await test('appel vidéo : le téléphone de l’autre sonne (signal « call ») et le détail montre qui appelle', async () => {
    const before = await signals(B, 'call');
    const started = await rpc(A, 'start_call', [matchId, true]);
    callId = started.call_id;
    assert(callId && started.call_type === 'video' && started.ring_seconds >= 15, JSON.stringify(started));
    assert((await signals(B, 'call')) === before + 1, 'signal call absent');
    const incoming = await rpc(B, 'call_details', [null]);
    assert(incoming && incoming.call_id === callId && incoming.incoming === true && incoming.status === 'ringing'
      && incoming.other_name === 'Awa' && incoming.other_photo_path === mainPhoto(A), JSON.stringify(incoming));
    const line = (await rpc(B, 'my_notifications', [50])).find((n) => n.kind === 'call' && n.entity_id === callId);
    assert(line && line.source_name === 'Awa' && line.source_photo_path === mainPhoto(A)
      && line.call_type === 'video' && line.call_status === 'ringing' && line.read === false, JSON.stringify(line));
    assert((await db.query(`select can_join_call($1, $2, $3) as allowed`, [matchId, callId, A])).rows[0].allowed);
    assert(!(await db.query(`select can_join_call($1, $2, $3) as allowed`, [matchId, callId, B])).rows[0].allowed,
      'le destinataire ne peut pas rejoindre avant d’accepter');
  });

  await test('un tiers ne voit ni ne décroche l’appel ; l’appelante ne peut pas répondre à sa place', async () => {
    assert((await rpc(X, 'call_details', [callId])) === null, 'détail visible par un tiers');
    const rows = await as(X, `select id from call_invites`);
    assert(rows.rows.length === 0, 'ligne visible par un tiers');
    await fails(rpc(X, 'answer_call', [callId]), /CALL_NOT_FOUND/);
    await fails(rpc(A, 'answer_call', [callId]), /CALL_NOT_FOUND/);
    await fails(as(A, `insert into call_invites (match_id, caller_id, callee_id, call_type) values ($1, $2, $3, 'audio')`,
      [matchId, A, B]), /permission denied|row-level security/i);
    await fails(as(A, `update call_invites set status = 'accepted' where id = $1`, [callId]), /permission denied|row-level security/i);
  });

  await test('décrocher : l’appel passe « en cours », l’appelante est prévenue, la ligne est lue', async () => {
    const before = await signals(A, 'call_update');
    const answered = await rpc(B, 'answer_call', [callId]);
    assert(answered.status === 'accepted' && answered.match_id === matchId, JSON.stringify(answered));
    assert((await signals(A, 'call_update')) === before + 1, 'appelante non prévenue');
    const line = (await rpc(B, 'my_notifications', [50])).find((n) => n.entity_id === callId);
    assert(line.read === true && line.call_status === 'accepted', JSON.stringify(line));
    await fails(rpc(B, 'answer_call', [callId]), /CALL_NOT_AVAILABLE/);
    await rpc(A, 'enable_call_video', [callId]);
    assert((await rpc(A, 'call_details', [callId])).call_type === 'video', 'passage audio → vidéo non enregistré');
    assert((await rpc(A, 'end_call', [callId])) === 'ended');
    assert((await rpc(B, 'end_call', [callId])) === 'ended', 'raccrocher deux fois ne change rien');
  });

  await test('un appel commencé en audio peut passer en vidéo après acceptation', async () => {
    const audioCall = (await rpc(A, 'start_call', [matchId, false])).call_id;
    await rpc(B, 'answer_call', [audioCall]);
    assert((await rpc(A, 'call_details', [audioCall])).call_type === 'audio');
    await rpc(B, 'enable_call_video', [audioCall]);
    assert((await rpc(A, 'call_details', [audioCall])).call_type === 'video');
    await rpc(A, 'end_call', [audioCall]);
  });

  await test('annulation par l’appelante : appel manqué non lu ; refus par l’appelé : ligne lue', async () => {
    const cancelled = (await rpc(A, 'start_call', [matchId, false])).call_id;
    assert((await rpc(A, 'end_call', [cancelled])) === 'cancelled');
    const missedLine = (await rpc(B, 'my_notifications', [50])).find((n) => n.entity_id === cancelled);
    assert(missedLine.call_status === 'cancelled' && missedLine.read === false && missedLine.call_type === 'audio',
      JSON.stringify(missedLine));
    const declined = (await rpc(A, 'start_call', [matchId, false])).call_id;
    assert((await rpc(B, 'end_call', [declined])) === 'declined');
    const declinedLine = (await rpc(B, 'my_notifications', [50])).find((n) => n.entity_id === declined);
    assert(declinedLine.read === true && declinedLine.call_status === 'declined', JSON.stringify(declinedLine));
    assert((await rpc(A, 'call_details', [declined])).status === 'declined');
  });

  await test('sans réponse dans le délai réglé : appel manqué, impossible à décrocher', async () => {
    const late = (await rpc(A, 'start_call', [matchId, true])).call_id;
    await db.query(`update call_invites set created_at = now() - interval '5 minutes' where id = $1`, [late]);
    assert((await rpc(B, 'call_details', [late])).status === 'missed');
    assert((await rpc(B, 'call_details', [null])) === null, 'un appel manqué ne sonne plus');
    await fails(rpc(B, 'answer_call', [late]), /CALL_NOT_AVAILABLE/);
    assert((await rpc(B, 'end_call', [late])) === 'missed');
  });

  await test('un nouvel appel clôt celui qui sonnait encore dans la même conversation', async () => {
    const first = (await rpc(A, 'start_call', [matchId, false])).call_id;
    const second = (await rpc(A, 'start_call', [matchId, true])).call_id;
    assert((await rpc(A, 'call_details', [first])).status === 'cancelled');
    assert((await rpc(B, 'call_details', [null])).call_id === second);
    await rpc(A, 'end_call', [second]);
  });

  await test('fréquence limitée par app_config (calls_per_10_minutes)', async () => {
    await db.query(`insert into app_config (key, value) values ('calls_per_10_minutes', '1'::jsonb)
                    on conflict (key) do update set value = excluded.value`);
    await fails(rpc(A, 'start_call', [matchId, false]), /CALL_RATE_LIMITED/);
    await db.query(`update app_config set value = '8'::jsonb where key = 'calls_per_10_minutes'`);
  });

  await test('visite : nom et photo seulement pour un membre Premium, et jamais pour une visite discrète', async () => {
    await db.query(`insert into profile_views (viewer, viewed) values ($1, $2)`, [X, B]);
    let visit = (await rpc(B, 'my_notifications', [50])).find((n) => n.kind === 'visit');
    assert(visit && visit.source_name == null && visit.source_photo_path == null, JSON.stringify(visit));
    await db.query(`insert into premium_grants (user_id, source, starts_at, ends_at, reason, origin, created_by)
                    values ($1, 'admin_grant', now() - interval '1 day', now() + interval '30 days', 'test', 'test', $1)`, [B]);
    visit = (await rpc(B, 'my_notifications', [50])).find((n) => n.kind === 'visit');
    assert(visit.source_name === 'Xavier' && visit.source_photo_path === mainPhoto(X), JSON.stringify(visit));
    await db.query(`update profile_views set discreet = true where viewer = $1 and viewed = $2`, [X, B]);
    visit = (await rpc(B, 'my_notifications', [50])).find((n) => n.kind === 'visit');
    assert(visit.source_name == null && visit.source_photo_path == null, 'visite discrète dévoilée');
  });

  await test('blocage : plus de nom ni de photo, et plus d’appel possible', async () => {
    await db.query(`insert into blocks (blocker, blocked) values ($1, $2)`, [B, A]);
    const list = await rpc(B, 'my_notifications', [50]);
    assert(list.filter((n) => !n.system).every((n) => n.source_photo_path == null || n.kind === 'visit'),
      JSON.stringify(list.map((n) => [n.kind, n.source_photo_path])));
    await fails(rpc(A, 'start_call', [matchId, false]), /ACTIVE_MATCH_REQUIRED/);
    await db.query(`delete from blocks where blocker = $1 and blocked = $2`, [B, A]);
  });

  await test('les annonces de l’équipe ZAYA reviennent dans le fil (système)', async () => {
    await db.query(`insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000118d4', 'equipe118@zaya.test', now())`);
    await db.query(`insert into system_notifications (kind, title, body, created_by)
                    values ('announcement', 'Annonce 0118', 'Bienvenue', '00000000-0000-0000-0000-0000000118d4')`);
    const list = await rpc(B, 'my_notifications', [200]);
    const item = list.find((n) => n.system && n.title === 'Annonce 0118');
    assert(item && item.kind === 'announcement' && item.read === false, JSON.stringify(list.filter((n) => n.system)));
  });
}
