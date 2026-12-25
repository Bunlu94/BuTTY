#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode=archive
if [[ $# == 1 && $1 == --update ]]; then
    mode=update
elif [[ $# != 0 ]]; then
    echo "Usage: bash build.sh [--update]" >&2
    exit 2
fi
mkdir -p .build
/bin/bash Tools/fetch-term.sh
/bin/bash Tools/fetch-sparkle.sh
if [[ ! -f .build/libSwiftTerm.a || ! -f .build/SwiftTerm.swiftmodule || Tools/SwiftTerm.patch -nt .build/libSwiftTerm.a || Tools/build-term.sh -nt .build/libSwiftTerm.a ]]; then
  /bin/bash Tools/build-term.sh
fi
if [[ ! -f .build/putty/LICENCE || ! -x .build/putty/plink || ! -x .build/putty/puttygen || ! -x .build/putty/pscp || ! -x .build/putty/psftp ]]; then
  /bin/bash Tools/putty.sh
fi
stage=$(/usr/bin/mktemp -d "$PWD/.build/app.XXXXXXXX")
trap '/bin/rm -rf "$stage"' EXIT
app="$stage/BuTTY.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res" "$app/Contents/Frameworks"
/usr/bin/ditto .build/sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
/bin/cp .build/sparkle/LICENSE "$res/Sparkle-LICENSE.txt"
/usr/bin/clang -target arm64-apple-macos14 -O2 -Wall -Wextra -Werror Tools/console.c -o "$bin/butty-console"
/usr/bin/clang -std=c11 -target arm64-apple-macos14 -O2 -Wall -Wextra -Werror Tools/login.c -o "$bin/butty-login"
/bin/cp .build/putty/plink .build/putty/puttygen .build/putty/pscp .build/putty/psftp "$bin/"
/bin/cp .build/putty/LICENCE "$res/PuTTY-LICENSE.txt"
/bin/cp Vendor/SwiftTerm-1.99.6/LICENSE "$res/SwiftTerm-LICENSE.txt"
/usr/bin/swift -module-cache-path .build/cache Tools/icon.swift
/bin/cp .build/PuTTY.icns "$res/PuTTY.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDisplayName</key><string>BuTTY</string>
<key>CFBundleExecutable</key><string>BuTTY</string>
<key>CFBundleName</key><string>BuTTY</string>
<key>CFBundleIdentifier</key><string>app.butty.mac</string>
<key>CFBundleIconFile</key><string>PuTTY.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.5.0</string>
<key>CFBundleVersion</key><string>8</string>
<key>SUFeedURL</key><string>https://raw.githubusercontent.com/Bunlu94/BuTTY/main/appcast.xml</string>
<key>SUPublicEDKey</key><string>PliBhZ2tWKkAn/S3SsZh3Jku2ta+fLYhPRJdY884HeQ=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
<key>SUAllowsAutomaticUpdates</key><false/>
<key>SUAutomaticallyUpdate</key><false/>
<key>SUSendProfileInfo</key><false/>
<key>SURequireSignedFeed</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUSignedFeedFailureExpirationInterval</key><integer>0</integer>
<key>CFBundleDevelopmentRegion</key><string>tr</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Seçtiğin yerel ağ cihazlarıyla bağlantı kurmak için kullanılır.</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
/usr/bin/swiftc -swift-version 5 -target arm64-apple-macosx14.0 -I .build -L .build -lSwiftTerm \
    -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -module-cache-path .build/cache -parse-as-library -O -whole-module-optimization -num-threads 5 -module-name BuTTY Sources/BuTTY/*.swift -o "$bin/BuTTY"
for tool in butty-console butty-login plink puttygen pscp psftp; do
    /usr/bin/codesign --force -s - --timestamp=none "$bin/$tool"
done
/usr/bin/codesign --force -s - --timestamp=none "$app"
/usr/bin/codesign --verify --strict --deep "$app"
if [[ "$mode" == update ]]; then
    # A local update always replaces this installation. Never fall back to another folder.
    /bin/bash Tools/update.sh "$app" "$PWD/../Uygulamalar/BuTTY.app"
else
    # Only a ZIP leaves the temporary workspace. Finder should see a single app.
    mkdir -p dist
    archive=BuTTY-macOS-arm64.zip
    /usr/bin/ditto -c -k --keepParent --norsrc "$app" "$stage/$archive"
    /usr/bin/unzip -tq "$stage/$archive"
    /bin/mv -f "$stage/$archive" "dist/$archive"
    echo "Hazır: $PWD/dist/$archive"
fi
