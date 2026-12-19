#!/usr/bin/env bash
set +x
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temp_dir="$(mktemp -d)"
cleanup() {
  find "$temp_dir" -type f -delete
  find "$temp_dir" -depth -type d -empty -delete
}
trap cleanup EXIT

mkdir -p "$temp_dir/stubs"
cat > "$temp_dir/stubs/git" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  'rev-parse --show-toplevel') printf '%s\n' "$TEST_ROOT" ;;
  'remote get-url origin') printf '%s\n' 'https://github.com/youh4ck3dme/BLESKFAKTURA' ;;
  'branch --show-current') printf '%s\n' 'test-branch' ;;
  'status --short'|'log -3 --oneline') ;;
  *) printf 'Unexpected git invocation: %s\n' "$*" >&2; exit 2 ;;
esac
STUB
cat > "$temp_dir/stubs/pnpm" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
chmod +x "$temp_dir/stubs/git" "$temp_dir/stubs/pnpm"

mkdir -p "$temp_dir/sdk/build-tools/36.0.0"
for tool in zipalign apksigner; do
  cat > "$temp_dir/sdk/build-tools/36.0.0/$tool" <<'STUB'
#!/usr/bin/env bash
printf '%s %s\n' "$(basename "$0")" "$*" >> "$TOOL_LOG"
exit 0
STUB
  chmod +x "$temp_dir/sdk/build-tools/36.0.0/$tool"
done
printf 'Pkg.Revision=36.0.0\n' > "$temp_dir/sdk/build-tools/36.0.0/source.properties"

set +e
dry_run_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$ROOT" bash "$ROOT/release.sh" --dry-run 2>&1)"
dry_run_status=$?
release_check_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$ROOT" ANDROID_HOME="$temp_dir/sdk" \
  bash "$ROOT/release.sh" release-check 2>&1)"
release_check_status=$?
set -e
[[ "$dry_run_status" -eq 1 && "$dry_run_output" == *'STATUS: BLOCKED:'* ]]
[[ "$release_check_status" -eq 1 &&
  "$release_check_output" == *'local upload certificate is an unapproved candidate'* &&
  "$release_check_output" == *'STATUS: BLOCKED:'* ]]
printf '%s\n' 'PASS: blocked dry-run and release eligibility checks return nonzero with explicit BLOCKED status.'

fixture="$temp_dir/release-fixture"
mkdir -p "$fixture/scripts" "$fixture/app/src/main/res/values" \
  "$fixture/app/src/main/java/com/example/data" "$fixture/functions/src"
printf 'android.buildToolsVersion=36.0.0\nandroid.bundletoolVersion=1.18.3\nandroid.bundletoolSha256=%064d\nandroid.nativeRequiredAbis=arm64-v8a\n' \
  0 > "$fixture/gradle.properties"
cp "$ROOT/release.sh" "$fixture/release.sh"
cp "$ROOT/scripts/android-toolchain.sh" "$ROOT/scripts/firebase-cli.sh" "$fixture/scripts/"
cp "$ROOT/gradlew" "$fixture/gradlew"
cp "$ROOT/scripts/release-signing-config.sh" "$fixture/scripts/release-signing-config.sh"
cat > "$fixture/scripts/release-signing-config.sh" <<'CONFIG'
UPLOAD_CERT_SHA1="0000000000000000000000000000000000000000"
UPLOAD_CERT_SHA256="0000000000000000000000000000000000000000000000000000000000000000"
UPLOAD_CERT_APPROVED="true"
PLAY_APP_SIGNING_CERT_SHA1="1111111111111111111111111111111111111111"
PLAY_APP_SIGNING_CERT_SHA256="2222222222222222222222222222222222222222222222222222222222222222"
PLAY_APP_SIGNING_CERT_APPROVED="true"
CONFIG
cat > "$fixture/firebase.json" <<'JSON'
{"functions":{"source":"functions","runtime":"nodejs22"},"firestore":[{"database":"ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d","rules":"firestore.rules"}],"emulators":{"firestore":{"host":"127.0.0.1","port":8085},"auth":{"host":"127.0.0.1","port":9099}}}
JSON
cat > "$fixture/app/build.gradle.kts" <<'GRADLE'
applicationId = "com.vorkei.bleskovafaktura"
keyAlias = "upload"
GRADLE
printf 'ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d\n' \
  > "$fixture/app/src/main/res/values/firebase_applet_config.xml"
printf 'FirebaseFirestore.getInstance(databaseId)\n' > "$fixture/app/src/main/java/com/example/data/InvoiceRepository.kt"
printf 'ai-studio-android-bleskovf-056698ab-4e20-4c12-b4ec-52ee9d53a81d\n' \
  > "$fixture/functions/src/verifier.ts"
printf 'getFirestore(FIRESTORE_DATABASE_ID)\n' > "$fixture/functions/src/index.ts"
printf '{"scripts":{"test":"node --test"}}\n' > "$fixture/functions/package.json"
touch "$fixture/functions/pnpm-lock.yaml" "$fixture/firestore.rules"
printf '#!/usr/bin/env bash\nexit 0\n' > "$fixture/scripts/build-local-debug.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > "$fixture/scripts/check-16kb.sh"
chmod +x "$fixture/release.sh" "$fixture/gradlew" \
  "$fixture/scripts/build-local-debug.sh" "$fixture/scripts/check-16kb.sh"
set +e
ready_dry_run_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$fixture" \
  bash "$fixture/release.sh" --dry-run 2>&1)"
ready_dry_run_status=$?
set -e
[[ "$ready_dry_run_status" -eq 2 &&
  "$ready_dry_run_output" == *'STATUS: NOT VERIFIED:'* &&
  "$ready_dry_run_output" != *'STATUS: READY:'* ]] || {
  printf 'FAIL: approved dry-run must remain NOT VERIFIED and nonzero (%s): %s\n' \
    "$ready_dry_run_status" "$ready_dry_run_output" >&2
  exit 1
}
printf '%s\n' 'PASS: even when approvals are present, dry-run reports NOT VERIFIED and returns nonzero.'
set +e
missing_release_config_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$fixture" ANDROID_HOME="$temp_dir/sdk" \
  bash "$fixture/release.sh" release-check 2>&1)"
missing_release_config_status=$?
set -e
[[ "$missing_release_config_status" -eq 1 &&
  "$missing_release_config_output" == *'A verified app/google-services.json is required'* &&
  "$missing_release_config_output" == *'STATUS: BLOCKED:'* ]] || {
  printf 'FAIL: release eligibility accepted missing Firebase configuration (%s): %s\n' \
    "$missing_release_config_status" "$missing_release_config_output" >&2
  exit 1
}
printf '%s\n' 'PASS: approved release eligibility remains BLOCKED when required Firebase configuration is absent.'
cat > "$fixture/app/google-services.json" <<'JSON'
{"project_info":{"project_id":"gen-lang-client-0115180408"},"client":[{"client_info":{"mobilesdk_app_id":"1:356987646276:android:8191ba13e7d72ade80e711","android_client_info":{"package_name":"com.vorkei.bleskovafaktura"}}}]}
JSON
set +e
missing_keystore_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$fixture" ANDROID_HOME="$temp_dir/sdk" \
  bash "$fixture/release.sh" release-check 2>&1)"
missing_keystore_status=$?
set -e
[[ "$missing_keystore_status" -eq 1 &&
  "$missing_keystore_output" == *'Existing KEYSTORE_PATH is required'* &&
  "$missing_keystore_output" == *'STATUS: BLOCKED:'* ]] || {
  printf 'FAIL: release eligibility accepted missing upload credentials (%s): %s\n' \
    "$missing_keystore_status" "$missing_keystore_output" >&2
  exit 1
}
printf '%s\n' 'PASS: release eligibility fails closed when the upload keystore is unavailable.'

cat > "$temp_dir/stubs/keytool" <<'STUB'
#!/usr/bin/env bash
printf 'test certificate bytes\n'
STUB
cat > "$temp_dir/stubs/openssl" <<'STUB'
#!/usr/bin/env bash
cat >/dev/null
case "$*" in
  *-sha1*) printf 'SHA1 Fingerprint=%s\n' "${FAKE_SHA1:-}" ;;
  *-sha256*) printf 'sha256 Fingerprint=%s\n' "${FAKE_SHA256:-}" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$temp_dir/stubs/keytool" "$temp_dir/stubs/openssl"
touch "$fixture/upload.jks"
set +e
matching_signing_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$fixture" \
  KEYSTORE_PATH="$fixture/upload.jks" STORE_PASSWORD=fixture-only \
  FAKE_SHA1=0000000000000000000000000000000000000000 \
  FAKE_SHA256=0000000000000000000000000000000000000000000000000000000000000000 \
  bash "$fixture/release.sh" signing-check 2>&1)"
matching_signing_status=$?
wrong_signing_output="$(PATH="$temp_dir/stubs:$PATH" TEST_ROOT="$fixture" \
  KEYSTORE_PATH="$fixture/upload.jks" STORE_PASSWORD=fixture-only \
  FAKE_SHA1=0000000000000000000000000000000000000000 \
  FAKE_SHA256=3333333333333333333333333333333333333333333333333333333333333333 \
  bash "$fixture/release.sh" signing-check 2>&1)"
wrong_signing_status=$?
set -e
[[ "$matching_signing_status" -eq 0 && "$matching_signing_output" == *'PASS: local upload-keystore candidate SHA-256'* ]] || {
  printf 'FAIL: matching signing fixture (%s): %s\n' "$matching_signing_status" "$matching_signing_output" >&2
  exit 1
}
[[ "$wrong_signing_status" -eq 1 &&
  "$wrong_signing_output" == *'does not match the configured upload-candidate fingerprint'* ]] || {
  printf 'FAIL: wrong signing fixture (%s): %s\n' "$wrong_signing_status" "$wrong_signing_output" >&2
  exit 1
}
printf '%s\n' 'PASS: signing-check accepts only the configured certificate fingerprint and rejects a different signer.'

ANDROID_HOME="$temp_dir/sdk" bash "$ROOT/scripts/android-toolchain.sh" check
printf 'Pkg.Revision=35.0.0\n' > "$temp_dir/sdk/build-tools/36.0.0/source.properties"
if ANDROID_HOME="$temp_dir/sdk" bash "$ROOT/scripts/android-toolchain.sh" check >/dev/null 2>&1; then
  printf '%s\n' 'FAIL: mismatched Build Tools revision was accepted.' >&2
  exit 1
fi
printf 'Pkg.Revision=36.0.0\n' > "$temp_dir/sdk/build-tools/36.0.0/source.properties"
printf '%s\n' 'PASS: Build Tools checks require the single configured revision.'

cat > "$temp_dir/readelf" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == -h ]]; then
  if grep -Fq ELF32 "$2"; then
    printf '  Class: ELF32\n'
  else
    printf '  Class: ELF64\n'
  fi
elif [[ "$1" == -lW ]]; then
  if grep -Fq ELF32 "$2"; then
    printf '  LOAD 0x000000 0x000000 0x000000 0x01000 0x01000 R E 0x1000\n'
  else
    printf '  LOAD 0x000000 0x000000 0x000000 0x04000 0x04000 R E 0x4000\n'
  fi
else
  exit 2
fi
STUB
chmod +x "$temp_dir/readelf"

mkdir -p "$temp_dir/empty" "$temp_dir/missing/base/lib/x86_64" \
  "$temp_dir/good/base/lib/arm64-v8a" "$temp_dir/good/base/lib/x86_64" \
  "$temp_dir/good/base/lib/armeabi-v7a" "$temp_dir/apk/base/lib/arm64-v8a"
printf 'manifest\n' > "$temp_dir/empty/manifest.txt"
printf ELF64 > "$temp_dir/missing/base/lib/x86_64/libonly.so"
printf ELF64 > "$temp_dir/good/base/lib/arm64-v8a/libarm.so"
printf ELF64 > "$temp_dir/good/base/lib/x86_64/libx86.so"
printf ELF32 > "$temp_dir/good/base/lib/armeabi-v7a/lib32.so"
printf ELF64 > "$temp_dir/apk/base/lib/arm64-v8a/libarm.so"
(
  cd "$temp_dir/empty"
  zip -q "$temp_dir/empty.aab" manifest.txt
  cd "$temp_dir/missing"
  zip -qr "$temp_dir/missing.aab" base
  cd "$temp_dir/good"
  zip -qr "$temp_dir/good.aab" base
  cd "$temp_dir/apk"
  zip -qr "$temp_dir/test.apk" base
)

set +e
empty_output="$(READELF="$temp_dir/readelf" bash "$ROOT/scripts/check-16kb.sh" --elf-only "$temp_dir/empty.aab" 2>&1)"
empty_status=$?
missing_output="$(READELF="$temp_dir/readelf" bash "$ROOT/scripts/check-16kb.sh" --elf-only "$temp_dir/missing.aab" 2>&1)"
missing_status=$?
good_output="$(READELF="$temp_dir/readelf" bash "$ROOT/scripts/check-16kb.sh" --elf-only "$temp_dir/good.aab" 2>&1)"
good_status=$?
set -e
[[ "$empty_status" -eq 1 && "$empty_output" == *'contains no native .so files'* ]] || {
  printf 'FAIL: empty-library archive check (%s): %s\n' "$empty_status" "$empty_output" >&2
  exit 1
}
[[ "$missing_status" -eq 1 && "$missing_output" == *'missing required native ABI arm64-v8a'* ]] || {
  printf 'FAIL: missing-ABI archive check (%s): %s\n' "$missing_status" "$missing_output" >&2
  exit 1
}
[[ "$good_status" -eq 2 && "$good_output" == *'PASS: AAB:base/lib/arm64-v8a/libarm.so ELF PT_LOAD alignment(s)'* ]] || {
  printf 'FAIL: valid native inventory check (%s): %s\n' "$good_status" "$good_output" >&2
  exit 1
}
[[ "$good_output" == *'ABI(s): arm64-v8a armeabi-v7a x86_64'* ]] || {
  printf 'FAIL: native ABI inventory was incomplete or unexpected: %s\n' "$good_output" >&2
  exit 1
}
[[ "$good_output" == *'NOT APPLICABLE: AAB:base/lib/armeabi-v7a/lib32.so'* ]] || {
  printf 'FAIL: 32-bit native inventory was not marked NOT APPLICABLE: %s\n' "$good_output" >&2
  exit 1
}
[[ "$good_output" == *'APK ZIP alignment, local APK signature, Bundletool APK-set, and Play-generated split APK validations were omitted.'* ]] || {
  printf 'FAIL: ELF-only mode did not identify omitted APK checks: %s\n' "$good_output" >&2
  exit 1
}
printf '%s\n' 'PASS: native inventory rejects empty/missing required ABIs, reports every ABI, and separates 32-bit NOT APPLICABLE from 64-bit PASS.'

TOOL_LOG="$temp_dir/tool-log" ANDROID_HOME="$temp_dir/sdk" READELF="$temp_dir/readelf" \
  bash "$ROOT/scripts/check-16kb.sh" --apk-only "$temp_dir/test.apk" > "$temp_dir/apk-check-output" 2>&1 || apk_status=$?
[[ "${apk_status:-0}" -eq 2 ]]
grep -Fq 'zipalign -c -P 16 4' "$temp_dir/tool-log"
grep -Fq 'apksigner verify --verbose' "$temp_dir/tool-log"
grep -Fq 'STATUS: NOT VERIFIED: required 16 KB release evidence is incomplete' "$temp_dir/apk-check-output"
printf '%s\n' 'PASS: APK ZIP alignment and signing are distinct checks; split APK distribution remains NOT VERIFIED.'

grep -Fq 'tasks.register<Exec>("verifyReleaseEligibility")' "$ROOT/app/build.gradle.kts"
grep -Fq 'dependsOn(verifyReleaseEligibility)' "$ROOT/app/build.gradle.kts"
grep -Fq 'STATUS: READY:' "$ROOT/release.sh"
grep -Fq 'STATUS: NOT VERIFIED:' "$ROOT/release.sh"
! grep -Fq 'my-upload-key.jks' "$ROOT/app/build.gradle.kts"
! grep -Eq 'secrets\.|UPLOAD_CERT_SHA|PLAY_APP_SIGNING_CERT_SHA|:app:bundleRelease|:app:assembleRelease' \
  "$ROOT/.github/workflows/android-ci.yml"
grep -Fq 'environment:' "$ROOT/.github/workflows/authorized-release.yml"
grep -Fq 'name: play-release-approval' "$ROOT/.github/workflows/authorized-release.yml"
grep -Fq './release.sh release-check' "$ROOT/.github/workflows/authorized-release.yml"
grep -Fq 'github.ref == '\''refs/heads/main'\''' "$ROOT/.github/workflows/authorized-release.yml"
printf '%s\n' 'PASS: release signing has no fallback; unprivileged CI has no signing secrets and authorized workflow gates release checks.'
