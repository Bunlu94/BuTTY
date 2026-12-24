#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ $# == 1 && $1 == /*/BuTTY.app && -d $1 ]] || fail "Supply an absolute path to BuTTY.app"
app=$1
root=$(/usr/bin/mktemp -d "/private/tmp/BuTTY update.XXXXXXXX")
trap '/bin/rm -rf "$root"' EXIT
export HOME="$root/Test Home" TMPDIR="$root/Temporary Files/"
install="$HOME/Applications"
target="$install/BuTTY.app"
plist="$target/Contents/Info.plist"
/bin/mkdir -p "$install" "$TMPDIR"
printf 'preserve these bytes\n' > "$root/reference"
for name in "Other file.txt" ".hidden"; do /bin/cp "$root/reference" "$install/$name"; done

prepare_candidate() {
    candidate="$(/usr/bin/mktemp -d "$root/Release copy.XXXXXXXX")/BuTTY.app"
    /usr/bin/ditto "$app" "$candidate"
}
verify() { /usr/bin/codesign --verify --strict --deep "$1"; }
resign_target() {
    /usr/bin/codesign --force --sign - --timestamp=none "$target"
    verify "$target"
}
update() { /bin/bash Tools/update.sh "$candidate" "$target"; }
expect_rejection() {
    if update > "$root/update.log" 2>&1; then fail "Accepted $1"; fi
}
check_install() {
    [[ -d "$target" && ! -L "$target" ]] || fail "Missing or linked target"
    [[ $(/usr/bin/find "$install" -maxdepth 1 -name '*.app' -print) == "$target" ]] || fail "Extra app copy"
    for name in "Other file.txt" ".hidden"; do /usr/bin/cmp "$root/reference" "$install/$name"; done
    verify "$target"
    # Compare symlink targets directly, without walking framework aliases twice.
    /usr/bin/python3 - "$1" "$target" <<'PYTHON'
import filecmp, os, pathlib, sys
def tree(folder):
    return {p.relative_to(folder): (os.readlink(p) if p.is_symlink() else p.is_dir())
            for p in pathlib.Path(folder).rglob('*')}
a, b = map(pathlib.Path, sys.argv[1:])
entries = tree(a)
if entries != tree(b):
    raise SystemExit("Bundle paths or links differ")
for path, kind in entries.items():
    if kind is False and not filecmp.cmp(a / path, b / path, shallow=False):
        raise SystemExit("Changed bundle file: " + str(path))
PYTHON
}

prepare_candidate
expect_rejection "missing target"
[[ ! -e "$target" && ! -L "$target" ]] || fail "Created a missing target"

/usr/bin/ditto "$app" "$target"
/usr/bin/plutil -replace CFBundleVersion -string 1 "$plist"
resign_target
/usr/bin/ditto "$target" "$root/Expected old files"

prepare_candidate
printf 'tamper\n' >> "$candidate/Contents/Resources/PuTTY-LICENSE.txt"
if verify "$candidate" 2>/dev/null; then fail "Tampered fixture still verifies"; fi
expect_rejection "invalid signature"
check_install "$root/Expected old files"

prepare_candidate
/bin/mv "$target" "$root/Linked target.app"
/bin/ln -s "$root/Linked target.app" "$target"
expect_rejection "symlink destination"
[[ -L "$target" && $(/usr/bin/readlink "$target") == "$root/Linked target.app" ]] || fail "Changed symlink"
/bin/unlink "$target"
/bin/mv "$root/Linked target.app" "$target"
check_install "$root/Expected old files"

for pass in upgrade same-version; do
    prepare_candidate
    update
    [[ ! -e "$candidate" ]] || fail "Left an old app in the staging directory"
    check_install "$app"
    echo "PASS $pass update in place"
done

prepare_candidate
/usr/bin/plutil -replace CFBundleIdentifier -string example.unrelated "$plist"
resign_target
/usr/bin/ditto "$target" "$root/Expected unrelated files"
expect_rejection "unrelated bundle ID"
check_install "$root/Expected unrelated files"
echo "PASS refused missing target, invalid signature, symlink and unrelated bundle ID"
