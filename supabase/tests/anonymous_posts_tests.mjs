export async function anonymousPostsTests({ test, assert, as, rpc, U }) {
  console.log('\nPublications anonymes du Foyer (0146)');
  await test('le nom, le badge et l’identifiant sont masqués aux autres membres', async () => {
    const communities = await as(U.aicha, `select community_id from list_communities() limit 1`);
    assert(communities.rows.length === 1, 'communauté active de test requise');
    const created = await rpc(U.aicha, 'create_community_post', [communities.rows[0].community_id, 'question', 'Publication anonyme de test', true]);
    assert(created.status === 'published' && created.id, JSON.stringify(created));
    const other = await as(U.paul, `select author_id, author_name, author_verified, is_mine from community_feed() where post_id = $1`, [created.id]);
    assert(other.rows.length === 1, JSON.stringify(other.rows));
    assert(other.rows[0].author_id === null && other.rows[0].author_name === 'Membre anonyme' && other.rows[0].author_verified === false, JSON.stringify(other.rows[0]));
    const own = await as(U.aicha, `select author_id, is_mine from community_feed() where post_id = $1`, [created.id]);
    assert(own.rows[0].author_id === null && own.rows[0].is_mine === true, JSON.stringify(own.rows[0]));
  });
}
