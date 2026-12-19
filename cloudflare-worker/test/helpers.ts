import { generateKeyPairSync, createSign } from "node:crypto";
import type { Jwk, JwksFetcher } from "../src/jwt.ts";

const b64url = (buf: Buffer | string) => Buffer.from(buf).toString("base64url");

export interface TestSigner {
  kid: string;
  jwk: Jwk;
  sign(payload: Record<string, unknown>, headerOverrides?: Record<string, unknown>): string;
}

export function createSigner(kid: string): TestSigner {
  const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const pub = publicKey.export({ format: "jwk" }) as { n: string; e: string };
  return {
    kid,
    jwk: { kid, kty: "RSA", n: pub.n, e: pub.e, alg: "RS256", use: "sig" },
    sign(payload, headerOverrides = {}) {
      const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT", kid, ...headerOverrides }));
      const body = b64url(JSON.stringify(payload));
      const signer = createSign("RSA-SHA256");
      signer.update(`${header}.${body}`);
      return `${header}.${body}.${signer.sign(privateKey).toString("base64url")}`;
    },
  };
}

/** JWKS fetcher returning test keys per well-known URL. */
export function fakeJwks(byUrl: Record<string, TestSigner[]>): JwksFetcher {
  return async (url) => (byUrl[url] ?? []).map((s) => s.jwk);
}

export const NOW = 1_800_000_000;

export function idTokenClaims(projectId: string, uid: string, googleSub: string | null, extra: Record<string, unknown> = {}) {
  return {
    iss: `https://securetoken.google.com/${projectId}`,
    aud: projectId,
    sub: uid,
    user_id: uid,
    auth_time: NOW - 100,
    iat: NOW - 10,
    exp: NOW + 3600,
    firebase: {
      sign_in_provider: googleSub ? "google.com" : "anonymous",
      identities: googleSub ? { "google.com": [googleSub], email: [`${uid}@example.com`] } : {},
    },
    ...extra,
  };
}

export function appCheckClaims(projectNumber: string, extra: Record<string, unknown> = {}) {
  return {
    iss: `https://firebaseappcheck.googleapis.com/${projectNumber}`,
    aud: [`projects/${projectNumber}`, "projects/test-project"],
    sub: "1:356987646276:android:abc",
    iat: NOW - 10,
    exp: NOW + 3600,
    ...extra,
  };
}
