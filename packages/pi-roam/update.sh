#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
manifest=$(mktemp ./hashes.json.XXXXXX)
trap 'rm -f "$manifest"' EXIT

curl -fsSL https://dl.earendil.com/pi-roam/stable/manifest.json |
  jq -e '
    select(.format == 2 and (.build | test("^[0-9]+$")))
    | .pieces.node |= {"linux-x64": .["linux-x64"]}
    | select(.pieces["pi-roam"] and .pieces.node["linux-x64"] and .pieces.piEnv["linux-x64"])
  ' > "$manifest"
chmod 644 "$manifest"
mv "$manifest" hashes.json
