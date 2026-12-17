const path = require("node:path");
const { createRequire } = require("node:module");
const functionsRequire = createRequire(path.join(__dirname, "functions", "package.json"));
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = functionsRequire("@firebase/rules-unit-testing");
functionsRequire("firebase/compat/firestore");
const { FieldValue } = functionsRequire("firebase/compat/app").default.firestore;
const { test, before, after, beforeEach, afterEach } = require("node:test");
const fs = require("node:fs");

let testEnv;
const PROJECT_ID = "demo-no-project";
const LOCAL_HOSTS = new Set(["127.0.0.1", "localhost"]);
const ALICE_UID = "alice_szco_01";
const BOB_UID = "bob_szco_02";
const TEST_OWNED_UIDS = [ALICE_UID, BOB_UID];

// Single source of emulator endpoints: firebase.json (the Android EmulatorEndpoints reads the same file).
function resolveLocalEmulators(config) {
  const service = (name) => {
    const svc = config && config.emulators && config.emulators[name];
    if (!svc || typeof svc.host !== "string" || !Number.isInteger(svc.port)) {
      throw new Error(`firebase.json has no valid ${name} host/port.`);
    }
    if (!LOCAL_HOSTS.has(svc.host)) {
      throw new Error(`${name} emulator host must be local, was '${svc.host}'.`);
    }
    if (svc.port < 1 || svc.port > 65535) {
      throw new Error(`${name} emulator port out of range: ${svc.port}`);
    }
    return { host: svc.host, port: svc.port };
  };
  const firestore = service("firestore");
  const auth = service("auth");
  if (firestore.port === auth.port) {
    throw new Error("Firestore and Auth emulators must use different ports.");
  }
  return { firestore, auth };
}

// Rejects conflicting environment overrides and non-demo project IDs before any SDK is created.
function assertDemoEmulatorEnvironment(env, emulators) {
  for (const name of ["GCP_PROJECT", "GCLOUD_PROJECT", "GOOGLE_CLOUD_PROJECT"]) {
    if (env[name] && env[name] !== PROJECT_ID) {
      throw new Error(`${name} must be ${PROJECT_ID}; refusing non-demo Firebase tests.`);
    }
  }
  const firestoreAddr = `${emulators.firestore.host}:${emulators.firestore.port}`;
  if (env.FIRESTORE_EMULATOR_HOST && env.FIRESTORE_EMULATOR_HOST !== firestoreAddr) {
    throw new Error(`FIRESTORE_EMULATOR_HOST must be ${firestoreAddr}; refusing non-local tests.`);
  }
  const authAddr = `${emulators.auth.host}:${emulators.auth.port}`;
  if (env.FIREBASE_AUTH_EMULATOR_HOST && env.FIREBASE_AUTH_EMULATOR_HOST !== authAddr) {
    throw new Error(`FIREBASE_AUTH_EMULATOR_HOST must be ${authAddr}; refusing non-local tests.`);
  }
}

const EMULATORS = resolveLocalEmulators(
  JSON.parse(fs.readFileSync(path.join(__dirname, "firebase.json"), "utf8"))
);
assertDemoEmulatorEnvironment(process.env, EMULATORS);
const EMULATOR_HOST = EMULATORS.firestore.host;
const EMULATOR_PORT = EMULATORS.firestore.port;

function starterUserDoc(uid) {
  return {
    userId: uid,
    credits: 0,
    isSubscribed: false,
    totalInvoiced: 0,
    totalInvoicedCents: 0,
    invoiceCount: 0,
    activeReservationId: null,
    createdAt: new Date(Date.now() - 1000),
    updatedAt: new Date(Date.now() - 1000),
  };
}

function validInvoiceDoc(uid) {
  return {
    userId: uid,
    supplierName: "Tesco Stores SR, a.s.",
    ico: "31322571",
    dic: "2020301142",
    issueDate: "2026-11-16",
    dueDate: "2026-11-30",
    isPaid: false,
    currency: "EUR",
    totalAmount: 45.9,
    totalAmountCents: 4590,
    vatAmount: 6.93,
    vatAmountCents: 693,
    vatRate: 20.0,
    category: "Kancelária",
    description: "Kancelárske potreby",
    createdAt: new Date(Date.now() - 1000),
    updatedAt: new Date(Date.now() - 1000),
  };
}

before(async () => {
  const rules = fs.readFileSync(path.join(__dirname, "firestore.rules"), "utf8");
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules,
      host: EMULATOR_HOST,
      port: EMULATOR_PORT,
    },
  });
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

// Removes only data owned by this file's fixed test UIDs (profiles, their invoices and
// billingTokens records whose ownerUid is a test UID). Never a global collection clear.
async function clearTestOwnedData() {
  if (!testEnv) return;
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    for (const uid of TEST_OWNED_UIDS) {
      const invoices = await db.collection("users").doc(uid).collection("invoices").get();
      await Promise.all(invoices.docs.map((doc) => doc.ref.delete()));
      await db.collection("users").doc(uid).delete();
    }
    const tokens = await db
      .collection("billingTokens")
      .where("ownerUid", "in", TEST_OWNED_UIDS)
      .get();
    await Promise.all(tokens.docs.map((doc) => doc.ref.delete()));
  });
}

// Before AND after each test, so a failing test cannot leak records into the next one.
beforeEach(clearTestOwnedData);
afterEach(clearTestOwnedData);

test("Unauthenticated user: denied read and write on users and invoices", async () => {
  const unauthDb = testEnv.unauthenticatedContext().firestore();
  await assertFails(unauthDb.collection("users").doc(ALICE_UID).get());
  await assertFails(
    unauthDb.collection("users").doc(ALICE_UID).set(starterUserDoc(ALICE_UID))
  );
  await assertFails(unauthDb.collection("users").doc(ALICE_UID).delete());
  await assertFails(
    unauthDb.collection("users").doc(ALICE_UID).collection("invoices").get()
  );
  await assertFails(
    unauthDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("invoices")
      .doc("inv-1")
      .set(validInvoiceDoc(ALICE_UID))
  );
});

// Simulates claimStarterCredits (Admin SDK bypasses rules) after the client created a 0-credit profile.
async function serverGrantStarterCredits(uid) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().collection("users").doc(uid).update({ credits: 10, starterClaimPending: FieldValue.delete() });
    await context.firestore().collection("starterGrants").doc(`hash-${uid}`).set({ provider: "google.com", firstUid: uid, creditsGranted: 10 });
  });
}

test("Starter claim marker: client may only open it on create and can never settle or reopen it", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const ref = aliceDb.collection("users").doc(ALICE_UID);
  await assertFails(ref.set({ ...starterUserDoc(ALICE_UID), starterClaimPending: false }));
  await assertFails(ref.set({ ...starterUserDoc(ALICE_UID), starterClaimPending: "yes" }));
  await assertSucceeds(ref.set({ ...starterUserDoc(ALICE_UID), starterClaimPending: true }));
  // Client cannot settle the claim itself (with or without minting credits).
  await assertFails(ref.update({ starterClaimPending: FieldValue.delete(), updatedAt: new Date(Date.now() - 500) }));
  await assertFails(ref.update({ starterClaimPending: false, updatedAt: new Date(Date.now() - 500) }));
  await assertFails(ref.update({ starterClaimPending: FieldValue.delete(), credits: 10, updatedAt: new Date(Date.now() - 500) }));
  // Normal aggregate updates still work while the claim is pending.
  await assertSucceeds(ref.update({ invoiceCount: 0, updatedAt: new Date(Date.now() - 500) }));
  // After the server settles it, the client cannot reopen it.
  await serverGrantStarterCredits(ALICE_UID);
  await assertFails(ref.update({ starterClaimPending: true, updatedAt: new Date(Date.now() - 500) }));
});

test("User profile create: owner may create only a 0-credit profile; starter bonus is server-only", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).set({ ...starterUserDoc(ALICE_UID), credits: 10 }));
  await assertFails(aliceDb.collection("users").doc(ALICE_UID).set({ ...starterUserDoc(ALICE_UID), credits: 1 }));
});

test("Starter grant ledger is invisible and immutable for clients, also across delete + re-registration", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const aliceRef = aliceDb.collection("users").doc(ALICE_UID);
  await assertSucceeds(aliceRef.set(starterUserDoc(ALICE_UID)));
  await serverGrantStarterCredits(ALICE_UID);

  const ledger = aliceDb.collection("starterGrants").doc(`hash-${ALICE_UID}`);
  await assertFails(ledger.get());
  await assertFails(ledger.delete());
  await assertFails(aliceDb.collection("starterGrants").doc("forged").set({ provider: "google.com", firstUid: ALICE_UID }));

  // Account deletion: profile goes away, ledger stays.
  await assertSucceeds(aliceRef.delete());
  // Same person signs in again with a new uid: may only create a 0-credit profile.
  const reborn = testEnv.authenticatedContext("alice-reborn-uid").firestore();
  await assertFails(reborn.collection("users").doc("alice-reborn-uid").set({ ...starterUserDoc("alice-reborn-uid"), credits: 10 }));
  await assertSucceeds(reborn.collection("users").doc("alice-reborn-uid").set(starterUserDoc("alice-reborn-uid")));
  await assertFails(
    reborn.collection("users").doc("alice-reborn-uid").update({ credits: 10, updatedAt: new Date(Date.now() - 500) })
  );
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const snap = await context.firestore().collection("starterGrants").doc(`hash-${ALICE_UID}`).get();
    require("node:assert/strict").equal(snap.exists, true);
  });
});

test("User profile create: owner gets a 0-credit profile and cannot self-grant subscription", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const aliceRef = aliceDb.collection("users").doc(ALICE_UID);
  await assertSucceeds(
    aliceRef.set(starterUserDoc(ALICE_UID))
  );
  await assertSucceeds(aliceRef.get());
  await assertFails(aliceDb.collection("users").get());

  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  await assertFails(bobDb.collection("users").doc(ALICE_UID).get());
  await assertFails(
    bobDb.collection("users").doc(BOB_UID).set(starterUserDoc(ALICE_UID))
  );
  await assertFails(
    bobDb
      .collection("users")
      .doc(BOB_UID)
      .set({ ...starterUserDoc(BOB_UID), isSubscribed: true })
  );
  await assertFails(
    bobDb
      .collection("users")
      .doc(BOB_UID)
      .set({ ...starterUserDoc(BOB_UID), credits: 999 })
  );
  await assertFails(
    bobDb
      .collection("users")
      .doc(BOB_UID)
      .set({ ...starterUserDoc(BOB_UID), ghostAdmin: true })
  );
});

test("Organization ownership is unsupported and cannot grant access", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  await assertFails(aliceDb.collection("organizations").doc("org-1").get());
  await assertFails(
    aliceDb
      .collection("organizations")
      .doc("org-1")
      .set({ ownerUid: ALICE_UID, memberUids: [ALICE_UID] })
  );
  await assertFails(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .set({ ...starterUserDoc(ALICE_UID), organizationId: "org-1" })
  );
});

test("User credit transitions: reserve (-1), commit, rollback (+1) succeed; arbitrary top-up fails", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const userRef = aliceDb.collection("users").doc(ALICE_UID);
  await assertSucceeds(userRef.set(starterUserDoc(ALICE_UID)));
  await serverGrantStarterCredits(ALICE_UID);

  // Arbitrary credit minting fails
  await assertFails(
    userRef.update({ credits: 100, updatedAt: new Date(Date.now() - 500) })
  );

  // Reserve 1 credit
  await assertSucceeds(
    userRef.update({
      credits: 9,
      activeReservationId: "res-abc-123",
      updatedAt: new Date(Date.now() - 400),
    })
  );

  // Cannot reserve a second time while reservation active
  await assertFails(
    userRef.update({
      credits: 8,
      activeReservationId: "res-abc-999",
      updatedAt: new Date(Date.now() - 300),
    })
  );

  // Rollback restores 1 credit and clears reservation
  await assertSucceeds(
    userRef.update({
      credits: 10,
      activeReservationId: null,
      updatedAt: new Date(Date.now() - 200),
    })
  );

  // Cannot rollback twice
  await assertFails(
    userRef.update({
      credits: 11,
      activeReservationId: null,
      updatedAt: new Date(Date.now() - 100),
    })
  );

  // Forged rollback adding +5 credits even while a valid reservation is active must fail
  await assertSucceeds(
    userRef.update({
      credits: 9,
      activeReservationId: "res-forged-check",
      updatedAt: new Date(Date.now() - 50),
    })
  );
  await assertFails(
    userRef.update({
      credits: 14,
      activeReservationId: null,
      updatedAt: new Date(Date.now() - 10),
    })
  );
  await assertFails(
    userRef.update({
      credits: 10,
      activeReservationId: null,
      isSubscribed: true,
      updatedAt: new Date(Date.now() - 10),
    })
  );
});

test("Clients cannot grant, revoke, or attach subscription state", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const userRef = aliceDb.collection("users").doc(ALICE_UID);
  await assertSucceeds(userRef.set(starterUserDoc(ALICE_UID)));

  await assertFails(
    userRef.update({
      isSubscribed: true,
      updatedAt: new Date(Date.now() - 500),
    })
  );
  await assertFails(
    userRef.update({
      subscriptionExpiresAt: new Date(Date.now() + 60_000),
      updatedAt: new Date(Date.now() - 400),
    })
  );

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context
      .firestore()
      .collection("users")
      .doc(ALICE_UID)
      .set({ ...starterUserDoc(ALICE_UID), isSubscribed: true });
  });
  await assertSucceeds(userRef.get());
  await assertFails(
    userRef.update({
      isSubscribed: false,
      updatedAt: new Date(Date.now() - 300),
    })
  );
});

test("Server-only billingTokens collection: clients cannot read, forge, or replay token records", async () => {
  const unauthDb = testEnv.unauthenticatedContext().firestore();
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const tokenDocId = "a".repeat(64);
  const forgedRecord = {
    tokenHash: tokenDocId,
    ownerUid: ALICE_UID,
    productId: "blesk_credits_100",
    productType: "INAPP",
    packageName: "sk.bizagent.bleskovafaktura",
    status: "CREDITED",
    creditsGranted: 100,
  };

  await assertFails(unauthDb.collection("billingTokens").doc(tokenDocId).get());
  await assertFails(aliceDb.collection("billingTokens").doc(tokenDocId).get());
  await assertFails(aliceDb.collection("billingTokens").doc(tokenDocId).set(forgedRecord));
  await assertFails(aliceDb.collection("billingTokens").doc(tokenDocId).delete());
});

test("Cross-user isolation: Bob cannot read, list, update, or delete Alice invoices", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  await assertSucceeds(
    aliceDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("invoices")
      .doc("inv-alice-1")
      .set(validInvoiceDoc(ALICE_UID))
  );

  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  await assertFails(
    bobDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("invoices")
      .doc("inv-alice-1")
      .get()
  );
  await assertFails(
    bobDb.collection("users").doc(ALICE_UID).collection("invoices").get()
  );
  await assertFails(
    bobDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("invoices")
      .doc("inv-alice-1")
      .update({ supplierName: "Hacked", updatedAt: new Date(Date.now() - 500) })
  );
  await assertFails(
    bobDb
      .collection("users")
      .doc(ALICE_UID)
      .collection("invoices")
      .doc("inv-alice-1")
      .delete()
  );
});

test("Invoice validation: rejects negative totalAmount, unknown category, and ghost fields; allows owner update", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const invRef = aliceDb
    .collection("users")
    .doc(ALICE_UID)
    .collection("invoices")
    .doc("inv-valid-1");

  await assertFails(
    invRef.set({ ...validInvoiceDoc(ALICE_UID), totalAmount: -5, totalAmountCents: -500 })
  );
  await assertFails(
    invRef.set({ ...validInvoiceDoc(ALICE_UID), category: "UnknownCat" })
  );
  await assertFails(
    invRef.set({ ...validInvoiceDoc(ALICE_UID), extraGhost: "nope" })
  );
  await assertFails(
    invRef.set({ ...validInvoiceDoc(BOB_UID) })
  );

  await assertSucceeds(invRef.set(validInvoiceDoc(ALICE_UID)));
  await assertSucceeds(
    invRef.update({
      supplierName: "Tesco SK",
      isPaid: true,
      updatedAt: new Date(Date.now() - 100),
    })
  );
  await assertSucceeds(invRef.delete());
});

test("Profile and invoice deletion is owner-only", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  const aliceProfile = aliceDb.collection("users").doc(ALICE_UID);
  const aliceInvoice = aliceProfile.collection("invoices").doc("inv-delete-1");
  await assertSucceeds(aliceProfile.set(starterUserDoc(ALICE_UID)));
  await assertSucceeds(aliceInvoice.set(validInvoiceDoc(ALICE_UID)));

  const bobDb = testEnv.authenticatedContext(BOB_UID).firestore();
  const bobInvoice = bobDb
    .collection("users")
    .doc(ALICE_UID)
    .collection("invoices")
    .doc("inv-delete-1");
  await assertFails(bobInvoice.delete());
  await assertFails(bobDb.collection("users").doc(ALICE_UID).delete());
  await assertFails(
    testEnv.unauthenticatedContext()
      .firestore()
      .collection("users")
      .doc(ALICE_UID)
      .collection("invoices")
      .doc("inv-delete-1")
      .delete()
  );

  await assertSucceeds(aliceInvoice.delete());
  await assertSucceeds(aliceProfile.delete());
});

const nodeAssert = require("node:assert/strict");
const DEMO_FIREBASE_JSON = { emulators: { firestore: { host: "127.0.0.1", port: 8085 }, auth: { host: "127.0.0.1", port: 9099 } } };

test("Emulator endpoints are read from firebase.json and match the Android test endpoints", () => {
  nodeAssert.equal(EMULATOR_HOST, "127.0.0.1");
  nodeAssert.equal(EMULATOR_PORT, 8085);
  nodeAssert.deepEqual(resolveLocalEmulators(DEMO_FIREBASE_JSON).auth, { host: "127.0.0.1", port: 9099 });
});

test("Endpoint policy rejects missing, external and conflicting emulator configuration", () => {
  nodeAssert.throws(() => resolveLocalEmulators({ emulators: { auth: { host: "127.0.0.1", port: 9099 } } }), /no valid firestore/);
  nodeAssert.throws(
    () => resolveLocalEmulators({ emulators: { firestore: { host: "firestore.googleapis.com", port: 8085 }, auth: { host: "127.0.0.1", port: 9099 } } }),
    /must be local/
  );
  nodeAssert.throws(
    () => resolveLocalEmulators({ emulators: { firestore: { host: "127.0.0.1", port: 9099 }, auth: { host: "127.0.0.1", port: 9099 } } }),
    /different ports/
  );
});

test("Environment overrides that point elsewhere or to another project are rejected", () => {
  const emulators = resolveLocalEmulators(DEMO_FIREBASE_JSON);
  nodeAssert.throws(() => assertDemoEmulatorEnvironment({ FIRESTORE_EMULATOR_HOST: "127.0.0.1:9999" }, emulators), /FIRESTORE_EMULATOR_HOST must be/);
  nodeAssert.throws(() => assertDemoEmulatorEnvironment({ FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9100" }, emulators), /FIREBASE_AUTH_EMULATOR_HOST must be/);
  nodeAssert.throws(() => assertDemoEmulatorEnvironment({ GOOGLE_CLOUD_PROJECT: "gen-lang-client-0115180408" }, emulators), /must be demo-no-project/);
  nodeAssert.doesNotThrow(() =>
    assertDemoEmulatorEnvironment({ FIRESTORE_EMULATOR_HOST: "127.0.0.1:8085", FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9099", GCLOUD_PROJECT: "demo-no-project" }, emulators)
  );
});

test("Unscoped collection-group query over invoices is denied; the owner's scoped list is allowed", async () => {
  const aliceDb = testEnv.authenticatedContext(ALICE_UID).firestore();
  await assertSucceeds(aliceDb.collection("users").doc(ALICE_UID).set(starterUserDoc(ALICE_UID)));
  await assertSucceeds(
    aliceDb.collection("users").doc(ALICE_UID).collection("invoices").doc("inv-scope-1").set(validInvoiceDoc(ALICE_UID))
  );
  await assertFails(aliceDb.collectionGroup("invoices").get());
  await assertFails(testEnv.authenticatedContext(BOB_UID).firestore().collectionGroup("invoices").get());
  await assertSucceeds(aliceDb.collection("users").doc(ALICE_UID).collection("invoices").get());
});
