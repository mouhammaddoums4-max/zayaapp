import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
const OPENAI_API_KEY = Deno.env.get('OPENAI_API_KEY') ?? '';
const OPENAI_MODEL = Deno.env.get('OPENAI_MODEL') ?? '';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json; charset=utf-8' },
  });
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'METHOD_NOT_ALLOWED' }, 405);

  const authorization = request.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return json({ error: 'NOT_AUTHENTICATED' }, 401);
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) return json({ error: 'SUPABASE_NOT_CONFIGURED' }, 503);

  try {
    const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: authorization } },
    });
    const { data: authData, error: authError } = await userClient.auth.getUser();
    if (authError || !authData.user) return json({ error: 'NOT_AUTHENTICATED' }, 401);

    const { data: access, error: accessError } = await userClient.rpc('admin_permissions');
    if (accessError || !access?.settings) return json({ error: 'FORBIDDEN' }, 403);

    const { message } = await request.json();
    if (typeof message !== 'string' || !message.trim() || message.length > 1200) {
      return json({ error: 'INVALID_MESSAGE' }, 400);
    }
    const prompt = message.trim();
    if (/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/i.test(prompt)
      || prompt.replace(/\D/g, '').length >= 8
      || /\b[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\b/i.test(prompt)) {
      return json({ error: 'REMOVE_PERSONAL_DATA' }, 400);
    }

    const { data: metrics, error: metricsError } = await userClient.rpc('admin_dashboard_snapshot');
    if (metricsError) return json({ error: 'METRICS_UNAVAILABLE' }, 503);
    if (!OPENAI_API_KEY || !OPENAI_MODEL) return json({ error: 'AI_PROVIDER_NOT_CONFIGURED' }, 503);

    const providerResponse = await fetch('https://api.openai.com/v1/responses', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + OPENAI_API_KEY,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: OPENAI_MODEL,
        store: false,
        max_output_tokens: 550,
        instructions: [
          'Tu es l’assistant de pilotage administratif de ZAYA, une application de rencontre sérieuse en Guinée.',
          'Réponds en français, avec des propositions concrètes et courtes.',
          'Utilise seulement les statistiques agrégées fournies. Les données sensibles, profils, coordonnées, photos et messages privés sont interdits.',
          'Tu peux analyser les tendances et rédiger des brouillons de campagnes ou de notifications.',
          'Ne prétends jamais avoir publié, envoyé, approuvé, suspendu ou modifié quoi que ce soit.',
          'N’invente pas de chiffres, d’événements, de budgets ou de résultats.',
          'Les annonces doivent rester générales et ne doivent pas cibler une religion, une origine ou une autre donnée sensible.',
        ].join(' '),
        input: [{
          role: 'user',
          content: 'Demande de l’administrateur :\n' + prompt + '\n\nIndicateurs agrégés ZAYA :\n' + JSON.stringify(metrics),
        }],
      }),
    });
    if (!providerResponse.ok) {
      return json({ error: 'AI_PROVIDER_ERROR' }, 502);
    }
    const result = await providerResponse.json();
    const reply = Array.isArray(result.output)
      ? result.output.flatMap((item: { content?: Array<{ type?: string; text?: string }> }) => item.content ?? [])
        .filter((item: { type?: string; text?: string }) => item.type === 'output_text' && typeof item.text === 'string')
        .map((item: { text: string }) => item.text).join('\n').trim()
      : '';
    if (!reply) return json({ error: 'AI_EMPTY_RESPONSE' }, 502);
    return json({ reply });
  } catch {
    return json({ error: 'ASSISTANT_UNAVAILABLE' }, 500);
  }
});
