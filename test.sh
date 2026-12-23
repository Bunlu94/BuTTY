#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=dist/BuTTY.app
bin="$app/Contents/MacOS"
if [[ ! -x "$bin/BuTTY" ]]; then /bin/bash build.sh; fi
/usr/bin/codesign --verify --strict --deep "$app"
mkdir -p .build/cache
compile=(/usr/bin/swiftc -swift-version 5 -module-cache-path .build/cache Sources/BuTTY/Models.swift)
"${compile[@]}" Tests/ModelTests.swift -o .build/ModelTests
.build/ModelTests
"${compile[@]}" Sources/BuTTY/Migration.swift Tests/MigrationTests.swift -o .build/MigrationTests
.build/MigrationTests
python3 Tests/console_test.py
python3 Tests/loopback.py "$bin/butty-console" "$bin/plink"
"$bin/puttygen" -V
