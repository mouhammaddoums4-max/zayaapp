// La boutique de cadeaux est retirée par 0076 ; les fonctions historiques restent fermées côté serveur.
export async function shopTests({ test, assert, as, rpc, fails, U }) {
  console.log('\nBoutique : suppression complète (0076)');

  await test('le catalogue est vide et la boutique désactivée pour les membres', async () => {
    const c = await rpc(U.aicha, 'shop_catalog');
    assert(c.enabled === false && c.items.length === 0, JSON.stringify(c));
    const direct = await as(U.aicha, `select active from shop_items`);
    assert(direct.rows.every((r) => r.active === false), 'un cadeau reste actif côté serveur');
  });

  await test('un membre et un administrateur ne peuvent plus acheter, envoyer ou modifier un cadeau', async () => {
    await fails(rpc(U.aicha, 'send_shop_item', [null, U.moussa]), /FEATURE_DISABLED/);
    await fails(rpc(U.admin, 'admin_save_shop_item', [null, JSON.stringify({ active: true })]), /FEATURE_DISABLED/);
    const before = await as(U.aicha, `select count(*)::int as n from shop_sends`);
    assert(before.rows[0].n === 0, 'une nouvelle livraison de cadeau a été enregistrée');
  });
}
