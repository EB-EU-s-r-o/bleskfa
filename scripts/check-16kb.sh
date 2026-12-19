#!/usr/bin/env bash
set +x
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/android-toolchain.sh"

CHECK_STATUS=0
NATIVE_CONFIG_KNOWN=false
NATIVE_CONFIG_NONE=false
NATIVE_REQUIREMENT_AVAILABLE=false
BUNDLETOOL_READY=false
ZIPALIGN_BIN=""
APKSIGNER_BIN=""
READELF_BIN="${READELF:-}"
declare -a REQUIRED_ABIS=()
declare -a LAST_ARCHIVE_ABIS=()
declare -A AAB_ABIS=()
declare -A UNIVERSAL_APK_ABIS=()
declare -A BUNDLETOOL_ABIS=()
declare -A PLAY_ABIS=()

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  CHECK_STATUS=1
}

not_verified() {
  printf 'NOT VERIFIED: %s\n' "$*" >&2
  if [[ "$CHECK_STATUS" -eq 0 ]]; then
    CHECK_STATUS=2
  fi
}

usage() {
  printf '%s\n' \
    'Usage: bash scripts/check-16kb.sh <release.aab> <release.apk> [--play-splits-dir DIR]' \
    '       bash scripts/check-16kb.sh --elf-only <bundle.aab>' \
    '       bash scripts/check-16kb.sh --apk-only <apk>' \
    'Play split evidence requires manifest.json with source, complete, aab_sha256,' \
    'device_specs, abis, and an apk_sha256 map. See docs/release-signing-and-smoke-test.md.'
}

read_property() {
  local key="$1" file="$ROOT/gradle.properties"
  local -a values=()
  [[ -f "$file" ]] || return 2
  mapfile -t values < <(awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print}' "$file")
  [[ "${#values[@]}" -gt 0 ]] || return 2
  [[ "${#values[@]}" -eq 1 ]] || return 1
  printf '%s\n' "${values[0]}"
}

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

load_native_abi_config() {
  local value rc abi
  if value="$(read_property android.nativeRequiredAbis)"; then
    NATIVE_CONFIG_KNOWN=true
  else
    rc=$?
    if [[ "$rc" -eq 2 ]]; then
      not_verified 'gradle.properties does not define android.nativeRequiredAbis; native inventory cannot be classified.'
    else
      fail 'gradle.properties defines android.nativeRequiredAbis more than once.'
    fi
    return
  fi

  if [[ "$value" == none ]]; then
    NATIVE_CONFIG_NONE=true
    NATIVE_REQUIREMENT_AVAILABLE=true
    return
  fi
  [[ -n "$value" ]] || {
    not_verified 'android.nativeRequiredAbis is empty; use an explicit ABI list or none.'
    return
  }

  local -a configured=()
  IFS=',' read -r -a configured <<< "$value"
  for abi in "${configured[@]}"; do
    abi="$(trim "$abi")"
    case "$abi" in
      arm64-v8a|x86_64|riscv64|armeabi-v7a|x86) ;;
      *) fail "Unsupported ABI '$abi' in android.nativeRequiredAbis."; return ;;
    esac
    for existing in "${REQUIRED_ABIS[@]}"; do
      [[ "$existing" != "$abi" ]] || {
        fail "Duplicate ABI '$abi' in android.nativeRequiredAbis."
        return
      }
    done
    REQUIRED_ABIS+=("$abi")
  done
  NATIVE_REQUIREMENT_AVAILABLE=true
}

load_tool_paths() {
  local version tool_status
  if [[ -z "$READELF_BIN" ]]; then
    READELF_BIN="$(command -v readelf || command -v llvm-readelf || true)"
  fi
  if [[ -z "$READELF_BIN" || ! -x "$READELF_BIN" ]]; then
    READELF_BIN=""
    not_verified 'readelf or llvm-readelf is required to inspect ELF PT_LOAD segments.'
  fi

  if command -v unzip >/dev/null 2>&1; then
    :
  else
    not_verified 'unzip is required to inspect AAB, APK, and APK-set contents.'
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    :
  else
    not_verified 'sha256sum is required to bind Play split evidence to the exact AAB.'
  fi

  if ZIPALIGN_BIN="$(android_build_tool zipalign 2>/dev/null)"; then
    :
  else
    ZIPALIGN_BIN=""
    not_verified 'The configured Android Build Tools zipalign is unavailable.'
  fi
  if APKSIGNER_BIN="$(android_build_tool apksigner 2>/dev/null)"; then
    :
  else
    APKSIGNER_BIN=""
    not_verified 'The configured Android Build Tools apksigner is unavailable.'
  fi

  if version="$(read_property android.bundletoolVersion)"; then
    if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      fail 'android.bundletoolVersion must be a semantic version.'
      return
    fi
  else
    tool_status=$?
    if [[ "$tool_status" -eq 2 ]]; then
      not_verified 'gradle.properties does not define android.bundletoolVersion.'
    else
      fail 'gradle.properties defines android.bundletoolVersion more than once.'
    fi
    return
  fi

  local expected_sha actual_sha java_bin version_output
  if expected_sha="$(read_property android.bundletoolSha256)"; then
    [[ "$expected_sha" =~ ^[[:xdigit:]]{64}$ ]] || {
      fail 'android.bundletoolSha256 must be a 64-character SHA-256 digest.'
      return
    }
    expected_sha="${expected_sha,,}"
  else
    tool_status=$?
    if [[ "$tool_status" -eq 2 ]]; then
      not_verified 'gradle.properties does not define android.bundletoolSha256.'
    else
      fail 'gradle.properties defines android.bundletoolSha256 more than once.'
    fi
    return
  fi

  if [[ -z "${BUNDLETOOL_JAR:-}" || ! -f "$BUNDLETOOL_JAR" ]]; then
    not_verified "Pinned Bundletool $version is unavailable; set BUNDLETOOL_JAR to its verified all-in-one jar."
    return
  fi
  if ! command -v sha256sum >/dev/null 2>&1; then
    not_verified 'sha256sum is required to verify the pinned Bundletool jar.'
    return
  fi
  actual_sha="$(sha256sum "$BUNDLETOOL_JAR" | awk '{print tolower($1)}')"
  if [[ "$actual_sha" != "$expected_sha" ]]; then
    fail "Bundletool jar SHA-256 does not match the pinned android.bundletoolSha256 (version $version)."
    return
  fi
  if [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]]; then
    java_bin="$JAVA_HOME/bin/java"
  else
    java_bin="$(command -v java || true)"
  fi
  if [[ -z "$java_bin" ]]; then
    not_verified 'Java is required to run the pinned Bundletool jar.'
    return
  fi
  BUNDLETOOL_EXECUTABLE="$java_bin"
  BUNDLETOOL_ARGUMENT="$BUNDLETOOL_JAR"

  if ! version_output="$(run_bundletool version 2>&1)"; then
    fail 'Bundletool could not report its version.'
    return
  fi
  if [[ "$(printf '%s' "$version_output" | tail -n 1 | tr -d '\r')" != "$version" ]]; then
    fail "Bundletool version does not match pinned version $version."
    return
  fi
  EXPECTED_BUNDLETOOL_VERSION="$version"
  BUNDLETOOL_READY=true
}

run_bundletool() {
  "$BUNDLETOOL_EXECUTABLE" -jar "$BUNDLETOOL_ARGUMENT" "$@"
}

check_archive_readable() {
  local archive="$1" label="$2"
  if ! command -v unzip >/dev/null 2>&1; then
    not_verified "unzip is unavailable; $label contents cannot be inspected."
    return 1
  fi
  if ! unzip -tq "$archive" >/dev/null 2>&1; then
    fail "$label is not a readable ZIP archive: $archive."
    return 1
  fi
  return 0
}

is_64_bit_abi() {
  case "$1" in
    arm64-v8a|x86_64|riscv64) return 0 ;;
    armeabi-v7a|x86) return 1 ;;
    *) return 2 ;;
  esac
}

check_required_abis() {
  local label="$1"
  shift
  local -a observed=("$@")
  local required present

  [[ "$NATIVE_REQUIREMENT_AVAILABLE" == true ]] || return
  if [[ "$NATIVE_CONFIG_NONE" == true ]]; then
    if [[ "${#observed[@]}" -gt 0 ]]; then
      fail "$label contains native libraries although android.nativeRequiredAbis=none."
    else
      printf 'NOT APPLICABLE: %s contains no native libraries and the project explicitly configures no required ABI.\n' "$label"
    fi
    return
  fi
  if [[ "${#observed[@]}" -eq 0 ]]; then
    fail "$label has an empty native library inventory; required ABI(s): ${REQUIRED_ABIS[*]}."
    return
  fi
  for required in "${REQUIRED_ABIS[@]}"; do
    present=false
    for abi in "${observed[@]}"; do
      [[ "$abi" == "$required" ]] && present=true
    done
    [[ "$present" == true ]] || fail "$label is missing required native ABI $required."
  done
}

inspect_native_archive() {
  local archive="$1" label="$2" temp_dir="$3" require_abis="$4"
  local entries_output entry rest abi elf_path header_output program_headers elf_class
  local alignment alignment_value segment_count native_count=0 index=0 file_failures
  local -a libraries=() alignments=()
  LAST_ARCHIVE_ABIS=()

  check_archive_readable "$archive" "$label" || return
  if ! entries_output="$(unzip -Z1 "$archive" 2>/dev/null)"; then
    fail "Could not list ZIP entries in $label."
    return
  fi
  while IFS= read -r entry; do
    [[ "$entry" =~ (^|/)lib/[^/]+/[^/]+\.so$ ]] && libraries+=("$entry")
  done <<< "$entries_output"

  if [[ "${#libraries[@]}" -eq 0 ]]; then
    if [[ "$require_abis" == true && "$NATIVE_REQUIREMENT_AVAILABLE" == true && "$NATIVE_CONFIG_NONE" != true ]]; then
      fail "$label contains no native .so files; configured required ABI(s): ${REQUIRED_ABIS[*]}."
    elif [[ "$NATIVE_CONFIG_NONE" == true ]]; then
      printf 'NOT APPLICABLE: %s contains no native libraries.\n' "$label"
    elif [[ "$NATIVE_REQUIREMENT_AVAILABLE" != true ]]; then
      not_verified "$label has an empty native inventory, but the project's required ABI configuration is unavailable."
    else
      printf 'NOT APPLICABLE: %s contains no native libraries.\n' "$label"
    fi
    return
  fi

  for entry in "${libraries[@]}"; do
    rest="${entry#*lib/}"
    abi="${rest%%/*}"
    case "$abi" in
      arm64-v8a|x86_64|riscv64|armeabi-v7a|x86) ;;
      *) fail "Unrecognized Android ABI '$abi' in $label:$entry."; continue ;;
    esac
    LAST_ARCHIVE_ABIS+=("$abi")
    native_count=$((native_count + 1))
    elf_path="$temp_dir/elf-${label//[^A-Za-z0-9]/_}-$index.so"
    index=$((index + 1))
    printf 'INSPECT: %s:%s (ABI %s)\n' "$label" "$entry" "$abi"
    if ! unzip -p "$archive" "$entry" > "$elf_path"; then
      fail "Could not extract $entry from $label."
      continue
    fi
    if [[ -z "$READELF_BIN" ]]; then
      printf 'NOT VERIFIED: %s:%s ELF PT_LOAD alignment could not be inspected without readelf.\n' "$label" "$entry"
      continue
    fi
    if ! header_output="$(LC_ALL=C "$READELF_BIN" -h "$elf_path" 2>&1)"; then
      fail "readelf could not parse $label:$entry."
      continue
    fi
    elf_class="$(awk -F: '/Class:/ {gsub(/[[:space:]]/, "", $2); print $2; exit}' <<< "$header_output")"
    if ! program_headers="$(LC_ALL=C "$READELF_BIN" -lW "$elf_path" 2>&1)"; then
      fail "readelf could not inspect PT_LOAD segments in $label:$entry."
      continue
    fi
    mapfile -t alignments < <(awk '$1 == "LOAD" {print $NF}' <<< "$program_headers")
    segment_count="${#alignments[@]}"
    if (( segment_count == 0 )); then
      fail "No PT_LOAD segments found in $label:$entry."
      continue
    fi

    if is_64_bit_abi "$abi"; then
      file_failures=0
      if [[ "$elf_class" != ELF64 ]]; then
        fail "$label:$entry is $elf_class, expected ELF64 for ABI $abi."
        file_failures=$((file_failures + 1))
      fi
      for alignment in "${alignments[@]}"; do
        if [[ ! "$alignment" =~ ^0x[[:xdigit:]]+$ ]]; then
          fail "Unrecognized PT_LOAD alignment '$alignment' in $label:$entry."
          file_failures=$((file_failures + 1))
          continue
        fi
        alignment_value=$((alignment))
        if (( alignment_value < 16384 || (alignment_value & (alignment_value - 1)) != 0 )); then
          fail "$label:$entry PT_LOAD alignment $alignment is not a power of two >= 0x4000."
          file_failures=$((file_failures + 1))
        fi
      done
      if (( file_failures == 0 )); then
        printf 'PASS: %s:%s ELF PT_LOAD alignment(s): %s\n' "$label" "$entry" "${alignments[*]}"
      fi
    else
      if [[ "$elf_class" != ELF32 ]]; then
        fail "$label:$entry is $elf_class, expected ELF32 for ABI $abi."
      else
        printf 'NOT APPLICABLE: %s:%s uses 32-bit ABI %s; PT_LOAD alignment(s) recorded, not counted as 64-bit 16 KB evidence: %s\n' \
          "$label" "$entry" "$abi" "${alignments[*]}"
      fi
    fi
  done

  mapfile -t LAST_ARCHIVE_ABIS < <(printf '%s\n' "${LAST_ARCHIVE_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort -u)
  printf 'INVENTORY: %s native ELF file(s) in %s; ABI(s): %s\n' \
    "$native_count" "$label" "${LAST_ARCHIVE_ABIS[*]:-none}"
  if [[ "$require_abis" == true ]]; then
    check_required_abis "$label" "${LAST_ARCHIVE_ABIS[@]}"
  fi
}

add_abis_to_map() {
  local map_name="$1" abi
  shift
  for abi in "$@"; do
    case "$map_name" in
      AAB_ABIS) AAB_ABIS["$abi"]=1 ;;
      UNIVERSAL_APK_ABIS) UNIVERSAL_APK_ABIS["$abi"]=1 ;;
      BUNDLETOOL_ABIS) BUNDLETOOL_ABIS["$abi"]=1 ;;
      PLAY_ABIS) PLAY_ABIS["$abi"]=1 ;;
    esac
  done
}

check_zip_alignment() {
  local apk="$1" label="$2"
  if [[ -z "$ZIPALIGN_BIN" ]]; then
    return
  fi
  if "$ZIPALIGN_BIN" -c -P 16 4 "$apk"; then
    printf 'PASS: %s ZIP alignment verified with zipalign -c -P 16 4.\n' "$label"
  else
    fail "$label failed zipalign -P 16 verification."
  fi
}

check_local_apk_signature() {
  local apk="$1" label="$2"
  if [[ -z "$APKSIGNER_BIN" ]]; then
    return
  fi
  if "$APKSIGNER_BIN" verify --verbose "$apk"; then
    printf 'PASS: %s APK signature verified; signer identity is checked by release.sh.\n' "$label"
  else
    fail "$label APK signature verification failed."
  fi
}

build_and_inspect_bundletool_apks() {
  local bundle="$1" temp_dir="$2" output="$temp_dir/bundletool.apks"
  local entries_output entry index=0 apk_path label
  local -a apk_entries=()

  if [[ "$BUNDLETOOL_READY" != true ]]; then
    not_verified 'AAB-derived APK-set inspection was not performed because the pinned Bundletool is unavailable.'
    return
  fi
  if run_bundletool validate "--bundle=$bundle"; then
    printf '%s\n' 'PASS: Bundletool validated the AAB.'
  else
    fail 'Bundletool rejected the AAB.'
    return
  fi
  if run_bundletool build-apks "--bundle=$bundle" "--output=$output" --mode=default --overwrite; then
    printf '%s\n' 'PASS: Bundletool generated the complete local APK-set archive (all supported targeting variants, not Play-generated artifacts).'
  else
    fail 'Bundletool could not generate an APK set from the AAB.'
    return
  fi
  check_archive_readable "$output" 'Bundletool APK set' || return
  if ! entries_output="$(unzip -Z1 "$output" 2>/dev/null)"; then
    fail 'Could not list entries in the Bundletool APK set.'
    return
  fi
  while IFS= read -r entry; do
    [[ "$entry" == *.apk ]] && apk_entries+=("$entry")
  done <<< "$entries_output"
  if [[ "${#apk_entries[@]}" -eq 0 ]]; then
    fail 'Bundletool APK set contains no APK files.'
    return
  fi

  for entry in "${apk_entries[@]}"; do
    index=$((index + 1))
    apk_path="$temp_dir/bundletool-split-$index.apk"
    label="Bundletool split $entry"
    if ! unzip -p "$output" "$entry" > "$apk_path"; then
      fail "Could not extract $entry from the Bundletool APK set."
      continue
    fi
    printf 'INSPECT APK: %s\n' "$label"
    check_zip_alignment "$apk_path" "$label"
    inspect_native_archive "$apk_path" "$label" "$temp_dir" false
    add_abis_to_map BUNDLETOOL_ABIS "${LAST_ARCHIVE_ABIS[@]}"
  done
  printf 'BUNDLETOOL INVENTORY: %s APK file(s); ABI(s): %s\n' \
    "${#apk_entries[@]}" "$(printf '%s\n' "${!BUNDLETOOL_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort | paste -sd ' ' -)"
  check_required_abis 'Bundletool APK set' "${!BUNDLETOOL_ABIS[@]}"
  printf '%s\n' 'NOT VERIFIED: locally generated Bundletool APK splits are not Google Play-generated delivery artifacts.'
}

validate_play_manifest() {
  local manifest="$1" expected_aab_sha="$2" directory="$3" rc
  if ! command -v python3 >/dev/null 2>&1; then
    not_verified 'python3 is required to validate the Play split evidence manifest.'
    return
  fi
  python3 - "$manifest" "$expected_aab_sha" "$directory" "${REQUIRED_ABIS[*]}" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

manifest_path = Path(sys.argv[1])
expected_aab_sha = sys.argv[2].lower()
root = Path(sys.argv[3]).resolve()
required_abis = set(sys.argv[4].split())

def incomplete(message):
    print(f"NOT VERIFIED: {message}", file=sys.stderr)
    raise SystemExit(2)

def invalid(message):
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)

try:
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError) as error:
    invalid(f"Play split evidence manifest is unreadable or invalid JSON: {error}")
if not isinstance(data, dict):
    invalid("Play split evidence manifest must be a JSON object.")

if data.get("source") != "google-play":
    incomplete("Play split manifest does not assert Google Play as the artifact source.")
if data.get("complete") is not True:
    incomplete("Play split manifest does not declare a complete device-split set.")
manifest_aab_sha = data.get("aab_sha256")
if not isinstance(manifest_aab_sha, str) or manifest_aab_sha.lower() != expected_aab_sha:
    invalid("Play split manifest AAB SHA-256 does not match the inspected release AAB.")

device_specs = data.get("device_specs")
if not isinstance(device_specs, list) or not device_specs or any(not isinstance(item, str) or not item.strip() for item in device_specs):
    incomplete("Play split manifest must list the device-spec coverage used for the complete set.")

abis = data.get("abis")
if not isinstance(abis, list) or any(not isinstance(item, str) for item in abis) or not required_abis.issubset(set(abis)):
    incomplete(f"Play split manifest does not cover every required ABI: {', '.join(sorted(required_abis))}.")

apk_hashes = data.get("apk_sha256")
if not isinstance(apk_hashes, dict) or not apk_hashes:
    incomplete("Play split manifest must enumerate every APK path and its SHA-256.")

actual_files = sorted(path for path in root.rglob("*.apk") if path.is_file())
if any(path.is_symlink() for path in actual_files):
    invalid("Play split evidence must not contain symlinked APK files.")
actual_paths = {path.relative_to(root).as_posix() for path in actual_files}
if set(apk_hashes) != actual_paths:
    invalid("Play split manifest APK paths do not exactly match the APK files in the evidence directory.")

for relative in sorted(actual_paths):
    path = root / relative
    try:
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
    except OSError as error:
        invalid(f"Could not read Play split APK {relative}: {error}")
    if not isinstance(apk_hashes[relative], str) or apk_hashes[relative].lower() != digest:
        invalid(f"Play split APK SHA-256 mismatch: {relative}.")

print(f"PASS: Play split manifest binds {len(actual_paths)} APK file(s) to the exact AAB SHA-256.")
PY
  rc=$?
  if [[ "$rc" -eq 2 ]]; then
    [[ "$CHECK_STATUS" -eq 1 ]] || CHECK_STATUS=2
  elif [[ "$rc" -ne 0 ]]; then
    CHECK_STATUS=1
  fi
}

check_play_splits() {
  local directory="$1" bundle="$2" expected_aab_sha="$3" manifest cert_sha output signer_sha
  local apk label
  local -a apk_files=()
  local -a cert_values=()

  if [[ ! -d "$directory" ]]; then
    not_verified "Google Play-generated split APK evidence directory is unavailable: $directory."
    return
  fi
  mapfile -t apk_files < <(find "$directory" -type f -name '*.apk' -print | LC_ALL=C sort)
  if [[ "${#apk_files[@]}" -eq 0 ]]; then
    not_verified "No Play split APK files were supplied in $directory."
    return
  fi
  manifest="$directory/manifest.json"
  if [[ ! -f "$manifest" ]]; then
    not_verified 'Play split evidence requires manifest.json with provenance, candidate hash, device coverage, ABI coverage, and APK hashes.'
    return
  fi
  validate_play_manifest "$manifest" "$expected_aab_sha" "$directory"
  [[ "$CHECK_STATUS" -eq 1 ]] && return

  local signing_config="$ROOT/scripts/release-signing-config.sh"
  PLAY_APP_SIGNING_CERT_SHA256=""
  PLAY_APP_SIGNING_CERT_APPROVED=false
  if [[ -f "$signing_config" ]]; then
    source "$signing_config"
  fi
  if [[ "$PLAY_APP_SIGNING_CERT_APPROVED" != true || ! "$PLAY_APP_SIGNING_CERT_SHA256" =~ ^[[:xdigit:]]{64}$ ]]; then
    not_verified 'Approved Play App Signing SHA-256 is required to authenticate Play-generated split APK signatures.'
  fi
  cert_sha="${PLAY_APP_SIGNING_CERT_SHA256^^}"

  for apk in "${apk_files[@]}"; do
    label="Play split ${apk#"$directory"/}"
    printf 'INSPECT APK: %s\n' "$label"
    check_zip_alignment "$apk" "$label"
    inspect_native_archive "$apk" "$label" "$directory" false
    add_abis_to_map PLAY_ABIS "${LAST_ARCHIVE_ABIS[@]}"
    if [[ -z "$APKSIGNER_BIN" ]]; then
      continue
    fi
    if ! output="$("$APKSIGNER_BIN" verify --verbose --print-certs "$apk" 2>&1)"; then
      fail "$label signature verification failed."
      continue
    fi
    mapfile -t cert_values < <(awk -F': ' '/Signer #1 certificate SHA-256 digest:/ {print toupper($2)}' <<< "$output")
    if [[ "${#cert_values[@]}" -ne 1 ]]; then
      fail "$label did not expose exactly one signer SHA-256."
      continue
    fi
    signer_sha="${cert_values[0]//:/}"
    if [[ -n "$cert_sha" && "$signer_sha" != "$cert_sha" ]]; then
      fail "$label signer does not match the approved Play App Signing certificate."
    elif [[ -n "$cert_sha" ]]; then
      printf 'PASS: %s signature matches the approved Play App Signing certificate.\n' "$label"
    fi
  done
  printf 'PLAY SPLIT INVENTORY: %s APK file(s); ABI(s): %s\n' \
    "${#apk_files[@]}" "$(printf '%s\n' "${!PLAY_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort | paste -sd ' ' -)"
  check_required_abis 'Play-generated split APK set' "${!PLAY_ABIS[@]}"
  if [[ "$CHECK_STATUS" -eq 0 ]]; then
    printf '%s\n' 'PASS: supplied Play-generated split files passed ZIP, native ELF, ABI, signature, candidate-hash, and manifest checks.'
    printf '%s\n' 'LIMITATION: Play provenance and completeness are operator-declared in manifest.json; this local check verifies the signed files and declared evidence.'
  fi
}

mode=full
play_splits_dir=""
if [[ "${1:-}" == --elf-only || "${1:-}" == --apk-only ]]; then
  mode="${1#--}"
  shift
fi

if [[ "$mode" == elf-only || "$mode" == apk-only ]]; then
  [[ "$#" -eq 1 ]] || { usage; exit 1; }
  if [[ "$mode" == elf-only ]]; then
    bundle="$1"
    apk=""
  else
    bundle=""
    apk="$1"
  fi
else
  [[ "$#" -ge 2 ]] || { usage; exit 1; }
  bundle="$1"
  apk="$2"
  shift 2
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --play-splits-dir)
        [[ "$#" -ge 2 && -n "$2" ]] || { usage; exit 1; }
        play_splits_dir="$2"
        shift 2
        ;;
      *) usage; exit 1 ;;
    esac
  done
fi

if [[ "$mode" != apk-only && ! -f "$bundle" ]]; then
  not_verified "AAB evidence is unavailable: $bundle."
fi
if [[ "$mode" != elf-only && ! -f "$apk" ]]; then
  not_verified "APK evidence is unavailable: $apk."
fi

load_native_abi_config
load_tool_paths

temp_dir="$(mktemp -d)"
cleanup() {
  find "$temp_dir" -depth -type f -delete
  find "$temp_dir" -depth -type d -empty -delete
}
trap cleanup EXIT

if [[ "$mode" != apk-only && -f "$bundle" ]]; then
  inspect_native_archive "$bundle" AAB "$temp_dir" true
  add_abis_to_map AAB_ABIS "${LAST_ARCHIVE_ABIS[@]}"
fi

if [[ "$mode" != elf-only && -f "$apk" ]]; then
  inspect_native_archive "$apk" 'Local APK' "$temp_dir" true
  add_abis_to_map UNIVERSAL_APK_ABIS "${LAST_ARCHIVE_ABIS[@]}"
  check_zip_alignment "$apk" 'Local APK'
  check_local_apk_signature "$apk" 'Local APK'
fi

if [[ "$mode" == full && -f "$bundle" ]]; then
  if command -v sha256sum >/dev/null 2>&1; then
    aab_sha="$(sha256sum "$bundle" | awk '{print tolower($1)}')"
    printf 'AAB SHA-256: %s\n' "$aab_sha"
  else
    aab_sha=""
  fi
  build_and_inspect_bundletool_apks "$bundle" "$temp_dir"
  if [[ -z "$play_splits_dir" ]]; then
    not_verified 'Google Play-generated split APK validation was not supplied; local Bundletool APKs are not a substitute.'
  elif [[ -n "$aab_sha" ]]; then
    check_play_splits "$play_splits_dir" "$bundle" "$aab_sha"
  else
    not_verified 'Play split manifest cannot be bound to the AAB because sha256sum is unavailable.'
  fi
elif [[ "$mode" == elf-only ]]; then
  not_verified 'APK ZIP alignment, local APK signature, Bundletool APK-set, and Play-generated split APK validations were omitted.'
elif [[ "$mode" == apk-only ]]; then
  not_verified 'AAB ELF alignment, Bundletool APK-set, and Play-generated split APK validations were omitted.'
fi

printf 'SUMMARY: required ABI(s): %s; AAB ABI(s): %s; local APK ABI(s): %s; Bundletool ABI(s): %s; Play split ABI(s): %s\n' \
  "${REQUIRED_ABIS[*]:-not configured}" \
  "$(printf '%s\n' "${!AAB_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort | paste -sd ' ' -)" \
  "$(printf '%s\n' "${!UNIVERSAL_APK_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort | paste -sd ' ' -)" \
  "$(printf '%s\n' "${!BUNDLETOOL_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort | paste -sd ' ' -)" \
  "$(printf '%s\n' "${!PLAY_ABIS[@]}" | sed '/^$/d' | LC_ALL=C sort | paste -sd ' ' -)"

case "$CHECK_STATUS" in
  0)
    printf '%s\n' 'STATUS: PASS: every requested 16 KB validation passed, including authenticated Play-generated split APK evidence.'
    exit 0
    ;;
  1)
    printf '%s\n' 'STATUS: FAIL: one or more requested 16 KB validations failed.' >&2
    exit 1
    ;;
  *)
    printf '%s\n' 'STATUS: NOT VERIFIED: required 16 KB release evidence is incomplete or unavailable.' >&2
    exit 2
    ;;
esac
