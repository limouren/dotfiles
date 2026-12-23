#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
version=$(curl -fsSL https://registry.npmjs.org/@earendil-works/pi-roam/latest | jq -er '.version')
current=$(jq -er '.packages["node_modules/@earendil-works/pi-roam"].version' package-lock.json)
if [[ "$version" == "$current" ]]; then
  echo "Pi Roam $current is up to date"
  exit 0
fi

source="https://raw.githubusercontent.com/earendil-works/pi/v$version"
work=$(mktemp -d ./release.XXXXXX)
trap 'rm -rf "$work"' EXIT

# The repository lock has different versions of the same dependency for different apps.
# Use Roam's release code to select its tree, and review changes to that code before running it.
curl -fsSL "$source/package-lock.json" -o "$work/upstream.json"
curl -fsSL "$source/apps/roam/scripts/release-lock.ts" -o "$work/release-lock.ts"
echo "a774098352caf509ad6fda8f906f3d68873068d0cc8e600ce482ef78da785c2e  $work/release-lock.ts" | sha256sum -c -

(
  cd "$work"
  node --input-type=module - "$version" > package-lock.json <<'JS'
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import upstream from './upstream.json' with { type: 'json' };
import { releaseLock } from './release-lock.ts';

const roam = upstream.packages['apps/roam'];
assert.equal(roam.version, process.argv[2]);

// Upstream packs its workspaces locally. Use their published tarballs at the same versions.
const published = {
  get(name) {
    const link = upstream.packages[`node_modules/${name}`];
    const { version } = upstream.packages[link.resolved];
    const url = `https://registry.npmjs.org/${name}/${version}`;
    const { dist } = JSON.parse(execFileSync('curl', ['-fsSL', url]));
    assert.ok(dist.tarball && dist.integrity, `Missing tarball or integrity for ${name}@${version}`);
    return { spec: dist.tarball, integrity: dist.integrity };
  },
};
const lock = releaseLock(upstream, 'apps/roam', published);
lock.packages[''].dependencies[roam.name] = roam.version;
console.log(JSON.stringify(lock, null, 2));
JS
)
mv "$work/package-lock.json" package-lock.json
