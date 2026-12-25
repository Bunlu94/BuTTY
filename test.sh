#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 1 || ( $# -eq 1 && $1 != --update-only ) ]]; then
    echo "Usage: bash test.sh [--update-only]" >&2
    exit 2
fi
archive=dist/BuTTY-macOS-arm64.zip
if [[ ! -f "$archive" ]]; then /bin/bash build.sh; fi
mkdir -p .build/cache
stage=$(/usr/bin/mktemp -d "$PWD/.build/test.XXXXXXXX")
trap '/bin/rm -rf "$stage"' EXIT
/usr/bin/ditto -x -k "$archive" "$stage"
app="$stage/BuTTY.app"
bin="$app/Contents/MacOS"
/usr/bin/codesign --verify --strict --deep "$app"
[[ "$(/usr/bin/plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")" == PuTTY.icns ]]
/usr/bin/cmp .build/PuTTY.icns "$app/Contents/Resources/PuTTY.icns"
/usr/bin/cmp Licenses/PuTTY.txt "$app/Contents/Resources/PuTTY-LICENSE.txt"
echo "PASS: PuTTY app icon and licence"
/usr/bin/cmp .build/sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
sources=()
for file in Sources/BuTTY/*.swift; do
    [[ "$file" == */BuTTYApp.swift ]] || sources+=("$file")
done
/usr/bin/swiftc -swift-version 5 -parse-as-library -module-cache-path .build/cache \
    -I .build -L .build -lSwiftTerm -F .build/sparkle -framework Sparkle \
    -Xlinker -rpath -Xlinker "$app/Contents/Frameworks" \
    "${sources[@]}" Tests/TerminalTests.swift Tests/EventLogTests.swift Tests/SessionTests.swift Tests/UpdateTests.swift -o "$stage/UpdateTests"
"$stage/UpdateTests" "$app/Contents/Info.plist"
/bin/bash Tests/update_test.sh "$app"
if [[ $# == 1 ]]; then exit 0; fi
compile=(/usr/bin/swiftc -swift-version 5 -module-cache-path .build/cache Sources/BuTTY/Models.swift Sources/BuTTY/TerminalSettings.swift)
"${compile[@]}" Tests/ModelTests.swift -o .build/ModelTests
.build/ModelTests "$bin/plink"
"${compile[@]}" Sources/BuTTY/Migration.swift Tests/MigrationTests.swift -o .build/MigrationTests
.build/MigrationTests
python3 Tests/login_test.py "$bin/butty-login"
python3 Tests/console_test.py
python3 Tests/loopback.py "$bin/butty-console" "$bin/plink"
for applet in plink puttygen pscp psftp; do
    "$bin/$applet" -V | head -1
done
if [[ -f Vendor/putty-0.85.tar.gz ]]; then
    python3 Tools/putty_layout.py --check
fi
