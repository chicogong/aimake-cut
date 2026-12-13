#!/usr/bin/env bash
set -euo pipefail

REGISTRY="https://registry.npmjs.org/"
PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PKG_DIR"

echo "==> 1/4 Checking npm authentication against $REGISTRY"
if ! npm whoami --registry="$REGISTRY" >/dev/null 2>&1; then
  echo "Not logged in to npm. Starting interactive login (browser 2FA/passkey)..."
  npm login --registry="$REGISTRY"
fi
echo "Logged in as: $(npm whoami --registry="$REGISTRY")"

echo "==> 2/4 Running pre-publish static checks"
npm run check

echo "==> 3/4 Dry-run packing to verify included files"
npm pack --dry-run

echo "==> 4/4 Publishing aimake-cut to npm (public)"
npm publish --access public --registry="$REGISTRY"

echo ""
echo "Published successfully! Verifying registry (new packages may take 10-60s to propagate):"
npm view aimake-cut version dist-tags --registry="$REGISTRY" || echo "Note: npm CDN is still indexing the new package; re-run 'npm view aimake-cut' in 1 minute."
