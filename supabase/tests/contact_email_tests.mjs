export async function contactEmailTests({ db, test, assert, as, rpc, fails, U }) {
  await test('email de contact facultatif : privé, validé et inclus dans l’export personnel', async () => {
    const email = 'awa@example.test';
    try {
      await as(U.aicha, `insert into profile_contact_details (user_id, email) values ($1, $2)`, [U.aicha, email]);

      const own = await as(U.aicha, `select email from profile_contact_details where user_id = $1`, [U.aicha]);
      assert(own.rows.length === 1 && own.rows[0].email === email, 'le propriétaire doit lire son e-mail');

      const other = await as(U.paul, `select email from profile_contact_details where user_id = $1`, [U.aicha]);
      assert(other.rows.length === 0, 'un autre membre ne doit pas lire cet e-mail');

      await fails(
        as(U.paul, `insert into profile_contact_details (user_id, email) values ($1, $2)`, [U.aicha, 'other@example.test']),
        /row-level security/,
      );
      await fails(
        as(U.aicha, `insert into profile_contact_details (user_id, email) values ($1, $2)`, [U.aicha, 'invalid']),
        /check constraint/,
      );

      const exported = await rpc(U.aicha, 'export_my_data');
      assert(exported.contact_email === email, 'l’export personnel doit inclure l’e-mail de contact');
    } finally {
      await db.query(`delete from profile_contact_details where user_id = $1`, [U.aicha]);
    }
  });
}
