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
  call: { title: 'Appel entrant', body: 'Un membre ZAYA vous appelle.' },
  birthday: {
    title: 'Un anniversaire aujourd’hui',
    body: 'Un membre de vos matchs fête son anniversaire. Envoyez-lui vos vœux.',
  },
  welcome: {
    title: 'Bienvenue sur ZAYA 💗',
    body: 'Votre espace est prêt. Complétez votre profil et commencez à découvrir des profils.',
  },
};

// Signaux techniques envoyés sans alerte : ils arrêtent la sonnerie d'un appel décroché, refusé ou annulé.
const SILENT_KINDS = new Set(['call_update']);

// Seuls ces types affichent le nom et la photo de la personne (mêmes règles que le centre de notifications).
const PERSON_KINDS = ['message', 'match', 'flower', 'call'];

const DEFAULT_NOTIFICATION_PREFERENCES: Record<string, boolean> = {
  message: true, match: true, like: true, flower: true, visit: true, premium: true, verification: true, call: true,
  welcome: true,
};

type CallInvite = {
  id: string;
  match_id: string;
  caller_id: string;
  callee_id: string;
  call_type: 'audio' | 'video';
  status: string;
  created_at: string;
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
  const silent = SILENT_KINDS.has(signal.kind);
  if (!content && !silent) return new Response(null, { status: 204 });

  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const accountValue = Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON');
  if (!serviceRoleKey || !supabaseUrl || !accountValue) {
    return new Response('Push sender is not configured', { status: 503 });
  }

  // Un appel ne sonne que s'il attend encore une réponse et s'adresse bien à ce membre.
  let call: CallInvite | null = null;
  let ringSeconds = 45;
  if (signal.kind === 'call' || silent) {
    call = signal.entity_id ? await getCallInvite(supabaseUrl, serviceRoleKey, signal.entity_id) : null;
    if (!call || ![call.caller_id, call.callee_id].includes(signal.user_id)) {
      return new Response(null, { status: 204 });
    }
    if (signal.kind === 'call') {
      ringSeconds = await getRingSeconds(supabaseUrl, serviceRoleKey);
      const remaining = ringSeconds - Math.floor((Date.now() - Date.parse(call.created_at)) / 1000);
      if (call.status !== 'ringing' || call.callee_id !== signal.user_id || remaining <= 2) {
        return new Response(null, { status: 204 });
      }
      ringSeconds = remaining;
    }
  }

  const preference = silent || await getNotificationPreference(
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

    const actorId = PERSON_KINDS.includes(signal.kind) ? signal.actor_id ?? null : null;
    const sourceName = actorId ? await getProfileName(supabaseUrl, serviceRoleKey, actorId) : null;
    // Photo ronde de la personne dans l'alerte : lien signé de courte durée, jamais la photo elle-même.
    const sourcePhotoUrl = actorId && sourceName ? await getMainPhotoUrl(supabaseUrl, serviceRoleKey, actorId) : null;
    const notificationId = silent ? null : await getNotificationItemId(supabaseUrl, serviceRoleKey, signal);
    const pushData: Record<string, string> = { kind: signal.kind };
    if (['message', 'match', 'birthday'].includes(signal.kind) && signal.entity_id) {
      pushData.match_id = signal.entity_id;
    }
    if (call) {
      pushData.match_id = call.match_id;
      pushData.call_id = call.id;
      pushData.call_type = call.call_type;
      pushData.call_status = call.status;
      if (signal.kind === 'call') pushData.ring_seconds = String(ringSeconds);
    }
    if (sourceName) pushData.source_name = sourceName;
    if (sourcePhotoUrl) pushData.source_photo_url = sourcePhotoUrl;
    if (notificationId) pushData.notification_id = notificationId;
    if (unreadCount != null) pushData.unread_count = String(unreadCount);
    pushData.unread_notification_count = String(unreadNotificationCount);
    // Un appel ou son arrêt qui arriverait trop tard ne doit plus faire sonner le téléphone.
    const androidTtl = signal.kind === 'call' ? `${ringSeconds}s` : silent ? '60s' : undefined;
    const apns = silent
      ? { headers: { 'apns-push-type': 'background', 'apns-priority': '5' }, payload: { aps: { 'content-available': 1 } } }
      : { payload: { aps: { alert: content, sound: 'default', badge: unreadNotificationCount } } };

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
              ...(androidTtl ? { ttl: androidTtl } : {}),
            },
            apns,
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

async function getCallInvite(baseUrl: string, serviceRoleKey: string, callId: string): Promise<CallInvite | null> {
  const response = await fetch(
    `${baseUrl}/rest/v1/call_invites?select=id,match_id,caller_id,callee_id,call_type,status,created_at&id=eq.${encodeURIComponent(callId)}`,
    { headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` } },
  );
  if (!response.ok) {
    console.warn('Call invite lookup failed', { httpStatus: response.status });
    return null;
  }
  const rows = await response.json() as CallInvite[];
  return rows[0] ?? null;
}

async function getRingSeconds(baseUrl: string, serviceRoleKey: string): Promise<number> {
  const response = await fetch(`${baseUrl}/rest/v1/app_config?select=value&key=eq.call_ring_seconds`, {
    headers: { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` },
  });
  if (!response.ok) return 45;
  const rows = await response.json() as Array<{ value?: unknown }>;
  const value = Number(rows[0]?.value);
  return Number.isFinite(value) ? Math.min(120, Math.max(15, Math.floor(value))) : 45;
}

async function getMainPhotoUrl(baseUrl: string, serviceRoleKey: string, userId: string): Promise<string | null> {
  try {
    const headers = { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}` };
    const query = new URLSearchParams({
      select: 'storage_path',
      user_id: `eq.${userId}`,
      moderation: 'eq.approved',
      visibility: 'eq.public',
      order: 'position.asc',
      limit: '1',
    });
    const photoResponse = await fetch(`${baseUrl}/rest/v1/profile_photos?${query}`, { headers });
    if (!photoResponse.ok) return null;
    const rows = await photoResponse.json() as Array<{ storage_path?: string }>;
    const path = rows[0]?.storage_path;
    if (!path) return null;
    const encodedPath = path.split('/').map(encodeURIComponent).join('/');
    const signResponse = await fetch(`${baseUrl}/storage/v1/object/sign/profile-photos/${encodedPath}`, {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify({ expiresIn: 600 }),
    });
    if (!signResponse.ok) return null;
    const signed = await signResponse.json() as { signedURL?: string; signedUrl?: string };
    const relative = signed.signedURL ?? signed.signedUrl;
    if (!relative) return null;
    if (relative.startsWith('http')) return relative;
    return `${baseUrl}/storage/v1${relative.startsWith('/') ? '' : '/'}${relative}`;
  } catch (error) {
    console.warn('Notification photo lookup failed', { error: error instanceof Error ? error.name : 'unknown' });
    return null;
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
