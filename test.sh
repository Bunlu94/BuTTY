#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=dist/BuTTY.app
bin="$app/Contents/MacOS"
if [[ ! -x "$bin/BuTTY" || ! -x "$bin/butty-login" ]]; then /bin/bash build.sh; fi
/usr/bin/codesign --verify --strict --deep "$app"
[[ "$(/usr/bin/plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")" == PuTTY.icns ]]
/usr/bin/cmp .build/PuTTY.icns "$app/Contents/Resources/PuTTY.icns"
/usr/bin/cmp Licenses/PuTTY.txt "$app/Contents/Resources/PuTTY-LICENSE.txt"
echo "PASS: PuTTY app icon and licence"
mkdir -p .build/cache
compile=(/usr/bin/swiftc -swift-version 5 -module-cache-path .build/cache Sources/BuTTY/Models.swift)
"${compile[@]}" Tests/ModelTests.swift -o .build/ModelTests
.build/ModelTests
"${compile[@]}" Sources/BuTTY/Migration.swift Tests/MigrationTests.swift -o .build/MigrationTests
.build/MigrationTests
python3 Tests/login_test.py
python3 Tests/console_test.py
python3 Tests/loopback.py "$bin/butty-console" "$bin/plink"
for applet in plink puttygen pscp psftp; do
    "$bin/$applet" -V | head -1
done
if [[ -f Vendor/putty-0.85.tar.gz ]]; then
    python3 Tools/putty_layout.py --check
fi
