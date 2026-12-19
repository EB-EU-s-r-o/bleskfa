#!/usr/bin/env bash
set +x
set -euo pipefail

readonly FIREBASE_VERSION="15.36.0"
readonly FIREBASE_REGISTRY="https://registry.npmjs.org/"

if [[ "${1:-}" == "--describe" ]]; then
  if [[ -n "${FIREBASE_BIN:-}" ]]; then
    printf '%s\n' 'FIREBASE_BIN configured; direct binary will run.'
  else
    printf 'npm_config_registry=%s pnpm dlx firebase-tools@%s\n' "$FIREBASE_REGISTRY" "$FIREBASE_VERSION"
  fi
  exit 0
fi

if [[ -n "${FIREBASE_BIN:-}" ]]; then
  [[ -x "$FIREBASE_BIN" ]] || {
    printf '%s\n' 'BLOCKED: FIREBASE_BIN must be an executable path.' >&2
    exit 1
  }
  exec "$FIREBASE_BIN" "$@"
fi

command -v pnpm >/dev/null || {
  printf '%s\n' 'BLOCKED: Missing command: pnpm' >&2
  exit 1
}

exec env npm_config_registry="$FIREBASE_REGISTRY" \
  pnpm dlx "firebase-tools@$FIREBASE_VERSION" "$@"
