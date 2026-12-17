# bleskova-faktura-api (Cloudflare Worker)

This Worker replaces Firebase Cloud Functions, which are not available on the Spark plan. Firebase Auth, App Check and Firestore stay on Google.

The business logic is shared with `../functions/src` (`starter.ts`, `verifier.ts`). Only the Firestore and Play access layer is different: here it goes over REST through a service account.

| Endpoint | What it does | Auth |
|---|---|---|
| `POST /claimStarterCredits` | One-time 10 credits per Google identity | Firebase ID token + App Check |
| `POST /verifyPlayPurchase` | Verifies a Play purchase and grants credits/subscription | Firebase ID token + App Check |
| `POST /rtdn` | Play RTDN through a Pub/Sub push subscription | Google OIDC token |

The endpoints follow the Firebase callable protocol. The app calls them with `getHttpsCallableFromUrl`, and the SDK attaches both tokens.

## Tests

```bash
pnpm install --ignore-workspace
pnpm run typecheck
node --test test/jwt.test.ts
# from the repo root (needs JAVA_HOME):
bash scripts/firebase-cli.sh emulators:exec --only firestore --project demo-bf-worker --config firebase.json \
  "cd cloudflare-worker && node --test --test-concurrency=1 test/worker.emulator.test.ts"
```

## Deploy (only with the owner's consent)

1. GCP: create a service account with the `Cloud Datastore User` role.
   - For Play purchases: Play Console → Users and permissions → invite the account, with financial data and order management permissions.
2. Create a JSON key, then load it as a secret: `npx wrangler secret put GOOGLE_SERVICE_ACCOUNT_JSON < key.json`. Delete the local file afterwards.
3. Deploy the Worker: `npx wrangler deploy`.
4. Build the app with `-Pblesk.backendBaseUrl=https://bleskova-faktura-api.<subdomain>.workers.dev`.
5. Only after that, deploy the rules: `firebase deploy --only firestore:rules`. The new rules allow `credits == 0` on create.
