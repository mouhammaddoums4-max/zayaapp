const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

type MatchRow = { id: string; user_a: string; user_b: string };
type ProfileRow = { id: string; status: string; verification_status: string };

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'METHOD_NOT_ALLOWED' }, 405);

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const livekitUrl = Deno.env.get('LIVEKIT_URL');
  const livekitKey = Deno.env.get('LIVEKIT_API_KEY');
  const livekitSecret = Deno.env.get('LIVEKIT_API_SECRET');
  if (!supabaseUrl || !anonKey || !serviceKey || !livekitUrl || !livekitKey || !livekitSecret) {
    return json({ error: 'CALLS_NOT_CONFIGURED' }, 503);
  }

  const authorization = request.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return json({ error: 'UNAUTHORIZED' }, 401);

  try {
    const authResponse = await fetch(`${supabaseUrl}/auth/v1/user`, {
      headers: { apikey: anonKey, Authorization: authorization },
    });
    if (!authResponse.ok) return json({ error: 'UNAUTHORIZED' }, 401);
    const authUser = await authResponse.json() as { id?: string };
    if (!authUser.id) return json({ error: 'UNAUTHORIZED' }, 401);

    const body = await request.json() as { match_id?: unknown; call_id?: unknown; call_type?: unknown };
    const matchId = typeof body.match_id === 'string' ? body.match_id : '';
    const callId = typeof body.call_id === 'string' ? body.call_id : '';
    const callType = body.call_type === 'video' ? 'video' : body.call_type === 'audio' ? 'audio' : null;
    const isUuid = (value: string) =>
      /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
    if (!isUuid(matchId) || !isUuid(callId) || !callType) {
      return json({ error: 'INVALID_CALL_REQUEST' }, 400);
    }

    const restHeaders = { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` };
    const enabledResponse = await fetch(
      `${supabaseUrl}/rest/v1/app_config?select=value&key=eq.calls_enabled`,
      { headers: restHeaders },
    );
    if (!enabledResponse.ok) return json({ error: 'CALLS_CONFIG_UNAVAILABLE' }, 503);
    const enabledRows = await enabledResponse.json() as Array<{ value?: unknown }>;
    if (enabledRows[0]?.value !== true) return json({ error: 'CALLS_DISABLED' }, 403);

    const matchResponse = await fetch(
      `${supabaseUrl}/rest/v1/matches?select=id,user_a,user_b&id=eq.${encodeURIComponent(matchId)}&ended_at=is.null`,
      { headers: restHeaders },
    );
    if (!matchResponse.ok) return json({ error: 'MATCH_LOOKUP_FAILED' }, 503);
    const matches = await matchResponse.json() as MatchRow[];
    const match = matches[0];
    if (!match || (authUser.id !== match.user_a && authUser.id !== match.user_b)) {
      return json({ error: 'ACTIVE_MATCH_REQUIRED' }, 403);
    }

    const profileIds = [match.user_a, match.user_b].map(encodeURIComponent).join(',');
    const profilesResponse = await fetch(
      `${supabaseUrl}/rest/v1/profiles?select=id,status,verification_status&id=in.(${profileIds})`,
      { headers: restHeaders },
    );
    if (!profilesResponse.ok) return json({ error: 'PROFILE_LOOKUP_FAILED' }, 503);
    const profiles = await profilesResponse.json() as ProfileRow[];
    if (profiles.length !== 2 || profiles.some((profile) =>
      profile.status !== 'active' || profile.verification_status !== 'approved'
    )) return json({ error: 'VERIFIED_MATCH_REQUIRED' }, 403);

    const accessResponse = await fetch(`${supabaseUrl}/rest/v1/rpc/can_join_call`, {
      method: 'POST',
      headers: { ...restHeaders, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_match: match.id, p_call: callId, p_user: authUser.id }),
    });
    if (!accessResponse.ok) return json({ error: 'CALL_ACCESS_CHECK_FAILED' }, 503);
    if (await accessResponse.json() !== true) return json({ error: 'CALL_NOT_AVAILABLE' }, 403);

    const now = Math.floor(Date.now() / 1000);
    const roomName = `zaya-${match.id}`;
    const grant = {
      roomJoin: true,
      room: roomName,
      canPublish: true,
      canSubscribe: true,
      canPublishData: false,
      // L'appel commence souvent en audio. La caméra ne s'active que par un geste explicite dans l'écran d'appel.
      canPublishSources: ['camera', 'microphone'],
    };
    const token = await createAccessToken(livekitKey, livekitSecret, authUser.id, grant, now);
    return json({ server_url: livekitUrl, token, room_name: roomName, expires_at: now + 600, call_type: callType }, 200);
  } catch (error) {
    console.error('LiveKit token request failed', error instanceof Error ? error.name : 'unknown');
    return json({ error: 'CALL_SETUP_FAILED' }, 500);
  }
});

async function createAccessToken(
  apiKey: string,
  apiSecret: string,
  identity: string,
  grant: Record<string, unknown>,
  now: number,
): Promise<string> {
  const encode = (value: unknown) => toBase64Url(new TextEncoder().encode(JSON.stringify(value)));
  const unsigned = `${encode({ alg: 'HS256', typ: 'JWT' })}.${encode({
    iss: apiKey,
    sub: identity,
    nbf: now - 5,
    exp: now + 600,
    video: grant,
  })}`;
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(apiSecret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const signature = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(unsigned)));
  return `${unsigned}.${toBase64Url(signature)}`;
}

function toBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}
