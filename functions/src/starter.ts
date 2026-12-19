import { createHash } from "node:crypto";

/** One-time starter bonus per real person (Google account), not per Firebase uid. */
export const STARTER_CREDITS = 10;

export type StarterClaimReason =
  | "granted"
  | "already_granted_to_identity"
  | "no_google_identity"
  | "profile_missing"
  | "not_pending";

export interface StarterClaimResult {
  granted: boolean;
  credits: number;
  reason: StarterClaimReason;
}

export interface StarterGrantRecord {
  provider: "google.com";
  firstUid: string;
  creditsGranted: number;
}

export interface StarterTransaction {
  getGrant(identityHash: string): Promise<StarterGrantRecord | null>;
  setGrant(identityHash: string, record: StarterGrantRecord): void;
  /**
   * Returns the profile's credits and whether a starter claim is still pending
   * (`starterClaimPending == true`, set only when the profile was created), or null
   * when users/{uid} does not exist.
   */
  getUserProfile(uid: string): Promise<{ credits: number; pending: boolean } | null>;
  /** Settles the claim: removes `starterClaimPending` and stores the resulting credits. */
  settleClaim(uid: string, credits: number): void;
}

export interface StarterStore {
  runInTransaction<T>(fn: (tx: StarterTransaction) => Promise<T>): Promise<T>;
}

/**
 * Stable, non-reversible key for a Google account. The raw `sub` is never stored.
 * The key survives account deletion on purpose: it is the only record that the
 * person already received the starter bonus.
 */
export function hashGoogleIdentity(googleSub: string): string {
  return createHash("sha256").update(`blesk-starter-v1:google.com:${googleSub}`, "utf8").digest("hex");
}

/**
 * Reads the Google `sub` from verified Firebase ID token claims
 * (`firebase.identities["google.com"][0]`). Never trust a client-supplied value.
 */
export function googleSubFromToken(token: unknown): string | null {
  const identities = (token as { firebase?: { identities?: Record<string, unknown> } } | undefined)
    ?.firebase?.identities;
  const google = identities?.["google.com"];
  if (!Array.isArray(google)) return null;
  const sub = google[0];
  return typeof sub === "string" && /^[0-9A-Za-z_-]{1,255}$/.test(sub) ? sub : null;
}

export async function claimStarterCredits(
  input: { uid: string; googleSub: string | null },
  store: StarterStore
): Promise<StarterClaimResult> {
  return store.runInTransaction(async (tx) => {
    const profile = await tx.getUserProfile(input.uid);
    if (profile === null) {
      return { granted: false, credits: 0, reason: "profile_missing" };
    }
    const current = profile.credits;
    // Idempotent: a settled claim (or a legacy profile without the marker) never grants again.
    if (!profile.pending) {
      return { granted: false, credits: current, reason: "not_pending" };
    }
    if (!input.googleSub) {
      // Final outcome: retrying cannot produce a Google identity.
      tx.settleClaim(input.uid, current);
      return { granted: false, credits: current, reason: "no_google_identity" };
    }
    const identityHash = hashGoogleIdentity(input.googleSub);
    const existing = await tx.getGrant(identityHash);
    if (existing) {
      tx.settleClaim(input.uid, current);
      return { granted: false, credits: current, reason: "already_granted_to_identity" };
    }
    const next = current + STARTER_CREDITS;
    tx.setGrant(identityHash, { provider: "google.com", firstUid: input.uid, creditsGranted: STARTER_CREDITS });
    tx.settleClaim(input.uid, next);
    return { granted: true, credits: next, reason: "granted" };
  });
}
