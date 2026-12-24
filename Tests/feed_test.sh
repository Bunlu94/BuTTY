#!/bin/bash
# Test a signed release before publishing or run against the live feed with --live.
set -euo pipefail
cd "$(dirname "$0")/.."
folder=${1:-dist}
stage=$(mktemp -d "$PWD/.build/feed-check.XXXXXXXX")
cleanup() {
    if [[ -n "${server:-}" ]]; then kill "$server" 2>/dev/null || true; wait "$server" || true; fi
    rm -rf "$stage"
}
trap cleanup EXIT
app="$stage/BuTTY.app"
plist="$app/Contents/Info.plist"
mkdir -p "$stage/home/Library/Preferences" "$stage/feed"
ditto -x -k dist/BuTTY-macOS-arm64.zip "$stage"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
feed=$(plutil -extract SUFeedURL raw "$plist")
key=$(plutil -extract SUPublicEDKey raw "$plist")
name="BuTTY-$version-macOS-arm64.zip"
asset="https://github.com/Bunlu94/BuTTY/releases/download/v$version/$name"
cmp "$folder/$name" dist/BuTTY-macOS-arm64.zip
cp "$folder/appcast.xml" "$stage/feed/"
sig=$(python3 - "$stage/feed/appcast.xml" "$folder/$name" "$asset" <<'PY'
import sys, os, xml.etree.ElementTree as ET
e=ET.parse(sys.argv[1]).find(".//enclosure")
if int(e.get("length")) != os.stat(sys.argv[2]).st_size or e.get("url")!=sys.argv[3]:
    raise SystemExit("Wrong enclosure metadata")
print(e.get("{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature"))
PY
)
/usr/bin/swift -module-cache-path .build/cache Tools/verify-archive.swift "$key" "$sig" "$folder/$name"
cp "$folder/$name" "$stage/changed.zip"
echo tamper >> "$stage/changed.zip"
if /usr/bin/swift -module-cache-path .build/cache Tools/verify-archive.swift "$key" "$sig" "$stage/changed.zip" 2>/dev/null; then
    echo "Accepted corrupted ZIP" >&2
    exit 1
fi
echo "PASS rejected changed ZIP"
if [[ "${2:-}" != --live ]]; then
    # Only this test copy points to the local loopback server.
    python3 -u - "$stage/feed" >"$stage/port" 2>"$stage/log" <<'PY' &
import os, sys, http.server
os.chdir(sys.argv[1])
srv = http.server.HTTPServer(("127.0.0.1",0), http.server.SimpleHTTPRequestHandler)
print(srv.server_port)
srv.serve_forever()
PY
    server=$!
fi
/usr/bin/swiftc -swift-version 5 -parse-as-library -module-cache-path .build/cache \
    -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    Tests/FeedProbe.swift -o "$app/Contents/MacOS/BuTTY"
if [[ -n "${server:-}" ]]; then
    port=$(head -1 "$stage/port")
    [[ "$port" =~ ^[0-9]+$ ]]
    feed="http://127.0.0.1:$port/appcast.xml"
fi
plutil -replace SUFeedURL -string "$feed" "$plist"
plutil -replace SUEnableAutomaticChecks -bool false "$plist"
probe() {
    plutil -replace CFBundleVersion -string "$1" "$plist"
    codesign --force -s - "$app" 2>"$stage/sign.log"
    HOME="$stage/home" CFFIXED_USER_HOME="$stage/home" "$app/Contents/MacOS/BuTTY" "$2" "$build" "$asset"
}
probe "$((build-1))" new
probe "$build" current
probe "$((build+1))" current
if [[ -n "${server:-}" ]]; then
    sed -i '' 's/<title>BuTTY</<title>Changed</' "$stage/feed/appcast.xml"
    probe "$((build-1))" invalid
fi
