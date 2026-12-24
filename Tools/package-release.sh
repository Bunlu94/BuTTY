#!/bin/bash
# Run after build.sh and test.sh. Nothing is published by this command.
set -euo pipefail
die() { echo "$*" >&2; exit 1; }
[[ $# == 1 ]] || die "Usage: bash Tools/package-release.sh NOTES.txt | --dmg-only"
notes=$1
if [[ "$notes" != --dmg-only ]]; then
    [[ -f "$notes" && -s "$notes" ]] || die "Supply nonempty UTF-8 release notes."
    [[ "$notes" == /* ]] || notes="$PWD/$notes"
fi
signing=(--account BuTTY)
if [[ -n "${BUTTY_ED_KEY_FILE:-}" ]]; then
    [[ "$BUTTY_ED_KEY_FILE" == /* ]] || die "Use an absolute path for BUTTY_ED_KEY_FILE."
    signing=(-f "$BUTTY_ED_KEY_FILE")
fi

cd "$(dirname "$0")/.."
stage=$(/usr/bin/mktemp -d "$PWD/.build/release.XXXXXXXX")
trap '/bin/rm -rf "$stage"' EXIT
# Snapshot once so the DMG and Sparkle ZIP always contain the same app.
/bin/cp dist/BuTTY-macOS-arm64.zip "$stage/build.zip"
/usr/bin/ditto -x -k "$stage/build.zip" "$stage/image"
app="$stage/image/BuTTY.app"
info() { /usr/bin/plutil -extract "$1" raw "$app/Contents/Info.plist"; }
[[ -d "$app" && ! -L "$app" && "$(info CFBundleIdentifier)" == app.butty.mac ]] || die "Invalid app."
/usr/bin/codesign --verify --deep --strict "$app"
version=$(info CFBundleShortVersionString)
build=$(info CFBundleVersion)
minimum=$(info LSMinimumSystemVersion)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]] || die "Invalid version or build."
base="BuTTY-$version-macOS-arm64"
zip="$stage/$base.zip"
feed="$stage/appcast.xml"
/bin/mv "$stage/build.zip" "$zip"

if [[ "$notes" != --dmg-only ]]; then
    signer=.build/sparkle/bin/sign_update
    [[ -x "$signer" && -n "$(info SUPublicEDKey)" && "$(info SURequireSignedFeed)" == true ]] ||
        die "Build BuTTY with Sparkle and signed feeds before packaging."
    signature=$("$signer" "${signing[@]}" -p "$zip")
    "$signer" "${signing[@]}" --verify "$zip" "$signature"
    /usr/bin/swift -module-cache-path .build/cache Tools/verify-archive.swift "$(info SUPublicEDKey)" "$signature" "$zip"
    /usr/bin/python3 - "$notes" "$version" "$build" "$minimum" "$zip" "$signature" "$feed" <<'PY'
from email.utils import formatdate
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

notes, version, build, minimum, archive, signature, output = sys.argv[1:]
text = Path(notes).read_text(encoding="utf-8").strip()
if not text:
    raise SystemExit("Release notes cannot be blank.")
zip_path = Path(archive)
url = f"https://github.com/Bunlu94/BuTTY/releases/download/v{version}/{zip_path.name}"
rss = ET.Element("rss", {"version": "2.0", "xmlns:sparkle": "http://www.andymatuschak.org/xml-namespaces/sparkle"})
channel = ET.SubElement(rss, "channel")
ET.SubElement(channel, "title").text = "BuTTY"
ET.SubElement(channel, "sparkle:bundleIdentifier").text = "app.butty.mac"
item = ET.SubElement(channel, "item")
ET.SubElement(item, "title").text = f"BuTTY {version}"
ET.SubElement(item, "pubDate").text = formatdate(usegmt=True)
ET.SubElement(item, "sparkle:version").text = build
ET.SubElement(item, "sparkle:shortVersionString").text = version
ET.SubElement(item, "sparkle:minimumSystemVersion").text = minimum
ET.SubElement(item, "description", {"sparkle:format": "plain-text"}).text = text
ET.SubElement(item, "enclosure", {
    "url": url, "type": "application/octet-stream",
    "length": str(zip_path.stat().st_size), "sparkle:edSignature": signature,
})
ET.indent(rss)
ET.ElementTree(rss).write(output, encoding="utf-8", xml_declaration=True)
ET.parse(output)  # Reject illegal XML characters before signing.
PY
    "$signer" "${signing[@]}" "$feed"
    "$signer" "${signing[@]}" --verify "$feed"
fi

# No mounted image, extra installed app, or privileged operation is needed.
/bin/ln -s /Applications "$stage/image/Applications"
/usr/bin/hdiutil makehybrid -quiet -hfs -hfs-volume-name "BuTTY $version" -o "$stage/raw.dmg" "$stage/image"
/usr/bin/hdiutil convert -quiet "$stage/raw.dmg" -format UDZO -o "$stage/$base.dmg"
/usr/bin/hdiutil verify -quiet "$stage/$base.dmg"
outputs=("$base.dmg")
[[ "$notes" == --dmg-only ]] || outputs+=("$base.zip" appcast.xml)
for name in "${outputs[@]}"; do
    /bin/mv -f "$stage/$name" "dist/$name"
    /usr/bin/shasum -a 256 "dist/$name"
done
