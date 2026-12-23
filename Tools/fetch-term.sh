#!/bin/bash
# Restore only the SwiftTerm code used by the macOS build, including its MIT license.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
root="$PWD"
folder=SwiftTerm-1.99.6
dest="Vendor/$folder"
archive="Vendor/SwiftTerm.tar.gz"
source_url="https://codeload.github.com/migueldeicaza/SwiftTerm/tar.gz/refs/tags/v1.99.6"
archive_sha=773a20263958e388b03421ec3d53605f8fc09f1adedf46cc5cbe130789c3ced6
# Sorted SHA-256 lines include each filename as well as its content digest.
tree_sha=c07e5c5681abdd6bc1d9c50e7b572e3a066b8cefd373d24f8cb85a4f4894f20a

verify_tree() (
    cd "$1" || exit 1
    [[ -z "$(/usr/bin/find . -type l -print -quit)" ]] || exit 1
    checksum=$(/usr/bin/find . -type f -print0 | /usr/bin/xargs -0 /usr/bin/shasum -a 256 |
        /usr/bin/sort | /usr/bin/shasum -a 256) || exit 1
    [[ "${checksum%% *}" == "$tree_sha" ]]
)

if [[ -e "$dest" || -L "$dest" ]]; then
    if [[ -d "$dest" && ! -L "$dest" ]] && verify_tree "$dest"; then
        echo "SwiftTerm 1.99.6 verified offline. License: $dest/LICENSE"
        exit 0
    fi
    echo "Existing $dest differs from the pinned source. Review or move it aside before retrying." >&2
    exit 1
fi

/bin/mkdir -p Vendor
stage=$(/usr/bin/mktemp -d "$root/Vendor/.swiftterm.XXXXXXXX")
trap '/bin/rm -rf -- "$stage"' EXIT
if [[ ! -f "$archive" ]]; then
    archive="$stage/SwiftTerm.tar.gz"
    /usr/bin/curl -q --fail --location --silent --show-error --proto '=https' --proto-redir '=https' \
        --retry 2 --connect-timeout 15 --max-time 180 --output "$archive" "$source_url"
fi
actual=$(/usr/bin/shasum -a 256 "$archive")
if [[ "${actual%% *}" != "$archive_sha" ]]; then
    echo "SwiftTerm archive SHA-256 mismatch. Nothing was installed." >&2
    exit 1
fi

/usr/bin/tar -xzf "$archive" -C "$stage" \
    "$folder/LICENSE" "$folder/Package.swift" "$folder/swifterm-terminfo" \
    "$folder/Plugins/SwiftTermBuildInfoPlugin" "$folder/Sources/SwiftTermBuildInfoGenerator" \
    "$folder/Sources/SwiftTerm"
(
    cd "$stage/$folder"
    /usr/bin/patch -s -p1 -F 0 < "$root/Tools/SwiftTerm.patch"
)
if ! verify_tree "$stage/$folder"; then
    echo "Patched SwiftTerm sources failed verification. Nothing was installed." >&2
    exit 1
fi
[[ ! -e "$dest" && ! -L "$dest" ]] || { echo "Destination appeared during preparation." >&2; exit 1; }
/bin/mv "$stage/$folder" "$dest"
echo "SwiftTerm 1.99.6 prepared. License: $dest/LICENSE"
