import { test } from "node:test";
import assert from "node:assert/strict";
import {
  STARTER_CREDITS,
  claimStarterCredits,
  googleSubFromToken,
  hashGoogleIdentity,
} from "../lib/starter.js";

// users: uid -> { credits, pending }
function createStore() {
  const grants = new Map();
  const users = new Map();
  const store = {
    grants,
    users,
    failNextCommits: 0,
    async runInTransaction(fn) {
      const g = new Map(grants);
      const u = new Map([...users].map(([k, v]) => [k, { ...v }]));
      const result = await fn({
        async getGrant(h) { return g.get(h) ?? null; },
        setGrant(h, r) { g.set(h, r); },
        async getUserProfile(uid) { return u.has(uid) ? { ...u.get(uid) } : null; },
        settleClaim(uid, c) { u.set(uid, { credits: c, pending: false }); },
      });
      if (store.failNextCommits > 0) {
        store.failNextCommits -= 1;
        throw new Error("UNAVAILABLE: transient failure");
      }
      grants.clear(); for (const [k, v] of g) grants.set(k, v);
      users.clear(); for (const [k, v] of u) users.set(k, v);
      return result;
    },
  };
  return store;
}

const credits = (store, uid) => store.users.get(uid)?.credits;

// Simulates the client: create profile with 0 credits (only allowed shape), then claim.
async function registerAndClaim(store, uid, googleSub) {
  store.users.set(uid, { credits: 0, pending: true });
  return claimStarterCredits({ uid, googleSub }, store);
}

test("first registration of a Google identity gets exactly one starter bonus", async () => {
  const store = createStore();
  const res = await registerAndClaim(store, "uid_1", "google-sub-A");
  assert.deepEqual(res, { granted: true, credits: STARTER_CREDITS, reason: "granted" });
  assert.equal(credits(store, "uid_1"), 10);
  assert.equal(store.grants.size, 1);
});

test("claiming twice with the same uid does not double the bonus", async () => {
  const store = createStore();
  await registerAndClaim(store, "uid_1", "google-sub-A");
  const again = await claimStarterCredits({ uid: "uid_1", googleSub: "google-sub-A" }, store);
  assert.equal(again.granted, false);
  assert.equal(credits(store, "uid_1"), 10);
});

test("repeated delete + re-registration with the same Google account never grants another bonus", async () => {
  const store = createStore();
  await registerAndClaim(store, "uid_1", "google-sub-A");

  for (const uid of ["uid_2", "uid_3", "uid_4"]) {
    // Account deletion removes users/{uid}, but never the starter grant ledger.
    for (const k of [...store.users.keys()]) store.users.delete(k);
    const res = await registerAndClaim(store, uid, "google-sub-A");
    assert.deepEqual(res, { granted: false, credits: 0, reason: "already_granted_to_identity" });
    assert.equal(credits(store, uid), 0, "new account must exist and work without bonus");
  }
  assert.equal(store.grants.size, 1);
  assert.equal(store.grants.get(hashGoogleIdentity("google-sub-A")).firstUid, "uid_1");
});

test("a different Google account still gets its own bonus", async () => {
  const store = createStore();
  await registerAndClaim(store, "uid_1", "google-sub-A");
  const res = await registerAndClaim(store, "uid_9", "google-sub-B");
  assert.equal(res.granted, true);
  assert.equal(credits(store, "uid_9"), 10);
});

test("no Google identity or missing profile grants nothing", async () => {
  const store = createStore();
  store.users.set("uid_x", { credits: 0, pending: true });
  assert.equal((await claimStarterCredits({ uid: "uid_x", googleSub: null }, store)).reason, "no_google_identity");
  assert.equal(credits(store, "uid_x"), 0);
  assert.equal(store.users.get("uid_x").pending, false);
  assert.equal((await claimStarterCredits({ uid: "missing", googleSub: "s" }, store)).reason, "profile_missing");
  assert.equal(store.grants.size, 0);
});

test("google sub is read only from verified token claims and stored hashed", () => {
  assert.equal(googleSubFromToken({ firebase: { identities: { "google.com": ["1234567890"] } } }), "1234567890");
  assert.equal(googleSubFromToken({ firebase: { identities: { email: ["a@b.sk"] } } }), null);
  assert.equal(googleSubFromToken({}), null);
  assert.equal(googleSubFromToken(undefined), null);
  assert.equal(googleSubFromToken({ firebase: { identities: { "google.com": ["bad sub/../"] } } }), null);
  const h = hashGoogleIdentity("1234567890");
  assert.match(h, /^[0-9a-f]{64}$/);
  assert.ok(!h.includes("1234567890"));
});

test("transient failure keeps the claim pending; the next attempt grants exactly once", async () => {
  const store = createStore();
  store.users.set("uid_1", { credits: 0, pending: true });
  store.failNextCommits = 1;
  await assert.rejects(claimStarterCredits({ uid: "uid_1", googleSub: "sub-T" }, store), /transient/);
  assert.deepEqual(store.users.get("uid_1"), { credits: 0, pending: true }, "failure must not look like success");
  assert.equal(store.grants.size, 0, "failed attempt must not consume the identity");

  const retry = await claimStarterCredits({ uid: "uid_1", googleSub: "sub-T" }, store);
  assert.deepEqual(retry, { granted: true, credits: 10, reason: "granted" });

  for (let i = 0; i < 3; i++) {
    const again = await claimStarterCredits({ uid: "uid_1", googleSub: "sub-T" }, store);
    assert.deepEqual(again, { granted: false, credits: 10, reason: "not_pending" });
  }
  assert.equal(credits(store, "uid_1"), 10);
  assert.equal(store.grants.size, 1);
});

test("legacy profile without the pending marker never receives a bonus", async () => {
  const store = createStore();
  store.users.set("legacy", { credits: 10, pending: false });
  const res = await claimStarterCredits({ uid: "legacy", googleSub: "sub-L" }, store);
  assert.deepEqual(res, { granted: false, credits: 10, reason: "not_pending" });
  assert.equal(store.grants.size, 0);
});
