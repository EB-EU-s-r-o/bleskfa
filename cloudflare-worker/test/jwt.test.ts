import { test } from "node:test";
import assert from "node:assert/strict";
import {
  APP_CHECK_JWKS,
  FIREBASE_ID_TOKEN_JWKS,
  GOOGLE_OIDC_JWKS,
  verifyAppCheckToken,
  verifyFirebaseIdToken,
  verifyPubSubPushToken,
} from "../src/jwt.ts";
import { appCheckClaims, createSigner, fakeJwks, idTokenClaims, NOW } from "./helpers.ts";

const PROJECT = "gen-lang-client-0115180408";
const NUMBER = "356987646276";
const auth = createSigner("auth-key");
const appCheck = createSigner("ac-key");
const google = createSigner("google-key");
const attacker = createSigner("auth-key"); // same kid, different private key
const jwks = fakeJwks({ [FIREBASE_ID_TOKEN_JWKS]: [auth], [APP_CHECK_JWKS]: [appCheck], [GOOGLE_OIDC_JWKS]: [google] });

test("valid Firebase ID token yields uid and google identity", async () => {
  const claims = await verifyFirebaseIdToken(auth.sign(idTokenClaims(PROJECT, "u1", "1234567890")), PROJECT, jwks, NOW);
  assert.equal(claims.uid, "u1");
  assert.deepEqual((claims.firebase as { identities: Record<string, string[]> }).identities["google.com"], ["1234567890"]);
});

test("ID token: forged signature, wrong project, expired, alg none, unknown kid are rejected", async () => {
  const cases: Array<[string, string]> = [
    ["forged", attacker.sign(idTokenClaims(PROJECT, "u1", "1"))],
    ["wrong aud", auth.sign(idTokenClaims(PROJECT, "u1", "1", { aud: "other-project" }))],
    ["wrong iss", auth.sign(idTokenClaims(PROJECT, "u1", "1", { iss: "https://securetoken.google.com/other" }))],
    ["expired", auth.sign(idTokenClaims(PROJECT, "u1", "1", { exp: NOW - 3600 }))],
    ["future iat", auth.sign(idTokenClaims(PROJECT, "u1", "1", { iat: NOW + 3600 }))],
    ["empty sub", auth.sign(idTokenClaims(PROJECT, "", "1"))],
    ["alg none", auth.sign(idTokenClaims(PROJECT, "u1", "1"), { alg: "none" })],
    ["unknown kid", auth.sign(idTokenClaims(PROJECT, "u1", "1"), { kid: "nope" })],
    ["app check token used as id token", appCheck.sign(idTokenClaims(PROJECT, "u1", "1"), { kid: "auth-key" })],
    ["garbage", "a.b.c"],
  ];
  for (const [name, token] of cases) {
    await assert.rejects(verifyFirebaseIdToken(token, PROJECT, jwks, NOW), Error, name);
  }
});

test("App Check token: valid accepted; wrong project / issuer / signer rejected", async () => {
  await verifyAppCheckToken(appCheck.sign(appCheckClaims(NUMBER)), NUMBER, jwks, NOW);
  await assert.rejects(verifyAppCheckToken(appCheck.sign(appCheckClaims("999")), NUMBER, jwks, NOW));
  await assert.rejects(
    verifyAppCheckToken(appCheck.sign(appCheckClaims(NUMBER, { aud: ["projects/999"] })), NUMBER, jwks, NOW)
  );
  await assert.rejects(verifyAppCheckToken(auth.sign(appCheckClaims(NUMBER), { kid: "ac-key" }), NUMBER, jwks, NOW));
  await assert.rejects(verifyAppCheckToken(appCheck.sign(appCheckClaims(NUMBER, { exp: NOW - 999 })), NUMBER, jwks, NOW));
});

test("Pub/Sub push token must match audience and the configured service account", async () => {
  const good = {
    iss: "https://accounts.google.com",
    aud: "https://api/rtdn",
    email: "rtdn@p.iam.gserviceaccount.com",
    email_verified: true,
    iat: NOW - 5,
    exp: NOW + 600,
  };
  await verifyPubSubPushToken(google.sign(good), "https://api/rtdn", good.email, jwks, NOW);
  await assert.rejects(verifyPubSubPushToken(google.sign({ ...good, aud: "x" }), "https://api/rtdn", good.email, jwks, NOW));
  await assert.rejects(
    verifyPubSubPushToken(google.sign({ ...good, email: "evil@x.com" }), "https://api/rtdn", good.email, jwks, NOW)
  );
  // Unconfigured service account must never accept anything.
  await assert.rejects(verifyPubSubPushToken(google.sign(good), "https://api/rtdn", "", jwks, NOW));
});
