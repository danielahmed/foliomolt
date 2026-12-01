#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-../Page Foundry.pkg}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
app="$scratch/Page Foundry.app"
bash build.sh "$app"
flags=()
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then
  flags+=(--sign "$INSTALLER_IDENTITY" --timestamp)
fi
if [[ -n "${APP_IDENTITY:-}" && -z "${INSTALLER_IDENTITY:-}" ]] ||
   [[ -n "${INSTALLER_IDENTITY:-}" && -z "${APP_IDENTITY:-}" ]]; then
  echo 'Set both Developer ID identities for a public release.' >&2
  exit 1
fi
productbuild --product product-requirements.plist --component "$app" /Applications ${flags[@]+"${flags[@]}"} "$destination"
