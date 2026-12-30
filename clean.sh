#!/bin/bash
# clean.sh
# Cleans build artifacts for PathPane (keeps .build for Sparkle cache)
# Usage: ./clean.sh

set -euo pipefail

APP_NAME="PathPane"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

echo "==> Cleaning build artifacts..."

# Remove .app bundle
APP_BUNDLE="${ROOT_DIR}/${APP_NAME}.app"
if [ -d "$APP_BUNDLE" ]; then
    rm -rf "$APP_BUNDLE"
    echo "    Removed ${APP_NAME}.app"
fi

# Clean Swift build artifacts (keep .build for Sparkle cache)
if [ -d ".build" ]; then
    echo "    Cleaning build products in .build/"
    rm -rf .build/debug 2>/dev/null || true
    rm -rf .build/release 2>/dev/null || true
    rm -rf .build/plugins 2>/dev/null || true
    rm -rf .build/arm64-apple-macosx 2>/dev/null || true
    # Keep: .build/checkouts, .build/repositories, .build/dependencies-state.json
fi

echo ""
echo "==> Done. Run ./build.sh to rebuild."