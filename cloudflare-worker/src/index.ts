import { claimStarterCredits, googleSubFromToken } from "../../functions/src/starter.ts";
import {
  FIRESTORE_DATABASE_ID,
  VerificationError,
  processPlayRtdnNotification,
  verifyAndGrantPlayPurchase,
  type PlayRtdnNotification,
} from "../../functions/src/verifier.ts";
import { createBillingStore, createStarterStore, FirestoreRest } from "./firestore-rest.ts";
import { createServiceAccountTokenProvider, parseServiceAccount, type AccessTokenProvider } from "./google-auth.ts";
import {
  AuthError,
  fetchJwksWithCache,
  verifyAppCheckToken,
  verifyFirebaseIdToken,
  verifyPubSubPushToken,
  type JwksFetcher,
} from "./jwt.ts";
import { createPlayClient } from "./play-rest.ts";

export interface Env {
  FIREBASE_PROJECT_ID: string;
  FIREBASE_PROJECT_NUMBER: string;
  FIRESTORE_DATABASE_ID: string;
  RTDN_AUDIENCE: string;
  RTDN_SERVICE_ACCOUNT_EMAIL: string;
  GOOGLE_SERVICE_ACCOUNT_JSON?: string;
}

/** Everything external is injectable so tests can run against the Firestore emulator and fake keys. */
export interface Deps {
  fetchJwks: JwksFetcher;
  accessToken: AccessTokenProvider;
  firestoreBaseUrl: string;
  fetchImpl?: typeof fetch;
  nowSeconds?: () => number;
}

type CallableStatus =
  | "INVALID_ARGUMENT"
  | "FAILED_PRECONDITION"
  | "UNAUTHENTICATED"
  | "PERMISSION_DENIED"
  | "NOT_FOUND"
  | "INTERNAL";

const HTTP_STATUS: Record<CallableStatus, number> = {
  INVALID_ARGUMENT: 400,
  FAILED_PRECONDITION: 400,
  UNAUTHENTICATED: 401,
  PERMISSION_DENIED: 403,
  NOT_FOUND: 404,
  INTERNAL: 500,
};

class CallableError extends Error {
  readonly status: CallableStatus;
  constructor(status: CallableStatus, message: string) {
    super(message);
    this.status = status;
  }
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

/** Firebase callable protocol: https://firebase.google.com/docs/functions/callable-reference */
const callableError = (status: CallableStatus, message: string) =>
  json({ error: { status, message } }, HTTP_STATUS[status]);

function log(level: "info" | "warn" | "error", message: string, fields: Record<string, unknown> = {}) {
  console[level](JSON.stringify({ level, message, ...fields }));
}

async function authenticateCallable(request: Request, env: Env, deps: Deps) {
  const auth = request.headers.get("authorization") ?? "";
  const idToken = /^Bearer (.+)$/.exec(auth)?.[1];
  if (!idToken) throw new CallableError("UNAUTHENTICATED", "Authentication required.");
  const appCheck = request.headers.get("x-firebase-appcheck");
  if (!appCheck) throw new CallableError("UNAUTHENTICATED", "App Check token required.");
  const now = deps.nowSeconds?.();
  try {
    await verifyAppCheckToken(appCheck, env.FIREBASE_PROJECT_NUMBER, deps.fetchJwks, now);
  } catch (err) {
    throw new CallableError("UNAUTHENTICATED", err instanceof AuthError ? `App Check: ${err.message}` : "App Check failed.");
  }
  try {
    return await verifyFirebaseIdToken(idToken, env.FIREBASE_PROJECT_ID, deps.fetchJwks, now);
  } catch (err) {
    throw new CallableError("UNAUTHENTICATED", err instanceof AuthError ? err.message : "Invalid ID token.");
  }
}

function firestoreFor(env: Env, deps: Deps) {
  return new FirestoreRest({
    baseUrl: deps.firestoreBaseUrl,
    projectId: env.FIREBASE_PROJECT_ID,
    databaseId: env.FIRESTORE_DATABASE_ID || FIRESTORE_DATABASE_ID,
    accessToken: deps.accessToken,
    fetchImpl: deps.fetchImpl,
  });
}

export async function handleRequest(request: Request, env: Env, deps: Deps): Promise<Response> {
  const { pathname } = new URL(request.url);
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  if (pathname === "/rtdn") return handleRtdn(request, env, deps);
  if (pathname !== "/claimStarterCredits" && pathname !== "/verifyPlayPurchase") {
    return json({ error: "Not found" }, 404);
  }

  let uid = "";
  try {
    const claims = await authenticateCallable(request, env, deps);
    uid = claims.uid;
    const body = (await request.json().catch(() => null)) as { data?: unknown } | null;
    if (!body || typeof body !== "object") throw new CallableError("INVALID_ARGUMENT", "Request body must be JSON.");
    const data = (body.data ?? {}) as Record<string, unknown>;
    const db = firestoreFor(env, deps);

    if (pathname === "/claimStarterCredits") {
      // The Google identity comes only from the verified ID token, never from request data.
      const result = await claimStarterCredits({ uid, googleSub: googleSubFromToken(claims) }, createStarterStore(db));
      log("info", "claimStarterCredits", { uid, granted: result.granted, reason: result.reason });
      return json({ result });
    }

    const result = await verifyAndGrantPlayPurchase(
      {
        uid,
        packageName: typeof data.packageName === "string" ? data.packageName : "",
        productId: typeof data.productId === "string" ? data.productId : "",
        purchaseToken: typeof data.purchaseToken === "string" ? data.purchaseToken : "",
      },
      createPlayClient(deps.accessToken, deps.fetchImpl),
      createBillingStore(db)
    );
    log("info", "verifyPlayPurchase", { uid, status: result.status, productId: result.productId });
    return json({ result });
  } catch (err) {
    if (err instanceof CallableError) return callableError(err.status, err.message);
    if (err instanceof VerificationError) {
      const status = err.code.toUpperCase().replace(/-/g, "_") as CallableStatus;
      return callableError(status in HTTP_STATUS ? status : "INTERNAL", err.message);
    }
    log("error", `${pathname} unexpected failure`, { uid, error: err instanceof Error ? err.message : String(err) });
    return callableError("INTERNAL", "Internal error.");
  }
}

/** Play Real-time developer notifications via a Pub/Sub push subscription with OIDC auth. */
async function handleRtdn(request: Request, env: Env, deps: Deps): Promise<Response> {
  const token = /^Bearer (.+)$/.exec(request.headers.get("authorization") ?? "")?.[1];
  try {
    if (!token) throw new AuthError("Missing push token.");
    await verifyPubSubPushToken(token, env.RTDN_AUDIENCE, env.RTDN_SERVICE_ACCOUNT_EMAIL, deps.fetchJwks, deps.nowSeconds?.());
  } catch (err) {
    log("warn", "rtdn rejected", { error: err instanceof Error ? err.message : String(err) });
    return json({ error: "Unauthorized" }, 401);
  }
  const envelope = (await request.json().catch(() => null)) as { message?: { data?: string } } | null;
  const raw = envelope?.message?.data;
  if (!raw) return json({ ok: true, ignored: "empty" }); // ack: nothing to retry
  let payload: PlayRtdnNotification;
  try {
    payload = JSON.parse(atob(raw)) as PlayRtdnNotification;
  } catch {
    return json({ ok: true, ignored: "malformed" });
  }
  try {
    const db = firestoreFor(env, deps);
    const outcome = await processPlayRtdnNotification(payload, createPlayClient(deps.accessToken, deps.fetchImpl), createBillingStore(db));
    log("info", "rtdn processed", outcome);
    return json({ ok: true, ...outcome });
  } catch (err) {
    // Non-2xx makes Pub/Sub retry delivery.
    log("error", "rtdn failed", { error: err instanceof Error ? err.message : String(err) });
    return json({ error: "Processing failed" }, 500);
  }
}

let cachedTokenProvider: { json: string; provider: AccessTokenProvider } | null = null;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const secret = env.GOOGLE_SERVICE_ACCOUNT_JSON ?? "";
    if (!cachedTokenProvider || cachedTokenProvider.json !== secret) {
      let provider: AccessTokenProvider;
      try {
        provider = createServiceAccountTokenProvider(parseServiceAccount(secret));
      } catch (err) {
        log("error", "service account not configured", { error: err instanceof Error ? err.message : String(err) });
        return callableError("FAILED_PRECONDITION", "Server is not configured.");
      }
      cachedTokenProvider = { json: secret, provider };
    }
    return handleRequest(request, env, {
      fetchJwks: fetchJwksWithCache,
      accessToken: cachedTokenProvider.provider,
      firestoreBaseUrl: "https://firestore.googleapis.com",
    });
  },
} satisfies ExportedHandler<Env>;
