/**
 * Minimal RS256 JWT verification with Web Crypto (Workers + Node 22).
 * Used for Firebase ID tokens, Firebase App Check tokens and Pub/Sub push OIDC tokens.
 */

export interface Jwk {
  kid: string;
  kty: string;
  n: string;
  e: string;
  alg?: string;
  use?: string;
}

export type JwksFetcher = (url: string) => Promise<Jwk[]>;

export class AuthError extends Error {}

const textDecoder = new TextDecoder();

export function base64UrlToBytes(input: string): Uint8Array {
  const b64 = input.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(input.length / 4) * 4, "=");
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export function bytesToBase64Url(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function decodeJson(segment: string): Record<string, unknown> {
  try {
    const value = JSON.parse(textDecoder.decode(base64UrlToBytes(segment)));
    if (value && typeof value === "object" && !Array.isArray(value)) return value as Record<string, unknown>;
  } catch {
    // fall through
  }
  throw new AuthError("Malformed token.");
}

const jwksCache = new Map<string, { keys: Jwk[]; expiresAt: number }>();

/** Default fetcher honouring Cache-Control max-age (keys rotate; never cache forever). */
export const fetchJwksWithCache: JwksFetcher = async (url) => {
  const now = Date.now();
  const cached = jwksCache.get(url);
  if (cached && cached.expiresAt > now) return cached.keys;
  const res = await fetch(url);
  if (!res.ok) throw new AuthError(`Could not load signing keys (${res.status}).`);
  const body = (await res.json()) as { keys?: Jwk[] };
  const keys = Array.isArray(body.keys) ? body.keys : [];
  const maxAge = /max-age=(\d+)/.exec(res.headers.get("cache-control") ?? "")?.[1];
  const ttl = Math.min(Number(maxAge ?? 300), 6 * 3600) * 1000;
  jwksCache.set(url, { keys, expiresAt: now + ttl });
  return keys;
};

export interface VerifyOptions {
  jwksUrl: string;
  fetchJwks: JwksFetcher;
  nowSeconds?: number;
  clockSkewSeconds?: number;
}

/** Verifies signature (RS256 only), exp and iat. Claim-specific checks are done by callers. */
export async function verifyRs256Jwt(token: string, opts: VerifyOptions): Promise<Record<string, unknown>> {
  const parts = token.split(".");
  if (parts.length !== 3 || parts.some((p) => p.length === 0)) throw new AuthError("Malformed token.");
  const header = decodeJson(parts[0]);
  const payload = decodeJson(parts[1]);
  if (header.alg !== "RS256" || typeof header.kid !== "string") throw new AuthError("Unsupported token algorithm.");

  const keys = await opts.fetchJwks(opts.jwksUrl);
  const jwk = keys.find((k) => k.kid === header.kid && k.kty === "RSA");
  if (!jwk) throw new AuthError("Unknown signing key.");

  const key = await crypto.subtle.importKey(
    "jwk",
    { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"]
  );
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    base64UrlToBytes(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`)
  );
  if (!valid) throw new AuthError("Invalid token signature.");

  const now = opts.nowSeconds ?? Math.floor(Date.now() / 1000);
  const skew = opts.clockSkewSeconds ?? 60;
  if (typeof payload.exp !== "number" || payload.exp <= now - skew) throw new AuthError("Token expired.");
  if (typeof payload.iat !== "number" || payload.iat > now + skew) throw new AuthError("Token issued in the future.");
  return payload;
}

export const FIREBASE_ID_TOKEN_JWKS =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
export const APP_CHECK_JWKS = "https://firebaseappcheck.googleapis.com/v1/jwks";
export const GOOGLE_OIDC_JWKS = "https://www.googleapis.com/oauth2/v3/certs";

/** Firebase Auth ID token: https://firebase.google.com/docs/auth/admin/verify-id-tokens#verify_id_tokens_using_a_third-party_jwt_library */
export async function verifyFirebaseIdToken(
  token: string,
  projectId: string,
  fetchJwks: JwksFetcher,
  nowSeconds?: number
): Promise<Record<string, unknown> & { uid: string }> {
  const claims = await verifyRs256Jwt(token, { jwksUrl: FIREBASE_ID_TOKEN_JWKS, fetchJwks, nowSeconds });
  const now = nowSeconds ?? Math.floor(Date.now() / 1000);
  if (claims.aud !== projectId) throw new AuthError("Wrong token audience.");
  if (claims.iss !== `https://securetoken.google.com/${projectId}`) throw new AuthError("Wrong token issuer.");
  const sub = claims.sub;
  if (typeof sub !== "string" || sub.length === 0 || sub.length > 128) throw new AuthError("Missing token subject.");
  if (typeof claims.auth_time !== "number" || claims.auth_time > now + 60) throw new AuthError("Invalid auth_time.");
  return { ...claims, uid: sub };
}

/** Firebase App Check token: https://firebase.google.com/docs/app-check/custom-resource-backend */
export async function verifyAppCheckToken(
  token: string,
  projectNumber: string,
  fetchJwks: JwksFetcher,
  nowSeconds?: number
): Promise<Record<string, unknown>> {
  const claims = await verifyRs256Jwt(token, { jwksUrl: APP_CHECK_JWKS, fetchJwks, nowSeconds });
  if (claims.iss !== `https://firebaseappcheck.googleapis.com/${projectNumber}`) {
    throw new AuthError("Wrong App Check issuer.");
  }
  const aud = claims.aud;
  if (!Array.isArray(aud) || !aud.includes(`projects/${projectNumber}`)) throw new AuthError("Wrong App Check audience.");
  return claims;
}

/** Google-signed OIDC token sent by a Pub/Sub push subscription. */
export async function verifyPubSubPushToken(
  token: string,
  audience: string,
  serviceAccountEmail: string,
  fetchJwks: JwksFetcher,
  nowSeconds?: number
): Promise<void> {
  const claims = await verifyRs256Jwt(token, { jwksUrl: GOOGLE_OIDC_JWKS, fetchJwks, nowSeconds });
  if (claims.iss !== "https://accounts.google.com" && claims.iss !== "accounts.google.com") {
    throw new AuthError("Wrong push token issuer.");
  }
  if (claims.aud !== audience) throw new AuthError("Wrong push token audience.");
  if (!serviceAccountEmail || claims.email !== serviceAccountEmail || claims.email_verified !== true) {
    throw new AuthError("Push token from an unexpected account.");
  }
}
