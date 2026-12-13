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

echo "==> 4/4 Publishing @aimake/cut to npm (public)"
if ! npm publish --access public --registry="$REGISTRY"; then
  echo ""
  echo "Publish failed. Common fix for @aimake/* scoped packages:"
  echo "  1. Ensure the free public org 'aimake' exists at npmjs.com/org/create"
  echo "  2. Confirm your logged-in user has publish access to @aimake"
  exit 1
fi

echo ""
echo "Published successfully! Verifying registry:"
npm view @aimake/cut version dist-tags --registry="$REGISTRY"
