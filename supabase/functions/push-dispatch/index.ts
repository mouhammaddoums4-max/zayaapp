const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-push-webhook-secret',
};

type Signal = { user_id?: string; kind?: string; actor_id?: string | null; entity_id?: string | null };

// Signaux qui méritent une alerte sonore ; les autres (photo, Premium, profil, visite, portefeuille) servent seulement
// à synchroniser l'application en temps réel. Textes neutres : aucun nom ni contenu privé sur l'écran verrouillé.
const NOTIFIED_KINDS: Record<string, { title: string; body: string }> = {
  flower: { title: 'Compliment reçu', body: 'Quelqu’un vous a envoyé un compliment.' },
  message: { title: 'Nouveau message', body: 'Vous avez reçu un message.' },
  match: { title: 'Nouveau match', body: 'Une nouvelle rencontre vous attend.' },
  like: { title: 'Nouvel intérêt', body: 'Quelqu’un s’intéresse à votre profil.' },
  visit: { title: 'Visite de profil', body: 'Une personne a consulté votre profil.' },
  premium: { title: 'Mise à jour du compte', body: 'Les informations de votre compte ZAYA ont changé.' },
  verification: {
    title: 'Profil vérifié',
    body: 'Votre profil a été vérifié et validé. Il peut maintenant apparaître aux membres compatibles.',
  },
};

const DEFAULT_NOTIFICATION_PREFERENCES: Record<string, boolean> = {
  message: true, match: true, like: true, flower: true, visit: true, premium: true, verification: true,
};

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return new Response('Method not allowed', { status: 405 });

  const hookSecret = Deno.env.get('PUSH_WEBHOOK_SECRET');
  if (!hookSecret || request.headers.get('x-push-webhook-secret') !== hookSecret) {
    return new Response('Unauthorized', { status: 401 });
  }

  let signal: Signal;
  try {
    const payload = await request.json();
    signal = payload.record ?? payload;
  } catch {
    return new Response('Invalid JSON', { status: 400 });
  }

  if (!signal.user_id || !signal.kind) return new Response('Missing signal fields', { status: 400 });
  const content = NOTIFIED_KINDS[signal.kind];
  if (!content) return new Response(null, { status: 204 });

  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const accountValue = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON');
  if (!serviceRoleKey || !supabaseUrl || !accountValue) {
    return new Response('Push sender is not configured', { status: 503 });
  }

  const preference = await getNotificationPreference(
    supabaseUrl,
    serviceRoleKey,
    signal.user_id,
    signal.kind,
  );
  if (!preference) {
    return new Response(JSON.stringify({ sent: 0, suppressed: true }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }

  let account: FirebaseServiceAccount;
  try {
    account = parseFirebaseServiceAccount(accountValue);
  } catch (error) {
    const reason = error instanceof Error ? error.message : 'Invalid Firebase service account';
    console.error('Push sender configuration is invalid', reason);
    return new Response(reason, { status: 503 });
  }

  try {
    const accessToken = await getGoogleAccessToken(account);
    const tokenResponse = await fetch(
      `${supabaseUrl}/rest/v1/member_push_tokens?select=token&user_id=eq.${encodeURIComponent(signal.user_id)}`,
      { headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` } },
    );
    if (!tokenResponse.ok) return new Response('Unable to read device registrations', { status: 502 });
    const devices = (await tokenResponse.json()) as Array<{ token: string }>;

    if (devices.length === 0) {
      console.warn('Push signal has no registered devices');
      return new Response(JSON.stringify({ sent: 0 }), {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    const unreadCount = signal.kind === 'message'
      ? await getUnreadMessageCount(supabaseUrl, serviceRoleKey, signal.user_id)
      : undefined;
    const unreadNotificationCount = await getUnreadNotificationCount(supabaseUrl, serviceRoleKey, signal.user_id);

    const sourceName = ['message', 'match', 'flower'].includes(signal.kind) && signal.actor_id
      ? await getProfileName(supabaseUrl, serviceRoleKey, signal.actor_id)
      : null;
    const notificationId = await getNotificationItemId(supabaseUrl, serviceRoleKey, signal);
    const pushData: Record<string, string> = { kind: signal.kind };
    if (['message', 'match'].includes(signal.kind) && signal.entity_id) pushData.match_id = signal.entity_id;
    if (sourceName) pushData.source_name = sourceName;
    if (notificationId) pushData.notification_id = notificationId;
    if (unreadCount != null) pushData.unread_count = String(unreadCount);
    pushData.unread_notification_count = String(unreadNotificationCount);

    const results = await Promise.all(devices.map(({ token }) => fetch(
      `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`,
      {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: {
            token,
            data: pushData,
            android: {
              priority: 'HIGH',
            },
            apns: {
              payload: {
                aps: {
                  alert: content,
                  sound: 'default',
                  badge: unreadNotificationCount,
                },
              },
            },
          },
        }),
      },
    )));
    const failures: string[] = [];
    for (let i = 0; i < results.length; i++) {
      const result = results[i];
      if (result.ok) continue;
      const providerError = await result.json().catch(() => null) as
        { error?: { status?: string; details?: Array<{ errorCode?: string }> } } | null;
      const code = providerError?.error?.details?.find((d) => d.errorCode)?.errorCode ?? providerError?.error?.status;
      console.error('FCM delivery failed', { httpStatus: result.status, providerStatus: code });
      // Téléphone désinstallé ou jeton périmé : on le retire, il ne recevra plus rien.
      if (code === 'UNREGISTERED') {
        await fetch(`${supabaseUrl}/rest/v1/member_push_tokens?token=eq.${encodeURIComponent(devices[i].token)}`, {
          method: 'DELETE',
          headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` },
        }).catch(() => null);
      }
      failures.push(`${result.status} ${code ?? ''}`.trim());
    }
    if (failures.length === devices.length) {
      return new Response(`FCM refused every device: ${failures.join(', ')}`, { status: 502 });
    }
    return new Response(JSON.stringify({ sent: devices.length - failures.length, failed: failures }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  } catch (error) {
    const reason = error instanceof Error ? error.message : 'Unknown error';
    console.error('Push dispatch failed', reason);
    // Raison sans secret (étape et code d'erreur de Google), lisible dans net._http_response par l'équipe.
    return new Response(`Push dispatch failed: ${reason}`, { status: 502 });
  }
});

type FirebaseServiceAccount = { client_email: string; private_key: string; project_id: string };

function parseFirebaseServiceAccount(raw: string): FirebaseServiceAccount {
  let value: unknown;
  try {
    value = JSON.parse(raw);
    // Tolère une valeur copiée avec un niveau de guillemets JSON en trop.
    if (typeof value === 'string') value = JSON.parse(value);
  } catch {
    throw new Error('FIREBASE_SERVICE_ACCOUNT_JSON doit contenir le JSON du compte de service Firebase.');
  }

  if (value && typeof value === 'object' && !Array.isArray(value)) {
    const root = value as Record<string, unknown>;
    const nested = root.service_account ?? root.serviceAccount;
    const account = nested && typeof nested === 'object' && !Array.isArray(nested)
      ? nested as Record<string, unknown>
      : root;
    const projectInfo = account.project_info && typeof account.project_info === 'object'
      ? account.project_info as Record<string, unknown>
      : undefined;
    const clientEmail = account.client_email;
    const privateKey = account.private_key;
    const projectId = account.project_id ?? projectInfo?.project_id;
    if (typeof clientEmail === 'string' && clientEmail.includes('@') &&
        typeof privateKey === 'string' && privateKey.includes('PRIVATE KEY') &&
        typeof projectId === 'string' && projectId.length > 0) {
      return {
        client_email: clientEmail,
        private_key: privateKey.replace(/\\n/g, '\n'),
        project_id: projectId,
      };
    }
    if (account.project_info || account.client || account.api_key) {
      throw new Error('La valeur Supabase est un google-services.json Android, pas un compte de service Firebase.');
    }
  }
  throw new Error('FIREBASE_SERVICE_ACCOUNT_JSON doit contenir client_email, private_key et project_id du compte de service Firebase.');
}

async function getUnreadMessageCount(baseUrl: string, serviceRoleKey: string, userId: string): Promise<number> {
  const response = await fetch(`${baseUrl}/rest/v1/rpc/unread_message_count`, {
    method: 'POST',
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ p_user: userId }),
  });
  if (!response.ok) {
    console.error('Unread message count lookup failed', { httpStatus: response.status });
    return 1;
  }
  const count: unknown = await response.json();
  return typeof count === 'number' && Number.isFinite(count) ? Math.max(1, Math.floor(count)) : 1;
}

async function getUnreadNotificationCount(baseUrl: string, serviceRoleKey: string, userId: string): Promise<number> {
  const response = await fetch(`${baseUrl}/rest/v1/rpc/unread_notifications_count_for`, {
    method: 'POST',
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ p_user: userId }),
  });
  if (!response.ok) {
    console.warn('Unread notification count lookup failed', { httpStatus: response.status });
    return 1;
  }
  const count: unknown = await response.json();
  return typeof count === 'number' && Number.isFinite(count) ? Math.max(1, Math.floor(count)) : 1;
}

async function getNotificationItemId(
  baseUrl: string,
  serviceRoleKey: string,
  signal: Signal,
): Promise<string | null> {
  const userId = signal.user_id;
  const kind = signal.kind;
  if (!userId || !kind) return null;
  const query = new URLSearchParams({
    select: 'id',
    user_id: `eq.${userId}`,
    kind: `eq.${kind}`,
    actor_id: signal.actor_id ? `eq.${signal.actor_id}` : 'is.null',
    entity_id: signal.entity_id ? `eq.${signal.entity_id}` : 'is.null',
    order: 'updated_at.desc',
    limit: '1',
  });
  const response = await fetch(`${baseUrl}/rest/v1/member_notifications?${query}`, {
    headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` },
  });
  if (!response.ok) {
    console.warn('Notification item lookup failed', { httpStatus: response.status });
    return null;
  }
  const rows = await response.json() as Array<{ id?: number | string }>;
  return rows[0]?.id == null ? null : String(rows[0].id);
}

async function getNotificationPreference(
  baseUrl: string,
  serviceRoleKey: string,
  userId: string,
  kind: string,
): Promise<boolean> {
  try {
    const response = await fetch(
      `${baseUrl}/rest/v1/member_notification_preferences?select=push_enabled,categories&user_id=eq.${encodeURIComponent(userId)}`,
      { headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` } },
    );
    if (!response.ok) {
      // Compatibilité avec les projets qui n'ont pas encore reçu la migration 0087.
      console.warn('Notification preferences unavailable; using default delivery settings', { httpStatus: response.status });
      return DEFAULT_NOTIFICATION_PREFERENCES[kind] ?? true;
    }
    const rows = await response.json() as Array<{ push_enabled?: boolean; categories?: Record<string, unknown> }>;
    const preference = rows[0];
    if (!preference) return DEFAULT_NOTIFICATION_PREFERENCES[kind] ?? true;
    if (preference.push_enabled === false) return false;
    const categoryValue = preference.categories?.[kind];
    return typeof categoryValue === 'boolean' ? categoryValue : (DEFAULT_NOTIFICATION_PREFERENCES[kind] ?? true);
  } catch (error) {
    console.warn('Notification preference lookup failed; using default delivery settings', {
      error: error instanceof Error ? error.name : 'unknown',
    });
    return DEFAULT_NOTIFICATION_PREFERENCES[kind] ?? true;
  }
}

async function getProfileName(baseUrl: string, serviceRoleKey: string, userId: string): Promise<string | null> {
  const response = await fetch(
    `${baseUrl}/rest/v1/profiles?select=display_name&id=eq.${encodeURIComponent(userId)}&status=eq.active`,
    { headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` } },
  );
  if (!response.ok) return null;
  const rows = await response.json() as Array<{ display_name?: string }>;
  const name = rows[0]?.display_name?.trim();
  return name ? name.slice(0, 60) : null;
}

async function getGoogleAccessToken(account: {
  client_email: string;
  private_key: string;
}): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const encode = (value: unknown) => base64Url(new TextEncoder().encode(JSON.stringify(value)));
  const unsigned = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode({
    iss: account.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  })}`;
  const pem = account.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, '');
  const binary = Uint8Array.from(atob(pem), (character) => character.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    'pkcs8', binary, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'],
  );
  const signature = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned)));
  const assertion = `${unsigned}.${base64Url(signature)}`;
  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!response.ok) {
    const detail = await response.json().catch(() => null) as { error?: string; error_description?: string } | null;
    throw new Error(`Google OAuth ${response.status} ${detail?.error ?? ''} ${detail?.error_description ?? ''}`.trim());
  }
  const result = await response.json();
  return result.access_token as string;
}

function base64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}
