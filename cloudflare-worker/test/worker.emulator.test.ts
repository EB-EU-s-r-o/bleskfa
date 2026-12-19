/**
 * End-to-end Worker handler tests against the Firestore emulator (FIRESTORE_EMULATOR_HOST).
 * Tokens are signed by locally generated keys; the emulator accepts "Bearer owner" as admin.
 */
import { before, test } from "node:test";
import assert from "node:assert/strict";
import { handleRequest, type Deps, type Env } from "../src/index.ts";
import { APP_CHECK_JWKS, FIREBASE_ID_TOKEN_JWKS } from "../src/jwt.ts";
import { hashGoogleIdentity } from "../../functions/src/starter.ts";
import { hashPurchaseToken } from "../../functions/src/verifier.ts";
import { appCheckClaims, createSigner, fakeJwks, idTokenClaims, NOW } from "./helpers.ts";

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = "demo-bf-worker";
const NUMBER = "123456789";
const DB = "ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d";
const base = `http://${host}`;
const docs = `${base}/v1/projects/${PROJECT}/databases/${DB}/documents`;
const admin = { authorization: "Bearer owner", "content-type": "application/json" };

const env: Env = {
  FIREBASE_PROJECT_ID: PROJECT,
  FIREBASE_PROJECT_NUMBER: NUMBER,
  FIRESTORE_DATABASE_ID: DB,
  RTDN_AUDIENCE: "https://test/rtdn",
  RTDN_SERVICE_ACCOUNT_EMAIL: "rtdn@test.iam.gserviceaccount.com",
};
const auth = createSigner("auth");
const appCheck = createSigner("ac");

/** Fake Play API: answers androidpublisher calls, everything else goes to the emulator. */
const playCalls: string[] = [];
const playPurchases = new Map<string, Record<string, unknown>>();
const fetchImpl: typeof fetch = async (input, init) => {
  const url = String(input);
  if (url.startsWith("https://androidpublisher.googleapis.com/")) {
    playCalls.push(`${init?.method ?? "GET"} ${url}`);
    if (url.endsWith(":consume") || url.endsWith(":acknowledge")) return new Response("{}", { status: 200 });
    const token = decodeURIComponent(url.split("/tokens/")[1] ?? "");
    const purchase = playPurchases.get(token);
    return purchase ? Response.json(purchase) : new Response("{}", { status: 404 });
  }
  return fetch(input, init);
};

const deps: Deps = {
  fetchJwks: fakeJwks({ [FIREBASE_ID_TOKEN_JWKS]: [auth], [APP_CHECK_JWKS]: [appCheck] }),
  accessToken: async () => "owner",
  firestoreBaseUrl: base,
  fetchImpl,
  nowSeconds: () => NOW,
};

function call(path: string, opts: { uid?: string; sub?: string | null; appCheck?: string | null; data?: unknown } = {}) {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (opts.uid) headers.authorization = `Bearer ${auth.sign(idTokenClaims(PROJECT, opts.uid, opts.sub ?? null))}`;
  if (opts.appCheck !== null) headers["x-firebase-appcheck"] = opts.appCheck ?? appCheck.sign(appCheckClaims(NUMBER));
  return handleRequest(
    new Request(`https://worker.test${path}`, { method: "POST", headers, body: JSON.stringify({ data: opts.data ?? {} }) }),
    env,
    deps
  );
}

async function getDoc(path: string) {
  const res = await fetch(`${docs}/${path}`, { headers: admin });
  if (res.status === 404) return null;
  const body = (await res.json()) as { fields?: Record<string, Record<string, unknown>> };
  return body.fields ?? {};
}

/** What the Android client writes on first sign-in (allowed by firestore.rules). */
async function createClientProfile(uid: string) {
  const res = await fetch(`${docs}/users?documentId=${uid}`, {
    method: "POST",
    headers: admin,
    body: JSON.stringify({
      fields: {
        userId: { stringValue: uid },
        credits: { integerValue: "0" },
        isSubscribed: { booleanValue: false },
        starterClaimPending: { booleanValue: true },
      },
    }),
  });
  assert.equal(res.status, 200, await res.text());
}

async function deleteDoc(path: string) {
  await fetch(`${docs}/${path}`, { method: "DELETE", headers: admin });
}

before(async () => {
  assert.ok(host, "FIRESTORE_EMULATOR_HOST must be set (run via firebase emulators:exec)");
  await fetch(`${base}/emulator/v1/projects/${PROJECT}/databases/${DB}/documents`, { method: "DELETE" });
});

test("rejects missing auth, missing/forged App Check, wrong method and unknown path", async () => {
  assert.equal((await call("/claimStarterCredits", { uid: undefined })).status, 401);
  assert.equal((await call("/claimStarterCredits", { uid: "u0", sub: "1", appCheck: null })).status, 401);
  const forged = createSigner("ac").sign(appCheckClaims(NUMBER));
  const res = await call("/claimStarterCredits", { uid: "u0", sub: "1", appCheck: forged });
  assert.equal(res.status, 401);
  assert.deepEqual(((await res.json()) as { error: { status: string } }).error.status, "UNAUTHENTICATED");
  assert.equal((await handleRequest(new Request("https://w/claimStarterCredits"), env, deps)).status, 405);
  assert.equal((await call("/nope", { uid: "u0", sub: "1" })).status, 404);
});

test("starter bonus: granted once per Google identity across delete + re-registration", async () => {
  const sub = "109876543210";
  await createClientProfile("uidA");
  let res = await call("/claimStarterCredits", { uid: "uidA", sub });
  assert.equal(res.status, 200);
  assert.deepEqual((await res.json()) as unknown, { result: { granted: true, reason: "granted", credits: 10 } });
  let user = await getDoc("users/uidA");
  assert.equal(user?.credits?.integerValue, "10");
  assert.equal(user?.starterClaimPending, undefined);
  const grant = await getDoc(`starterGrants/${hashGoogleIdentity(sub)}`);
  assert.ok(grant, "ledger entry written");
  assert.ok(grant.createdAt?.timestampValue, "server timestamp set");

  // Second claim on the same account: no-op.
  res = await call("/claimStarterCredits", { uid: "uidA", sub });
  assert.equal(((await res.json()) as { result: { reason: string } }).result.reason, "not_pending");

  // Delete account three times, re-register with new Firebase uids, same Google account.
  for (const uid of ["uidA2", "uidA3", "uidA4"]) {
    await deleteDoc("users/uidA");
    await createClientProfile(uid);
    res = await call("/claimStarterCredits", { uid, sub });
    const body = (await res.json()) as { result: { granted: boolean; reason: string } };
    assert.equal(body.result.granted, false);
    assert.equal(body.result.reason, "already_granted_to_identity");
    user = await getDoc(`users/${uid}`);
    assert.equal(user?.credits?.integerValue, "0");
    assert.equal(user?.starterClaimPending, undefined, "marker settled so the client stops retrying");
  }

  // A different Google account still gets its own bonus.
  await createClientProfile("uidB");
  res = await call("/claimStarterCredits", { uid: "uidB", sub: "222" });
  assert.equal(((await res.json()) as { result: { granted: boolean } }).result.granted, true);
});

test("starter bonus: concurrent claims for one identity grant exactly once", async () => {
  const sub = "333333";
  await createClientProfile("race1");
  await createClientProfile("race2");
  const results = await Promise.all([
    call("/claimStarterCredits", { uid: "race1", sub }),
    call("/claimStarterCredits", { uid: "race2", sub }),
    call("/claimStarterCredits", { uid: "race1", sub }),
  ]);
  const bodies = (await Promise.all(results.map((r) => r.json()))) as Array<{ result?: { granted: boolean } }>;
  assert.equal(bodies.filter((b) => b.result?.granted).length, 1, JSON.stringify(bodies));
  const total =
    Number((await getDoc("users/race1"))?.credits?.integerValue) + Number((await getDoc("users/race2"))?.credits?.integerValue);
  assert.equal(total, 10);
});

test("starter bonus: no Google identity and missing profile", async () => {
  await createClientProfile("anon");
  let body = (await (await call("/claimStarterCredits", { uid: "anon", sub: null })).json()) as { result: { reason: string } };
  assert.equal(body.result.reason, "no_google_identity");
  assert.equal((await getDoc("users/anon"))?.credits?.integerValue, "0");
  body = (await (await call("/claimStarterCredits", { uid: "ghost", sub: "444" })).json()) as { result: { reason: string } };
  assert.equal(body.result.reason, "profile_missing");
  assert.equal(await getDoc(`starterGrants/${hashGoogleIdentity("444")}`), null);
});

test("verifyPlayPurchase: credits pack granted once, replay is idempotent, foreign token rejected", async () => {
  await createClientProfile("buyer");
  const token = "purchase-token-1";
  const { obfuscatePlayAccountId } = await import("../../functions/src/verifier.ts");
  playPurchases.set(token, {
    purchaseState: 0,
    acknowledgementState: 0,
    consumptionState: 0,
    orderId: "GPA.1",
    obfuscatedExternalAccountId: obfuscatePlayAccountId("buyer"),
  });
  const data = { packageName: "com.vorkei.bleskovafaktura", productId: "blesk_credits_10", purchaseToken: token };
  let res = await call("/verifyPlayPurchase", { uid: "buyer", sub: "555", data });
  let body = (await res.json()) as { result: { status: string; creditsGranted: number } };
  assert.equal(res.status, 200, JSON.stringify(body));
  assert.equal(body.result.status, "GRANTED");
  assert.equal((await getDoc("users/buyer"))?.credits?.integerValue, "10");
  assert.ok(await getDoc(`billingTokens/${hashPurchaseToken(token)}`));
  assert.ok(playCalls.some((c) => c.startsWith("POST") && c.endsWith(":consume")));

  res = await call("/verifyPlayPurchase", { uid: "buyer", sub: "555", data });
  body = (await res.json()) as { result: { status: string; creditsGranted: number } };
  assert.equal(body.result.status, "ALREADY_PROCESSED");
  assert.equal((await getDoc("users/buyer"))?.credits?.integerValue, "10");

  // Another user replaying the same token gets nothing.
  await createClientProfile("thief");
  res = await call("/verifyPlayPurchase", { uid: "thief", sub: "666", data });
  assert.equal(res.status, 403);
  assert.equal((await getDoc("users/thief"))?.credits?.integerValue, "0");

  // Unknown product is rejected before touching Play.
  res = await call("/verifyPlayPurchase", { uid: "buyer", sub: "555", data: { ...data, productId: "free_money" } });
  assert.equal(res.status, 400);
});

test("RTDN endpoint rejects unauthenticated pushes", async () => {
  const res = await handleRequest(
    new Request("https://w/rtdn", { method: "POST", body: JSON.stringify({ message: { data: "e30=" } }) }),
    env,
    deps
  );
  assert.equal(res.status, 401);
});
