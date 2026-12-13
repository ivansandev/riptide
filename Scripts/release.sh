#!/bin/bash
# Builds, signs, notarizes and (optionally) publishes a Riptide release.
#
#   Scripts/release.sh 1.2.0             build and notarize into build/release/
#   Scripts/release.sh 1.2.0 --publish   …then tag, create the GitHub release and update the Homebrew cask
#
# One-time setup on the release Mac (see RELEASING.md):
#   - a "Developer ID Application" certificate in the login keychain
#   - notarization credentials:  xcrun notarytool store-credentials riptide …
#   - the Sparkle EdDSA key:     ~/.config/riptide/sparkle_ed25519.key
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: Scripts/release.sh <version> [--publish]}"
PUBLISH="${2:-}"
REPO="ivansandev/riptide"
TAP="ivansandev/homebrew-tap"
NOTARY_PROFILE="${RIPTIDE_NOTARY_PROFILE:-riptide}"
ED_KEY="${RIPTIDE_SPARKLE_KEY:-$HOME/.config/riptide/sparkle_ed25519.key}"
SPARKLE_BIN=.build/artifacts/sparkle/Sparkle/bin
OUT=build/release
DMG="$OUT/Riptide-$VERSION.dmg"

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 1.2.3"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first."; exit 1; }
[ -f "$ED_KEY" ] || { echo "Missing Sparkle key at $ED_KEY"; exit 1; }
grep -q "^## $VERSION" CHANGELOG.md || { echo "Add a '## $VERSION' section to CHANGELOG.md first."; exit 1; }
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')
[ -n "$IDENTITY" ] || { echo "No Developer ID Application certificate found."; exit 1; }

BUILD=$(git rev-list --count HEAD)
echo "==> Riptide $VERSION ($BUILD), signing as $IDENTITY"
swift test
RIPTIDE_UNIVERSAL=1 RIPTIDE_SIGN_IDENTITY="$IDENTITY" RIPTIDE_VERSION="$VERSION" RIPTIDE_BUILD="$BUILD" Scripts/build-app.sh
APP=build/Riptide.app
for binary in Riptide riptidectl; do
    archs=$(lipo -archs "$APP/Contents/MacOS/$binary")
    [[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || { echo "$binary is not universal ($archs)"; exit 1; }
done

rm -rf "$OUT" && mkdir -p "$OUT"

echo "==> Notarizing the app"
ditto -c -k --keepParent "$APP" "$OUT/Riptide.zip"
xcrun notarytool submit "$OUT/Riptide.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
rm "$OUT/Riptide.zip"

echo "==> Building the disk image"
STAGE=$(mktemp -d)
ditto "$APP" "$STAGE/Riptide.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Riptide $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"

echo "==> Gatekeeper check"
spctl --assess --type execute --verbose "$APP"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

echo "==> Signing the update"
SIGNATURE=$("$SPARKLE_BIN/sign_update" --ed-key-file "$ED_KEY" "$DMG")
# Release notes: this version's CHANGELOG section as simple HTML.
SECTION=$(awk -v v="## $VERSION" '$0==v {on=1; next} /^## / {on=0} on' CHANGELOG.md | sed -E 's/&/\&amp;/g; s/</\&lt;/g')
PARAS=$(printf '%s\n' "$SECTION" | grep -vE '^- |^[[:space:]]*$' | sed -E 's/(.+)/<p>\1<\/p>/' || true)
ITEMS=$(printf '%s\n' "$SECTION" | grep -E '^- ' | sed -E 's/^- (.*)/<li>\1<\/li>/' || true)
NOTES="$PARAS"
[ -n "$ITEMS" ] && NOTES="$NOTES<ul>$ITEMS</ul>"
cat > "$OUT/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Riptide</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>Riptide $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases/tag/v$VERSION</sparkle:fullReleaseNotesLink>
      <description><![CDATA[$NOTES]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/Riptide-$VERSION.dmg"
                 type="application/octet-stream" $SIGNATURE />
    </item>
  </channel>
</rss>
EOF
xmllint --noout "$OUT/appcast.xml"
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
echo "Built $DMG"
echo "sha256 $SHA"

[ "$PUBLISH" = "--publish" ] || { echo "Dry run finished. Re-run with --publish to release."; exit 0; }

echo "==> Publishing v$VERSION"
git rev-parse "v$VERSION" >/dev/null 2>&1 || git tag -a "v$VERSION" -m "Riptide $VERSION"
git push origin HEAD "v$VERSION"
awk -v v="## $VERSION" '$0==v {on=1; next} /^## / {on=0} on' CHANGELOG.md > "$OUT/notes.md"
gh release create "v$VERSION" "$DMG" "$OUT/appcast.xml" --repo "$REPO" \
    --title "Riptide $VERSION" --notes-file "$OUT/notes.md"

echo "==> Updating the Homebrew cask"
TAP_DIR=$(mktemp -d)
gh repo clone "$TAP" "$TAP_DIR" -- --quiet
mkdir -p "$TAP_DIR/Casks"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA/" Scripts/riptide.rb.template > "$TAP_DIR/Casks/riptide.rb"
git -C "$TAP_DIR" add Casks/riptide.rb
git -C "$TAP_DIR" commit -m "riptide $VERSION" --quiet
git -C "$TAP_DIR" push --quiet
rm -rf "$TAP_DIR"
echo "Released https://github.com/$REPO/releases/tag/v$VERSION"
