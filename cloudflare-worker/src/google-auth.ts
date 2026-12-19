import { bytesToBase64Url } from "./jwt.ts";

/** Fields used from a Google service account JSON key (stored only as a Worker secret). */
export interface ServiceAccountKey {
  client_email: string;
  private_key: string;
  token_uri?: string;
}

export type AccessTokenProvider = () => Promise<string>;

export const GOOGLE_SCOPES = [
  "https://www.googleapis.com/auth/datastore",
  "https://www.googleapis.com/auth/androidpublisher",
];

export function parseServiceAccount(json: string | undefined): ServiceAccountKey {
  if (!json) throw new Error("GOOGLE_SERVICE_ACCOUNT_JSON secret is not configured.");
  const key = JSON.parse(json) as Partial<ServiceAccountKey>;
  if (typeof key.client_email !== "string" || typeof key.private_key !== "string") {
    throw new Error("GOOGLE_SERVICE_ACCOUNT_JSON is missing client_email or private_key.");
  }
  return { client_email: key.client_email, private_key: key.private_key, token_uri: key.token_uri };
}

function pemToPkcs8(pem: string): ArrayBuffer {
  const b64 = pem.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "").replace(/\s+/g, "");
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes.buffer;
}

/**
 * OAuth2 service-account flow (JWT bearer grant). The token is cached in the isolate until
 * shortly before expiry; it is credential material, never logged or returned to clients.
 */
export function createServiceAccountTokenProvider(
  key: ServiceAccountKey,
  scopes: string[] = GOOGLE_SCOPES,
  fetchImpl: typeof fetch = fetch
): AccessTokenProvider {
  let cached: { token: string; expiresAt: number } | null = null;
  let signingKey: Promise<CryptoKey> | null = null;
  return async () => {
    const now = Math.floor(Date.now() / 1000);
    if (cached && cached.expiresAt - 60 > now) return cached.token;
    signingKey ??= crypto.subtle.importKey(
      "pkcs8",
      pemToPkcs8(key.private_key),
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["sign"]
    );
    const tokenUri = key.token_uri ?? "https://oauth2.googleapis.com/token";
    const enc = new TextEncoder();
    const header = bytesToBase64Url(enc.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
    const claims = bytesToBase64Url(
      enc.encode(JSON.stringify({ iss: key.client_email, scope: scopes.join(" "), aud: tokenUri, iat: now, exp: now + 3600 }))
    );
    const signature = new Uint8Array(
      await crypto.subtle.sign("RSASSA-PKCS1-v1_5", await signingKey, enc.encode(`${header}.${claims}`))
    );
    const assertion = `${header}.${claims}.${bytesToBase64Url(signature)}`;
    const res = await fetchImpl(tokenUri, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
    });
    if (!res.ok) throw new Error(`Google token exchange failed (${res.status}).`);
    const body = (await res.json()) as { access_token?: string; expires_in?: number };
    if (!body.access_token) throw new Error("Google token exchange returned no access token.");
    cached = { token: body.access_token, expiresAt: now + (body.expires_in ?? 3600) };
    return cached.token;
  };
}
