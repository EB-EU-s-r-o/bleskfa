#!/usr/bin/env bash
set +x
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temp_dir="$(mktemp -d)"
fixture="$temp_dir/project"
sdk="$temp_dir/sdk"
fake_tools="$temp_dir/tools"
readonly play_cert="A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1A1"

cleanup() {
  find "$temp_dir" -depth -type f -delete
  find "$temp_dir" -depth -type d -empty -delete
}
trap cleanup EXIT

mkdir -p "$fixture/scripts" "$fixture/app" "$fixture/play-splits" "$fixture/tooling" \
  "$sdk/build-tools/36.0.0" "$fake_tools"
cp "$ROOT/scripts/check-16kb.sh" "$ROOT/scripts/android-toolchain.sh" "$fixture/scripts/"
printf 'fake pinned bundletool jar for isolated test fixture\n' > "$fixture/tooling/bundletool-test.jar"
bundletool_test_sha="$(sha256sum "$fixture/tooling/bundletool-test.jar" | awk '{print $1}')"
cat > "$fixture/gradle.properties" <<'PROPERTIES'
android.buildToolsVersion=36.0.0
android.bundletoolVersion=1.18.3
android.nativeRequiredAbis=arm64-v8a
PROPERTIES
printf 'android.bundletoolSha256=%s\n' "$bundletool_test_sha" >> "$fixture/gradle.properties"
cat > "$fixture/scripts/release-signing-config.sh" <<CONFIG
PLAY_APP_SIGNING_CERT_SHA1="$(printf '1%.0s' {1..40})"
PLAY_APP_SIGNING_CERT_SHA256="$play_cert"
PLAY_APP_SIGNING_CERT_APPROVED="true"
CONFIG
printf 'Pkg.Revision=36.0.0\n' > "$sdk/build-tools/36.0.0/source.properties"

cat > "$sdk/build-tools/36.0.0/zipalign" <<'STUB'
#!/usr/bin/env bash
[[ "${FAIL_ZIPALIGN:-false}" != true ]]
STUB
cat > "$sdk/build-tools/36.0.0/apksigner" <<'STUB'
#!/usr/bin/env bash
if [[ "${1:-}" == verify ]]; then
  if [[ " $* " == *' --print-certs '* ]]; then
    printf 'Signer #1 certificate SHA-256 digest: %s\n' "${SIGNER_SHA:-}"
  fi
  exit 0
fi
exit 2
STUB
cat > "$fake_tools/readelf" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  -h)
    if grep -Fq ELF32 "$2"; then
      printf '  Class: ELF32\n'
    else
      printf '  Class: ELF64\n'
    fi
    ;;
  -lW)
    if grep -Fq MISALIGNED "$2"; then
      printf '  LOAD 0x000000 0x000000 0x000000 0x1000 0x1000 R E 0x1000\n'
    elif grep -Fq ELF32 "$2"; then
      printf '  LOAD 0x000000 0x000000 0x000000 0x1000 0x1000 R E 0x1000\n'
    else
      printf '  LOAD 0x000000 0x000000 0x000000 0x4000 0x4000 R E 0x4000\n'
    fi
    ;;
  *) exit 2 ;;
esac
STUB
cat > "$fake_tools/java" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "${1:-}" == -jar && -f "${2:-}" ]]
shift 2
case "${1:-}" in
  version) printf '1.18.3\n' ;;
  validate) exit 0 ;;
  build-apks)
    output=""
    for argument in "$@"; do
      case "$argument" in --output=*) output="${argument#--output=}" ;; esac
    done
    [[ -n "$output" && -f "$TEST_APKS" ]]
    cp "$TEST_APKS" "$output"
    ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$sdk/build-tools/36.0.0/zipalign" "$sdk/build-tools/36.0.0/apksigner" \
  "$fake_tools/readelf" "$fake_tools/java"

make_archive() {
  local output="$1" abi="$2" payload="$3" work="$temp_dir/archive-work"
  mkdir -p "$work/base/lib/$abi"
  printf '%s\n' "$payload" > "$work/base/lib/$abi/libfixture.so"
  (cd "$work" && zip -qr "$output" base)
  find "$work" -depth -type f -delete
  find "$work" -depth -type d -empty -delete
}

make_archive "$fixture/app/release.aab" arm64-v8a ELF64
make_archive "$fixture/app/release.apk" arm64-v8a ELF64
mkdir -p "$temp_dir/apkset/splits"
cp "$fixture/app/release.apk" "$temp_dir/apkset/splits/base-arm64.apk"
(cd "$temp_dir/apkset" && zip -qr "$temp_dir/bundletool.apks" splits)
cp "$fixture/app/release.apk" "$fixture/play-splits/base-arm64.apk"

write_play_manifest() {
  python3 - "$fixture/app/release.aab" "$fixture/play-splits" "$1" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

aab = Path(sys.argv[1])
directory = Path(sys.argv[2])
complete = sys.argv[3] == "true"
apk = directory / "base-arm64.apk"
manifest = {
    "source": "google-play",
    "complete": complete,
    "aab_sha256": hashlib.sha256(aab.read_bytes()).hexdigest(),
    "device_specs": ["arm64-16kb-api35"],
    "abis": ["arm64-v8a"],
    "apk_sha256": {"base-arm64.apk": hashlib.sha256(apk.read_bytes()).hexdigest()},
}
(directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
PY
}

write_play_manifest true

check() {
  local label="$1"
  shift
  local output="$temp_dir/$label.out" status=0
  if env ANDROID_HOME="$sdk" READELF="$fake_tools/readelf" \
    BUNDLETOOL_JAR="$fixture/tooling/bundletool-test.jar" JAVA_HOME="" \
    TEST_APKS="$temp_dir/bundletool.apks" SIGNER_SHA="$play_cert" PATH="$fake_tools:$PATH" \
    bash "$fixture/scripts/check-16kb.sh" "$@" >"$output" 2>&1; then
    status=0
  else
    status=$?
  fi
  printf '%s %s\n' "$label" "$status"
  CHECK_OUTPUT="$output"
  CHECK_STATUS="$status"
}

check good "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits"
[[ "$CHECK_STATUS" -eq 0 ]] || { cat "$CHECK_OUTPUT" >&2; exit 1; }
grep -Fq 'STATUS: PASS:' "$CHECK_OUTPUT"
grep -Fq 'Bundletool split splits/base-arm64.apk' "$CHECK_OUTPUT"
grep -Fq 'Play split base-arm64.apk signature matches' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: fully evidenced AAB, local APK set, and Play split validation returns 0.'

if env ANDROID_HOME="$sdk" READELF="$fake_tools/readelf" FAIL_ZIPALIGN=true \
  BUNDLETOOL_JAR="$fixture/tooling/bundletool-test.jar" JAVA_HOME="" \
  TEST_APKS="$temp_dir/bundletool.apks" SIGNER_SHA="$play_cert" PATH="$fake_tools:$PATH" \
  bash "$fixture/scripts/check-16kb.sh" "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits" >"$temp_dir/bad_zip_alignment.out" 2>&1; then
  status=0
else
  status=$?
fi
[[ "$status" -eq 1 ]]
grep -Fq 'failed zipalign -P 16 verification' "$temp_dir/bad_zip_alignment.out"
printf '%s\n' 'PASS: invalid APK ZIP alignment fails independently with exit 1.'

wrong_cert="$(printf 'B%.0s' {1..64})"
sed -i "s/^PLAY_APP_SIGNING_CERT_SHA256=.*/PLAY_APP_SIGNING_CERT_SHA256=\"$wrong_cert\"/" \
  "$fixture/scripts/release-signing-config.sh"
check wrong_play_signer "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'signer does not match the approved Play App Signing certificate' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: Play split signed by the wrong certificate fails with exit 1.'
sed -i "s/^PLAY_APP_SIGNING_CERT_SHA256=.*/PLAY_APP_SIGNING_CERT_SHA256=\"$play_cert\"/" \
  "$fixture/scripts/release-signing-config.sh"

sed -i 's/^PLAY_APP_SIGNING_CERT_APPROVED=.*/PLAY_APP_SIGNING_CERT_APPROVED="false"/' \
  "$fixture/scripts/release-signing-config.sh"
check missing_play_approval "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits"
[[ "$CHECK_STATUS" -eq 2 ]]
grep -Fq 'Approved Play App Signing SHA-256 is required' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: missing Play signing approval returns NOT VERIFIED (2).'
sed -i 's/^PLAY_APP_SIGNING_CERT_APPROVED=.*/PLAY_APP_SIGNING_CERT_APPROVED="true"/' \
  "$fixture/scripts/release-signing-config.sh"

check no_play_evidence "$fixture/app/release.aab" "$fixture/app/release.apk"
[[ "$CHECK_STATUS" -eq 2 ]]
grep -Fq 'Google Play-generated split APK validation was not supplied' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: missing Play-generated split evidence returns NOT VERIFIED (2).'

if env ANDROID_HOME="$sdk" READELF="$fake_tools/readelf" \
  BUNDLETOOL_JAR=/missing/bundletool.jar JAVA_HOME="" \
  SIGNER_SHA="$play_cert" PATH="$fake_tools:$PATH" \
  bash "$fixture/scripts/check-16kb.sh" "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits" >"$temp_dir/missing_bundletool.out" 2>&1; then
  status=0
else
  status=$?
fi
[[ "$status" -eq 2 ]]
grep -Fq 'Pinned Bundletool 1.18.3 is unavailable' "$temp_dir/missing_bundletool.out"
printf '%s\n' 'PASS: unavailable pinned Bundletool returns NOT VERIFIED (2).'

printf 'tampered Bundletool jar\n' > "$fixture/tooling/bundletool-test.jar"
check wrong_bundletool_hash "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'Bundletool jar SHA-256 does not match' "$CHECK_OUTPUT"
printf 'fake pinned bundletool jar for isolated test fixture\n' > "$fixture/tooling/bundletool-test.jar"
printf '%s\n' 'PASS: a tampered Bundletool distribution fails closed with exit 1.'

python3 - "$fixture/play-splits/manifest.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text(encoding="utf-8"))
data["apk_sha256"]["base-arm64.apk"] = "0" * 64
path.write_text(json.dumps(data), encoding="utf-8")
PY
check bad_play_hash "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'Play split APK SHA-256 mismatch' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: altered Play split evidence hash is rejected with exit 1.'
write_play_manifest false
check incomplete_play_set "$fixture/app/release.aab" "$fixture/app/release.apk" \
  --play-splits-dir "$fixture/play-splits"
[[ "$CHECK_STATUS" -eq 2 ]]
printf '%s\n' 'PASS: explicitly incomplete Play split coverage returns NOT VERIFIED (2).'
write_play_manifest true

mkdir -p "$temp_dir/empty-root"
printf 'manifest\n' > "$temp_dir/empty-root/manifest.txt"
(cd "$temp_dir/empty-root" && zip -q "$temp_dir/empty.aab" manifest.txt)
check empty_inventory --elf-only "$temp_dir/empty.aab"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'contains no native .so files' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: empty required native inventory fails with exit 1.'

make_archive "$temp_dir/x86-only.aab" x86_64 ELF64
check x86_only --elf-only "$temp_dir/x86-only.aab"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'missing required native ABI arm64-v8a' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: x86_64-only AAB fails the arm64-v8a requirement.'

make_archive "$temp_dir/32bit-only.aab" armeabi-v7a ELF32
check bit32_only --elf-only "$temp_dir/32bit-only.aab"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'missing required native ABI arm64-v8a' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: 32-bit-only AAB fails the required 64-bit ABI check.'

make_archive "$temp_dir/misaligned.aab" arm64-v8a MISALIGNED
check misaligned_elf --elf-only "$temp_dir/misaligned.aab"
[[ "$CHECK_STATUS" -eq 1 ]]
grep -Fq 'PT_LOAD alignment 0x1000' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: misaligned 64-bit ELF PT_LOAD segment fails with exit 1.'

sed -i '/^android.nativeRequiredAbis=/d' "$fixture/gradle.properties"
check missing_abi_config --elf-only "$fixture/app/release.aab"
[[ "$CHECK_STATUS" -eq 2 ]]
grep -Fq 'does not define android.nativeRequiredAbis' "$CHECK_OUTPUT"
printf '%s\n' 'PASS: missing native ABI configuration returns NOT VERIFIED (2).'
printf 'android.nativeRequiredAbis=arm64-v8a\n' >> "$fixture/gradle.properties"

mkdir -p "$temp_dir/missing-sdk"
if env ANDROID_HOME="$temp_dir/missing-sdk" READELF="$fake_tools/readelf" \
  BUNDLETOOL_JAR="$fixture/tooling/bundletool-test.jar" JAVA_HOME="" \
  TEST_APKS="$temp_dir/bundletool.apks" PATH="$fake_tools:$PATH" \
  bash "$fixture/scripts/check-16kb.sh" --apk-only "$fixture/app/release.apk" \
  >"$temp_dir/missing_build_tools.out" 2>&1; then
  status=0
else
  status=$?
fi
[[ "$status" -eq 2 ]]
grep -Fq 'configured Android Build Tools zipalign is unavailable' "$temp_dir/missing_build_tools.out"
printf '%s\n' 'PASS: missing configured Android Build Tools returns NOT VERIFIED (2).'

printf '%s\n' 'PASS: Wave 2E-A 16 KB regression cases completed.'
