#!/usr/bin/env bash
set +x
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temp_dir="$(mktemp -d)"
pnpm_stub="$temp_dir/pnpm"
args_file="$temp_dir/args"
registry_file="$temp_dir/registry"
cleanup() {
  rm -f "$pnpm_stub" "$args_file" "$registry_file"
  rmdir "$temp_dir"
}
trap cleanup EXIT

cat > "$pnpm_stub" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "$CAPTURE_ARGS"
printf '%s\n' "${npm_config_registry:-}" > "$CAPTURE_REGISTRY"
STUB
chmod +x "$pnpm_stub"

PATH="$temp_dir:$PATH" CAPTURE_ARGS="$args_file" CAPTURE_REGISTRY="$registry_file" \
  bash "$ROOT/scripts/firebase-cli.sh" emulators:exec --only firestore,auth --project demo-no-project

expected_args="$(printf '%s\n' dlx firebase-tools@15.36.0 emulators:exec --only firestore,auth --project demo-no-project)"
[[ "$(cat "$args_file")" == "$expected_args" ]]
[[ "$(cat "$registry_file")" == 'https://registry.npmjs.org/' ]]
description="$(bash "$ROOT/scripts/firebase-cli.sh" --describe)"
[[ "$description" == 'npm_config_registry=https://registry.npmjs.org/ pnpm dlx firebase-tools@15.36.0' ]]
! grep -F 'pnpm --registry=' "$ROOT/release.sh"

printf '%s\n' 'PASS: Firebase CLI wrapper preserves pinned version and uses npm_config_registry.'
