#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
latest=$(curl -fsSL https://registry.npmjs.org/@earendil-works/pi-roam/latest | jq -er '.version')
current=$(jq -er '.packages["node_modules/@earendil-works/pi-roam"].version' package-lock.json)
if [[ "$latest" == "$current" ]]; then
  echo "Pi Roam $current is up to date"
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
jq --arg version "$latest" '.packages[""] | .dependencies["@earendil-works/pi-roam"] = $version' \
  package-lock.json > "$work/package.json"
cp package-lock.json "$work/"
npm --prefix "$work" install --package-lock-only --ignore-scripts --no-audit --no-fund
mv "$work/package-lock.json" package-lock.json
