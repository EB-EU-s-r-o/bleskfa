#!/usr/bin/env bash

android_toolchain_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

android_build_tools_version() {
  local -a versions=()
  mapfile -t versions < <(
    sed -n 's/^android\.buildToolsVersion=//p' "$android_toolchain_root/gradle.properties"
  )
  if [[ "${#versions[@]}" -ne 1 || ! "${versions[0]}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'BLOCKED: gradle.properties must define one valid android.buildToolsVersion.\n' >&2
    return 1
  fi
  printf '%s\n' "${versions[0]}"
}

android_require_build_tools() {
  local version build_tools_dir
  version="$(android_build_tools_version)" || return 1
  if [[ -z "${ANDROID_HOME:-}" ]]; then
    printf 'BLOCKED: ANDROID_HOME is required for Android Build Tools %s.\n' "$version" >&2
    return 1
  fi
  build_tools_dir="$ANDROID_HOME/build-tools/$version"
  if [[ ! -x "$build_tools_dir/zipalign" || ! -x "$build_tools_dir/apksigner" ]]; then
    printf 'BLOCKED: Android Build Tools %s are unavailable or incomplete at %s.\n' \
      "$version" "$build_tools_dir" >&2
    return 1
  fi
  if ! grep -Fqx "Pkg.Revision=$version" "$build_tools_dir/source.properties"; then
    printf 'BLOCKED: Android Build Tools at %s do not report the required revision %s.\n' \
      "$build_tools_dir" "$version" >&2
    return 1
  fi
}

android_build_tool() {
  local tool="$1" version
  case "$tool" in
    zipalign|apksigner) ;;
    *) printf 'BLOCKED: Unsupported Android Build Tool: %s.\n' "$tool" >&2; return 1 ;;
  esac
  android_require_build_tools || return 1
  version="$(android_build_tools_version)" || return 1
  printf '%s\n' "$ANDROID_HOME/build-tools/$version/$tool"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  case "${1:-version}" in
    version)
      [[ "$#" -le 1 ]] || { printf 'Usage: %s [version|check]\n' "$0" >&2; exit 2; }
      android_build_tools_version
      ;;
    check)
      [[ "$#" -eq 1 ]] || { printf 'Usage: %s [version|check]\n' "$0" >&2; exit 2; }
      android_require_build_tools
      ;;
    *)
      printf 'Usage: %s [version|check]\n' "$0" >&2
      exit 2
      ;;
  esac
fi
