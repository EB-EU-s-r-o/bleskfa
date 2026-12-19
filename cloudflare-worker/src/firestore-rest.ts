import type { StarterStore, StarterGrantRecord } from "../../functions/src/starter.ts";
import type { BillingStore, TokenRecord } from "../../functions/src/verifier.ts";
import type { AccessTokenProvider } from "./google-auth.ts";

/**
 * Firestore REST client with server-side (IAM) access, mirroring the Admin SDK transactions
 * used in functions/src/index.ts. Security rules do not apply to this access path.
 */

type Fields = Record<string, FirestoreValue>;
type FirestoreValue =
  | { nullValue: null }
  | { booleanValue: boolean }
  | { integerValue: string }
  | { doubleValue: number }
  | { stringValue: string }
  | { timestampValue: string }
  | { mapValue: { fields?: Fields } }
  | { arrayValue: { values?: FirestoreValue[] } };

export type PlainValue = null | boolean | number | string | PlainValue[] | { [k: string]: PlainValue };

export function encodeValue(v: PlainValue): FirestoreValue {
  if (v === null) return { nullValue: null };
  if (typeof v === "boolean") return { booleanValue: v };
  if (typeof v === "number") return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === "string") return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(encodeValue) } };
  return { mapValue: { fields: encodeFields(v) } };
}

export function encodeFields(obj: Record<string, PlainValue>): Fields {
  const out: Fields = {};
  for (const [k, v] of Object.entries(obj)) out[k] = encodeValue(v);
  return out;
}

export function decodeValue(v: FirestoreValue): PlainValue {
  if ("nullValue" in v) return null;
  if ("booleanValue" in v) return v.booleanValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return v.doubleValue;
  if ("stringValue" in v) return v.stringValue;
  if ("timestampValue" in v) return v.timestampValue;
  if ("arrayValue" in v) return (v.arrayValue.values ?? []).map(decodeValue);
  return decodeFields(v.mapValue.fields ?? {});
}

export function decodeFields(fields: Fields): Record<string, PlainValue> {
  const out: Record<string, PlainValue> = {};
  for (const [k, v] of Object.entries(fields)) out[k] = decodeValue(v);
  return out;
}

export interface FirestoreRestConfig {
  /** e.g. https://firestore.googleapis.com or http://127.0.0.1:8085 (emulator) */
  baseUrl: string;
  projectId: string;
  databaseId: string;
  accessToken: AccessTokenProvider;
  fetchImpl?: typeof fetch;
  maxAttempts?: number;
}

interface PendingWrite {
  path: string;
  /** null = full overwrite of the document */
  mask: string[] | null;
  fields: Record<string, PlainValue>;
  mustExist: boolean;
  touchUpdatedAt: boolean;
  touchCreatedAt: boolean;
}

export class TransactionContention extends Error {}

export class FirestoreRest {
  private readonly cfg: FirestoreRestConfig;
  private readonly dbPath: string;
  private readonly fetchImpl: typeof fetch;

  constructor(cfg: FirestoreRestConfig) {
    this.cfg = cfg;
    this.dbPath = `projects/${cfg.projectId}/databases/${cfg.databaseId}`;
    this.fetchImpl = cfg.fetchImpl ?? ((input, init) => fetch(input, init));
  }

  private url(suffix: string): string {
    return `${this.cfg.baseUrl}/v1/${this.dbPath}/documents${suffix}`;
  }

  private async call(url: string, init: RequestInit): Promise<Response> {
    const token = await this.cfg.accessToken();
    return this.fetchImpl(url, {
      ...init,
      headers: { ...(init.headers ?? {}), authorization: `Bearer ${token}`, "content-type": "application/json" },
    });
  }

  /** Runs fn in a read-write transaction; reads see a consistent snapshot, writes commit atomically. */
  async runTransaction<T>(
    fn: (tx: {
      get(path: string): Promise<Record<string, PlainValue> | null>;
      set(path: string, fields: Record<string, PlainValue>, opts?: { createdAt?: boolean }): void;
      update(path: string, fields: Record<string, PlainValue>, deleteFields?: string[]): void;
    }) => Promise<T>
  ): Promise<T> {
    const attempts = this.cfg.maxAttempts ?? 5;
    let lastError: unknown;
    for (let attempt = 0; attempt < attempts; attempt++) {
      const begin = await this.call(this.url(":beginTransaction"), { method: "POST", body: "{}" });
      if (!begin.ok) throw new Error(`beginTransaction failed (${begin.status}).`);
      const { transaction } = (await begin.json()) as { transaction: string };
      const writes: PendingWrite[] = [];
      try {
        const result = await fn({
          get: async (path) => {
            // batchGet (as the official SDKs do) - reads inside the transaction and reports missing docs.
            const res = await this.call(this.url(":batchGet"), {
              method: "POST",
              body: JSON.stringify({ documents: [`${this.dbPath}/documents/${path}`], transaction }),
            });
            if (!res.ok) throw new Error(`get ${path} failed (${res.status}).`);
            const results = (await res.json()) as Array<{ found?: { fields?: Fields }; missing?: string }>;
            const found = results.find((r) => r.found)?.found;
            return found ? decodeFields(found.fields ?? {}) : null;
          },
          set: (path, fields, opts) =>
            writes.push({ path, mask: null, fields, mustExist: false, touchUpdatedAt: true, touchCreatedAt: opts?.createdAt ?? false }),
          update: (path, fields, deleteFields = []) =>
            writes.push({
              path,
              mask: [...Object.keys(fields), ...deleteFields],
              fields,
              mustExist: true,
              touchUpdatedAt: true,
              touchCreatedAt: false,
            }),
        });
        const commit = await this.call(this.url(":commit"), {
          method: "POST",
          body: JSON.stringify({ transaction, writes: writes.map((w) => this.toWrite(w)) }),
        });
        if (commit.ok) return result;
        if (commit.status === 409 || commit.status === 400 || commit.status === 503) {
          // ABORTED / contention or invalid (expired) transaction: retry with a fresh snapshot.
          lastError = new TransactionContention(`commit failed (${commit.status}).`);
          continue;
        }
        throw new Error(`commit failed (${commit.status}).`);
      } catch (err) {
        await this.call(this.url(":rollback"), { method: "POST", body: JSON.stringify({ transaction }) }).catch(() => {});
        throw err;
      }
    }
    throw lastError ?? new TransactionContention("Transaction did not commit.");
  }

  private toWrite(w: PendingWrite): Record<string, unknown> {
    const name = `${this.dbPath}/documents/${w.path}`;
    const write: Record<string, unknown> = { update: { name, fields: encodeFields(w.fields) } };
    if (w.mask) write.updateMask = { fieldPaths: w.mask.map((f) => (/^[A-Za-z_][A-Za-z0-9_]*$/.test(f) ? f : `\`${f}\``)) };
    if (w.mustExist) write.currentDocument = { exists: true };
    const transforms: Array<Record<string, string>> = [];
    if (w.touchUpdatedAt) transforms.push({ fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" });
    if (w.touchCreatedAt) transforms.push({ fieldPath: "createdAt", setToServerValue: "REQUEST_TIME" });
    if (transforms.length) write.updateTransforms = transforms;
    return write;
  }
}

/** Same semantics as firestoreStarterStore in functions/src/index.ts. */
export function createStarterStore(db: FirestoreRest): StarterStore {
  return {
    runInTransaction: (fn) =>
      db.runTransaction(async (tx) => {
        const deferred: Array<() => void> = [];
        const result = await fn({
          async getGrant(identityHash) {
            const doc = await tx.get(`starterGrants/${identityHash}`);
            return doc ? (doc as unknown as StarterGrantRecord) : null;
          },
          setGrant(identityHash, record) {
            deferred.push(() =>
              // createdAt = server REQUEST_TIME (grant time).
              tx.set(`starterGrants/${identityHash}`, { ...record }, { createdAt: true })
            );
          },
          async getUserProfile(uid) {
            const doc = await tx.get(`users/${uid}`);
            if (!doc) return null;
            return { credits: Number(doc.credits ?? 0), pending: doc.starterClaimPending === true };
          },
          settleClaim(uid, credits) {
            deferred.push(() => tx.update(`users/${uid}`, { credits }, ["starterClaimPending"]));
          },
        });
        deferred.forEach((w) => w());
        return result;
      }),
  };
}

/** Same semantics as firestoreBillingStore in functions/src/index.ts (no starter bonus on implicit create). */
export function createBillingStore(db: FirestoreRest): BillingStore {
  return {
    runInTransaction: (fn) =>
      db.runTransaction(async (tx) => {
        const deferred: Array<() => void> = [];
        const userCache = new Map<string, Record<string, PlainValue> | null>();
        const readUser = async (uid: string) => {
          if (!userCache.has(uid)) userCache.set(uid, await tx.get(`users/${uid}`));
          return userCache.get(uid) ?? null;
        };
        const newProfile = (uid: string, credits: number, isSubscribed: boolean, expiry: number | null) => ({
          userId: uid,
          credits,
          isSubscribed,
          subscriptionExpiryMillis: expiry,
          totalInvoiced: 0,
          totalInvoicedCents: 0,
          invoiceCount: 0,
          activeReservationId: null,
        });
        const result = await fn({
          async getToken(tokenHash) {
            const doc = await tx.get(`billingTokens/${tokenHash}`);
            return doc ? (doc as unknown as TokenRecord) : null;
          },
          setToken(tokenHash, record) {
            deferred.push(() => tx.set(`billingTokens/${tokenHash}`, record as unknown as Record<string, PlainValue>));
          },
          async grantInAppCredits(uid, creditsDelta) {
            const user = await readUser(uid);
            if (!user) {
              const credits = Math.max(0, creditsDelta);
              userCache.set(uid, newProfile(uid, credits, false, null));
              deferred.push(() => tx.set(`users/${uid}`, newProfile(uid, credits, false, null), { createdAt: true }));
            } else {
              const credits = Math.max(0, Number(user.credits ?? 0) + creditsDelta);
              user.credits = credits;
              deferred.push(() => tx.update(`users/${uid}`, { credits }));
            }
          },
          async setUserSubscription(uid, isSubscribed, expiryMillis) {
            const user = await readUser(uid);
            if (!user) {
              userCache.set(uid, newProfile(uid, 0, isSubscribed, expiryMillis));
              deferred.push(() => tx.set(`users/${uid}`, newProfile(uid, 0, isSubscribed, expiryMillis), { createdAt: true }));
            } else {
              deferred.push(() => tx.update(`users/${uid}`, { isSubscribed, subscriptionExpiryMillis: expiryMillis }));
            }
          },
        });
        deferred.forEach((w) => w());
        return result;
      }),
  };
}
