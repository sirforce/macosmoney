#!/bin/bash
# Publishes a finished release build: GitHub release with the DMG, then appcast.xml on main so
# installed copies of MacMoney offer the update.
#
# Usage: tools/release/publish.sh [--prerelease]
#
# Run tools/release/release.sh first (notarized, with the DMG) on a committed, pushed main.
# Needs: gh (signed in), the Sparkle signing key in your login keychain (see docs/releasing.md),
# and a "## <version>" section in docs/release-notes.md.
set -euo pipefail
cd "$(dirname "$0")/../.."

step() { printf '\n\033[1;34m▸ %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

PRERELEASE=()
for arg in "$@"; do
  case $arg in
    --prerelease) PRERELEASE=(--prerelease) ;;
    *) fail "Unknown option $arg" ;;
  esac
done

VERSION=$(sed -nE 's/^ *MARKETING_VERSION: *"?([^"]+)"?/\1/p' App/project.yml | head -1)
BUILD=$(git rev-list --count HEAD)
OUT="App/build/release/MacMoney-$VERSION-$BUILD"
DMG="$OUT/MacMoney-$VERSION.dmg"
TAG="v$VERSION"
REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
URL="https://github.com/$REPO/releases/download/$TAG/MacMoney-$VERSION.dmg"
SPARKLE_BIN=$(ls -d App/build/DD*/SourcePackages/artifacts/sparkle/Sparkle/bin 2>/dev/null | head -1)

step "Checking MacMoney $VERSION (build $BUILD)"
[ -f "$DMG" ] || fail "No $DMG. Run tools/release/release.sh first (from this commit)."
[ -n "$SPARKLE_BIN" ] || fail "Sparkle's tools aren't downloaded yet. Run tools/release/release.sh first."
[ -z "$(git status --porcelain)" ] || fail "Commit your changes first: the release is tagged at HEAD."
[ "$(git branch --show-current)" = main ] || fail "Publish from main (appcast.xml is read from main)."
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "Push main first (git push)."
plutil -extract CFBundleVersion raw "$OUT/MacMoney.app/Contents/Info.plist" | grep -qx "$BUILD" \
  || fail "The built app isn't build $BUILD. Rebuild with tools/release/release.sh."
xcrun stapler validate -q "$DMG" || fail "The DMG isn't notarized. Rebuild without --no-notarize."
gh release view "$TAG" >/dev/null 2>&1 && fail "GitHub already has a $TAG release."
python3 tools/release/appcast.py notes "$VERSION" >/dev/null

step "Signing the update"
# Prints: sparkle:edSignature="…" length="…"
SIG_LINE=$("$SPARKLE_BIN/sign_update" "$DMG")
SIGNATURE=$(sed -nE 's/.*sparkle:edSignature="([^"]+)".*/\1/p' <<<"$SIG_LINE")
LENGTH=$(sed -nE 's/.*length="([0-9]+)".*/\1/p' <<<"$SIG_LINE")
[ -n "$SIGNATURE" ] && [ -n "$LENGTH" ] || fail "sign_update failed: $SIG_LINE"

step "Creating the GitHub release $TAG"
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
BODY=$(mktemp)
cat > "$BODY" <<EOF
MacMoney $VERSION, a native macOS replacement for Microsoft Money Plus Sunset Edition.

## Download

Already running MacMoney 0.11.1 or later? It will offer this update itself, or choose MacMoney ▸ Check for Updates….

Otherwise, **MacMoney-$VERSION.dmg**: open it and drag MacMoney to Applications, replacing the old copy. Your data and backups are kept. The app and disk image are signed with a Developer ID and notarized by Apple.

SHA-256: \`$SHA\`

## What's new

$(python3 tools/release/appcast.py notes "$VERSION")

## Requirements

- macOS 26 (Tahoe) or later.
- A Java runtime (8 or later) only to import \`.mny\` files, for example \`brew install openjdk\`.

Keep your original \`.mny\` file; MacMoney never modifies it. See the [User Guide](https://github.com/$REPO/blob/$TAG/docs/user-guide.md) and [all release notes](https://github.com/$REPO/blob/$TAG/docs/release-notes.md).
EOF
gh release create "$TAG" "$DMG" --target "$(git rev-parse HEAD)" --title "MacMoney $VERSION" \
  --notes-file "$BODY" ${PRERELEASE[@]+"${PRERELEASE[@]}"}  # empty-array-safe on bash 3.2
rm -f "$BODY"

step "Updating appcast.xml"
python3 tools/release/appcast.py add "$VERSION" "$BUILD" "$URL" "$SIGNATURE" "$LENGTH"
git add appcast.xml
git commit -q -m "Appcast: MacMoney $VERSION"
git push -q origin main

printf '\n\033[1;32m✓ Published MacMoney %s (build %s)\033[0m\n' "$VERSION" "$BUILD"
echo "  https://github.com/$REPO/releases/tag/$TAG"
echo "  Installed copies see it within a few minutes (GitHub caches appcast.xml for up to 5)."
