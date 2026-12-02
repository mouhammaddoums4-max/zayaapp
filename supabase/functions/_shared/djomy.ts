// Client Djomy partagé par les fonctions de paiement des billets.
// SANDBOX UNIQUEMENT : l'adresse est figée ici. Passer en production exigera une décision explicite du propriétaire
// (frais, remboursements, compte marchand réel) et une modification revue de ce fichier.
// Les identifiants marchands viennent des secrets Edge DJOMY_CLIENT_ID / DJOMY_CLIENT_SECRET, jamais de Git ni de l'APK.

export const DJOMY_API = 'https://sandbox-api.djomy.africa';
export const DJOMY_CLIENT_ID = Deno.env.get('DJOMY_CLIENT_ID') ?? '';
export const DJOMY_CLIENT_SECRET = Deno.env.get('DJOMY_CLIENT_SECRET') ?? '';
const TIMEOUT_MS = 15000;

export function djomyConfigured(): boolean {
  return DJOMY_CLIENT_ID.length > 0 && DJOMY_CLIENT_SECRET.length >= 16;
}

export function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

export async function hmacSha256Hex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  return hex(new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(message))));
}

export async function sha256Hex(message: string): Promise<string> {
  return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(message))));
}

export function constantTimeEqual(left: string, right: string): boolean {
  if (left.length !== right.length) return false;
  let difference = 0;
  for (let index = 0; index < left.length; index++) difference |= left.charCodeAt(index) ^ right.charCodeAt(index);
  return difference === 0;
}

/** Réponses Djomy : { success, data: {...} } ; on lit `data` quand il existe. */
export function unwrap(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== 'object') return {};
  const record = value as Record<string, unknown>;
  const data = record.data;
  return data && typeof data === 'object' && !Array.isArray(data) ? data as Record<string, unknown> : record;
}

export function str(record: Record<string, unknown>, ...keys: string[]): string | null {
  for (const key of keys) {
    const value = record[key];
    if (typeof value === 'string' && value.trim()) return value.trim();
  }
  return null;
}

export function int(record: Record<string, unknown>, ...keys: string[]): number | null {
  for (const key of keys) {
    const raw = record[key];
    if (raw === undefined || raw === null || raw === '') continue;
    const value = Number(raw);
    if (Number.isSafeInteger(value)) return value;
  }
  return null;
}

async function timedFetch(url: string, init: RequestInit): Promise<Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
  try {
    return await fetch(url, { ...init, signal: controller.signal, redirect: 'error' });
  } finally {
    clearTimeout(timer);
  }
}

/** En-tête X-API-KEY : clientId:hex(HMAC-SHA256(clé = clientSecret, message = clientId)). */
async function apiKeyHeader(): Promise<string> {
  return `${DJOMY_CLIENT_ID}:${await hmacSha256Hex(DJOMY_CLIENT_SECRET, DJOMY_CLIENT_ID)}`;
}

export class DjomyError extends Error {
  constructor(readonly code: string, readonly uncertain = false) {
    super(code);
  }
}

export interface DjomySession {
  apiKey: string;
  token: string;
}

export async function djomyAuthenticate(): Promise<DjomySession> {
  const apiKey = await apiKeyHeader();
  let response: Response;
  try {
    response = await timedFetch(`${DJOMY_API}/v1/auth`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-API-KEY': apiKey },
      body: '{}',
    });
  } catch {
    throw new DjomyError('djomy_auth_unreachable');
  }
  const data = unwrap(await response.json().catch(() => ({})));
  const token = str(data, 'accessToken', 'access_token', 'token');
  if (!response.ok || !token) throw new DjomyError(`djomy_auth_http_${response.status}`);
  return { apiKey, token };
}

export interface GatewayRequest {
  amount: number;
  payerNumber: string;
  description: string;
  merchantPaymentReference: string;
  returnUrl: string;
  metadata: Record<string, string>;
}

export interface GatewayResult {
  redirectUrl: string | null;
  transactionId: string | null;
  rawHost: string | null;
}

/** Crée le paiement sur le portail Djomy. Une erreur réseau après envoi est « incertaine » (paiement peut exister). */
export async function djomyCreateGatewayPayment(session: DjomySession, request: GatewayRequest): Promise<GatewayResult> {
  let response: Response;
  try {
    response = await timedFetch(`${DJOMY_API}/v1/payments/gateway`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-API-KEY': session.apiKey,
        Authorization: `Bearer ${session.token}`,
      },
      body: JSON.stringify({
        amount: request.amount,
        countryCode: 'GN',
        payerNumber: request.payerNumber,
        description: request.description,
        merchantPaymentReference: request.merchantPaymentReference,
        returnUrl: request.returnUrl,
        cancelUrl: request.returnUrl,
        metadata: request.metadata,
      }),
    });
  } catch {
    throw new DjomyError('provider_network_uncertain', true);
  }
  const body = await response.json().catch(() => ({}));
  if (!response.ok || (body && typeof body === 'object' && (body as Record<string, unknown>).success === false)) {
    throw new DjomyError(`djomy_gateway_http_${response.status}`);
  }
  const data = unwrap(body);
  const url = str(data, 'redirectUrl', 'paymentUrl', 'redirect_url', 'payment_url');
  let rawHost: string | null = null;
  try {
    rawHost = url ? new URL(url).hostname : null;
  } catch {
    rawHost = null;
  }
  return { redirectUrl: safeCheckoutUrl(url), transactionId: str(data, 'transactionId', 'transaction_id'), rawHost };
}

export interface DjomyStatus {
  status: string;
  paidAmount: number | null;
  currency: string | null;
  merchantReference: string | null;
}

/** Statut officiel d'une transaction, lu chez Djomy (source de vérité pour confirmer un billet). */
export async function djomyPaymentStatus(session: DjomySession, transactionId: string): Promise<DjomyStatus> {
  if (!/^[A-Za-z0-9-]{8,80}$/.test(transactionId)) throw new DjomyError('invalid_transaction_id');
  let response: Response;
  try {
    response = await timedFetch(`${DJOMY_API}/v1/payments/${encodeURIComponent(transactionId)}/status`, {
      method: 'GET',
      headers: { 'X-API-KEY': session.apiKey, Authorization: `Bearer ${session.token}` },
    });
  } catch {
    throw new DjomyError('djomy_status_unreachable');
  }
  const data = unwrap(await response.json().catch(() => ({})));
  const status = str(data, 'status');
  if (!response.ok || !status) throw new DjomyError(`djomy_status_http_${response.status}`);
  const returnedTransaction = str(data, 'transactionId', 'transaction_id');
  if (returnedTransaction && returnedTransaction !== transactionId) throw new DjomyError('djomy_status_transaction_mismatch');
  return {
    status: status.toUpperCase(),
    // Montant payé par le client (paidAmount) ; jamais receivedAmount, qui est net des frais Djomy.
    paidAmount: int(data, 'paidAmount', 'amount'),
    currency: str(data, 'currency'),
    merchantReference: str(data, 'merchantPaymentReference'),
  };
}

/** N'ouvre sur le téléphone qu'une page HTTPS d'un domaine Djomy, sans identifiants dans l'adresse. */
export function safeCheckoutUrl(value: string | null): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    const allowedHost = url.hostname === 'djomy.africa' || url.hostname.endsWith('.djomy.africa');
    return url.protocol === 'https:' && allowedHost && !url.username && !url.password && !url.port
      ? url.toString()
      : null;
  } catch {
    return null;
  }
}

/** Numéro du payeur au format international Djomy (00 + indicatif + numéro). Supabase le stocke sans « + ». */
export function djomyPayerNumber(phone: string | null | undefined): string | null {
  let digits = (phone ?? '').replace(/[\s+()-]/g, '');
  if (!/^\d+$/.test(digits)) return null;
  if (digits.startsWith('00')) digits = digits.slice(2);
  if (digits.length < 8 || digits.length > 15) return null;
  return `00${digits}`;
}
