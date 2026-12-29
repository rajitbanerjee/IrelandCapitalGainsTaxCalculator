#!/bin/zsh
# Packages dist/<app>.app into dist/IrelandCapitalGainsTaxCalculator[-VERSION].dmg
# with an Applications shortcut for drag-to-install. Run after build-app.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Ireland Capital Gains Tax Calculator"
APP="dist/$NAME.app"
DMG="dist/IrelandCapitalGainsTaxCalculator${VERSION:+-$VERSION}.dmg"
[[ -d "$APP" ]] || { echo "Missing $APP; run scripts/build-app.sh first" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
echo "Built $DMG"
