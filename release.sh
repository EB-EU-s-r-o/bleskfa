#!/usr/bin/env bash
# Local verification for BLESKFAKTURA. No cloud deployment or Play upload.
set +x
set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly PROJECT_ID="gen-lang-client-0115180408"
readonly FIREBASE_ANDROID_APP_ID="1:356987646276:android:8191ba13e7d72ade80e711"
readonly DB_ID="ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d"
source "$ROOT/scripts/release-signing-config.sh"
source "$ROOT/scripts/android-toolchain.sh"
cd "$ROOT"

fail() {
  printf 'STATUS: BLOCKED: %s\n' "$*" >&2
  case "${mode:-}" in
    dry-run|    release-check|verify-artifacts|release-artifacts|aab)
      printf '%s\n' 'RELEASE ELIGIBILITY — BLOCKED' >&2
      ;;
  esac
  exit 1
}
need() { command -v "$1" >/dev/null || fail "Missing command: $1"; }
require_space() {
  local target="$1" minimum_gib="$2" free_kib
  while [[ ! -e "$target" ]]; do target="$(dirname "$target")"; done
  free_kib="$(LC_ALL=C df -Pk "$target" | awk 'NR==2 {print $4}')"
  [[ "$free_kib" =~ ^[0-9]+$ && "$free_kib" -ge $((minimum_gib * 1024 * 1024)) ]] || \
    fail "Need at least $minimum_gib GiB free on the filesystem containing $target."
}
usage() {
  printf '%s\n' 'Usage: ./release.sh [check|--dry-run|release-check|signing-check|verify-artifacts|backend|android|local|release-artifacts|aab]' \
    'check: inspect configuration only (default)' \
    '--dry-run: run preflight; report NOT VERIFIED or BLOCKED and never approve a release' \
    'release-check: verify local signed-build prerequisites; this does not approve publication' \
    'signing-check: compare the available local upload keystore to the candidate fingerprint' \
    'verify-artifacts: verify existing signed release AAB/APK and the complete 16 KB release gate without rebuilding' \
    'backend: frozen pnpm install, TypeScript build and backend tests' \
    'android: debug APK, all debug tests and lint under Firestore/Auth emulators' \
    'local: backend + android' \
    'release-artifacts: build and verify signed release bundle/APK; requires release-check prerequisites' \
    'aab: signing preflight + local checks + signed artifacts and the complete 16 KB release gate' \
    '' \
    'Release pipeline modes:' \
    '--audit: read-only audit (check + application ID, Worker and backend URL consistency)' \
    '--test: backend + Cloudflare Worker + Firestore rules (emulator) + Android tests and lint' \
    '--build: signed AAB/APK + verification + SHA-256 + build/release-report.md; requires BLESK_BACKEND_BASE_URL' \
    '--deploy-functions: production Firebase Functions deploy; requires a TTY, CONFIRM_PROJECT and a typed confirmation' \
    'Cloud deployment is never part of a default mode.'
}

firebase_cli() {
  bash "$ROOT/scripts/firebase-cli.sh" "$@"
}

valid_fingerprint() {
  local value="$1" length="$2"
  [[ "${#value}" -eq "$length" && "$value" =~ ^[[:xdigit:]]+$ ]]
}

check_signing_config() {
  valid_fingerprint "$UPLOAD_CERT_SHA1" 40 || fail 'Invalid upload certificate SHA-1 in scripts/release-signing-config.sh.'
  valid_fingerprint "$UPLOAD_CERT_SHA256" 64 || fail 'Invalid upload certificate SHA-256 in scripts/release-signing-config.sh.'
  [[ "$UPLOAD_CERT_APPROVED" == true || "$UPLOAD_CERT_APPROVED" == false ]] || \
    fail 'UPLOAD_CERT_APPROVED must be true or false.'
  [[ "$PLAY_APP_SIGNING_CERT_APPROVED" == true || "$PLAY_APP_SIGNING_CERT_APPROVED" == false ]] || \
    fail 'PLAY_APP_SIGNING_CERT_APPROVED must be true or false.'

  if [[ -n "$PLAY_APP_SIGNING_CERT_SHA1" ]]; then
    valid_fingerprint "$PLAY_APP_SIGNING_CERT_SHA1" 40 || fail 'Invalid Play App Signing SHA-1.'
  fi
  if [[ -n "$PLAY_APP_SIGNING_CERT_SHA256" ]]; then
    valid_fingerprint "$PLAY_APP_SIGNING_CERT_SHA256" 64 || fail 'Invalid Play App Signing SHA-256.'
  fi
  if [[ "$PLAY_APP_SIGNING_CERT_APPROVED" == true ]]; then
    valid_fingerprint "$PLAY_APP_SIGNING_CERT_SHA1" 40 && \
      valid_fingerprint "$PLAY_APP_SIGNING_CERT_SHA256" 64 || \
      fail 'Approved Play App Signing fingerprints are required.'
  fi
}

require_release_signing_approval() {
  [[ "$UPLOAD_CERT_APPROVED" == true ]] || \
    fail 'The local upload certificate is an unapproved candidate; operator confirmation is required.'
  [[ "$PLAY_APP_SIGNING_CERT_APPROVED" == true ]] || \
    fail 'Play App Signing certificate fingerprints and operator confirmation are required.'
  valid_fingerprint "$PLAY_APP_SIGNING_CERT_SHA1" 40 && \
    valid_fingerprint "$PLAY_APP_SIGNING_CERT_SHA256" 64 || \
    fail 'Play App Signing SHA-1 and SHA-256 are unavailable; signed release is blocked.'
}

check_release_firebase_config() {
  [[ -s "$ROOT/app/google-services.json" ]] || \
    fail 'A verified app/google-services.json is required for a signed release build.'
  node - "$PROJECT_ID" "$FIREBASE_ANDROID_APP_ID" <<'NODE'
const fs = require('node:fs');
const [projectId, appId] = process.argv.slice(2);
let config;
try {
  config = JSON.parse(fs.readFileSync('app/google-services.json', 'utf8'));
} catch {
  console.error('STATUS: BLOCKED: app/google-services.json is not valid JSON.');
  process.exit(1);
}
const matches = Array.isArray(config.client) && config.client.some(client =>
  client?.client_info?.mobilesdk_app_id === appId &&
  client?.client_info?.android_client_info?.package_name === 'com.vorkei.bleskovafaktura'
);
if (config.project_info?.project_id !== projectId || !matches) {
  console.error('STATUS: BLOCKED: Firebase client configuration does not match the authorized project and Android app.');
  process.exit(1);
}
console.log('PASS: Firebase client configuration matches the authorized project and Android app.');
NODE
}

preflight() {
  need git; need node; need pnpm
  check_signing_config
  [[ "$(git rev-parse --show-toplevel)" == "$ROOT" ]] || fail 'Place release.sh at the repository root.'
  case "$(git remote get-url origin)" in
    https://github.com/EB-EU-s-r-o/bleskfa|https://github.com/EB-EU-s-r-o/bleskfa.git|git@github.com:EB-EU-s-r-o/bleskfa.git) ;;
    # Historický remote, ponechaný pre staršie klony:
    https://github.com/youh4ck3dme/BLESKFAKTURA|https://github.com/youh4ck3dme/BLESKFAKTURA.git|git@github.com:youh4ck3dme/BLESKFAKTURA.git) ;;
    *) fail 'Unexpected origin; inspect it locally before proceeding.' ;;
  esac
  printf 'Repository: %s\nCloud target (not deployed): %s\n' "$(git remote get-url origin)" "$PROJECT_ID"
  git branch --show-current
  git status --short
  git log -3 --oneline
  node - "$DB_ID" "$UPLOAD_CERT_APPROVED" "$PLAY_APP_SIGNING_CERT_SHA256" <<'NODE'
const fs = require('node:fs');
const assert = require('node:assert/strict');
const read = p => fs.readFileSync(p, 'utf8');
const db = process.argv[2];
assert.equal(Number(process.versions.node.split('.')[0]), 22, 'Use the declared Node 22 runtime');
const cfg = JSON.parse(read('firebase.json'));
assert.equal(cfg.functions.source, 'functions');
assert.equal(cfg.functions.runtime, 'nodejs22');
assert.ok(Array.isArray(cfg.firestore) && cfg.firestore.length === 1);
assert.equal(cfg.firestore[0].database, db);
assert.equal(cfg.firestore[0].rules, 'firestore.rules');
for (const [service, port] of [['firestore',8085],['auth',9099]]) {
  assert.equal(cfg.emulators[service].host, '127.0.0.1');
  assert.equal(cfg.emulators[service].port, port);
}
assert.ok(read('app/src/main/res/values/firebase_applet_config.xml').includes(db));
assert.match(read('app/src/main/java/com/example/data/InvoiceRepository.kt'), /FirebaseFirestore\.getInstance\(databaseId\)/);
assert.ok(read('functions/src/verifier.ts').includes(db));
assert.match(read('functions/src/index.ts'), /getFirestore\(FIRESTORE_DATABASE_ID\)/);
const gradle = read('app/build.gradle.kts');
assert.match(gradle, /applicationId\s*=\s*"com\.vorkei\.bleskovafaktura"/);
assert.match(gradle, /keyAlias\s*=\s*"upload"/);
assert.ok(fs.existsSync('functions/pnpm-lock.yaml'));
assert.ok(JSON.parse(read('functions/package.json')).scripts.test);
for (const key of ['KEYSTORE_PATH','STORE_PASSWORD','KEY_PASSWORD']) {
  console.log(`${key}: ${process.env[key] ? 'present' : 'missing'}`);
}
console.log(`Upload certificate approval: ${process.argv[3]}`);
console.log(`Play App Signing certificate configured: ${Boolean(process.argv[4])}`);
console.log('PASS: named database, application identity, emulator configuration and pnpm lockfile');
NODE
[[ -x ./gradlew && -x ./scripts/build-local-debug.sh ]] || fail 'Missing executable wrapper or debug build script.'
[[ -f ./scripts/firebase-cli.sh && -f ./scripts/check-16kb.sh ]] || fail 'Missing release validation helper.'
}

backend() {
  require_space "$ROOT" 1
  pnpm --dir functions install --frozen-lockfile --ignore-scripts --registry=https://registry.npmjs.org/
  pnpm --dir functions test
}

select_java() {
  # Match build-local-debug.sh: use an explicit JAVA_HOME or discover javac.
  if [[ -z "${JAVA_HOME:-}" ]]; then
    local java_compiler
    java_compiler="$(command -v javac || true)"
    [[ -n "$java_compiler" ]] || fail 'Select JDK 21+ with JAVA_HOME or place javac on PATH.'
    export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$java_compiler")")")"
  fi
  [[ -x "$JAVA_HOME/bin/java" ]] || fail 'JAVA_HOME must point to a JDK 21+ installation.'
  local java_major
  java_major="$("$JAVA_HOME/bin/java" -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)"
  [[ "$java_major" =~ ^[0-9]+$ && "$java_major" -ge 21 ]] || fail 'Select JDK 21+ for Android SDK 36 and Firebase emulators.'
}

android() {
  require_space "$ROOT" 1
  # A lower bound to catch a full disk; cold dependency downloads need more room.
  require_space "${GRADLE_USER_HOME:-$ROOT/../gradle-cache}" 1
  select_java
  pnpm --dir functions install --frozen-lockfile --ignore-scripts --registry=https://registry.npmjs.org/
  firebase_cli emulators:exec --only firestore,auth --project demo-no-project \
    --config "$ROOT/firebase.json" 'pnpm --dir functions test:rules && ./scripts/build-local-debug.sh'
}

signing_preflight() {
  require_release_signing_approval
  check_release_firebase_config
  signing_check
  [[ -n "${KEY_PASSWORD:-}" ]] || fail 'KEY_PASSWORD must be set locally.'
}

signing_check() {
  [[ -n "${KEYSTORE_PATH:-}" && -f "$KEYSTORE_PATH" ]] || fail 'Existing KEYSTORE_PATH is required; no replacement key will be created.'
  [[ "$KEYSTORE_PATH" == /* ]] || fail 'Use an absolute KEYSTORE_PATH so Gradle and certificate checks resolve the same file.'
  [[ -n "${STORE_PASSWORD:-}" ]] || fail 'STORE_PASSWORD must be set locally.'
  need keytool; need openssl
  local sha1 sha256
  sha1="$(keytool -exportcert -rfc -alias upload -keystore "$KEYSTORE_PATH" \
    -storepass:env STORE_PASSWORD | openssl x509 -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':\r\n' | tr '[:lower:]' '[:upper:]')"
  sha256="$(keytool -exportcert -rfc -alias upload -keystore "$KEYSTORE_PATH" \
    -storepass:env STORE_PASSWORD | openssl x509 -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':\r\n' | tr '[:lower:]' '[:upper:]')"
  [[ "$sha1" == "$UPLOAD_CERT_SHA1" ]] || fail 'Local keystore SHA-1 does not match the configured upload-candidate fingerprint.'
  [[ "$sha256" == "$UPLOAD_CERT_SHA256" ]] || fail 'Local keystore SHA-256 does not match the configured upload-candidate fingerprint.'
  printf 'PASS: local upload-keystore candidate SHA-1: %s\n' "$sha1"
  printf 'PASS: local upload-keystore candidate SHA-256: %s\n' "$sha256"
  printf 'CONFIG: upload approved=%s; Play App Signing approved=%s.\n' \
    "$UPLOAD_CERT_APPROVED" "$PLAY_APP_SIGNING_CERT_APPROVED"
  printf '%s\n' 'NOT VERIFIED: this local check does not query Play Console registration.'
}

verify_signed_artifacts() {
  local bundle="$1" apk="$2" bundle_sha256 apk_sha256 jarsigner_output validation_status
  local -a checker_args=("$bundle" "$apk")
  need sha256sum
  [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/jarsigner" && -x "$JAVA_HOME/bin/keytool" ]] || \
    fail 'Select a JDK containing jarsigner and keytool.'
  local apksigner
  apksigner="$(android_build_tool apksigner)" || fail 'Configured Android Build Tools are unavailable.'
  if ! jarsigner_output="$("$JAVA_HOME/bin/jarsigner" -verify "$bundle" 2>&1)"; then
    printf '%s\n' "$jarsigner_output" >&2
    fail 'jarsigner rejected the AAB signature.'
  fi
  grep -Fq 'jar verified.' <<< "$jarsigner_output" || {
    printf '%s\n' "$jarsigner_output" >&2
    fail 'jarsigner did not confirm the AAB signature.'
  }
  printf '%s\n' 'PASS: jarsigner verified AAB integrity (certificate trust warnings may apply).'
  bundle_sha256="$("$JAVA_HOME/bin/keytool" -printcert -jarfile "$bundle" |
    awk '/SHA256:/ {print $2; exit}' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  apk_sha256="$("$apksigner" verify --print-certs "$apk" 2>/dev/null |
    awk -F': ' '/Signer #1 certificate SHA-256 digest:/ {print $2; exit}' |
    tr -d ':' | tr '[:lower:]' '[:upper:]')"
  [[ "$bundle_sha256" == "$UPLOAD_CERT_SHA256" ]] || fail 'AAB signer does not match the configured upload-candidate certificate.'
  [[ "$apk_sha256" == "$UPLOAD_CERT_SHA256" ]] || fail 'APK signer does not match the configured upload-candidate certificate.'
  printf '%s\n' 'PASS: AAB and APK signatures match the configured upload-candidate certificate.'
  sha256sum "$bundle" "$apk"
  if [[ -n "${PLAY_SPLITS_DIR:-}" ]]; then
    checker_args+=(--play-splits-dir "$PLAY_SPLITS_DIR")
  fi
  if bash "$ROOT/scripts/check-16kb.sh" "${checker_args[@]}"; then
    printf '%s\n' 'RELEASE ELIGIBILITY — APPROVED FOR LOCAL SIGNED BUILD; PUBLICATION NOT APPROVED.'
  else
    validation_status=$?
    case "$validation_status" in
      1)
        printf '%s\n' 'RELEASE ELIGIBILITY — BLOCKED' >&2
        ;;
      2)
        printf '%s\n' 'RELEASE ELIGIBILITY — NOT VERIFIED' >&2
        ;;
      *)
        fail "Unexpected 16 KB validation exit code: $validation_status."
        ;;
    esac
    return "$validation_status"
  fi
}

build_release_artifacts() {
  require_space "$ROOT" 1
  require_space "${GRADLE_USER_HOME:-$ROOT/../gradle-cache}" 1
  select_java
  export ANDROID_HOME="${ANDROID_HOME:-$ROOT/../android-sdk}"
  export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$ROOT/../gradle-cache}"
  local -a backend_args=()
  if [[ -n "${BLESK_BACKEND_BASE_URL:-}" ]]; then
    backend_args=("-Pblesk.backendBaseUrl=$BLESK_BACKEND_BASE_URL")
  else
    printf '%s\n' 'WARNING: BLESK_BACKEND_BASE_URL is unset; the release calls Firebase callable functions in europe-west1.' >&2
  fi
  ./gradlew :app:lintRelease :app:bundleRelease :app:assembleRelease "${backend_args[@]}" --no-daemon --console=plain
  local bundle="$ROOT/app/build/outputs/bundle/release/app-release.aab"
  local apk="$ROOT/app/build/outputs/apk/release/app-release.apk"
  [[ -s "$bundle" ]] || fail 'Release AAB was not created.'
  [[ -s "$apk" ]] || fail 'Release APK was not created.'
  verify_signed_artifacts "$bundle" "$apk"
  ls -l "$bundle"
  printf '%s\n' 'Signed artifacts were built locally. Play availability, Play-generated splits, legal review, and device billing E2E remain separate gates.'
}

release_artifacts() {
  signing_preflight
  build_release_artifacts
}

aab() {
  signing_preflight
  backend
  android
  build_release_artifacts
}

readonly APPLICATION_ID="com.vorkei.bleskovafaktura"
readonly LEGACY_APPLICATION_ID="sk.bizagent.bleskovafaktura"
readonly FUNCTIONS_REGION="europe-west1"
readonly FUNCTION_TARGETS="functions:verifyPlayPurchase,functions:handlePlayRtdn,functions:claimStarterCredits"
readonly REPORT_PATH="$ROOT/build/release-report.md"

step() { printf '\n==> %s\n' "$*"; }

pipeline_audit() {
  step 'Application ID, Worker and backend URL consistency'
  node - "$APPLICATION_ID" "$LEGACY_APPLICATION_ID" "$PROJECT_ID" "$DB_ID" <<'NODE'
const fs = require('node:fs');
const assert = require('node:assert/strict');
const [appId, legacyId, projectId, db] = process.argv.slice(2);
const read = p => fs.readFileSync(p, 'utf8');
const gradle = read('app/build.gradle.kts');
assert.ok(!gradle.includes(legacyId), `Legacy application ID ${legacyId} must not appear in app/build.gradle.kts`);
assert.ok(read('functions/src/verifier.ts').includes(`"${appId}"`), 'Backend verifier must expect the release application ID');
const versionCode = gradle.match(/versionCode\s*=\s*(\d+)/)?.[1];
const versionName = gradle.match(/versionName\s*=\s*"([^"]+)"/)?.[1];
const targetSdk = Number(gradle.match(/targetSdk\s*=\s*(\d+)/)?.[1]);
assert.ok(versionCode && versionName, 'versionCode and versionName are required');
assert.ok(targetSdk >= 35, `targetSdk ${targetSdk} is below the Google Play minimum 35`);
const worker = read('cloudflare-worker/wrangler.jsonc');
assert.ok(worker.includes(`"FIREBASE_PROJECT_ID": "${projectId}"`), 'Worker FIREBASE_PROJECT_ID mismatch');
assert.ok(worker.includes(`"FIRESTORE_DATABASE_ID": "${db}"`), 'Worker FIRESTORE_DATABASE_ID mismatch');
console.log(`PASS: applicationId=${appId} versionCode=${versionCode} versionName=${versionName} targetSdk=${targetSdk}`);
console.log(`PASS: legacy ${legacyId} absent from Gradle; backend verifier and Worker target the same project and database`);
NODE
  if [[ -n "${BLESK_BACKEND_BASE_URL:-}" ]]; then
    [[ "$BLESK_BACKEND_BASE_URL" == https://* ]] || fail 'BLESK_BACKEND_BASE_URL must be an https:// URL.'
    printf 'PASS: release backend URL configured: %s\n' "$BLESK_BACKEND_BASE_URL"
  else
    printf '%s\n' 'NOT VERIFIED: BLESK_BACKEND_BASE_URL is unset; a release would call undeployed Firebase Functions.'
  fi
  printf '%s\n' 'NOT VERIFIED: Play Console, App Check registration and production rules are not queried by this audit.'
}

worker_tests() {
  step 'Cloudflare Worker typecheck and unit tests'
  pnpm --dir cloudflare-worker install --frozen-lockfile --ignore-workspace
  (cd cloudflare-worker && pnpm exec tsc --noEmit && node --test test/jwt.test.ts)
}

pipeline_test() {
  backend
  worker_tests
  step 'Firestore rules + Worker integration tests (emulator, demo project)'
  select_java
  firebase_cli emulators:exec --only firestore,auth --project demo-no-project --config "$ROOT/firebase.json" \
    'pnpm --dir functions test:rules && cd cloudflare-worker && node --test --test-concurrency=1 --test-timeout=60000 test/worker.emulator.test.ts'
  step 'Android unit tests and lint (emulators)'
  android
}

write_report() {
  local bundle="$1" status="$2" bundle_sha256 signer_sha256
  need sha256sum
  bundle_sha256="$(sha256sum "$bundle" | awk '{print $1}')"
  signer_sha256="$("$JAVA_HOME/bin/keytool" -printcert -jarfile "$bundle" |
    awk '/SHA256:/ {print $2; exit}' | tr -d ':' | tr '[:lower:]' '[:upper:]')"
  mkdir -p "$(dirname "$REPORT_PATH")"
  {
    printf '# Release report\n\n'
    printf '| Field | Value |\n|---|---|\n'
    printf '| Date (UTC) | %s |\n' "$(date -u +%FT%TZ)"
    printf '| Git commit | %s%s |\n' "$(git rev-parse --short HEAD)" "$([[ -n "$(git status --porcelain)" ]] && echo ' (dirty working tree)')"
    printf '| Firebase project | %s |\n' "$PROJECT_ID"
    printf '| Application ID | %s |\n' "$APPLICATION_ID"
    printf '| Backend URL | %s |\n' "${BLESK_BACKEND_BASE_URL:-unset}"
    printf '| AAB | %s (%s bytes) |\n' "${bundle#"$ROOT"/}" "$(stat -c %s "$bundle")"
    printf '| AAB SHA-256 | %s |\n' "$bundle_sha256"
    printf '| Signer certificate SHA-256 | %s |\n' "$signer_sha256"
    printf '| Upload certificate approved | %s |\n' "$UPLOAD_CERT_APPROVED"
    printf '| Verification | %s |\n' "$status"
    printf '\nA local build is not a published release. Play upload and review are separate gates.\n'
  } > "$REPORT_PATH"
  printf 'Report: %s\n' "$REPORT_PATH"
}

pipeline_build() {
  [[ -n "${BLESK_BACKEND_BASE_URL:-}" ]] || \
    fail 'BLESK_BACKEND_BASE_URL is required for --build (e.g. the deployed Cloudflare Worker URL).'
  [[ "$BLESK_BACKEND_BASE_URL" == https://* ]] || fail 'BLESK_BACKEND_BASE_URL must be an https:// URL.'
  signing_preflight
  local status=0
  build_release_artifacts || status=$?
  local bundle="$ROOT/app/build/outputs/bundle/release/app-release.aab"
  [[ -s "$bundle" ]] && write_report "$bundle" "$([[ $status -eq 0 ]] && echo PASS || echo "exit $status")"
  return "$status"
}

deploy_functions() {
  [[ -t 0 ]] || fail '--deploy-functions requires an interactive terminal.'
  [[ "${CONFIRM_PROJECT:-}" == "$PROJECT_ID" ]] || \
    fail "Set CONFIRM_PROJECT=$PROJECT_ID to confirm the production project."
  printf 'PRODUCTION DEPLOY\n  project: %s\n  region:  %s\n  targets: %s\n' "$PROJECT_ID" "$FUNCTIONS_REGION" "$FUNCTION_TARGETS"
  printf '%s\n' 'Cloud Functions require the Blaze plan. The app currently uses the Cloudflare Worker when built with BLESK_BACKEND_BASE_URL.'
  local answer
  read -r -p "Type 'deploy $PROJECT_ID' to continue: " answer
  [[ "$answer" == "deploy $PROJECT_ID" ]] || fail 'Confirmation mismatch; nothing was deployed.'
  backend
  firebase_cli deploy --only "$FUNCTION_TARGETS" --project "$PROJECT_ID"
}

mode="${1:-check}"
[[ "$#" -le 1 ]] || { usage; exit 2; }
case "$mode" in
  --dry-run) mode="dry-run" ;;
  --audit) mode="pipeline-audit" ;;
  --test) mode="pipeline-test" ;;
  --build) mode="pipeline-build" ;;
  --deploy-functions) mode="deploy-functions" ;;
esac
case "$mode" in
  -h|--help) usage; exit 0 ;;
  deploy) fail 'Cloud deployment disabled: 0 EUR / no Blaze. Other release blockers also remain.' ;;
  check|dry-run|release-check|signing-check|verify-artifacts|backend|android|local|release-artifacts|aab) ;;
  pipeline-audit|pipeline-test|pipeline-build|deploy-functions) ;;
  *) usage; exit 2 ;;
esac
preflight
case "$mode" in
  check) ;;
  dry-run)
    printf '%s\n' 'DRY RUN: no install, build, deployment or upload was performed.'
    printf 'Firebase CLI: '
    bash "$ROOT/scripts/firebase-cli.sh" --describe
    if [[ "$UPLOAD_CERT_APPROVED" != true || "$PLAY_APP_SIGNING_CERT_APPROVED" != true ]]; then
      printf '%s\n' 'STATUS: BLOCKED: signed release eligibility requires verified certificates and operator approval.'
      printf '%s\n' 'RELEASE ELIGIBILITY — BLOCKED'
      exit 1
    fi
    printf '%s\n' 'STATUS: NOT VERIFIED: dry-run does not build or inspect signed artifacts and is not release approval.'
    printf '%s\n' 'RELEASE ELIGIBILITY — NOT VERIFIED'
    exit 2
    ;;
  release-check)
    export ANDROID_HOME="${ANDROID_HOME:-$ROOT/../android-sdk}"
    android_require_build_tools || fail 'Configured Android Build Tools are unavailable.'
    signing_preflight
    printf '%s\n' 'RELEASE ELIGIBILITY — APPROVED FOR LOCAL SIGNED BUILD; PUBLICATION NOT APPROVED.'
    printf '%s\n' 'STATUS: READY: approved signing credentials and the local upload certificate are verified for a signed build.'
    printf '%s\n' 'NOT VERIFIED: this eligibility check does not verify a built artifact, Play-generated splits, or Play Console review.'
    ;;
  signing-check) signing_check ;;
  verify-artifacts)
    signing_preflight
    bundle="$ROOT/app/build/outputs/bundle/release/app-release.aab"
    apk="$ROOT/app/build/outputs/apk/release/app-release.apk"
    [[ -s "$bundle" ]] || fail 'Existing release AAB is unavailable.'
    [[ -s "$apk" ]] || fail 'Existing release APK is unavailable.'
    verify_signed_artifacts "$bundle" "$apk"
    ;;
  backend) backend ;;
  android) android ;;
  local) backend; android ;;
  release-artifacts) release_artifacts ;;
  aab) aab ;;
  pipeline-audit) pipeline_audit ;;
  pipeline-test) pipeline_test ;;
  pipeline-build) pipeline_build ;;
  deploy-functions) deploy_functions ;;
esac
if [[ "$mode" == check || "$mode" == pipeline-audit ]]; then
  printf '%s\n' 'CONFIGURATION INSPECTION COMPLETE — RELEASE NOT APPROVED.'
elif [[ "$mode" != release-check ]]; then
  printf '%s\n' 'Selected local checks completed. This does not approve a release or deploy any cloud resources.'
fi
