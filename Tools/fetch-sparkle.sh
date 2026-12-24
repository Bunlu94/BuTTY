#!/bin/bash
# Fetch only the upstream framework, release tools and license. Never use an unverified download.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
sha=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
name="Sparkle-$version.tar.xz"
file="Vendor/$name"
mkdir -p .build Vendor
stage=$(mktemp -d "$PWD/.build/sparkle.XXXXXXXX")
trap '/bin/rm -rf "$stage"' EXIT
if [[ ! -f "$file" ]]; then
    /usr/bin/curl -qfsSL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 15 --max-time 180 \
      "https://github.com/sparkle-project/Sparkle/releases/download/$version/$name" -o "$stage/$name"
    echo "$sha  $stage/$name" | /usr/bin/shasum -a 256 -c - >/dev/null
    mv "$stage/$name" "$file"
fi
echo "$sha  $file" | /usr/bin/shasum -a 256 -c -
mkdir "$stage/sdk"
/usr/bin/tar -xf "$file" -C "$stage/sdk" ./Sparkle.framework ./bin/sign_update ./bin/generate_keys ./LICENSE
/usr/bin/codesign --verify --deep --strict "$stage/sdk/Sparkle.framework"
if [[ -d .build/sparkle ]]; then mv .build/sparkle "$stage/old"; fi
mv "$stage/sdk" .build/sparkle
